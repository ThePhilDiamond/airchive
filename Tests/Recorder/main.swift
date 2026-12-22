// Tests on made-up log lines. Every name, path, and ID here is invented.
import AppKit
import SQLite3

var failures = 0, checks = 0
func check(_ ok: @autoclosure () throws -> Bool, _ what: String) {
    checks += 1
    let good = (try? ok()) ?? false
    if !good { failures += 1; print("FAIL  ", what) }
}

// MARK: Making log lines

let t0 = Date(timeIntervalSince1970: 1_800_000_000)
let stamp: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(secondsFromGMT: -5 * 3600)
    f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
    return f
}()

func logLine(_ s: Double, _ activity: UInt64, _ format: String, _ message: String, category: String = "AirDropNW", process: Int = 700) -> LogLine {
    let d: [String: Any] = ["timestamp": stamp.string(from: t0 + s) + "000-0500", "bootUUID": "BOOT", "processID": process, "activityIdentifier": activity,
                            "category": category, "formatString": format, "eventMessage": message]
    return LogLine(json: try! JSONSerialization.data(withJSONObject: d))!
}

let P = "<private>"
func serviceLine(_ d: String, _ verb: String, _ id: String, _ s: Double, _ a: UInt64, state: String? = nil) -> LogLine {
    let rest = state.map { ", state: \($0)" } ?? ""
    return logLine(s, a, "SDAirDrop\(d)Service.transfers \(verb) {id: %s\(state == nil ? "" : ", state: %s")}", "SDAirDrop\(d)Service.transfers \(verb) {id: \(id)\(rest)}")
}
func addLine(_ id: String, _ s: Double, _ a: UInt64, _ d: String = "Send") -> LogLine { serviceLine(d, "ADD", id, s, a) }
func stateLine(_ id: String, _ s: Double, _ a: UInt64, _ v: String, _ d: String = "Send") -> LogLine { serviceLine(d, "UPDATE", id, s, a, state: v) }
func removeLine(_ id: String, _ s: Double, _ a: UInt64, _ d: String = "Send") -> LogLine { serviceLine(d, "REMOVE", id, s, a) }
func startLine(_ id: String, _ s: Double, _ a: UInt64, name: String = "nil", contact: String = "C1:ABPerson") -> LogLine {
    logLine(s, a, "Send StateMachine START %s {initialEndpoints: %s}", "Send StateMachine START \(id) {initialEndpoints: [\(endpoint(name, contact))]}", category: "AirDrop.\(id)")
}
func endpoint(_ name: String, _ contact: String) -> String { "Application Service <E1 Nm \(name) Md MacBookPro99,9 ID D1 CID \(contact) AU true>" }
func startingLine(_ s: Double, _ a: UInt64, _ name: String, _ contact: String) -> LogLine { logLine(s, a, "Starting send to %s", "Starting send to [\(endpoint(name, contact))]") }
func errorLine(_ id: String, _ s: Double, _ a: UInt64, _ text: String) -> LogLine {
    logLine(s, a, "SDAirDropSendService.transfers ERROR {id: %s, error: %@}", "SDAirDropSendService.transfers ERROR {id: \(id), error: \(text)}")
}
func fileItemsLine(_ list: String, _ count: String, _ s: Double, _ a: UInt64) -> LogLine {
    logLine(s, a, "Adding file items (count=%ld) to request: %{private,mask.hash}s", "Adding file items (count=\(count)) to request: \(list)")
}
func urlItemsLine(_ count: String, _ s: Double, _ a: UInt64) -> LogLine {
    logLine(s, a, "Adding URL items (count=%ld) to request: %{private,mask.hash}s", "Adding URL items (count=\(count)) to request: []")
}
func answerLine(_ name: String, _ s: Double, _ a: UInt64) -> LogLine {
    logLine(s, a, "Received ASK response {response: %s}", "Received ASK response {response: ASK response Nm \"\(name)\", Md MacBook Pro, supportsContactExchange false}")
}
func zipperLine(_ n: String, _ s: Double, _ a: UInt64) -> LogLine { logLine(s, a, "Zipper Update: %s", "Zipper Update: {\n    TotalBytes = \(n);\n}") }
func fixedLine(_ text: String, _ s: Double, _ a: UInt64, category: String = "AirDropNW") -> LogLine { logLine(s, a, text, text, category: category) }
func uploadEndLine(_ id: String, _ s: Double, _ a: UInt64) -> LogLine { fixedLine("Send StateMachine UPLOAD END", s, a, category: "AirDrop.\(id)") }

/// A whole send, in the order macOS logged the real one.
func sendLines(_ id: String, at s: Double, _ a: UInt64, name: String = "Ada's Mac", count: Int = 1, list: String = "[file:///Users/ada/Papers/a.pdf]", size: Int = 5000) -> [LogLine] {
    [logLine(s, a, "Starting send to %s", "Starting send to [Application Service <E1 Nm nil Md MacBookPro99,9 ID D1 CID C1:ABPerson AU true>]"),
     startLine(id, s + 0.001, a), addLine(id, s + 0.005, a), stateLine(id, s + 0.006, a, ".created"),
     fixedLine("Send StateMachine ASK START", s + 0.007, a, category: "AirDrop.\(id)"),
     stateLine(id, s + 0.008, a, ".waitingForAskResponse"), urlItemsLine("0", s + 0.009, a), fileItemsLine(list, "\(count)", s + 0.01, a),
     answerLine(name, s + 3, a), zipperLine("\(size)", s + 3.1, a), stateLine(id, s + 3.2, a, ".transferring(10/\(size) (0.20% - 4s left)"),
     uploadEndLine(id, s + 5, a), stateLine(id, s + 5.1, a, ".transferring(completed(file://./a b.pdf)"), removeLine(id, s + 5.2, a)]
}
/// The same send as macOS logs it without the profile.
func maskedSendLines(_ id: String, at s: Double, _ a: UInt64) -> [LogLine] {
    [logLine(s, a, "Starting send to %s", "Starting send to \(P)"),
     logLine(s + 0.001, a, "Send StateMachine START %s {initialEndpoints: %s}", "Send StateMachine START \(P) {initialEndpoints: \(P)}", category: "AirDrop.\(id)"),
     addLine(P, s + 0.005, a), stateLine(P, s + 0.006, a, P), urlItemsLine(P, s + 0.009, a), fileItemsLine("<mask.hash: 'abc='>", P, s + 0.01, a),
     logLine(s + 3, a, "Received ASK response {response: %s}", "Received ASK response {response: \(P)}"), logLine(s + 3.1, a, "Zipper Update: %s", "Zipper Update: \(P)"),
     uploadEndLine(id, s + 5, a), stateLine(P, s + 5.1, a, P), removeLine(P, s + 5.2, a)]
}
func parse(_ l: [LogLine]) -> [TransferRecord] { LogParser.transfers(l.sorted { $0.time < $1.time }) }

// MARK: One transfer

do {
    let r = parse(sendLines("AAAA0001", at: 0, 11))
    check(r.count == 1, "one send is one transfer")
    check(r[0].direction == .sent && r[0].outcome == .completed, "it is sent, and completed")
    check(r[0].fileCount == 1 && r[0].linkCount == 0 && r[0].size == 5000, "its counts and size")
    check(r[0].name == "Ada's Mac" && r[0].model == "MacBook Pro" && r[0].contactID == "C1:ABPerson", "its name, model, and contact")
    check(r[0].files == [TransferFile(name: "a.pdf", folder: "/Users/ada/Papers")], "its file")
    check(abs(r[0].start.timeIntervalSince(t0) - 0.005) < 0.0005 && abs(r[0].end!.timeIntervalSince(t0) - 5.2) < 0.0005, "its start and end")
    let m = parse(maskedSendLines("AAAA0001", at: 0, 11))
    check(m.count == 1 && m[0].outcome == .completed && m[0].end != nil, "a masked send still has its outcome and end")
    check(m[0].fileCount == nil && m[0].linkCount == nil && m[0].size == nil && m[0].name == nil && m[0].model == nil && m[0].contactID == nil && m[0].files.isEmpty, "what is masked stays unknown")
    let named = parse([startLine("AAAA0001", 0, 11, name: "Bo's Phone"), addLine("AAAA0001", 1, 11), removeLine("AAAA0001", 2, 11)])
    check(parse([addLine("AAAA0001", 0, 11), zipperLine("7000", 1, 11)])[0].size == 7000, "size, before any progress")
    check(named[0].name == "Bo's Phone" && named[0].model == "MacBookPro99,9", "with no answer, the name seen while browsing")
    let two = parse([logLine(0, 11, "Starting send to %s", "Starting send to [<E1 Nm One Md A1 ID D CID x>, <E2 Nm Two Md A2 ID D CID y>]"), addLine("AAAA0001", 1, 11)])
    check(two[0].name == nil && two[0].model == nil, "of two names, neither is guessed")
    func recordFromList(_ list: String) -> TransferRecord { parse([logLine(0, 11, "Starting send to %s", "Starting send to " + list), addLine("AAAA0001", 1, 11)])[0] }
    check(recordFromList("[\(endpoint("Ada", "C9:ABPerson")), <E2 Nm B").name == nil, "nor is the first of a list cut short")
    check(recordFromList("[\(endpoint("Ada", "C9:ABPerson")), <E2").name == nil, "wherever it is cut")
    let half = recordFromList("[<E1 Nm One Md A1 ID D AU true>, <E2 Nm Two Md A2 ID D CID C2:ABPerson AU true>]")
    check(half.name == nil && half.contactID == nil, "nor is one read across two")
    check(recordFromList("[\(endpoint("Ada", "C9:ABPerson"))]").contactID == "C9:ABPerson" && recordFromList("[\(endpoint("Ada", "C9:ABPerson"))]").deviceID == "D1", "one alone is, with its device")
    check(half.deviceID == nil && recordFromList("[<E1 Nm Ada Md A1 ID nil CID x AU true>]").deviceID == nil, "two give no device, nor does nil")
    var known = TransferRecord(id: "x", direction: .sent, start: t0); known.deviceID = "D1"
    check(known.updated(with: TransferRecord(id: "x", direction: .sent, start: t0)).deviceID == "D1", "an unknown device does not replace a known one")
    check(parse([startLine("AAAA0001", 0, 11), addLine("AAAA0001", 1, 11), logLine(2, 11, "Received ASK response {response: %s}", "Received ASK response {response: ASK response Nm \"Bo\", Md nil, supportsContactExchange false}")])[0].model == "MacBookPro99,9", "a model of nil is no model")
    let zero = parse([addLine("AAAA0001", 0, 11), zipperLine("0", 1, 11), stateLine("AAAA0001", 2, 11, ".transferring(0/0 (0% - 0s left)")])[0]
    check(zero.size == nil, "a size of zero is unknown")
    check(parse([addLine("AAAA0001", 0, 11), zipperLine("7", 1, 11), zipperLine("99999999999999999999", 2, 11), stateLine("AAAA0001", 3, 11, ".transferring(0/99999999999999999999 (")])[0].size == 7, "a size too big to hold changes nothing")
    let twice = parse([addLine("AAAA0001", 0, 11), addLine("BBBB0002", 0, 11), removeLine("AAAA0001", 1, 11), stateLine("BBBB0002", 2, 11, ".completedSuccessfully")])
    check(twice.count == 2 && twice[0].id != twice[1].id, "two that start in the same microsecond are two")
    check(parse(sendLines("AAAA0001", at: 0, 11, name: "The \"Big\" Mac, really"))[0].name == "The \"Big\" Mac, really", "quotes and commas in a name")
}

// MARK: Counts and lists

do {
    func recordWithFiles(_ list: String, _ n: Int) -> TransferRecord { parse(sendLines("AAAA0001", at: 0, 11, count: n, list: list))[0] }
    let twelve = (1...12).map { "file:///Users/ada/Photos/p\($0).jpg" }
    let full = recordWithFiles("[" + twelve.joined(separator: ", ") + "]", 12)
    check(full.fileCount == 12 && full.files.count == 12 && full.files[11].name == "p12.jpg", "twelve files, not two")
    let cut = recordWithFiles("[" + twelve.prefix(7).joined(separator: ", ") + ", file:///Users/ada/Pho", 12)
    check(cut.fileCount == 12 && cut.files.count == 7, "a list cut short keeps the count and the whole paths")
    check(recordWithFiles("[file:///Users/ada/Pho", 12).files.isEmpty, "a list cut in its first path keeps none")
    check(recordWithFiles("[file:///Users/ada/A%20b,%20c%5D.pdf, file:///Users/ada/d.pdf]", 2).files.map(\.name) == ["A b, c].pdf", "d.pdf"], "spaces, commas, and brackets in a file's name")
    check(recordWithFiles("[file:///Users/ada/100%.pdf]", 1).files.map(\.name) == ["100%.pdf"], "a stray percent sign")
    let t = recordWithFiles("[file:///private/var/folders/x/y/T/TemporaryItems/z/Trip/]", 1).files[0]
    check(t.name == "Trip" && t.isTemporaryCopy && t.path == "/var/folders/x/y/T/TemporaryItems/z/Trip", "a temporary copy of a folder")
    check(!TransferFile(name: "a", folder: "/Users/ada/tmp").isTemporaryCopy && !TransferFile(name: "a", folder: nil).isTemporaryCopy, "an ordinary place is not a temporary copy")
    check(TransferFile(name: "a", folder: "/Users/ada/Library/Containers/app/Data/tmp/x").isTemporaryCopy, "an app's own temporary folder is")
    check(parse([addLine("AAAA0001", 0, 11), urlItemsLine("3", 1, 11)])[0].linkCount == 3, "links are counted")
    let shorter = parse([addLine("AAAA0001", 0, 11), fileItemsLine("[file:///a/1, file:///a/2, file:///a/3]", "3", 1, 11), fileItemsLine("[file:///a/3]", "1", 2, 11)])[0]
    check(shorter.fileCount == 3 && shorter.files.count == 3, "a shorter second list takes nothing away")
    let noList = parse([addLine("AAAA0001", 0, 11), logLine(1, 11, "Passing real URLS to zipper %s", "Passing real URLS to zipper [file:///private/var/folders/q/b.pdf]")])[0]
    check(noList.files.map(\.name) == ["b.pdf"], "the second list is used when the first is missing")
}

// MARK: Outcomes

do {
    func outcomeAfter(_ l: [LogLine]) -> TransferOutcome { parse([addLine("AAAA0001", 0, 11)] + l)[0].outcome }
    let bye = removeLine("AAAA0001", 9, 11)
    check(outcomeAfter([stateLine("AAAA0001", 5, 11, ".completedSuccessfully(metrics: x)"), bye]) == .completed, "completed, by its state")
    check(outcomeAfter([uploadEndLine("AAAA0001", 5, 11), bye]) == .completed, "completed, by the upload")
    check(outcomeAfter([stateLine("AAAA0001", 5, 11, ".transferFailed(metrics: x, failure: .receiverDeclined)"), bye]) == .declined, "declined")
    check(outcomeAfter([stateLine("AAAA0001", 5, 11, ".transferFailed(.cancelled)"), bye]) == .cancelled, "cancelled, by its state")
    check(outcomeAfter([logLine(5, 99, "Canceling send transfer %s", "Canceling send transfer AAAA0001"), bye]) == .cancelled, "cancelled, by a line from another activity")
    check(outcomeAfter([logLine(5, 0, "Transfer %s was cancelled.", "Transfer AAAA0001 was cancelled."), bye]) == .cancelled, "cancelled, by a line from no activity")
    check(outcomeAfter([logLine(5, 99, "Canceling send transfer %s", "Canceling send transfer BBBB0002"), bye]) == .unknown, "another transfer's cancel is not this one's")
    check(outcomeAfter([logLine(5, 99, "Canceling send transfer %s", "Canceling send transfer AAAA0001"), stateLine("AAAA0001", 6, 11, ".transferFailed(x)"), bye]) == .cancelled, "a cancel explains a failure")
    check(outcomeAfter([logLine(5, 99, "Canceling send transfer %s", "Canceling send transfer AAAA0001"), stateLine("AAAA0001", 6, 11, ".completedSuccessfully(x)"), bye]) == .completed, "a cancel that came too late")
    check(outcomeAfter([fixedLine("ASK request timeout", 5, 11), bye]) == .noAnswer, "no answer")
    check(outcomeAfter([fixedLine("ASK request timeout", 5, 11), stateLine("AAAA0001", 6, 11, ".transferFailed(x)"), bye]) == .noAnswer, "no answer explains a failure")
    check(outcomeAfter([stateLine("AAAA0001", 5, 11, ".transferFailed(x, failure: .streamError)"), bye]) == .failed, "failed, by its state")
    check(outcomeAfter([fixedLine("UPLOAD response timeout", 5, 11), bye]) == .failed, "failed, by a line")
    check(outcomeAfter([logLine(5, 11, "SDAirDropSendService.transfers ERROR {id: %s, error: %@}", "SDAirDropSendService.transfers ERROR {id: AAAA0001, error: badResponse}"), bye]) == .failed, "failed, by an error")
    check(outcomeAfter([logLine(5, 11, "SDAirDropSendService.transfers ERROR {id: %s, error: %@}", "SDAirDropSendService.transfers ERROR {id: AAAA0001, error: receiverDeclined}"), bye]) == .declined, "declined, by an error")
    check(outcomeAfter([logLine(5, 11, "SDAirDropSendService.transfers ERROR {id: %s, error: %@}", "SDAirDropSendService.transfers ERROR {id: AAAA0001, error: Error Domain=NSCocoaErrorDomain Code=3072 \"x\"}"), bye]) == .cancelled, "cancelled, by an error's number")
    check(outcomeAfter([stateLine("AAAA0001", 5, 11, ".transferFailed(x, failure: .receiverDeclined)"), errorLine("AAAA0001", 6, 11, "badResponse"), bye]) == .declined, "a plain error does not hide a decline")
    check(outcomeAfter([errorLine("AAAA0001", 5, 11, "receiverDeclined"), stateLine("AAAA0001", 6, 11, ".transferFailed(x)"), bye]) == .declined, "nor does a plain failure")
    check(outcomeAfter([stateLine("AAAA0001", 5, 11, ".transferFailed(x)"), errorLine("AAAA0001", 6, 11, "receiverDeclined"), bye]) == .declined, "a reason replaces a plain failure")
    check(outcomeAfter([stateLine("AAAA0001", 5, 11, ".transferring(completed(file://./x)"), errorLine("AAAA0001", 6, 11, "badResponse"), bye]) == .failed, "a failure after all was sent is a failure")
    check(outcomeAfter([uploadEndLine("AAAA0001", 5, 11), errorLine("AAAA0001", 6, 11, P), bye]) == .unknown, "an error that is masked may be a cancel")
    check(outcomeAfter([stateLine("AAAA0001", 5, 11, ".transferFailed(x, failure: .receiverDeclined)"), errorLine("AAAA0001", 6, 11, P), bye]) == .declined, "and changes nothing known")
    check(outcomeAfter([uploadEndLine("AAAA0001", 5, 11), logLine(6, 99, "Canceling send transfer %s", "Canceling send transfer AAAA0001"), bye]) == .unknown, "a cancel after all was sent may be too late")
    check(outcomeAfter([bye]) == .unknown, "an end with no sign of how is unknown")
    check(outcomeAfter([stateLine("AAAA0001", 5, 11, ".transferring(.notStarted)")]) == .unknown, "one still under way is unknown")
    check(outcomeAfter([stateLine("AAAA0001", 5, 11, ".transferring(completed(file://./I declined.pdf)"), bye]) == .completed, "a file called declined")
    check(outcomeAfter([stateLine("AAAA0001", 5, 11, ".transferFailed(x, url: file:///Users/ada/(declined).pdf, failure: .streamError)"), bye]) == .failed, "a file called (declined).pdf in a failure")
    check(outcomeAfter([logLine(5, 11, "SDAirDropSendService.transfers ERROR {id: %s, error: %@}", "SDAirDropSendService.transfers ERROR {id: AAAA0001, error: Error Domain=X Code=1 \"/Users/ada/cancelled.pdf\"}"), bye]) == .failed, "a file called cancelled in an error")
    check(parse([addLine("AAAA0001", 0, 11)])[0].end == nil, "no end line, no end")
}

// MARK: Overlapping transfers

do {
    let a = sendLines("AAAA0001", at: 0, 11, name: "Ada's Mac", count: 12, list: "[file:///a/1]", size: 1), b = sendLines("BBBB0002", at: 1, 22, name: "Bo's Mac", count: 3, list: "[file:///b/2]", size: 2)
    let r = parse(a + b)
    check(r.count == 2 && r[0].name == "Ada's Mac" && r[0].fileCount == 12 && r[0].size == 1 && r[1].name == "Bo's Mac" && r[1].fileCount == 3 && r[1].size == 2, "two sends at once keep their own values")
    let m = parse(maskedSendLines("AAAA0001", at: 0, 11) + maskedSendLines("BBBB0002", at: 1, 22))
    check(m.count == 2 && m.allSatisfy { $0.outcome == .completed && $0.end != nil }, "two masked sends at once")

    // One send to two people may share one activity.
    let same = parse([startLine("AAAA0001", 0, 11), addLine("AAAA0001", 0.1, 11), startLine("BBBB0002", 0.2, 11), addLine("BBBB0002", 0.3, 11), fileItemsLine("[file:///a/1]", "5", 1, 11),
                      answerLine("Ada's Mac", 2, 11), answerLine("Bo's Mac", 3, 11), stateLine("AAAA0001", 4, 11, ".transferFailed(failure: .receiverDeclined)"), removeLine("AAAA0001", 4.1, 11),
                      stateLine("BBBB0002", 5, 11, ".completedSuccessfully"), removeLine("BBBB0002", 5.1, 11)])
    check(same.count == 2 && same[0].outcome == .declined && same[1].outcome == .completed, "two in one activity keep their own outcomes")
    check(same.allSatisfy { $0.name == nil && $0.fileCount == nil }, "a line that could be either's is neither's")
    let later = parse(sendLines("AAAA0001", at: 0, 11, name: "Ada's Mac") + sendLines("BBBB0002", at: 60, 11, name: "Bo's Mac"))
    check(later.count == 2 && later[0].name == "Ada's Mac" && later[1].name == "Bo's Mac", "two in a row in one activity")
    let maskedRow = parse(maskedSendLines("AAAA0001", at: 0, 11) + maskedSendLines("BBBB0002", at: 60, 11))
    check(maskedRow.count == 2 && maskedRow.allSatisfy { $0.end != nil && $0.outcome == .completed }, "two masked in a row in one activity")
    // A read that begins after Ada's ADD must not give her lines to Bo.
    let cut = parse([stateLine("AAAA0001", 0, 11, ".waitingForAskResponse"), startLine("BBBB0002", 1, 11), addLine("BBBB0002", 1.1, 11), answerLine("Ada's Mac", 2, 11), removeLine("AAAA0001", 3, 11), answerLine("Bo's Mac", 4, 11)])
    check(cut.count == 1 && cut[0].name == "Bo's Mac", "a transfer that began before the read keeps its lines")
    let reused = parse(sendLines("AAAA0001", at: 0, 11) + sendLines("AAAA0001", at: 60, 22))
    check(reused.count == 2 && reused[0].id != reused[1].id && reused.allSatisfy { $0.end != nil }, "an ID used again is a second transfer")
    let bare = parse([addLine("AAAA0001", 0, 11), removeLine("AAAA0001", 1, 11), addLine("AAAA0001", 60, 22), removeLine("AAAA0001", 61, 22)])
    check(bare.count == 2 && bare[0].end! < bare[1].start, "even with nothing before it")
    let again = parse([startLine("AAAA0001", 0, 11, name: "Ada", contact: "CA:ABPerson"), addLine("AAAA0001", 1, 11), removeLine("AAAA0001", 2, 11), startLine("AAAA0001", 60, 22, name: "Bo", contact: "CB:ABPerson"), addLine("AAAA0001", 61, 22)])
    check(again.map(\.name) == ["Ada", "Bo"] && again.map(\.contactID) == ["CA:ABPerson", "CB:ABPerson"], "and leaves the first its name")
    // Bo's send begins while Ada's is under way in the same activity.
    let joined = parse([startingLine(0, 11, "Ada", "CA:ABPerson"), startLine("AAAA0001", 0.1, 11, name: "Ada", contact: "CA:ABPerson"), addLine("AAAA0001", 0.2, 11), startingLine(1, 11, "Bo", "CB:ABPerson"),
                        startLine("BBBB0002", 1.1, 11, name: "Bo", contact: "CB:ABPerson"), addLine("BBBB0002", 1.2, 11), removeLine("AAAA0001", 2, 11), removeLine("BBBB0002", 3, 11)])
    check(joined.map(\.name) == ["Ada", "Bo"] && joined.map(\.contactID) == ["CA:ABPerson", "CB:ABPerson"], "a second send's start is not the first one's")
    let nameless = parse([addLine("AAAA0001", 0, 11), startingLine(1, 11, "Bo", "CB:ABPerson"), addLine("BBBB0002", 1.2, 11)])
    check(nameless.allSatisfy { $0.name == nil && $0.contactID == nil }, "nor is it anyone's, when only it names them")
    let both = parse([startingLine(0, 11, "Ada", "CA:ABPerson"), startingLine(0.1, 11, "Bo", "CB:ABPerson"), addLine("AAAA0001", 1, 11)])
    check(both[0].name == nil && both[0].contactID == nil, "of two starts, neither is guessed")
    let repeated = parse([startingLine(0, 11, "Ada", "CA:ABPerson"), startingLine(0.1, 11, "Ada", "CA:ABPerson"), addLine("AAAA0001", 1, 11)])
    check(repeated[0].name == "Ada", "the same start twice is one")
    let wrong = parse([startingLine(0, 11, "Bo", "CB:ABPerson"), startLine("AAAA0001", 0.1, 11, name: "Ada", contact: "nil"), addLine("AAAA0001", 1, 11)])
    check(wrong[0].name == "Ada" && wrong[0].contactID == nil, "a start with the transfer's own ID is the one believed")
    let restarted = parse([addLine("AAAA0001", 0, 11), logLine(1, 11, "Received ASK response {response: %s}", "Received ASK response {response: ASK response Nm \"Bo\", Md X, supportsContactExchange false}", process: 800)])
    check(restarted[0].name == nil, "another run of the service is another activity")
    let none = parse([addLine("AAAA0001", 0, 0), addLine("BBBB0002", 1, 0), answerLine("Ada's Mac", 2, 0), stateLine("BBBB0002", 3, 0, ".completedSuccessfully"), removeLine("BBBB0002", 4, 0)])
    check(parse([addLine("AAAA0001", 0, 0), answerLine("Ada's Mac", 2, 0)])[0].name == nil, "lines with no activity are not joined by having none")
    check(none.count == 2 && none[0].name == nil && none[1].name == nil && none[1].outcome == .completed && none[0].end == nil, "with no activity, only lines naming a transfer count")
}

// MARK: Received. The shapes are guesses: none has been seen in a real log.

do {
    let r = parse([logLine(0, 55, "Message id: %s, message: %s", "Message id: 1, message: ASK (transferID: CCCC0003), Sender S1, Nm \"Cy's Phone\", Md iPhone, files.count: 11, x"),
                   addLine("CCCC0003", 1, 33, "Receive"), stateLine("CCCC0003", 2, 33, ".transferring(5/900 (1% - 1s left)", "Receive"),
                   stateLine("CCCC0003", 3, 33, ".opening(importedURLs: [file:///Users/ada/Downloads/x.pdf, file:///Users/ada/Downloads/y.pdf], request: z)", "Receive"),
                   stateLine("CCCC0003", 4, 33, ".completedSuccessfully(importedURLs: [file:///Users/ada/Downloads/x.pdf, file:///Users/ada/Downloads/y.pdf], openedURLs: [])", "Receive"), removeLine("CCCC0003", 5, 33, "Receive")])
    check(r.count == 1 && r[0].direction == .received && r[0].outcome == .completed && r[0].name == "Cy's Phone" && r[0].fileCount == 11 && r[0].size == 900, "a received transfer")
    check(r[0].files.map(\.path) == ["/Users/ada/Downloads/x.pdf", "/Users/ada/Downloads/y.pdf"], "where its files landed")
    let no = parse([addLine("CCCC0003", 1, 33, "Receive"), fixedLine("User did not accept request, invalidating connection", 2, 33), removeLine("CCCC0003", 3, 33, "Receive")])
    check(no[0].outcome == .declined, "one declined here")
}

// MARK: Reading lines

do {
    check(LogLine.microseconds("2026-01-02 10:20:30.123456-0500") == LogLine.microseconds("2026-01-02 15:20:30.123456+0000"), "a time is the same in any time zone")
    check(LogLine.microseconds("1970-01-01 00:00:01.000002+0000") == 1_000_002 && LogLine.microseconds("1970-01-01 05:30:00.000000+0530") == 0, "times are exact")
    check(LogLine.microseconds("not a time at all, not at all..") == nil && LogLine.microseconds("") == nil, "a bad time is no time")
    let good = #"{"timestamp":"2026-01-02 10:20:30.123456-0500","formatString":"f","eventMessage":"m","category":"c","processID":1,"activityIdentifier":18446744073709551615}"#
    let l = try? LogReader.lines(Data("\(good)\nnot json\n{\"a\":1}\n{\"count\":1,\"finished\":1}\n".utf8))
    check(l?.count == 1 && l?[0].activity == .max, "bad lines are passed over")
    check(LogLine(json: Data(good.replacingOccurrences(of: #""m""#, with: #""m\u0000n""#).utf8))?.message == "mn", "a message loses what would end it early")
    let torn = Data(#"{"timestamp":"2026-01-02 10:20:30.123456-0500","formatString":"f","category":"c","eventMessage":"count=3 "#.utf8) + Data([0xF0, 0x9F]) + Data("\"}".utf8)
    check(LogLine(json: torn)?.message.hasPrefix("count=3") == true, "a line cut partway through a letter keeps the rest")
    check((try? LogReader.lines(Data("\(good)\n".utf8))) == nil && (try? LogReader.lines(Data())) == nil, "a read that stops early is an error")
    check((try? LogReader.lines(Data("{\"count\":0,\"finished\":1}".utf8)))?.isEmpty == true, "a read that finds nothing is not")
}

// MARK: The saved history

let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("recorder-tests-\(getpid())", isDirectory: true)
var made = 0
func newFolder() -> URL { made += 1; return scratch.appendingPathComponent("\(made)", isDirectory: true) }

/// A recorder on a made-up log: each read sees the lines from its start to the clock's time.
final class World {
    var log: [LogLine] = [], clock = t0, fails = false, starts: [Date] = [], during: () -> Void = {}
    var watches = 0, stops = 0, watching = false, ended: () -> Void = {}
    let folder = newFolder()
    lazy var recorder = makeRecorder()
    func makeRecorder() -> Recorder {
        try! Recorder(folder: folder, read: { [unowned self] from in
            starts.append(from)
            if fails { throw LogReader.Failure(errorDescription: "no log") }
            let seen = log.filter { $0.time >= from.logMicroseconds && $0.time <= clock.logMicroseconds }.sorted { $0.time < $1.time }
            during()
            return seen
        }, now: { [unowned self] in clock }, watch: { [unowned self] call in
            watches += 1; watching = true; ended = call
            return LogReader.Watch(stop: { [unowned self] in stops += 1; watching = false }, isRunning: { [unowned self] in watching })
        })
    }
    @discardableResult func update(at s: Double) -> Bool { clock = t0 + s; return (try? recorder.updateNow()) ?? false }
    var sent: [TransferRecord] { recorder.rows(.sent) }
}

do {
    let w = World()
    w.log = sendLines("AAAA0001", at: 0, 11) + sendLines("BBBB0002", at: 30, 22)
    check(w.update(at: 100) && w.sent.count == 2, "a read saves its transfers")
    check(w.sent[0].start > w.sent[1].start, "newest first")
    check(w.sent[1] == parse(sendLines("AAAA0001", at: 0, 11))[0] && w.sent[1].deviceID == "D1", "a saved row is the row that was read, exactly")
    check(!w.update(at: 160) && w.sent.count == 2 && w.starts[1] < t0, "the same lines read again change nothing")
    check(w.makeRecorder().rows(.sent) == w.sent && w.recorder.rows(.received).isEmpty, "rows survive a relaunch")
}
do {    // Split across two reads, hours apart, so the second must reach back past the usual overlap.
    let w = World(), all = sendLines("AAAA0001", at: 0, 11)
    w.log = all.filter { $0.time < (t0 + 2).logMicroseconds } + all.filter { $0.time >= (t0 + 2).logMicroseconds }.map { logLine(Double($0.time - t0.logMicroseconds) / 1e6 + 7200, 11, $0.format, $0.message, category: $0.category) }
    check(w.update(at: 10) && w.sent.count == 1 && w.sent[0].end == nil && w.sent[0].outcome == .unknown && w.sent[0].fileCount == 1, "half a transfer is saved as it stands")
    check(w.update(at: 3600) == false && w.sent[0].end == nil, "and waits")
    check(w.update(at: 7300) && w.sent.count == 1 && w.sent[0].end != nil && w.sent[0].outcome == .completed && w.sent[0].name == "Ada's Mac", "a later read finishes it")
    w.log.append(fixedLine("Screen state changed", 49_000, 0))
    w.update(at: 50_000)
    check(w.starts.last! < t0, "a read never begins partway through one")
    w.update(at: 60_000)
    check(w.starts.last! > t0 + 48_000, "and a finished one is not read again")
}
do {
    let w = World()
    w.log = [addLine("AAAA0001", 0, 11), fixedLine("Screen state changed", 89_000, 0)]
    w.update(at: 10); w.update(at: 90_000); w.update(at: 180_000)
    check(w.starts[2] > t0 + 80_000 && w.sent.count == 1, "one never seen to end is given up after a day")
}
do {
    let w = World()
    w.log = maskedSendLines("AAAA0001", at: 0, 11); w.update(at: 60)
    check(w.sent.count == 1 && w.sent[0].fileCount == nil, "masked first")
    w.log = sendLines("AAAA0001", at: 0, 11); w.update(at: 120)
    check(w.sent.count == 1 && w.sent[0].fileCount == 1 && w.sent[0].name == "Ada's Mac", "then readable fills it in")
    w.log = maskedSendLines("AAAA0001", at: 0, 11)
    check(!w.update(at: 180) && w.sent[0].fileCount == 1 && w.sent[0].name == "Ada's Mac" && w.sent[0].files.count == 1 && w.sent[0].size == 5000 && w.sent[0].outcome == .completed, "then masked takes nothing away")
    w.log = [addLine("AAAA0001", 0.005, 11), fixedLine("Screen state changed", 5.2, 0)]
    check(!w.update(at: 240) && w.sent[0].end != nil && w.sent[0].outcome == .completed, "nor does seeing less of it")
}
do {
    let w = World()
    w.log = sendLines("AAAA0001", at: 0, 11); w.update(at: 60)
    w.fails = true; let before = w.sent
    w.clock = t0 + 5000
    check((try? w.recorder.updateNow()) == nil && w.sent == before, "a read that fails changes nothing")
    w.fails = false; w.log += sendLines("BBBB0002", at: 70, 22)
    check(w.update(at: 6000) && w.sent.count == 2 && w.starts.last! < t0 + 60, "and the next one covers its time")
}
do {
    let w = World()
    w.log = sendLines("AAAA0001", at: 0, 11) + [addLine("DDDD0004", 50, 44), removeLine("DDDD0004", 200, 44)] + sendLines("BBBB0002", at: 130, 22)
    w.update(at: 60)
    check(w.sent.count == 2, "before Clear")
    w.clock = t0 + 100; try! w.recorder.clear()
    check(w.sent.isEmpty, "Clear removes every row")
    w.update(at: 300)
    check(w.sent.count == 1 && abs(w.sent[0].start.timeIntervalSince(t0) - 130.005) < 0.01, "only what began after Clear comes in, even one that ended after it")
    let bytes = (try? Data(contentsOf: w.folder.appendingPathComponent("history.sqlite"))) ?? Data()
    w.clock = t0 + 400; try! w.recorder.clear()
    let wiped = (try? Data(contentsOf: w.folder.appendingPathComponent("history.sqlite"))) ?? Data(Array("Ada's Mac".utf8))
    check(bytes.range(of: Data("Ada's Mac".utf8)) != nil && wiped.range(of: Data("Ada's Mac".utf8)) == nil, "Clear leaves nothing in the file")
    check(w.makeRecorder().rows(.sent).isEmpty && { w.update(at: 500); return w.sent.isEmpty }(), "and it lasts through a relaunch")
}
do {    // Cleared while a read is under way
    let w = World()
    w.log = sendLines("AAAA0001", at: 0, 11)
    w.during = { try! w.recorder.clear() }
    w.update(at: 60)
    check(w.sent.isEmpty, "a read under way when Clear is pressed adds nothing older")
}
do {
    let w = World(), day = 86_400.0
    w.log = sendLines("AAAA0001", at: 0, 11); w.update(at: 60)
    w.log = []
    w.update(at: 364 * day); check(w.sent.count == 1, "kept for a year")
    check(w.update(at: 366 * day) && w.sent.isEmpty, "then dropped")
    check((try? Data(contentsOf: w.folder.appendingPathComponent("history.sqlite")))?.range(of: Data("Ada's Mac".utf8)) == nil, "with nothing left in the file")
    w.log = sendLines("AAAA0001", at: 0, 11)
    let s = try! HistoryStore(folder: newFolder())
    check(try !s.save(parse(w.log), lines: [], readBegan: t0 + 366 * day, now: t0 + 366 * day), "and not read back in")
}
do {
    let f = newFolder(), s = try! HistoryStore(folder: f)
    check(try s.nextReadStart(now: t0) == t0 - HistoryStore.firstRead, "the first read goes back as far as the log might")
    _ = try? s.save([], lines: [], readBegan: t0 + 1000, now: t0 + 1000)
    check(try s.nextReadStart(now: t0 + 900) == t0 + 900 - HistoryStore.firstRead, "a clock set back does not skip ahead, whenever the wrong read was")
    check(try s.nextReadStart(now: t0 + 2000) == t0 + 400, "each read begins ten minutes before the last")
    _ = try? s.save([], lines: [t0.logMicroseconds], readBegan: t0 + 5000, now: t0 + 5000)
    check(try s.nextReadStart(now: t0 + 6000) == t0, "or at the last line seen")
    func permissions(_ p: String) -> Int? { (try? FileManager.default.attributesOfItem(atPath: p))?[.posixPermissions] as? Int }
    check(permissions(f.path) == 0o700 && permissions(f.path + "/history.sqlite") == 0o600, "only this account can read it")
    chmod(f.path + "/history.sqlite", 0o644); chmod(f.path, 0o755)
    _ = try? HistoryStore(folder: f)
    check(permissions(f.path) == 0o700 && permissions(f.path + "/history.sqlite") == 0o600, "and is put back that way if it changes")
    let many = (0..<50).map { TransferFile(name: "f\($0).jpg", folder: $0 < 25 ? "/Users/ada/A" : nil) }
    check(HistoryStore.decodeFiles(HistoryStore.encodeFiles(many)) == many && HistoryStore.encodeFiles([]) == nil && HistoryStore.decodeFiles(nil).isEmpty, "files come back as they were, in order")
    let g = newFolder()
    try? FileManager.default.createDirectory(at: g, withIntermediateDirectories: true)
    try? Data(repeating: 65, count: 5000).write(to: g.appendingPathComponent("history.sqlite"))
    check((try? HistoryStore(folder: g).rows(.sent))?.isEmpty == true && (try? Data(contentsOf: g.appendingPathComponent("history-damaged.sqlite")))?.count == 5000, "a file that is not a history is set aside")
    let n = newFolder()
    try? FileManager.default.createDirectory(at: n.appendingPathComponent("history.sqlite"), withIntermediateDirectories: true)
    check((try? HistoryStore(folder: n)) == nil, "a folder in its place is an error")
}
do {    // A history saved by version 2, before the device was kept
    let f = newFolder(), file = f.appendingPathComponent("history.sqlite").path
    try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
    var old: OpaquePointer?
    sqlite3_open(file, &old)
    sqlite3_exec(old, """
        CREATE TABLE transfer (id TEXT PRIMARY KEY, direction TEXT NOT NULL, start INTEGER NOT NULL, finish INTEGER, outcome TEXT NOT NULL, files INTEGER,
            links INTEGER, name TEXT, model TEXT, size INTEGER, contact TEXT, items TEXT);
        CREATE TABLE gap (start INTEGER NOT NULL, finish INTEGER NOT NULL); CREATE TABLE mark (key TEXT PRIMARY KEY, at INTEGER NOT NULL);
        INSERT INTO transfer VALUES ('a', 'sent', \(t0.logMicroseconds), NULL, 'completed', 1, 0, 'Ada', NULL, NULL, NULL, NULL); PRAGMA user_version = 2;
        """, nil, nil, nil)
    sqlite3_close(old)
    let s = try? HistoryStore(folder: f), r = s.flatMap { try? $0.rows(.sent) } ?? []
    check(r.count == 1 && r[0].name == "Ada" && r[0].deviceID == nil, "an older history opens, with its rows")
    check((try? s?.nextReadStart(now: t0 + 50)) == t0 + 50 - HistoryStore.firstRead, "the next read goes back as far as the log holds")
    var n = TransferRecord(id: "b", direction: .sent, start: t0 + 1); n.deviceID = "D2"
    _ = try? s?.save([n], lines: [], readBegan: t0 + 10, now: t0 + 10)
    check((try? HistoryStore(folder: f).rows(.sent))?.first?.deviceID == "D2", "and keeps devices from then on")
    check((try? HistoryStore(folder: f).nextReadStart(now: t0 + 50)).map { $0 > t0 - 3600 } == true, "going back only once")
}
do {    // Rows saved before version 3 gain their device from lines the log still holds
    let w = World(), row = parse(sendLines("AAAA0001", at: 0, 11))[0], file = w.folder.appendingPathComponent("history.sqlite").path
    try? FileManager.default.createDirectory(at: w.folder, withIntermediateDirectories: true)
    var old: OpaquePointer?
    sqlite3_open(file, &old)
    sqlite3_exec(old, """
        CREATE TABLE transfer (id TEXT PRIMARY KEY, direction TEXT NOT NULL, start INTEGER NOT NULL, finish INTEGER, outcome TEXT NOT NULL, files INTEGER,
            links INTEGER, name TEXT, model TEXT, size INTEGER, contact TEXT, items TEXT);
        CREATE TABLE gap (start INTEGER NOT NULL, finish INTEGER NOT NULL); CREATE TABLE mark (key TEXT PRIMARY KEY, at INTEGER NOT NULL);
        INSERT INTO transfer VALUES ('\(row.id)', 'sent', \(row.start.logMicroseconds), \(row.end!.logMicroseconds), 'declined', 1, 0, NULL, 'MacBookPro99,9', NULL, NULL, NULL);
        INSERT INTO mark VALUES ('lastRead', \((t0 + 7200).logMicroseconds)); INSERT INTO mark VALUES ('lastLine', \((t0 + 7100).logMicroseconds)); PRAGMA user_version = 2;
        """, nil, nil, nil)
    sqlite3_close(old)
    w.log = sendLines("AAAA0001", at: 0, 11) + [fixedLine("Screen state changed", 7100, 0)]
    check(w.update(at: 7300) && w.sent.count == 1 && w.sent[0].deviceID == "D1" && w.recorder.gaps.isEmpty, "an upgraded history fills in its devices on the next read")
    w.update(at: 7400)
    check(w.starts.last! > t0 + 6000, "and reads as usual after")
}
do {    // One page of a long history damaged
    let w = World(), file = w.folder.appendingPathComponent("history.sqlite"), aside = w.folder.appendingPathComponent("history-damaged.sqlite")
    w.log = (0..<600).flatMap { sendLines(String(format: "%08d", $0), at: Double($0) * 10, UInt64($0 + 1)) }
    w.update(at: 7000)
    w.clock = t0 + 100; let whole = w.sent.count
    var bytes = (try? Data(contentsOf: file)) ?? Data()
    let page = bytes.count / 4096 / 2 * 4096
    bytes.replaceSubrange(page..<page + 4096, with: Data(repeating: 0x5A, count: 4096))
    try? bytes.write(to: file)
    let after = try! Recorder(folder: w.folder, read: { _ in [] }, now: { t0 + 7100 })
    let left = after.rows(.sent)
    check(whole == 600 && left.count > 400 && left.count < 600 && after.lastError == nil, "a damaged history keeps the rows that can be read")
    check(after.gaps.count == 1, "and says some may be missing")
    check((try? after.updateNow()) != nil && FileManager.default.fileExists(atPath: aside.path), "it can be added to again")
    try? after.clear()
    check(after.rows(.sent).isEmpty && !FileManager.default.fileExists(atPath: aside.path), "Clear removes the damaged one too")
}
do {    // The file cannot be changed
    let w = World(), file = w.folder.appendingPathComponent("history.sqlite").path
    w.log = sendLines("AAAA0001", at: 0, 11); w.update(at: 60)
    _ = chflags(file, UInt32(UF_IMMUTABLE))
    check(w.makeRecorder().rows(.sent).count == 1, "a history that cannot be changed can still be shown")
    check((try? w.makeRecorder().updateNow()) == nil, "and a read that cannot save is an error")
    _ = chflags(file, 0)
}
do {    // The file is in use by another process
    let w = World()
    w.log = sendLines("AAAA0001", at: 0, 11); w.update(at: 60)
    var other: OpaquePointer?
    sqlite3_open(w.folder.appendingPathComponent("history.sqlite").path, &other)
    sqlite3_exec(other, "BEGIN IMMEDIATE", nil, nil, nil)
    var began = Date()
    check(w.sent.count == 1 && Date().timeIntervalSince(began) < 0.9, "rows do not wait for another process's save")
    began = Date()
    check((try? w.recorder.clear()) == nil && Date().timeIntervalSince(began) < 3, "Clear waits a second at most")
    sqlite3_exec(other, "COMMIT; BEGIN EXCLUSIVE", nil, nil, nil)
    var told = 0
    w.recorder.onStatus = { told += 1; _ = w.sent }
    began = Date()
    check(w.sent.isEmpty && w.sent.isEmpty && told == 1 && w.recorder.lastError != nil && Date().timeIntervalSince(began) < 3, "when they cannot be read, the pane is told why, once")
    sqlite3_exec(other, "COMMIT", nil, nil, nil)
    sqlite3_close(other)
    check(w.sent.count == 1, "and can read them after")
}
do {    // A wrong clock
    let w = World(), day = 86_400.0
    w.log = sendLines("AAAA0001", at: 0, 11); w.update(at: 60)
    w.update(at: 400 * day)
    check(w.sent.count == 1, "a clock set far ahead by mistake costs nothing")
    w.log += sendLines("BBBB0002", at: 100, 22); w.update(at: 200)
    check(w.sent.count == 2, "and once it is right, reading goes on")
    var asked = 0
    w.during = { asked += 1 }
    w.clock = t0 + 100; w.recorder.clockChanged()
    let end = Date() + 5
    while w.recorder.isUpdating, Date() < end { RunLoop.main.run(until: Date() + 0.01) }
    check(asked == 1, "setting the clock back reads at once")
    w.clock = t0 + 500; w.recorder.clockChanged()
    check(!w.recorder.isUpdating, "setting it ahead does not")
    let c = World()
    c.log = sendLines("AAAA0001", at: 0, 11); c.update(at: 60)
    c.clock = t0 - 3600; try! c.recorder.clear()
    c.update(at: 600)
    check(c.sent.isEmpty, "Clear with the clock set back still keeps out what it removed")
    c.clock = t0 - 7200; try! c.recorder.clear()
    c.update(at: 700)
    check(c.sent.isEmpty, "and so does a second Clear")
}
do {    // A transfer already saved is never read from its middle, where its lines look like another's.
    let w = World()
    w.log = [addLine("AAAA0001", 390, 11), addLine("BBBB0002", 401, 11), answerLine("Ada's Mac", 410, 11), removeLine("AAAA0001", 420, 11), answerLine("Bo's Phone", 425, 11), removeLine("BBBB0002", 430, 11),
             fixedLine("Screen state changed", 999, 0)]
    w.update(at: 1000)
    let first = w.sent
    w.update(at: 1001)
    check(first[0].name == "Bo's Phone" && w.sent == first, "a read that overlaps one changes nothing in it")
}
do {    // Gaps: macOS dropping its log before it was read
    func chatterLine(_ s: Double) -> LogLine { logLine(s, 0, "Screen state changed", "Screen state changed") }
    let w = World()
    w.log = (0..<10).map { chatterLine(Double($0) * 10) }
    w.update(at: 100)
    check(w.recorder.gaps.isEmpty, "the first read has no gap")
    w.update(at: 400_000)
    check(w.recorder.gaps.isEmpty && w.starts[1] <= t0 + 90, "a quiet stretch with nothing dropped is no gap")
    w.log.removeFirst(5); w.log.append(chatterLine(400_100)); w.update(at: 400_200)
    check(w.recorder.gaps.isEmpty, "dropping only what was already read is no gap")
    w.log = [chatterLine(700_000), chatterLine(800_000)]
    w.fails = true; w.clock = t0 + 750_000
    check((try? w.recorder.updateNow()) == nil && w.recorder.gaps.isEmpty, "a failed read finds no gap")
    w.fails = false
    check(w.update(at: 800_100), "a new gap is a change to show")
    check(w.recorder.gaps == [DateInterval(start: t0 + 400_200, end: t0 + 700_000)], "a gap runs from the last read that worked to the oldest line left")
    w.update(at: 800_200)
    check(w.recorder.gaps.count == 1 && w.makeRecorder().gaps.count == 1, "a gap is saved once, and lasts through a relaunch")
    w.log = []; w.update(at: 900_000)
    check(w.recorder.gaps.first == DateInterval(start: t0 + 800_200, end: t0 + 900_000), "with no line left, it runs to the read itself")
    w.update(at: 900_100)
    check(w.recorder.gaps.count == 2, "and is not found again")
    w.log = [chatterLine(900_200)]; w.update(at: 900_300)
    w.clock = t0 + 900_400; try! w.recorder.clear()
    check(w.recorder.gaps.isEmpty, "Clear removes gaps")
    w.log = [chatterLine(950_000)]; w.update(at: 950_100)
    check(w.recorder.gaps == [DateInterval(start: t0 + 900_400, end: t0 + 950_000)], "a later gap does not reach back past Clear")
    w.update(at: 366 * 86_400 + 950_000)
    check(w.update(at: 366 * 86_400 + 950_100) && w.recorder.gaps.isEmpty, "and gaps go after a year")
}
do {    // The same rule, by numbers of days
    func gapEnd(last: Double, seen: Double?, lines: [Double], now: Double) -> Double? {
        func daysToMicroseconds(_ d: Double) -> Int64 { Int64(d * 86_400 * 1e6) }
        return HistoryStore.gapEnd(since: daysToMicroseconds(last), seen: seen.map(daysToMicroseconds), lines: lines.map(daysToMicroseconds), now: daysToMicroseconds(now)).map { Double($0) / 86_400 / 1e6 }
    }
    check(gapEnd(last: 10, seen: 10, lines: [10, 11], now: 11) == nil, "the last line seen is still there")
    check(gapEnd(last: 10, seen: 7.5, lines: [], now: 11) == nil, "one quiet line growing old is no gap")
    check(gapEnd(last: 10, seen: 10, lines: [10.5], now: 11) == 10.5, "one gone early is")
    check(gapEnd(last: 10, seen: 10, lines: [9.9, 10.5], now: 11) == 10.5, "even if an older line is left")
    check(gapEnd(last: 10, seen: 10, lines: [], now: 20) == 20, "many days unread are")
    check(gapEnd(last: 10, seen: nil, lines: [19], now: 20) == 19, "even if the last read saw nothing")
    check(gapEnd(last: 10, seen: nil, lines: [], now: 11) == nil, "but not a quiet day after a quiet day")
    check(gapEnd(last: 10, seen: 10, lines: [9.9, 12, 19], now: 20) == 17, "stray old lines do not hide or shorten one")
    check(gapEnd(last: 10, seen: 10, lines: [10, 19], now: 20) == nil, "many days unread, but all still there, is none")
}
do {
    func nextReadDelay(_ ago: Double?, failed: Bool = false) -> Double { Recorder.nextReadDelay(lastRead: ago.map { t0 - $0 }, failed: failed, now: t0) }
    check(nextReadDelay(0) == 86_400 && nextReadDelay(80_000) == 6_400, "the next read is a day after the last")
    check(nextReadDelay(200_000) == 60 && nextReadDelay(nil) == 60, "one overdue is soon, but not at once")
    check(nextReadDelay(200_000, failed: true) == 3600, "a failure waits an hour")
    check(nextReadDelay(-500_000) == 86_400, "a clock set back does not put it off")
    check(Recorder.timeLeft(until: t0 + 600, now: t0) == 600 && Recorder.timeLeft(until: t0 - 5, now: t0) == 1, "waking waits what is left, not the whole wait again")
    check(Recorder.timeLeft(until: t0 + 900_000, now: t0) == 86_400, "but no more than a day")
}
do {
    func unmasks(_ d: [String: Any]) -> Bool { Recorder.unmasksAirDrop(d) }
    check(unmasks(["AirDropNW": ["Enable-Private-Data": true]]) && unmasks(["DEFAULT-OPTIONS": ["Enable-Private-Data": true]]), "either profile counts")
    check(!unmasks([:]) && !unmasks(["AirDropNW": ["Enable-Private-Data": false], "DEFAULT-OPTIONS": ["Enable-Private-Data": true]]) && !unmasks(["Other": ["Enable-Private-Data": true]]), "no profile, one that is off, and another's")
}
do {    // The pane's side: not blocked by a read, told when one ends, and one more read when asked during one
    let w = World(), gate = DispatchSemaphore(value: 0)
    w.log = sendLines("AAAA0001", at: 0, 11); w.clock = t0 + 60
    var reads = 0, changes = 0
    w.during = { reads += 1; if reads == 1 { gate.wait() } }
    w.recorder.onChange = { changes += 1; check(Thread.isMainThread, "told on the main thread") }
    w.recorder.update()
    check(w.recorder.isUpdating && w.sent.isEmpty, "rows do not wait for a read")
    w.recorder.update(); w.recorder.update()
    gate.signal()
    let end = Date() + 5
    while (reads < 2 || w.recorder.isUpdating), Date() < end { RunLoop.main.run(until: Date() + 0.01) }
    check(reads == 2 && changes == 1 && w.sent.count == 1 && w.recorder.lastError == nil && w.recorder.lastUpdate == t0 + 60, "one more read, however often it is asked")
    w.fails = true; w.recorder.update()
    while w.recorder.isUpdating, Date() < end { RunLoop.main.run(until: Date() + 0.01) }
    check(w.recorder.lastError == "no log" && w.sent.count == 1, "a failed read says why and keeps the rows")
}

do {    // Noticing the end of a transfer under way
    let w = World(), whole = sendLines("AAAA0001", at: 0, 11)
    func waitForUpdate() { let end = Date() + 5; while w.recorder.isUpdating, Date() < end { RunLoop.main.run(until: Date() + 0.01) } }
    w.log = Array(whole.prefix(8)); w.clock = t0 + 2
    w.recorder.update(); waitForUpdate()
    check(w.watches == 1 && w.recorder.isWatching && w.sent[0].end == nil, "a read that finds one under way watches for its end")
    w.recorder.update(); waitForUpdate()
    check(w.watches == 1, "once, however many reads find it")
    w.watching = false; w.recorder.update(); waitForUpdate()
    check(w.watches == 2 && w.stops == 1, "and again if the watch stopped by itself, letting the old one go")
    w.log = whole; w.clock = t0 + 8
    w.ended(); waitForUpdate()
    check(w.sent[0].end != nil && w.stops == 2 && !w.recorder.isWatching, "its end is read at once, and the watch stops")
    w.recorder.update(); waitForUpdate()
    check(w.watches == 2 && w.stops == 2, "nothing under way, nothing watched")
    w.log = Array(whole.prefix(8)) + sendLines("BBBB0002", at: 20, 22).prefix(8); w.clock = t0 + 21
    w.recorder.update(); waitForUpdate()
    check(w.recorder.isWatching, "watching again for another")
    NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: nil)
    check(w.stops == 3 && !w.recorder.isWatching, "the watch stops when the app quits")
    NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: nil)
    check(w.stops == 3, "and only once")
    let old = World()
    old.log = [addLine("AAAA0001", 0, 11), fixedLine("Screen state changed", 89_000, 0)]; old.clock = t0 + 90_000
    old.recorder.update(); let end = Date() + 5; while old.recorder.isUpdating, Date() < end { RunLoop.main.run(until: Date() + 0.01) }
    check(old.watches == 0, "nor one given up after a day")
}

do {    // A watched program that ends by itself
    var ends = 0
    let w = LogReader.watchProgram({ ends += 1 }, run: "/bin/echo", [#"{"eventMessage":"x"}"#])
    let until = Date() + 3
    while Date() < until, ends == 0 { RunLoop.main.run(until: Date() + 0.05) }
    let settled = Date() + 2
    while Date() < settled, w.isListening() { RunLoop.main.run(until: Date() + 0.05) }
    check(ends == 1 && !w.isRunning() && !w.isListening(), "its last line is still read, and then its output is no longer read")
    let before = clock()
    Thread.sleep(forTimeInterval: 1)
    let busy = Double(clock() - before) / Double(CLOCKS_PER_SEC)
    check(busy < 0.25, "and then it costs nothing (\(busy) s of processor time in 1 s)")
    w.stop()
    var late = 0
    let s = LogReader.watchProgram({ late += 1 }, run: "/bin/echo", [#"{"eventMessage":"x"}"#])
    RunLoop.main.run(until: Date() + 0.5)
    s.stop()
    RunLoop.main.run(until: Date() + 2.5)
    check(late == 0, "an end seen just before stop is not reported after it")
}

try? FileManager.default.removeItem(at: scratch)
print("\(checks - failures) of \(checks) passed")
exit(failures == 0 ? 0 : 1)
