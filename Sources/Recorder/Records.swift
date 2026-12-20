import Foundation

enum TransferDirection: String { case sent, received }

enum TransferOutcome: String { case completed, declined, cancelled, failed, noAnswer, unknown }

/// One file in a transfer, as macOS logged it. It may no longer be there.
struct TransferFile: Equatable {
    let name: String
    let folder: String?             // nil: unknown

    var path: String? { folder.map { $0 == "/" ? "/" + name : $0 + "/" + name } }

    /// macOS deletes these, and the original is elsewhere.
    var isTemporaryCopy: Bool {
        guard let folder else { return false }
        let f = folder + "/"
        return f.hasPrefix("/var/folders/") || f.hasPrefix("/tmp/") || f.contains("/TemporaryItems/")
            || (f.contains("/Library/Containers/") && f.contains("/Data/tmp/"))
    }

    /// From a file URL in the log, with or without percent-encoding.
    init?(url: Substring) {
        guard url.hasPrefix("file://") else { return nil }
        let raw = String(url.dropFirst("file://".count))
        var p = raw.removingPercentEncoding ?? raw
        for real in ["/var/", "/tmp/"] where p.hasPrefix("/private" + real) { p.removeFirst("/private".count) }
        let last = (p as NSString).lastPathComponent
        guard !last.isEmpty, last != "/", last != "." else { return nil }
        self.init(name: last, folder: p.hasPrefix("/") ? (p as NSString).deletingLastPathComponent : nil)
    }

    init(name: String, folder: String?) { self.name = name; self.folder = folder }
}

/// One AirDrop transfer. nil always means unknown, never zero or empty.
struct TransferRecord: Equatable {
    let id: String                  // the same on every read of the same log lines
    let direction: TransferDirection
    let start: Date
    var end: Date?                  // nil: not seen to end; it may still be under way
    var outcome = TransferOutcome.unknown
    var fileCount: Int?
    var linkCount: Int?
    var name: String?               // the other device's name
    var model: String?
    var size: Int64?                // bytes
    var contactID: String?          // the other side's Contacts card
    var deviceID: String?           // the other device, as macOS names it when sending; the same on every send to it
    var files: [TransferFile] = []  // may be fewer than fileCount: macOS cuts long lines

    init(id: String, direction: TransferDirection, start: Date) { self.id = id; self.direction = direction; self.start = start }

    /// What two reads know together: the newer one wins, but unknown never replaces known.
    func updated(with new: TransferRecord) -> TransferRecord {
        var r = self
        r.end = new.end ?? end
        if new.outcome != .unknown { r.outcome = new.outcome }
        r.fileCount = new.fileCount ?? fileCount
        r.linkCount = new.linkCount ?? linkCount
        r.name = new.name ?? name
        r.model = new.model ?? model
        r.size = new.size ?? size
        r.contactID = new.contactID ?? contactID
        r.deviceID = new.deviceID ?? deviceID
        if new.files.count >= files.count { r.files = new.files }
        return r
    }
}

/// Whole microseconds since 1970: the log's own precision, and exact both ways.
extension Date {
    var logMicroseconds: Int64 { Int64((timeIntervalSince1970 * 1_000_000).rounded()) }
    init(logMicroseconds n: Int64) { self.init(timeIntervalSince1970: Double(n) / 1_000_000) }
}
