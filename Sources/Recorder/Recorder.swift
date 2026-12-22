import AppKit

/// Saves the AirDrop transfers macOS logs. Use it from the main thread.
final class Recorder {
    var onChange: () -> Void = {}       // saved rows changed
    var onStatus: () -> Void = {}       // isUpdating, lastUpdate, or lastError changed
    private(set) var isUpdating = false
    private(set) var lastUpdate: Date?
    private(set) var lastError: String?

    private let store: HistoryStore
    private let read: (Date) throws -> [LogLine]
    private let now: () -> Date
    private let watch: (@escaping () -> Void) -> LogReader.Watch
    private var watcher: LogReader.Watch?
    private let reading = DispatchQueue(label: "Airchive.Recorder", qos: .utility)
    private var again = false
    private var timer: Timer?
    private var due = Date.distantPast      // the next read
    private var isStarted = false
    private var quitting: NSObjectProtocol?

    /// The arguments other than the folder are for tests.
    init(folder: URL = HistoryStore.defaultFolder, read: @escaping (Date) throws -> [LogLine] = LogReader.read, now: @escaping () -> Date = { Date() },
         watch: @escaping (@escaping () -> Void) -> LogReader.Watch = LogReader.watchEnds) throws {
        store = try HistoryStore(folder: folder)
        self.read = read
        self.now = now
        self.watch = watch
        // Quitting the app runs no deinit, and a child process outlives its parent, so the watch is stopped here.
        quitting = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            self?.watcher?.stop()
            self?.watcher = nil
        }
    }

    deinit {
        watcher?.stop()
        if let quitting { NotificationCenter.default.removeObserver(quitting) }
    }

    /// While a saved transfer is under way, macOS's live log says when one ends, and a read then finishes its row. It stops
    /// once none is under way. Begun only by a read that saw the transfer start, so by the pane opening during one.
    private func watchWhileUnderWay() {
        let underWay = (try? store.isUnderWay(now: now())) ?? false
        if underWay, watcher?.isRunning() != true {
            watcher?.stop()                             // one that ended by itself
            watcher = watch { [weak self] in self?.update() }
        } else if !underWay {
            watcher?.stop()
            watcher = nil
        }
    }

    /// Whether macOS's live log is being watched for a transfer to end.
    var isWatching: Bool { watcher?.isRunning() == true }

    /// Reads now, and then whenever a day has passed since the last read that worked.
    func start() {
        guard !isStarted else { return }
        isStarted = true
        update()
        // A timer does not count time asleep, so it is set again on waking. Waking alone reads nothing.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.setTimer() }
        NotificationCenter.default.addObserver(forName: .NSSystemClockDidChange, object: nil, queue: .main) { [weak self] _ in self?.clockChanged() }
    }

    /// Reads at once if the clock was set back to before the last read, so what follows is not skipped.
    func clockChanged() {
        if let last = try? store.lastRead(), last > now() { update() } else { setTimer() }
    }

    private func setTimer() {
        guard isStarted, !isUpdating else { return }        // a read sets it when it ends
        timer?.invalidate()
        let wait = Self.timeLeft(until: due, now: now())
        let t = Timer(timeInterval: wait, repeats: false) { [weak self] _ in self?.update() }
        t.tolerance = wait / 10
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// From waking or a clock change to the next read. What is left, not the whole wait again: a Mac that often wakes would never reach it.
    static func timeLeft(until due: Date, now: Date) -> TimeInterval { min(max(due.timeIntervalSince(now), 1), 86_400) }

    /// A day after the last read that worked; an hour if the last try failed; never at once, so a failure cannot loop.
    static func nextReadDelay(lastRead: Date?, failed: Bool, now: Date) -> TimeInterval {
        if failed { return 3600 }
        let due = lastRead.map { min($0, now).addingTimeInterval(86_400).timeIntervalSince(now) } ?? 0
        return max(due, 60)
    }

    /// Spans when macOS dropped its log before it was read, newest first: "History may be incomplete from ... to ...".
    var gaps: [DateInterval] { (try? store.gaps()) ?? [] }

    func rows(_ direction: TransferDirection) -> [TransferRecord] {
        do { return try store.rows(direction) } catch {
            if lastError != error.localizedDescription { lastError = error.localizedDescription; onStatus() }
            return []
        }
    }

    func clear() throws {
        try store.clear(now: now())
        onChange()
    }

    /// Reads what is new, off the main thread. Called during a read, it reads once more after it.
    func update() {
        guard !isUpdating else { again = true; return }
        isUpdating = true
        onStatus()
        reading.async { [self] in
            let result = Result { try updateNow() }
            DispatchQueue.main.async { [self] in
                isUpdating = false
                switch result {
                case .success(let changed):
                    lastUpdate = now()
                    lastError = nil
                    if changed { onChange() }
                    watchWhileUnderWay()
                case .failure(let error): lastError = error.localizedDescription
                }
                due = now() + Self.nextReadDelay(lastRead: try? store.lastRead(), failed: lastError != nil, now: now())
                setTimer()
                onStatus()
                if again { again = false; update() }
            }
        }
    }

    /// Reads what is new and waits for it. True if any saved row changed.
    func updateNow() throws -> Bool {
        let began = now()
        let lines = try read(try store.nextReadStart(now: began))
        return try store.save(LogParser.transfers(lines), lines: lines.map(\.time), readBegan: began, now: now())
    }

    /// Without the logging profile macOS hides the count, name, size, and files of every transfer from then on.
    var isProfileMissing: Bool {
        let file = "/Library/Preferences/Logging/Subsystems/com.apple.sharing.plist"    // where macOS puts the profile's setting
        return !Self.unmasksAirDrop(NSDictionary(contentsOfFile: file) as? [String: Any] ?? [:])
    }

    static func unmasksAirDrop(_ settings: [String: Any]) -> Bool {
        for key in ["AirDropNW", "DEFAULT-OPTIONS"] {
            if let on = (settings[key] as? [String: Any])?["Enable-Private-Data"] as? Bool { return on }
        }
        return false
    }
}
