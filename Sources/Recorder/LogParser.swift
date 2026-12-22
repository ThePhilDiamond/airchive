import Foundation

/// Turns log lines into transfers.
///
/// Lines are told apart by their format string, which stays readable when macOS masks the values. They are joined into
/// transfers by the transfer's ID where a line carries one, and otherwise by the activity they were logged under. Two
/// transfers can be under way in one activity; a line that could belong to either is left out, never guessed.
///
/// Which lines carry names and counts was learned from AirDropAssistant (MIT, copyright its authors); no code is copied.
final class LogParser {
    /// A transfer being put together. `record` is nil until its ADD line.
    private final class Slot {
        var id: String?
        var record: TransferRecord?
        var waiting: [LogLine] = []
        var state: TransferOutcome?         // how it ended, by its last logged state
        var sign: TransferOutcome?          // declined, cancelled, or no answer, by another line
        var failed = false, uploaded = false
        var hidden = false                  // it met an error macOS masked, which may have been a cancel
        var places: Set<String> = []        // the activities it is open under

        var outcome: TransferOutcome {
            if let state { return state == .failed ? sign ?? .failed : state }
            if let sign { return sign == .cancelled && uploaded ? .unknown : sign }     // a cancel may come too late to matter
            return failed ? .failed : hidden ? .unknown : uploaded ? .completed : .unknown
        }
    }

    private var open: [String: [Slot]] = [:]        // by activity
    private var byID: [String: Slot] = [:]          // open and finished, by transfer ID
    private var early: [String: [LogLine]] = [:]    // lines naming a transfer not yet added
    private var all: [Slot] = []
    private var ids: Set<String> = []

    static func transfers(_ lines: [LogLine]) -> [TransferRecord] {
        let p = LogParser()
        lines.forEach(p.processLine)
        return p.all.compactMap { slot in
            guard var r = slot.record else { return nil }
            r.outcome = slot.outcome
            return r
        }
    }

    // MARK: Which transfer a line belongs to

    private static let starts = ["Starting send to", "Send StateMachine START", "Message id:"]

    private func processLine(_ l: LogLine) {
        let f = l.format
        let isService = f.hasPrefix("SDAirDropSendService.transfers ") || f.hasPrefix("SDAirDropReceiveService.transfers ")
        let process = "\(l.boot)/\(l.process)/"
        let activity = l.activity == 0 ? nil : process + "\(l.activity)"
        let id = Self.transferID(l).map { process + $0 }

        if isService, f.contains(".transfers ADD ") {
            let slot = slotForAdd(id, in: activity)
            var row = "\(l.time)-\(l.activity)"
            while !ids.insert(row).inserted { row += "+" }
            slot.record = TransferRecord(id: row, direction: f.hasPrefix("SDAirDropSend") ? .sent : .received, start: Date(logMicroseconds: l.time))
            all.append(slot)
            let before = slot.waiting + (id.flatMap { early.removeValue(forKey: $0) } ?? [])
            slot.waiting = []
            before.forEach { apply($0, to: slot) }
            return
        }
        guard let slot = slotForLine(id, in: activity, line: l, isService: isService) else { return }
        if slot.record == nil { slot.waiting.append(l) } else { apply(l, to: slot) }
        if isService, f.contains(".transfers REMOVE ") {
            slot.record?.end = Date(logMicroseconds: l.time)
            for place in slot.places { open[place]?.removeAll { $0 === slot } }
            slot.places = []
        }
    }

    private func openSlot(_ slot: Slot, in activity: String) {
        if slot.places.insert(activity).inserted { open[activity, default: []].append(slot) }
    }

    private func slotForAdd(_ id: String?, in activity: String?) -> Slot {
        let here = activity.flatMap { open[$0] } ?? []
        let unnamed = here.filter { $0.record == nil && (id == nil || $0.id == nil) }
        // An ID that already had an ADD is a new transfer, not more of the old one.
        let slot = id.flatMap { byID[$0] }.flatMap { $0.record == nil ? $0 : nil } ?? (unnamed.count == 1 ? unnamed[0] : Slot())
        if let id { slot.id = id; byID[id] = slot }
        if let activity { openSlot(slot, in: activity) }
        return slot
    }

    private func slotForLine(_ id: String?, in activity: String?, line: LogLine, isService: Bool) -> Slot? {
        let here = activity.flatMap { open[$0] } ?? []
        if let id {
            let isStart = line.format.hasPrefix("Send StateMachine START")
            if let known = byID[id], !(isStart && known.record?.end != nil) { return known }    // one that ended cannot start: its ID is used again
            let unnamed = here.filter { $0.id == nil }
            if here.count == 1, unnamed.count == 1 { unnamed[0].id = id; byID[id] = unnamed[0]; return unnamed[0] }
            if line.format.hasPrefix("Message id:") { early[id, default: []].append(line); return nil }
            // A transfer whose ADD is further on, or before this read began: hold its place, so its lines go to no other.
            guard let activity, isService || line.category.hasPrefix("AirDrop.") else { return nil }
            let slot = Slot()
            slot.id = id
            byID[id] = slot
            openSlot(slot, in: activity)
            return slot
        }
        if here.count == 1 {
            guard line.format.hasPrefix("Starting send to") else { return here[0] }
            if here[0].record != nil { return nil }                             // the start of another
            let others = here[0].waiting.filter { $0.format.hasPrefix("Starting send to") && $0.message != line.message }
            if others.isEmpty { return here[0] }
            here[0].waiting.removeAll { $0.format.hasPrefix("Starting send to") }    // two starts, and which is this one's is not known
            return nil
        }
        guard here.isEmpty, let activity, Self.starts.contains(where: line.format.hasPrefix) else { return nil }
        let slot = Slot()
        openSlot(slot, in: activity)
        return slot
    }

    private static func transferID(_ l: LogLine) -> String? {
        if l.category.hasPrefix("AirDrop."), l.category.count > 8 { return String(l.category.dropFirst(8)) }
        let pattern: String
        if l.format.contains("Service.transfers ") { pattern = #"^\S+ [A-Z]+ \{id: ([0-9A-Za-z-]+)[,}]"# }
        else if l.format.hasPrefix("Canceling send transfer") || l.format.hasPrefix("Canceling receive transfer")
                    || l.format.hasPrefix("Receiver cancelled transfer") { pattern = #" transfer ([0-9A-Za-z-]+)"# }
        else if l.format.hasPrefix("Transfer %s was cancelled") { pattern = #"^Transfer ([0-9A-Za-z-]+) was"# }
        else if l.format.hasPrefix("Message id:") { pattern = #"transferID: ([0-9A-Za-z-]+)\)"# }
        else { return nil }
        return firstCapture(pattern, l.message)
    }

    // MARK: What a line says

    private func apply(_ l: LogLine, to slot: Slot) {
        guard var r = slot.record else { return }
        defer { slot.record = r }
        let f = l.format, m = l.message
        func formatStarts(_ prefix: String) -> Bool { f.hasPrefix(prefix) }

        if formatStarts("Adding file items") || formatStarts("Adding URL items") {
            let n = Self.firstCapture(#"^Adding \w+ items \(count=(\d+)\)"#, m).flatMap { Int($0) }
            if formatStarts("Adding URL") { r.linkCount = n ?? r.linkCount; return }
            r.fileCount = [n, r.fileCount].compactMap { $0 }.max()
            if let at = m.range(of: " to request: [") {
                let found = Self.parseFiles(m[at.upperBound...], closing: "]")
                if found.count >= r.files.count { r.files = found }
            }
        } else if formatStarts("Passing real URLS to zipper") {
            if r.files.isEmpty, let at = m.range(of: "file://") { r.files = Self.parseFiles(m[at.lowerBound...], closing: "]") }
        } else if formatStarts("Zipper Update") {
            if let n = Self.firstCapture(#"TotalBytes = (\d+);"#, m) { r.size = Self.sizeFromDigits(n) ?? r.size }
        } else if formatStarts("Received ASK response"), r.direction == .sent {
            r.name = Self.firstCapture(#"ASK response Nm "(.+?)", Md "#, m) ?? r.name
            r.model = Self.firstCapture(#"", Md (?!nil,)(.+?), supportsContactExchange"#, m) ?? r.model
        } else if formatStarts("Starting send to") || formatStarts("Send StateMachine START") {
            // With several devices, or with the list cut short, which one it reached is not said here.
            guard m.hasSuffix("]") || m.hasSuffix("]}"), m.components(separatedBy: " Nm ").count == 2,
                  let to = Self.matches(#"Nm (.+?) Md (\S+) ID (\S+) CID (\S+)"#, m).first else { return }
            r.name = to[1] == "nil" ? nil : to[1]
            r.model = to[2] == "nil" ? nil : to[2]
            r.deviceID = to[3] == "nil" ? nil : to[3]
            r.contactID = to[4].hasSuffix(":ABPerson") ? to[4] : nil
        } else if formatStarts("Message id:"), r.direction == .received {            // untested
            r.name = Self.firstCapture(#"Nm "(.+?)""#, m) ?? r.name
            r.model = Self.firstCapture(#"\bMd ([^,]+),"#, m) ?? r.model
            r.fileCount = Self.firstCapture(#"files\.count: (\d+)"#, m).flatMap { Int($0) } ?? r.fileCount
        } else if formatStarts("Importing END {") {                                  // untested
            slot.uploaded = true
            if let at = m.range(of: "importedURLs: [") { Self.recordLandedFiles(m[at.upperBound...], &r) }
        } else if f.contains(".transfers UPDATE ") {
            guard let at = m.range(of: ", state: ") else { return }
            let state = m[at.upperBound...]
            if let n = Self.firstCapture(#"^\.transferring\(\d+/(\d+) \("#, String(state)) { r.size = Self.sizeFromDigits(n) ?? r.size }
            if let o = Self.outcomeFromState(String(state)) { slot.state = Self.clearerOutcome(o, slot.state) }
            if r.direction == .received, let u = state.range(of: "importedURLs: [") { Self.recordLandedFiles(state[u.upperBound...], &r) }    // untested
        } else if f.contains(".transfers ERROR ") {
            let error = m.range(of: "error: ").map { String(m[$0.upperBound...]) } ?? ""
            if error.hasPrefix("<private>") || error.hasPrefix("<mask.hash") { slot.hidden = true; return }
            let o = error.contains("Code=3072 ") || error.contains("Code=-999 ") ? .cancelled : Self.firstCapture(#"^\(?\.?(?:\w+\.)*(\w+)"#, error).flatMap(Self.outcomeNamed)
            slot.state = Self.clearerOutcome(o ?? .failed, slot.state)
        } else if formatStarts("Send StateMachine UPLOAD END") {
            slot.uploaded = true
        } else if formatStarts("ASK request timeout") {
            slot.sign = .noAnswer
        } else if formatStarts("Canceling send transfer") || formatStarts("Canceling receive transfer") || formatStarts("Receiver cancelled transfer")
                    || formatStarts("Transfer %s was cancelled") || formatStarts("Transfer cancelled at resolve step") {
            slot.sign = .cancelled
        } else if formatStarts("User did not accept request") || formatStarts("ASK declined") || f.hasSuffix("returning .decline") {
            slot.sign = .declined
        } else if formatStarts("UPLOAD response timeout") || formatStarts("Importing END - Failure") || formatStarts("No resolved endpoints")
                    || formatStarts("Receive StateMachine PostAccept FAILED") || formatStarts("Receive StateMachine PreChecks FAILED") {
            slot.failed = true
        }
    }

    /// How a transfer ended, by the names in its state: `.transferring(completed(...` is completed. Names are read only
    /// where macOS puts them, because the rest can hold a file's name, and a file can be called "declined".
    /// The failure names are the ones in macOS 27.2's Sharing framework; only completed has been seen in a real log.
    static func outcomeFromState(_ state: String) -> TransferOutcome? {
        guard let names = firstCapture(#"^((?:\.?\w+\()*\.?\w+)"#, state) else { return nil }
        if let o = outcomeNamed(names) { return o }
        guard names.range(of: "fail", options: .caseInsensitive) != nil else { return names.lowercased().contains("completed") ? .completed : nil }
        return firstCapture(#"failure: \.?(\w+)"#, state).flatMap(outcomeNamed) ?? .failed
    }

    /// A plain failure does not replace the reason for it.
    private static func clearerOutcome(_ new: TransferOutcome, _ old: TransferOutcome?) -> TransferOutcome {
        new == .failed && old != .completed ? old ?? new : new
    }

    /// Zero is macOS not knowing yet.
    private static func sizeFromDigits(_ digits: String) -> Int64? { Int64(digits).flatMap { $0 > 0 ? $0 : nil } }

    private static func outcomeNamed(_ s: String) -> TransferOutcome? {
        let s = s.lowercased()
        return s.contains("declined") ? .declined : s.contains("cancelled") ? .cancelled : s.contains("askdismissed") ? .noAnswer : nil
    }

    /// The file URLs in a list that began before `text`. With no closing mark the line was cut, perhaps partway through a
    /// path, so the last one is dropped.
    static func parseFiles(_ text: Substring, closing: Character) -> [TransferFile] {
        let whole = text.last == closing
        var urls = (whole ? text.dropLast() : text).components(separatedBy: ", file://").enumerated().map { $0 == 0 ? $1 : "file://" + $1 }
        if !whole { urls.removeLast() }
        return urls.compactMap { TransferFile(url: $0[...]) }
    }

    /// Where received files landed. Untested.
    private static func recordLandedFiles(_ text: Substring, _ r: inout TransferRecord) {
        guard let list = firstCapture(#"^([^\]]*)\]"#, String(text)) else { return }
        let found = parseFiles((list + "]")[...], closing: "]")
        if found.count >= r.files.count { r.files = found }
        r.fileCount = r.fileCount ?? (found.isEmpty ? nil : found.count)
    }

    private static var compiled: [String: NSRegularExpression] = [:]
    private static let lock = NSLock()

    static func matches(_ pattern: String, _ s: String) -> [[String]] {
        lock.lock()
        let re = compiled[pattern] ?? { let r = try! NSRegularExpression(pattern: pattern, options: .dotMatchesLineSeparators); compiled[pattern] = r; return r }()
        lock.unlock()
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { m in
            (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
        }
    }

    static func firstCapture(_ pattern: String, _ s: String) -> String? { matches(pattern, s).first?[1] }
}
