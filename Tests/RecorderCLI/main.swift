// Runs the recorder alone, for testing. Usage: airchive-recorder update|list|status [--folder DIR] [--names]
import Foundation

let args = CommandLine.arguments
let folder = args.firstIndex(of: "--folder").flatMap { args.indices.contains($0 + 1) ? URL(fileURLWithPath: args[$0 + 1], isDirectory: true) : nil }
func nameForDisplay(_ s: String?) -> String { s.map { args.contains("--names") ? $0 : "\($0.prefix(1))… (\($0.count) chars)" } ?? "?" }

do {
    let recorder = try Recorder(folder: folder ?? HistoryStore.defaultFolder)
    switch args.dropFirst().first {
    case "update":
        let began = Date()
        print(try recorder.updateNow() ? "changed" : "no change", String(format: "in %.1fs", -began.timeIntervalSinceNow))
    case "list":
        let time = DateFormatter()
        time.dateFormat = "yyyy-MM-dd HH:mm:ss"
        for d in [TransferDirection.sent, .received] {
            for r in recorder.rows(d) {
                print(d.rawValue, time.string(from: r.start), "| files", r.fileCount.map { "\($0)" } ?? "?", "| links", r.linkCount.map { "\($0)" } ?? "?",
                      "| size", r.size.map { String(format: "%.1f MB", Double($0) / 1e6) } ?? "?", "|", r.outcome.rawValue, "|", nameForDisplay(r.name), "|", r.model ?? "?",
                      "| contact", r.contactID == nil ? "?" : "yes", "| device", r.deviceID == nil ? "?" : "yes", "| ended", r.end == nil ? "?" : "yes",
                      "|", r.files.map { nameForDisplay($0.name) + ($0.isTemporaryCopy ? " (temporary copy)" : $0.folder == nil ? " (no folder)" : "") })
            }
        }
    case "status": print("profile", recorder.isProfileMissing ? "missing" : "on")
    default: print("usage: airchive-recorder update|list|status [--folder DIR] [--names]")
    }
} catch {
    print(error.localizedDescription)
    exit(1)
}
