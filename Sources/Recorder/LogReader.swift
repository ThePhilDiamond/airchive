import Foundation

/// One line of the system log, from `log show --style ndjson`.
struct LogLine {
    let time: Int64                 // microseconds since 1970
    let boot: String, process: Int, activity: UInt64
    let category, format, message: String

    init?(json: Data) {
        // A line cut partway through a letter is not valid text, but the rest of it still counts.
        guard let d = ((try? JSONSerialization.jsonObject(with: json))
                ?? (try? JSONSerialization.jsonObject(with: Data(String(decoding: json, as: UTF8.self).utf8)))) as? [String: Any],
              let stamp = d["timestamp"] as? String, let time = LogLine.microseconds(stamp),
              let format = d["formatString"] as? String, let message = d["eventMessage"] as? String,
              let category = d["category"] as? String else { return nil }
        self.time = time
        boot = d["bootUUID"] as? String ?? ""
        process = (d["processID"] as? NSNumber)?.intValue ?? 0
        activity = (d["activityIdentifier"] as? NSNumber)?.uint64Value ?? 0
        self.category = category
        self.format = format
        self.message = message.replacingOccurrences(of: "\0", with: "")     // SQLite would end the text there
    }

    /// "2026-01-02 10:20:30.123456-0500", whatever the Mac's own time zone is now.
    static func microseconds(_ s: String) -> Int64? {
        let u = Array(s.utf8)
        guard u.count >= 31, u[4] == 45, u[7] == 45, u[10] == 32, u[13] == 58, u[16] == 58, u[19] == 46 else { return nil }
        func parseDigits(_ a: Int, _ b: Int) -> Int64? {
            var v: Int64 = 0
            for c in u[a..<b] { guard c >= 48, c <= 57 else { return nil }; v = v * 10 + Int64(c - 48) }
            return v
        }
        guard let y = parseDigits(0, 4), let mo = parseDigits(5, 7), let d = parseDigits(8, 10), let h = parseDigits(11, 13), let mi = parseDigits(14, 16),
              let sec = parseDigits(17, 19), let us = parseDigits(20, 26), u[26] == 43 || u[26] == 45, let oh = parseDigits(27, 29), let om = parseDigits(29, 31) else { return nil }
        var t = tm()
        t.tm_year = Int32(y - 1900); t.tm_mon = Int32(mo - 1); t.tm_mday = Int32(d)
        t.tm_hour = Int32(h); t.tm_min = Int32(mi); t.tm_sec = Int32(sec)
        let offset = (oh * 3600 + om * 60) * (u[26] == 45 ? -1 : 1)
        return (Int64(timegm(&t)) - offset) * 1_000_000 + us
    }
}

enum LogReader {
    struct Failure: LocalizedError { let errorDescription: String? }

    /// AirDrop's own lines since a time. Blocks; call it off the main thread.
    static func read(from start: Date) throws -> [LogLine] {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        p.arguments = ["show", "--start", "@\(Int64(start.timeIntervalSince1970.rounded(.down)))", "--style", "ndjson", "--predicate",
                       #"subsystem == "com.apple.sharing" AND process == "sharingd" AND (category == "AirDropNW" OR category BEGINSWITH "AirDrop.")"#]
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice         // not a second pipe: an unread one that fills would hang it
        do { try p.run() } catch { throw Failure(errorDescription: "The system log could not be opened.") }
        let tooLong = DispatchWorkItem {
            p.terminate()
            DispatchQueue.global().asyncAfter(deadline: .now() + 10) { if p.isRunning { kill(p.processIdentifier, SIGKILL) } }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 300, execute: tooLong)
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        tooLong.cancel()
        guard p.terminationReason == .exit, p.terminationStatus == 0 else { throw Failure(errorDescription: "The system log could not be read.") }
        return try lines(data)
    }

    /// Calls `ended` soon after macOS logs the end of any AirDrop transfer, until the returned stop is called. `log stream`
    /// costs next to nothing while nothing is logged (measured 9 December 2026).
    static func watchEnds(_ ended: @escaping () -> Void) -> Watch {
        watchProgram(ended, run: "/usr/bin/log", ["stream", "--style", "ndjson", "--predicate",
              #"subsystem == "com.apple.sharing" AND process == "sharingd" AND category == "AirDropNW" AND eventMessage CONTAINS ".transfers REMOVE ""#])
    }

    /// `watchEnds` with another program in place of `log stream`, for tests.
    static func watchProgram(_ ended: @escaping () -> Void, run program: String, _ arguments: [String]) -> Watch {
        let p = Process(), out = Pipe(), reader = out.fileHandleForReading
        final class Flag { var on = false }
        let stopped = Flag()                            // read and set on the main thread
        p.executableURL = URL(fileURLWithPath: program)
        p.arguments = arguments
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        reader.readabilityHandler = { h in
            let data = h.availableData
            // Nothing to read means the program has ended. Left set, the handler would be called again at once, without end.
            guard !data.isEmpty else { h.readabilityHandler = nil; return }
            // Its first line is a plain note; each line after it is one end. A moment later the transfer's last lines are logged too.
            if data.range(of: Data("\"eventMessage\"".utf8)) != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { if !stopped.on { ended() } } }
        }
        do { try p.run() } catch { return Watch(stop: {}, isRunning: { false }) }
        return Watch(stop: { stopped.on = true; reader.readabilityHandler = nil; if p.isRunning { p.terminate() } }, isRunning: { p.isRunning },
                     isListening: { reader.readabilityHandler != nil })
    }

    struct Watch {
        let stop: () -> Void
        let isRunning: () -> Bool
        var isListening: () -> Bool = { false }     // for tests: whether its output is still being read
    }

    static func lines(_ data: Data) throws -> [LogLine] {
        let all = data.split(separator: 10)
        // `log` ends with {"count":…,"finished":1}. Without it the read stopped early, and must not count as done.
        guard let last = all.last, let end = (try? JSONSerialization.jsonObject(with: Data(last))) as? [String: Any],
              (end["finished"] as? NSNumber)?.intValue == 1 else { throw Failure(errorDescription: "The system log was not read to the end.") }
        return all.compactMap { line in autoreleasepool { LogLine(json: Data(line)) } }
    }
}
