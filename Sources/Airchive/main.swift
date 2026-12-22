// Airchive: a History button that floats over Finder's AirDrop window and nowhere else, and a pane listing the
// AirDrop transfers macOS has logged, saved by the recorder (Sources/Recorder). Right-click the button for its menu.
//   --ask        ask macOS for the Accessibility permission, then wait for it
//   --samples    show sample rows (Resources/Samples) in place of the saved history
//   --selftest   run the checks and quit (no permission needed)
//   --render F   draw the button and the list to the PNG file F and quit (no permission needed); --setup STATE draws
//                the settings window instead
// layout.txt in Application Support/Airchive can adjust the pane without a rebuild: top=, width= (points)
import Cocoa
import ApplicationServices
import Carbon.HIToolbox
import UniformTypeIdentifiers
import os

let log = Logger(subsystem: Identity.id, category: "button")
let finderID = "com.apple.finder"
let layoutPath = Identity.support.appendingPathComponent("layout.txt").path

// MARK: - Rules, kept apart so they can be tested

/// AirDrop's window is titled "AirDrop" and, unlike a folder of that name, has no folder behind it. English only.
func isAirDrop(title: String?, document: String?, subrole: String?) -> Bool {
    title == "AirDrop" && (document ?? "").isEmpty && subrole == kAXStandardWindowSubrole
}

/// Accessibility measures from the top left of the primary screen; AppKit from its bottom left.
func flipped(_ r: CGRect, primaryHeight: CGFloat) -> CGRect {
    CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
}

/// Bottom right corner, in AirDrop's own footer. nil when the button would cover the footer's menu.
func buttonFrame(window w: CGRect, menu: CGRect?, size: CGSize) -> CGRect? {
    let f = CGRect(x: w.maxX - 16 - size.width, y: w.minY + 30 - size.height / 2, width: size.width, height: size.height)
    let leftLimit = menu.map { $0.maxX + 12 } ?? w.minX + 320
    return f.minX >= leftLimit ? f : nil
}

/// Measured on this Mac, macOS 27.2.1: AirDrop's footer line is 61 to 62 points up from the window's bottom edge,
/// and the line under "Use AirDrop as" is 80 to 81 points down from the toolbar.
let footerHeight: CGFloat = 62, headerLine: CGFloat = 80

/// The History pane: the right half of AirDrop's content, between the toolbar and the footer, so the History button
/// in the footer stays where it is. Its left edge moves right to clear "Use AirDrop as" and the name under it,
/// when the columns still fit.
func paneFrame(window w: CGRect, contentLeft: CGFloat?, top: CGFloat, headerRight: CGFloat? = nil) -> CGRect? {
    let content = w.maxX - max(contentLeft ?? w.minX, w.minX)
    let width = max((content / 2).rounded(), 290)
    guard content >= width + 30, w.height - top - footerHeight >= 80 else { return nil }
    var x = w.maxX - width
    if let headerRight, headerRight + 12 > x, w.maxX - (headerRight + 12) >= 250 { x = (headerRight + 12).rounded(.up) }
    return CGRect(x: x, y: w.minY + footerHeight, width: w.maxX - x, height: w.height - top - footerHeight)
}

func selftest() -> Never {
    var failed = 0
    func check(_ ok: Bool, _ what: String) { print(ok ? "ok    " : "FAIL  ", what); if !ok { failed += 1 } }
    let std = kAXStandardWindowSubrole
    check(isAirDrop(title: "AirDrop", document: nil, subrole: std), "AirDrop window")
    check(isAirDrop(title: "AirDrop", document: "", subrole: std), "AirDrop window, empty document")
    check(!isAirDrop(title: "AirDrop", document: "file:///Users/x/AirDrop/", subrole: std), "a folder named AirDrop")
    check(!isAirDrop(title: "Downloads", document: nil, subrole: std), "another place with no folder")
    check(!isAirDrop(title: nil, document: nil, subrole: std), "no title")
    check(!isAirDrop(title: "AirDrop", document: nil, subrole: kAXDialogSubrole), "a dialog")
    let primary = flipped(CGRect(x: 100, y: 50, width: 892, height: 446), primaryHeight: 956)
    check(primary == CGRect(x: 100, y: 460, width: 892, height: 446), "primary screen")
    check(flipped(CGRect(x: -800, y: -900, width: 700, height: 400), primaryHeight: 956) == CGRect(x: -800, y: 1456, width: 700, height: 400), "screen above and left")
    check(flipped(CGRect(x: 0, y: 1000, width: 700, height: 400), primaryHeight: 956).minY == -444, "screen below")
    let size = CGSize(width: 90, height: 28)
    let f = buttonFrame(window: primary, menu: nil, size: size)
    check(f == CGRect(x: 886, y: 476, width: 90, height: 28), "bottom right")
    check(f.map(primary.contains) == true, "inside the window")
    check(buttonFrame(window: primary, menu: CGRect(x: 543, y: 470, width: 110, height: 22), size: size) == f, "room beside the menu")
    check(buttonFrame(window: primary, menu: CGRect(x: 780, y: 470, width: 100, height: 22), size: size) == nil, "no room beside the menu")
    check(buttonFrame(window: CGRect(x: 0, y: 0, width: 400, height: 300), menu: nil, size: size) == nil, "window too narrow")
    let split = paneFrame(window: primary, contentLeft: 358, top: 52)
    check(split == CGRect(x: 675, y: 522, width: 317, height: 332), "right half, above the footer")
    check(split.map(primary.contains) == true, "pane inside the window")
    check(split.map { !$0.intersects(f!) } == true, "pane never over the History button")
    check(paneFrame(window: primary, contentLeft: nil, top: 52)?.width == 446, "no sidebar")
    check(paneFrame(window: primary, contentLeft: -50, top: 52)?.width == 446, "sidebar edge outside the window")
    check(paneFrame(window: primary, contentLeft: 600, top: 52)?.width == 290, "never narrower than its columns need")
    check(paneFrame(window: primary, contentLeft: 672, top: 52) != nil && paneFrame(window: primary, contentLeft: 673, top: 52) == nil, "no room beside AirDrop")
    func paneLeftEdge(_ headerRight: CGFloat) -> CGFloat? { paneFrame(window: CGRect(x: 0, y: 0, width: 707, height: 436), contentLeft: 266, top: 52, headerRight: headerRight)?.minX }
    check(paneLeftEdge(433) == 445, "moves clear of AirDrop's own text")
    check(paneLeftEdge(400) == 417, "stays put when the text is already clear")
    check(paneLeftEdge(445) == 457 && paneLeftEdge(446) == 417, "but not past what the columns need")
    check(paneFrame(window: CGRect(x: 0, y: 0, width: 892, height: 180), contentLeft: 250, top: 52) == nil, "window too short")
    check(Export.escapedField("Alice") == "Alice", "a plain name stays as it is")
    check(Export.escapedField("Ann, \"Mac\"\n2") == "\"Ann, \"\"Mac\"\"\n2\"", "commas, quotes and new lines stay in one cell")
    check(Export.escapedField("=1+1") == "'=1+1" && Export.escapedField("@x,y") == "\"'@x,y\"", "a name cannot run as a formula")
    let hidden = ["=\u{0301}1+1", "=\u{FE0F}1+1", "+\u{0300}1+1", "-\u{20E3}2", "@\u{0308}x"]
    // Checked as scalars: a joiner after the ' would join it into one Character, as the bug did with "=".
    check(hidden.allSatisfy { Export.escapedField($0).unicodeScalars.elementsEqual(("'" + $0).unicodeScalars) }, "a formula sign with a combining mark or variation selector after it is still caught")
    let behind = ["\u{200B}=1+1", "\u{FEFF}=1+1", "\u{200D}+1", " =1+1", "\u{00A0}-1", "\t1", "\r1"]
    check(behind.allSatisfy { Export.escapedField($0).unicodeScalars.drop { $0 == "\"" }.first == "'" }, "a formula sign behind spaces or invisible characters, and a leading tab or return, are caught")
    check(Export.escapedField("\u{00C9}mile's Mac") == "\u{00C9}mile's Mac" && Export.escapedField("E\u{0301}mile") == "E\u{0301}mile" && Export.escapedField("Ann-Marie") == "Ann-Marie"
          && Export.escapedField("\u{FF1D}1") == "\u{FF1D}1", "names with accents, a dash inside, or a full-width sign stay as they are")
    let day = Date(timeIntervalSince1970: 1_765_300_000)
    let csv = Export.csv([("Sent", [Transfer(files: 12, who: "Zo\u{eb}", when: day)]), ("Received", [Transfer(files: 1, who: "B", when: day + 60)])])
    let lines = csv.components(separatedBy: "\r\n")
    check(lines.count == 4 && lines[0] == "\u{FEFF}Direction,Files,Name,Date,Outcome" && lines[1].hasPrefix("Received,1,B,2025-12-09 ") && lines[2].hasPrefix("Sent,12,Zo\u{eb},2025-12-09 ") && lines[2].hasSuffix(",Completed"), "both tabs, newest first")
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("airdrop-history-selftest-\(getpid())")
    try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let one = try? Export.save("one", in: folder, day: day), two = try? Export.save("two", in: folder, day: day)
    check(one?.lastPathComponent == "AirDrop History 2025-12-09.csv" && two?.lastPathComponent == "AirDrop History 2025-12-09 2.csv", "a second export gets a number")
    check(one.flatMap { try? String(contentsOf: $0, encoding: .utf8) } == "one", "and leaves the first alone")
    try? FileManager.default.removeItem(at: folder)
    check((try? Export.save("x", in: folder)) == nil, "a missing folder is an error, not a crash")

    _ = NSApplication.shared
    let history = HistoryView(), v = history.view, samples = HistoryView.samples()
    check(!history.clear.isEnabled && !history.export.isEnabled, "nothing to clear or export before any history")
    history.show(sent: samples.sent, received: samples.received)
    for width in [250.0, 288, 600] {
        v.frame = NSRect(x: 0, y: 0, width: width, height: 322)
        v.layoutSubtreeIfNeeded()
        check(history.lists.allSatisfy { $0.1.fitsWidth }, "every column fits at \(Int(width))")
        check(history.lists.allSatisfy { $0.1.width(of: "who") >= ceil(("MacBook Pro (7)" as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13)]).width) + 2 }, "a name like MacBook Pro (7) has room at \(Int(width))")
        check(history.tabs.frame.maxX + 4 <= history.clear.frame.minX && history.clear.frame.maxX <= history.export.frame.minX && history.export.frame.maxX <= history.close.frame.minX, "bar fits at \(Int(width))")
        history.askToClear()
        v.layoutSubtreeIfNeeded()
        check(history.message.frame.maxX + 4 <= history.confirm.frame.minX && history.confirm.frame.maxX <= history.cancel.frame.minX, "question fits at \(Int(width))")
        check(!history.confirm.frame.intersects(history.clear.frame), "a double click on the trash clears nothing at \(Int(width))")
        history.showUsualBar()
    }
    history.askToClear()
    check(history.isAsking && !history.confirm.isHidden && history.tabs.isHidden && history.clear.isHidden, "the trash asks first")
    history.showUsualBar()
    check(!history.isAsking && history.confirm.isHidden && !history.tabs.isHidden && history.clear.isEnabled, "cancel puts the bar back and keeps the history")
    history.clearHistory()
    check(history.lists.allSatisfy { $0.1.rows.isEmpty } && !history.clear.isEnabled && !history.export.isEnabled, "clear empties both tabs")

    // Open rows, on files made for the test
    try! FileManager.default.createDirectory(at: folder.appendingPathComponent("b"), withIntermediateDirectories: true)
    let here = folder.appendingPathComponent("here.txt").path, there = folder.appendingPathComponent("b/there.txt").path, gone = folder.appendingPathComponent("gone.txt").path
    for path in [here, there] { FileManager.default.createFile(atPath: path, contents: Data()) }
    let mixed = Transfer(files: 12, who: "A", when: day, items: [.file(here), .file(there), .file(gone), .named("n.pdf"), .link("https://example.com")])
    let bare = Transfer(files: 4, who: "B", when: day + 60)
    let list = HistoryList(rows: [mixed, bare], who: "Recipient(s)")
    func lineKinds() -> String {
        list.lines.map { line -> String in
            switch line { case .transfer(let t): return t.who ?? "?"; case .item(let i): return i.canShow ? "file" : i.isLink ? "link" : "dim"; case .note(let n): return n; case .showAll(let i): return "all\(i.count)" }
        }.joined(separator: " ")
    }
    func runMainLoopBriefly() { let end = Date() + 0.5; while Date() < end { RunLoop.main.run(until: Date() + 0.02) } }
    var shown: [[String]] = []
    list.onShow = { shown.append($0.map(\.lastPathComponent)) }
    check(lineKinds() == "B A", "rows start closed")
    list.click(0)
    check(lineKinds() == "B A", "a transfer with no names does not open")
    list.click(1)
    check(lineKinds() == "B A file file file dim link Only 5 of 12 logged by macOS all3", "an open row lists what was recorded")
    check(shown.isEmpty, "opening a row opens no windows")
    runMainLoopBriefly()
    check(lineKinds() == "B A file file dim dim link Only 5 of 12 logged by macOS all2", "a missing file dims once looked for")
    list.click(2); runMainLoopBriefly()
    list.click(4); list.click(5); list.click(6); list.click(7); runMainLoopBriefly()
    check(shown == [["here.txt"]], "only a file that is there shows in Finder")
    list.click(8); runMainLoopBriefly()
    check(shown.last == ["here.txt", "there.txt"], "show all shows every file still there")
    if case .showAll(let items) = list.lines[8] { check(Line.showAllTitle(items) == "Show All in Finder (2 windows)", "and says how many windows") } else { check(false, "show all line") }
    try? FileManager.default.removeItem(atPath: there)
    list.click(3); runMainLoopBriefly()
    check(shown.count == 2 && lineKinds() == "B A file dim dim dim link Only 5 of 12 logged by macOS", "a file deleted since does not open Finder, and dims")
    list.sort(by: NSSortDescriptor(key: "who", ascending: true))
    check(lineKinds() == "A file dim dim dim link Only 5 of 12 logged by macOS B", "sorting keeps an open row's files under it")
    check(Export.csv([("Sent", list.rows)]).components(separatedBy: "\r\n").count == 4, "export has one line a transfer, open or not")
    list.click(0)
    check(lineKinds() == "A B", "clicking again closes it")
    let second = Transfer(files: 1, who: "C", when: day + 120, items: [.file(here)])
    let pair = HistoryList(rows: [mixed, second], who: "Recipient(s)")
    pair.click(0); pair.click(2)
    check(mixed.isOpen && !second.isOpen, "opening one row closes the other")
    pair.click(0)
    check(!mixed.isOpen && second.isOpen, "in either order")
    pair.click(0)
    check(!mixed.isOpen && !second.isOpen, "and it still closes by itself")
    runMainLoopBriefly()

    let many = (0..<20).map { n in Transfer(files: 6, who: "P\(n)", when: day - Double(n), items: (0..<6).map { .file("\(here)\($0)") }) }
    let long = HistoryList(rows: many, who: "Recipient(s)")
    long.scroll.frame = NSRect(x: 0, y: 0, width: 280, height: 270)
    long.scroll.tile()
    let clip = long.scroll.contentView
    func lineTopInView(_ n: Int) -> CGFloat { long.rowTop(n) - clip.bounds.minY }
    check(clip.bounds.minY == 0 && clip.frame.minY == 28, "the first row starts right under the titles")
    // Transfer 8 open: lines 9 to 14 are its files, 15 is Show All, 16 is transfer 9.
    long.click(8)
    clip.scroll(to: NSPoint(x: 0, y: 450))
    check(clip.frame.minY == 28, "scrolled rows stop at the titles")
    let spot = lineTopInView(16)
    long.click(16)
    check(many[9].isOpen && !many[8].isOpen && abs(lineTopInView(9) - spot) < 1, "the clicked row stays under the pointer when one above it closes")
    clip.scroll(to: NSPoint(x: 0, y: long.rowBottom(long.lines.count - 1) - clip.bounds.height))
    long.click(9)
    check(!many[9].isOpen && clip.bounds.minY >= 0 && clip.bounds.maxY <= long.rowBottom(long.lines.count - 1) + 4.5, "closing the last open row leaves no gap below")

    list.click(0); list.clear(); runMainLoopBriefly()
    check(list.lines.isEmpty, "clear empties an open list, and a late look does not bring it back")
    list.click(0); list.click(-1)
    check(Item.file(gone).checkOnDisk() == ENOENT && Item.file(here).checkOnDisk() == 0, "looking tells there from gone")
    let odd = Item.file(here); odd.recordCheck(EPERM)
    check(odd.canShow, "a refusal from macOS is not taken for a missing file")
    try? FileManager.default.removeItem(at: folder)

    // Rows arriving while the pane is open
    func makeTransfer(_ id: Int, _ who: String? = "W", files: Int? = 1, _ outcome: Outcome = .completed, at: Double? = nil, items: Int = 3) -> Transfer {
        Transfer(id: "\(id)", files: files, who: who, when: day + (at ?? Double(id) * 60), outcome: outcome, items: (0..<items).map { .named("f\($0)") })
    }
    func makeTransfers(_ ids: Range<Int>) -> [Transfer] { ids.map { makeTransfer($0) } }
    let live = HistoryList(rows: [], who: "Sender"), port = live.scroll.contentView
    live.scroll.frame = NSRect(x: 0, y: 0, width: 280, height: 270)
    live.scroll.tile()
    func transferTopInView(_ id: Int) -> CGFloat? { live.lines.firstIndex { if case .transfer(let x) = $0 { return x.id == "\(id)" } else { return false } }.map { live.rowTop($0) - port.bounds.minY } }
    func openIDs() -> [String] { live.rows.filter(\.isOpen).map(\.id) }
    live.update(makeTransfers(0..<20))
    check(live.rows.first?.id == "19" && live.rows.count == 20, "rows arrive, newest first")
    live.update(makeTransfers(0..<21))
    check(transferTopInView(20) == 0 && port.bounds.minY == 0, "at the top with nothing open, a new row shows")
    let kept = live.rows[5]
    live.update(makeTransfers(0..<21))
    check(live.rows[5] === kept, "reading the same rows again changes nothing")
    port.scroll(to: NSPoint(x: 0, y: 140))
    let before = transferTopInView(12)
    live.update(makeTransfers(0..<24))
    check(before != nil && abs(transferTopInView(12)! - before!) < 1, "scrolled down, what is in view stays put")
    live.click(live.lines.firstIndex { if case .transfer(let x) = $0 { return x.id == "10" } else { return false } }!)
    runMainLoopBriefly()
    let held = transferTopInView(10)
    live.update(makeTransfers(0..<30))
    check(openIDs() == ["10"] && abs(transferTopInView(10)! - held!) < 1, "the open row stays open, and where it is")
    var changed = makeTransfers(0..<30)
    changed[10] = makeTransfer(10, "Renamed", files: 9, .declined)
    live.update(changed)
    check(openIDs() == ["10"] && live.rows.first { $0.id == "10" }?.outcome == .declined, "an open row that changes stays open with its new values")
    runMainLoopBriefly()
    let others = live.rows.filter { $0.id != "11" }
    var only = makeTransfers(0..<30)
    only[10] = makeTransfer(10, "Renamed", files: 9, .declined)
    only[11] = makeTransfer(11, "W", .canceled)
    live.update(only)
    check(live.rows.first { $0.id == "11" }?.outcome == .canceled, "a change of outcome alone shows")
    check(live.rows.filter { $0.id != "11" }.elementsEqual(others, by: ===), "and leaves every other row as it was")
    live.update(changed)
    live.sort(by: NSSortDescriptor(key: "who", ascending: true))
    changed.append(makeTransfer(99, "Aaron"))
    live.update(changed)
    check(live.rows.first?.who == "Aaron" && live.rows[1].who == "Renamed", "the chosen sort holds")
    live.update(Array(changed.dropFirst(11)))
    check(openIDs().isEmpty && live.rows.count == 20, "a row that expires goes, open or not")
    changed = makeTransfers(0..<30)
    changed[10] = makeTransfer(10, items: 0)
    live.update(makeTransfers(0..<30))
    live.click(live.lines.firstIndex { if case .transfer(let x) = $0 { return x.id == "10" } else { return false } }!)
    live.update(changed)
    check(openIDs().isEmpty, "an open row left with nothing to list closes")
    live.update([])
    check(live.rows.isEmpty && live.lines.isEmpty && port.bounds.minY == 0, "every row can go")
    runMainLoopBriefly()

    // Gray only where a word says why
    for layout in [Layout.symbol, .word] {
        HistoryList.layout = layout
        let g = HistoryList(rows: [], who: "Sender")
        g.update([makeTransfer(1, nil, files: nil, .completed, at: 0), makeTransfer(2, "B", .declined, at: -60), makeTransfer(3, "C", .unknown, at: -120)])
        let who = (0..<3).map { g.texts($0, "who") }, files = g.texts(0, "files")
        if layout == .word {
            check(who[0].map(\.0) == ["Unnamed device", "Delivered"] && who[0].allSatisfy { !$0.1 } && !files[0].1, "words: a missing value is not grayed, and a completed row says Delivered")
            check(who[1].map(\.0) == ["B", "Declined"] && who[1].allSatisfy(\.1) && who[2].map(\.0) == ["C", "Incomplete"] && who[2].allSatisfy(\.1), "words: a grayed row always has its word")
        } else {
            check(who.allSatisfy { $0.count == 1 && !$0[0].1 } && !files[0].1 && g.texts(1, "state").isEmpty, "symbols: one line, nothing grayed")
        }
    }
    // Each outcome's symbol, its word under the name, and one color for both, as the row draws them
    HistoryList.layout = .both
    let marks = HistoryList(rows: [], who: "Recipient(s)")
    marks.clock = { day + 10 }
    let each: [(Transfer, String, String)] = [
        (Transfer(id: "1", files: 1, who: "A", when: day - 1, outcome: .completed), "checkmark.circle.fill", "Delivered"),
        (Transfer(id: "2", files: 1, who: "A", when: day - 2, outcome: .completed, isReceived: true), "checkmark.circle.fill", "Received"),
        (Transfer(id: "3", files: 1, who: "A", when: day - 3, outcome: .declined), "xmark.circle", "Declined"),
        (Transfer(id: "4", files: 1, who: "A", when: day - 4, outcome: .canceled), "minus.circle", "Canceled"),
        (Transfer(id: "5", files: 1, who: "A", when: day - 5, outcome: .failed), "exclamationmark.triangle", "Failed"),
        (Transfer(id: "6", files: 1, who: "A", when: day - 6, outcome: .noAnswer), "clock.badge.xmark", "Not accepted"),
        (Transfer(id: "7", files: 1, who: "A", when: day - 7, outcome: .unknown), "circle.dashed", "Incomplete: macOS didn\u{2019}t log how this ended"),
        (Transfer(id: "8", files: 1, who: "A", when: day - 8, outcome: .unknown, hasEnded: false), "arrow.up.circle", "Sending"),
        (Transfer(id: "9", files: 1, who: "A", when: day - 9, outcome: .unknown, isReceived: true, hasEnded: false), "arrow.down.circle", "Receiving"),
    ]
    marks.update(each.map(\.0))
    let words = ["Delivered", "Received", "Declined", "Canceled", "Failed", "Not accepted", "Incomplete", "Sending\u{2026}", "Receiving\u{2026}"]
    for (i, (t, symbol, tip)) in each.enumerated() {
        let m = marks.statusSymbol(i), w = marks.statusWord(i), name = tip.prefix(while: { $0 != ":" })
        check(marks.rows[i] === t && m.symbol == symbol && m.tip == tip && m.spoken == tip, "\(name): shows \(symbol), and says so on hover and to VoiceOver")
        check(w?.text == words[i], "\(name): the word \(words[i]) under the name")
        check(w?.color != nil && w?.color == m.color && m.color == t.status(at: day + 10).color, "\(name): symbol and word share one color")
    }
    check(Set(each.map(\.1)).count == 8, "symbols: only delivered and received share one")
    check(marks.texts(0, "who").map(\.1) == [false, false], "a completed row's name and word are not grayed")
    // The stacked layout, the one the app uses: the same symbols, words, and colors, with the count beside the word and the time under the day
    HistoryList.layout = .stacked
    let stack = HistoryList(rows: [], who: "Recipient(s)")
    stack.clock = { day + 10 }
    stack.update(each.map(\.0))
    for (i, (t, symbol, tip)) in each.enumerated() {
        let m = stack.statusSymbol(i), w = stack.statusWord(i), name = tip.prefix(while: { $0 != ":" })
        check(m.symbol == symbol && m.tip == tip && m.spoken == tip, "stacked, \(name): shows \(symbol), and says so on hover and to VoiceOver")
        check(w?.text == words[i], "stacked, \(name): the word \(words[i]) under the name")
        check(w?.color != nil && w?.color == m.color && m.color == t.status(at: day + 10).color, "stacked, \(name): symbol and word share one color")
    }
    check(stack.texts(0, "who").map(\.0) == ["A", "Delivered", "\u{00B7} 1 file"], "stacked: name, then word and count")
    let counts = HistoryList(rows: [], who: "Sender")
    counts.update([Transfer(id: "a", files: 3, who: "B", when: Date()), Transfer(id: "b", files: nil, who: "C", when: day - 60), Transfer(id: "c", files: 0, who: "D", when: day - 120),
                   Transfer(id: "d", files: 1, who: "E", when: Date() - 400 * 86_400)])
    check(counts.texts(0, "who").map(\.0).last == "\u{00B7} 3 files" && counts.texts(1, "who").count == 2 && counts.texts(2, "who").map(\.0).last == "\u{00B7} 0 files",
          "stacked: a count of many, of none, and an unknown count left out rather than shown as zero")
    let today = counts.texts(0, "when").map(\.0), lastYear = counts.texts(3, "when").map(\.0)
    check(today.count == 2 && today[1].hasSuffix("m") && !today[0].contains(":") && lastYear.count == 2 && lastYear[1].hasSuffix(", \(Calendar.current.component(.year, from: Date() - 400 * 86_400))"),
          "stacked: the day over the time, and the year with the time for another year")
    check(counts.texts(0, "who").map(\.1) == [false, false, true], "stacked: the name and word in full color, the count in gray")
    HistoryList.layout = .symbol
    let plain = HistoryList(rows: [], who: "Recipient(s)")
    plain.update([each[2].0])
    check(plain.texts(0, "who").map(\.0) == ["A"] && plain.statusSymbol(0).symbol == "xmark.circle", "symbols alone: no word under the name")

    // Contrast: each color against the pane, light and dark, at 4.5 to 1 or more
    func luminance(_ v: UInt32) -> Double {
        func linearize(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linearize(Double(v >> 16 & 0xFF) / 255) + 0.7152 * linearize(Double(v >> 8 & 0xFF) / 255) + 0.0722 * linearize(Double(v & 0xFF) / 255)
    }
    func contrast(_ a: UInt32, _ b: UInt32) -> Double { let (x, y) = (luminance(a), luminance(b)); return (max(x, y) + 0.05) / (min(x, y) + 0.05) }
    // Light pane: Finder's white content under the frost, down to a light gray. Dark: 46,49,49 measured in Finder's dark AirDrop window, with room either side.
    let lightPanes: [UInt32] = [0xFFFFFF, 0xF0F0F0, 0xE1E1E1], darkPanes: [UInt32] = [0x1E1E1E, 0x2E3131, 0x464646]
    var worst = (light: 99.0, dark: 99.0)
    for (status, p) in Status.palette {
        let light = lightPanes.map { contrast(p.light, $0) }.min()!, dark = darkPanes.map { contrast(p.dark, $0) }.min()!
        worst = (min(worst.light, light), min(worst.dark, dark))
        check(light >= 4.5 && dark >= 4.5, "\(status.word): reads at \(String(format: "%.1f", light)) to 1 light and \(String(format: "%.1f", dark)) to 1 dark")
    }
    var resolved: (light: NSColor?, dark: NSColor?) = (nil, nil)
    NSAppearance(named: .aqua)!.performAsCurrentDrawingAppearance { resolved.light = Status.declined.color.usingColorSpace(.sRGB) }
    NSAppearance(named: .darkAqua)!.performAsCurrentDrawingAppearance { resolved.dark = Status.declined.color.usingColorSpace(.sRGB) }
    check(resolved.light.map { abs($0.redComponent - 0xB8 / 255.0) < 0.01 } == true && resolved.dark.map { abs($0.redComponent - 1) < 0.01 && abs($0.greenComponent - 0xA0 / 255.0) < 0.01 } == true, "each color switches with light and dark mode")
    check(Set(Status.palette.values.map(\.light)).count == 6, "six colors: green, blue, red, orange, purple, and gray")
    HistoryList.layout = .word
    let running = HistoryList(rows: [], who: "Recipient(s)")
    running.clock = { day + 10 }
    running.update([Transfer(id: "r", files: 1, who: "A", when: day, outcome: .unknown, hasEnded: false)])
    check(running.hasUnderWay && running.texts(0, "who").map(\.0).last == "Sending\u{2026}", "a send under way says Sending")
    running.clock = { day + Transfer.underWayLimit + 1 }
    running.refreshUnderWay()
    check(!running.hasUnderWay && running.texts(0, "who").map(\.0).last == "Incomplete", "past the limit it is redrawn as Incomplete")
    HistoryList.layout = .symbol

    // Values macOS did not log
    let blanks = [makeTransfer(1, nil, files: nil, .unknown, at: 0), makeTransfer(2, "B", files: 0, at: 0), makeTransfer(3, nil, files: 5, .noAnswer, at: 0)]
    live.update(blanks)
    for (key, up, want) in [("files", true, "123".map(String.init)), ("who", true, ["2", "1", "3"])] {
        live.sort(by: NSSortDescriptor(key: key, ascending: up))
        let once = live.rows.map(\.id)
        check((key == "files" ? once == ["1", "2", "3"] : once == want), "rows with unknown values sort by \(key)")
        live.sort(by: NSSortDescriptor(key: key, ascending: up))
        check(live.rows.map(\.id) == once, "and the same way again")
    }
    let unknowns = Export.csv([("Sent", blanks)])
    check(unknowns.contains("Sent,Not logged,Unnamed device,") && unknowns.contains(",Incomplete\r\n") && unknowns.contains("Sent,0,B,") && unknowns.contains(",Not accepted\r\n") && !unknowns.lowercased().contains("unknown"), "export says what was not logged, never unknown, and keeps a real zero")
    // How each transfer reads
    func statusFor(_ o: Outcome, received: Bool = false, ended: Bool = true, ago: Double = 60) -> Status {
        Transfer(files: 1, who: "A", when: day, outcome: o, isReceived: received, hasEnded: ended).status(at: day + ago)
    }
    check(statusFor(.completed) == .delivered && statusFor(.completed, received: true) == .received && statusFor(.declined) == .declined && statusFor(.canceled) == .canceled
          && statusFor(.failed) == .failed && statusFor(.noAnswer) == .notAccepted, "every outcome has its own status")
    check(statusFor(.unknown, ended: false) == .sending && statusFor(.unknown, received: true, ended: false) == .receiving, "a transfer not seen to end, and recent, is under way")
    check(statusFor(.unknown, ended: false, ago: Transfer.underWayLimit - 1) == .sending && statusFor(.unknown, ended: false, ago: Transfer.underWayLimit) == .incomplete, "until the limit, then incomplete")
    check(statusFor(.unknown) == .incomplete && statusFor(.unknown, ended: false, ago: -3600) == .incomplete, "an ended one, or one dated ahead of the clock, is incomplete")
    check(statusFor(.declined, ended: false) == .declined, "a known outcome wins over a missing end")
    check(Status.incomplete.tip.contains("log how this ended") && Status.sending.tip == "Sending" && Status.declined.tip == "Declined", "hovering says what each means")
    check(Export.csv([("Sent", [Transfer(files: 1, who: "A", when: day, outcome: .unknown, hasEnded: false)])], now: day + 5).contains(",In progress\r\n"), "export says a transfer is in progress")
    check(Transfer.deviceKind("MacBookPro18,2") == "MacBook Pro" && Transfer.deviceKind("Mac14,2") == "Mac" && Transfer.deviceKind("iPhone15,3") == "iPhone" && Transfer.deviceKind("MacBook Pro") == "MacBook Pro"
          && Transfer.deviceKind("Watch6,1") == "Apple Watch" && Transfer.deviceKind("Zz9,1") == nil && Transfer.deviceKind(" ") == nil, "a model identifier becomes the kind of device, or nothing")
    check(Transfer(files: 1, who: nil, model: "MacBookPro18,2", when: day).shownName == "MacBook Pro" && Transfer(files: 1, who: nil, model: "Zz9,1", when: day).shownName == "Unnamed device", "and that is what shows for a missing name")
    let duplicate = Item.copy("a.txt")
    check(!duplicate.canShow && duplicate.detail == "Original location not logged by macOS", "a temporary copy is listed, not opened")

    let quiet = HistoryView(), pane = quiet.view
    func layOutPane() { pane.frame = NSRect(x: 0, y: 0, width: 288, height: 322); pane.layoutSubtreeIfNeeded() }
    layOutPane()
    let full = quiet.lists[0].1.scroll.frame
    check(quiet.empty.stringValue == "No history yet" && !quiet.empty.isHidden, "an empty history says so")
    quiet.show(notice: HistoryView.noticeText(profileMissing: true, error: nil)); layOutPane()
    check(quiet.noticeHeight > 30 && abs(quiet.lists[0].1.scroll.frame.minY - quiet.noticeHeight) < 1, "a missing profile shows a notice, clear of the list")
    quiet.show(notice: HistoryView.noticeText(profileMissing: false, error: nil)); quiet.show(sent: [], received: [makeTransfer(1)]); layOutPane()
    check(quiet.noticeHeight == 0 && quiet.lists[0].1.scroll.frame == full, "and the notice goes when the profile comes")
    check(quiet.empty.stringValue == "No files sent yet" && !quiet.empty.isHidden, "one empty tab says so")
    quiet.tabs.selectedSegment = 1; quiet.switchTab()
    check(quiet.empty.isHidden, "a tab with rows does not")
    var told = 0
    quiet.onClear = { told += 1 }
    quiet.askToClear()
    quiet.show(sent: [makeTransfer(2)], received: [makeTransfer(1)])
    check(quiet.isAsking && told == 0, "a row arriving leaves the question up")
    quiet.clearHistory()
    check(told == 1, "clear tells the recorder")
    quiet.show(sent: [makeTransfer(2)], received: [makeTransfer(1)])
    quiet.onClear = { throw CocoaError(.fileWriteNoPermission) }
    quiet.askToClear(); quiet.clearHistory()
    check(quiet.lists[0].1.rows.count == 1 && quiet.message.stringValue.contains("clear history") && !quiet.isAsking, "a clear that fails keeps the rows and says so")
    quiet.showUsualBar()
    check(HistoryView.noticeText(profileMissing: true, error: "x")?.contains("failed") == true, "a failed read is said before a missing profile")

    // From the recorder
    var first = TransferRecord(id: "1", direction: .sent, start: day), other = TransferRecord(id: "2", direction: .sent, start: day)
    first.name = "Ann"
    var mac = TransferRecord(id: "m1", direction: .sent, start: day), declined = TransferRecord(id: "m2", direction: .sent, start: day + 60), stranger = TransferRecord(id: "m3", direction: .received, start: day + 120)
    (mac.deviceID, mac.name, mac.model, mac.contactID) = ("D1", "Ada's Mac", "MacBook Pro", "C1")
    (declined.deviceID, declined.model, declined.contactID) = ("D1", "MacBookPro18,2", "C1")
    (stranger.model, stranger.contactID) = ("MacBookPro18,2", "C1")
    var newer = mac
    newer = TransferRecord(id: "m4", direction: .received, start: day + 30); (newer.deviceID, newer.name) = ("D1", "Renamed Mac")
    let lent = Transfer.fromRecords([declined, stranger, mac], keeping: [], names: Transfer.deviceNames([declined, stranger, mac]))
    check(lent[0].who == "Ada's Mac" && lent[0].isNameLent && lent[1].shownName == "MacBook Pro" && !lent[1].isNameLent && !lent[2].isNameLent,
          "a missing name comes from the same device ID only, never the same model or contact card")
    check(Transfer.deviceNames([mac, newer, declined])["D1"] == "Renamed Mac", "the newest name the device gave wins, from either tab")
    let relent = Transfer.fromRecords([declined], keeping: lent, names: Transfer.deviceNames([declined, newer]))
    check(relent[0] !== lent[0] && relent[0].who == "Renamed Mac", "a row is made again when the name it borrows changes")
    check(Transfer.fromRecords([declined], keeping: lent, names: Transfer.deviceNames([declined, mac]))[0] === lent[0], "and kept when it does not")
    let made = Transfer.fromRecords([first, other], keeping: [])
    other.outcome = .declined
    let again = Transfer.fromRecords([first, other], keeping: made)
    check(again[0] === made[0] && again[1] !== made[1] && again[1].outcome == .declined, "only a changed record is made again")
    func transferFromRecord(files: Int?, links: Int?, name: String? = nil, model: String? = nil, _ outcome: TransferOutcome = .completed, _ list: [TransferFile] = []) -> Transfer {
        var r = TransferRecord(id: "r", direction: .sent, start: day)
        (r.outcome, r.fileCount, r.linkCount, r.name, r.model, r.files) = (outcome, files, links, name, model, list)
        return Transfer(r)
    }
    check(transferFromRecord(files: nil, links: nil).files == nil && transferFromRecord(files: 2, links: nil).files == 2 && transferFromRecord(files: 2, links: 1).files == 3 && transferFromRecord(files: nil, links: 1).files == 1 && transferFromRecord(files: 0, links: 0).files == 0, "files and links share a count, and unknown stays unknown")
    check(transferFromRecord(files: 1, links: nil, name: "", model: "").shownName == "Unnamed device" && transferFromRecord(files: 1, links: nil, model: "MacBook Pro").shownName == "MacBook Pro" && transferFromRecord(files: 1, links: nil, name: "Ann", model: "x").shownName == "Ann", "with no name, the kind of device, or Unnamed device")
    check([TransferOutcome.completed, .declined, .cancelled, .failed, .noAnswer, .unknown].map { Outcome($0).rawValue } == ["Completed", "Declined", "Canceled", "Failed", "Not accepted", "Incomplete"], "every outcome carries over")
    let carried = transferFromRecord(files: 3, links: nil, .completed, [TransferFile(name: "a", folder: "/x"), TransferFile(name: "b", folder: "/var/folders/ab/T/TemporaryItems"), TransferFile(name: "c", folder: nil)]).items
    check(carried[0].path == "/x/a" && carried[0].canShow && !carried[1].canShow && carried[1].isCopy && !carried[2].canShow && carried[2].detail == "Location not logged by macOS", "only a file with its own location can be shown")

    let escape = EscapeKey()
    escape.isOn = true
    check(escape.isOn, "Escape can be taken")
    escape.isOn = false
    check(!escape.isOn, "and given back")
    escape.isOn = true
    check(escape.isOn, "and taken again")
    escape.isOn = false
    setupSelftest(check)
    exit(failed == 0 ? 0 : 1)
}

// MARK: - The history list (sample rows)

/// One thing in a transfer: a link, or a file. A file's path is nil when only its name was recorded.
final class Item {
    let name: String, path: String?, isLink: Bool
    /// The path was of a copy macOS made to send, not of the original. The copy is in a system folder, so it is never shown.
    let isCopy: Bool
    /// Found missing, the last time anyone looked.
    var isGone = false

    private init(name: String, path: String?, isLink: Bool = false, isCopy: Bool = false) {
        self.name = name
        self.path = path
        self.isLink = isLink
        self.isCopy = isCopy
    }
    static func file(_ path: String) -> Item { Item(name: (path as NSString).lastPathComponent, path: path) }
    static func named(_ name: String) -> Item { Item(name: name, path: nil) }
    static func copy(_ name: String) -> Item { Item(name: name, path: nil, isCopy: true) }
    static func link(_ address: String) -> Item { Item(name: address, path: nil, isLink: true) }

    func isSame(as other: Item) -> Bool { name == other.name && path == other.path && isLink == other.isLink && isCopy == other.isCopy }
    var canShow: Bool { path != nil && !isGone }
    var folder: String? { path.map { (($0 as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath } }
    var detail: String {
        if isLink { return "Link" }
        if isCopy { return "Original location not logged by macOS" }
        guard let folder else { return "Location not logged by macOS" }
        return isGone ? "No longer in \(folder)" : folder
    }

    /// Looks for the file without opening it or its folder. Returns the error, or 0.
    func checkOnDisk() -> Int32 {
        guard let path else { return 0 }
        var info = stat()
        return lstat(path, &info) == 0 ? 0 : errno
    }
    /// Anything but "no such file" proves nothing, so the file stays clickable.
    func recordCheck(_ error: Int32) { isGone = error == ENOENT || error == ENOTDIR }
}

/// What a row says about how a transfer went: macOS's outcome, read with its direction and whether it has ended.
enum Status: Equatable {
    case delivered, received, sending, receiving, declined, canceled, failed, notAccepted, incomplete
    var word: String {
        switch self {
        case .delivered: return "Delivered"
        case .received: return "Received"
        case .sending: return "Sending\u{2026}"
        case .receiving: return "Receiving\u{2026}"
        case .declined: return "Declined"
        case .canceled: return "Canceled"
        case .failed: return "Failed"
        case .notAccepted: return "Not accepted"
        case .incomplete: return "Incomplete"
        }
    }
    /// On hovering over the word or symbol.
    var tip: String { self == .incomplete ? "Incomplete: macOS didn\u{2019}t log how this ended" : word.replacingOccurrences(of: "\u{2026}", with: "") }
    var symbol: String {
        switch self {
        case .delivered, .received: return "checkmark.circle.fill"
        case .sending: return "arrow.up.circle"
        case .receiving: return "arrow.down.circle"
        case .declined: return "xmark.circle"
        case .canceled: return "minus.circle"
        case .failed: return "exclamationmark.triangle"
        case .notAccepted: return "clock.badge.xmark"
        case .incomplete: return "circle.dashed"
        }
    }
    /// The symbol's and the word's color, one for light mode and one for dark, each chosen to read at 4.5 to 1 or more
    /// against the pane (the selftest measures it). Gray is a solid gray, not the faded gray of a dimmed row.
    var color: NSColor { Self.palette[self]!.color }
    static let palette: [Status: (light: UInt32, dark: UInt32, color: NSColor)] = {
        let pairs: [Status: (UInt32, UInt32)] = [
            .delivered: (0x1B6D2E, 0x4CD964), .received: (0x1B6D2E, 0x4CD964),     // green
            .sending: (0x0A5BC4, 0x83BEFF), .receiving: (0x0A5BC4, 0x83BEFF),       // blue
            .declined: (0xB8251D, 0xFFA099),                                        // red
            .failed: (0x964B00, 0xFFA54A),                                          // orange
            .notAccepted: (0x7B3FB8, 0xD0A8FF),                                     // purple
            .canceled: (0x5E5E63, 0xB9B9BD), .incomplete: (0x5E5E63, 0xB9B9BD),    // gray
        ]
        func colorFromHex(_ v: UInt32) -> NSColor { NSColor(srgbRed: CGFloat(v >> 16 & 0xFF) / 255, green: CGFloat(v >> 8 & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1) }
        return pairs.mapValues { light, dark in
            (light, dark, NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? colorFromHex(dark) : colorFromHex(light) })
        }
    }()
    /// Dimmed, in the layout with a word under every name: it did not go through.
    var isDim: Bool { ![.delivered, .received, .sending, .receiving].contains(self) }
}

/// The row layouts: the symbol, its word under the name, or both, in one color.
enum Layout {
    /// stacked: three columns at any width. The symbol (and the arrow that opens a row) at the left; the name over the
    /// word and file count; the day over the time. Nothing is squeezed into a column of its own, so a narrow pane stays readable.
    case symbol, word, both, stacked
    var hasSymbol: Bool { self != .word }
    var hasWord: Bool { self != .symbol }
}

extension Status {
    /// In Export: the status words, plus the two words a completed or running transfer needs.
    var exportWord: String {
        switch self {
        case .delivered, .received: return "Completed"
        case .sending, .receiving: return "In progress"
        default: return word
        }
    }
}

enum Outcome: String {
    case completed = "Completed", declined = "Declined", canceled = "Canceled", failed = "Failed", noAnswer = "Not accepted", unknown = "Incomplete"
}

/// nil is a value macOS did not log. It stays unknown: never shown as zero, as blank, or as a guess.
final class Transfer {
    let id: String, files: Int?, who: String?, model: String?, when: Date, outcome: Outcome, isReceived: Bool
    /// macOS logged its end. One that has not may still be under way.
    let hasEnded: Bool
    /// Made only when a row is opened.
    private(set) lazy var items: [Item] = source?.files.map(Item.recorded) ?? []
    var hasItems: Bool { source.map { !$0.files.isEmpty } ?? !items.isEmpty }
    var isOpen = false
    /// The name came from another transfer to the same device.
    private(set) var isNameLent = false
    /// The saved record this came from, so that reading it again can tell nothing changed.
    let source: TransferRecord?
    init(id: String = UUID().uuidString, files: Int?, who: String?, model: String? = nil, when: Date, outcome: Outcome = .completed, isReceived: Bool = false, hasEnded: Bool = true, items: [Item] = [], source: TransferRecord? = nil) {
        self.isReceived = isReceived
        self.hasEnded = hasEnded
        self.source = source
        self.id = id
        self.files = files
        self.who = who
        self.model = model
        self.when = when
        self.outcome = outcome
        if source == nil { self.items = items }
    }
    /// The name; or the kind of device, if only that was logged.
    var shownName: String { who ?? model.flatMap(Self.deviceKind) ?? "Unnamed device" }

    /// How long a transfer with no logged end counts as under way. Past it, it is incomplete.
    static let underWayLimit: TimeInterval = 30 * 60
    func status(at now: Date = Date()) -> Status {
        switch outcome {
        case .completed: return isReceived ? .received : .delivered
        case .declined: return .declined
        case .canceled: return .canceled
        case .failed: return .failed
        case .noAnswer: return .notAccepted
        case .unknown:
            guard !hasEnded, now.timeIntervalSince(when) < Self.underWayLimit, now >= when - 60 else { return .incomplete }
            return isReceived ? .receiving : .sending
        }
    }

    /// The kind of device in words, from an Apple model identifier such as "MacBookPro18,2". Words pass through; an
    /// identifier not in the list gives nil, never a guess.
    static func deviceKind(_ model: String) -> String? {
        let m = model.trimmingCharacters(in: .whitespaces)
        guard !m.isEmpty else { return nil }
        guard let digit = m.firstIndex(where: \.isNumber), m[digit...].contains(",") else { return m }
        let kinds = ["MacBookPro": "MacBook Pro", "MacBookAir": "MacBook Air", "MacBook": "MacBook", "iMac": "iMac", "iMacPro": "iMac Pro",
                     "Macmini": "Mac mini", "MacPro": "Mac Pro", "Mac": "Mac", "iPhone": "iPhone", "iPad": "iPad", "iPod": "iPod touch",
                     "Watch": "Apple Watch", "RealityDevice": "Apple Vision Pro"]
        return kinds[String(m[..<digit])]
    }
    func isSame(as o: Transfer) -> Bool {
        if self === o { return true }
        if let a = source, let b = o.source { return a == b }
        return id == o.id && isNameLent == o.isNameLent && hasEnded == o.hasEnded && isReceived == o.isReceived && files == o.files && who == o.who && model == o.model && when == o.when && outcome == o.outcome
            && items.count == o.items.count && zip(items, o.items).allSatisfy { $0.isSame(as: $1) }
    }
}

// The recorder's rows, as the pane shows them.
extension Outcome {
    init(_ o: TransferOutcome) {
        switch o {
        case .completed: self = .completed
        case .declined: self = .declined
        case .cancelled: self = .canceled
        case .failed: self = .failed
        case .noAnswer: self = .noAnswer
        case .unknown: self = .unknown
        }
    }
}
extension Item {
    static func recorded(_ f: TransferFile) -> Item {
        if f.isTemporaryCopy { return .copy(f.name) }
        return f.path.map { Item.file($0) } ?? .named(f.name)
    }
}
extension Transfer {
    /// The name each device gave, newest first, by the device's ID alone: never by its model or the person's card.
    static func deviceNames(_ records: [TransferRecord]) -> [String: String] {
        var names: [String: String] = [:]
        for r in records.sorted(by: { $0.start > $1.start }) {
            guard let id = r.deviceID, let name = r.name, !name.isEmpty, names[id] == nil else { continue }
            names[id] = name
        }
        return names
    }
    convenience init(_ r: TransferRecord, names: [String: String] = [:]) {
        let own = r.name.flatMap { $0.isEmpty ? nil : $0 }
        let lent = own == nil ? r.deviceID.flatMap { names[$0] } : nil
        // Files and links share a column. One of them unknown leaves the other's count standing; both leave it unknown.
        let counts = [r.fileCount, r.linkCount].compactMap { $0 }
        self.init(id: r.id, files: counts.isEmpty ? nil : counts.reduce(0, +), who: own ?? lent, model: r.model.flatMap { $0.isEmpty ? nil : $0 },
                  when: r.start, outcome: Outcome(r.outcome), isReceived: r.direction == .received, hasEnded: r.end != nil, source: r)
        isNameLent = lent != nil
    }
    /// One for each record, keeping those already made from the same one.
    static func fromRecords(_ records: [TransferRecord], keeping old: [Transfer], names: [String: String] = [:]) -> [Transfer] {
        let made = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return records.map { r in
            let t = Transfer(r, names: names)
            if let o = made[r.id], o.source == r, o.who == t.who { return o }
            return t
        }
    }
}

/// A line of the list: a transfer, or part of an open one.
enum Line {
    case transfer(Transfer), item(Item), note(String), showAll([Item])

    static func fromTransfers(_ transfers: [Transfer]) -> [Line] {
        transfers.flatMap { t -> [Line] in
            guard t.isOpen, t.hasItems else { return [.transfer(t)] }
            var lines = [Line.transfer(t)] + t.items.map { .item($0) }
            if let files = t.files, t.items.count < files { lines.append(.note("Only \(t.items.count) of \(files) logged by macOS")) }
            let shown = t.items.filter(\.canShow)
            if shown.count > 1 { lines.append(.showAll(shown)) }
            return lines
        }
    }

    /// Many folders open many windows, so it says how many.
    static func showAllTitle(_ items: [Item]) -> String {
        let folders = Set(items.compactMap(\.folder)).count
        return folders == 1 ? "Show All in Finder" : "Show All in Finder (\(folders) windows)"
    }

    var isClickable: Bool {
        switch self {
        case .transfer(let t): return t.hasItems
        case .item(let i): return i.canShow
        case .note: return false
        case .showAll: return true
        }
    }
}

enum Export {
    /// Other people choose the names of their devices, so a name must not break the file or run as a spreadsheet formula.
    /// A spreadsheet reads a cell as a formula from its first character, so the test is on Unicode scalars, not on Swift's
    /// Characters: "=" with a combining mark or variation selector after it is one Character, but its first scalar is "=".
    /// Leading spaces and invisible characters (zero-width spaces, joiners, a byte order mark) are looked past too.
    static func escapedField(_ s: String) -> String {
        var s = s
        let skipped = CharacterSet.whitespacesAndNewlines.union(.controlCharacters)   // controlCharacters holds Cc and Cf
        let lead = s.unicodeScalars.first, head = s.unicodeScalars.first { !skipped.contains($0) }
        if lead == "\t" || lead == "\r" || head.map({ "=+-@".unicodeScalars.contains($0) }) == true { s = "'" + s }
        guard s.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline }) else { return s }
        return "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private static let stamp: DateFormatter = {
        let d = DateFormatter()
        d.locale = Locale(identifier: "en_US_POSIX")
        d.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return d
    }()

    /// Newest first. The mark at the start tells Excel the file is UTF-8.
    static func csv(_ lists: [(direction: String, rows: [Transfer])], now: Date = Date()) -> String {
        let all = lists.flatMap { l in l.rows.map { (l.direction, $0) } }.sorted { $0.1.when > $1.1.when }
        return "\u{FEFF}" + (["Direction,Files,Name,Date,Outcome"] + all.map { "\($0),\($1.files.map(String.init) ?? "Not logged"),\(escapedField($1.shownName)),\(stamp.string(from: $1.when)),\($1.status(at: now).exportWord)" }).joined(separator: "\r\n") + "\r\n"
    }

    /// Never overwrites: a second export on the same day gets a number.
    static func save(_ text: String, in folder: URL, day: Date = Date()) throws -> URL {
        let name = "AirDrop History " + stamp.string(from: day).prefix(10)
        for n in 1...999 {
            let url = folder.appendingPathComponent(n == 1 ? "\(name).csv" : "\(name) \(n).csv")
            do {
                try Data(text.utf8).write(to: url, options: .withoutOverwriting)
                return url
            } catch CocoaError.fileWriteFileExists { continue }
        }
        throw CocoaError(.fileWriteFileExists)
    }
}

// The list never takes the keyboard from Finder, so a first click must act rather than only focus it.
final class FirstClickTabs: NSSegmentedControl { override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true } }
/// Draws only the titles and the sort arrow: the pane draws the line below them, level with AirDrop's own.
final class FirstClickHeader: NSTableHeaderView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func draw(_ dirty: NSRect) {
        guard let table = tableView else { return }
        let sorted = table.sortDescriptors.first
        for (i, column) in table.tableColumns.enumerated() {
            let cell = headerRect(ofColumn: i), isSorted = sorted?.key == column.identifier.rawValue
            let font = NSFont.systemFont(ofSize: 11, weight: isSorted ? .semibold : .regular)
            let fit = NSMutableParagraphStyle()
            fit.lineBreakMode = .byTruncatingTail
            let text = NSAttributedString(string: column.title, attributes: [.font: font, .paragraphStyle: fit, .foregroundColor: isSorted ? NSColor.labelColor : .secondaryLabelColor])
            let x = cell.minX + (column.identifier.rawValue == "files" ? 8 : 7) // digits sit a point further in than letters
            // A narrow pane cuts a title short inside its own column, leaving room for the sort arrow.
            var size = text.size()
            size.width = min(size.width, max(0, cell.maxX - x - (isSorted ? 16 : 4)))
            text.draw(with: NSRect(x: x, y: cell.midY - size.height / 2, width: size.width, height: size.height), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            guard isSorted, let sorted else { continue }
            let look = NSImage.SymbolConfiguration(pointSize: 8, weight: .semibold).applying(.init(paletteColors: [.secondaryLabelColor]))
            if let arrow = NSImage(systemSymbolName: sorted.ascending ? "chevron.up" : "chevron.down", accessibilityDescription: nil)?.withSymbolConfiguration(look) {
                arrow.draw(in: NSRect(x: x + size.width + 4, y: cell.midY - arrow.size.height / 2, width: arrow.size.width, height: arrow.size.height),
                           from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
        }
    }
}
/// Passes a click on a line to onClick, rather than selecting it, and marks the clickable line under the pointer.
final class FirstClickTable: NSTableView {
    var onClick: (Int) -> Void = { _ in }
    var isClickable: (Int) -> Bool = { _ in false }
    private var pressed = -1
    private var hot = -1 {
        didSet {
            guard hot != oldValue else { return }
            for (r, on) in [(oldValue, false), (hot, true)] where r >= 0 && r < numberOfRows {
                (rowView(atRow: r, makeIfNecessary: false) as? LineView)?.isHot = on
            }
        }
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    private func clickableLine(_ event: NSEvent) -> Int {
        let r = row(at: convert(event.locationInWindow, from: nil))
        return r >= 0 && isClickable(r) ? r : -1
    }
    override func mouseDown(with event: NSEvent) { pressed = clickableLine(event) }
    override func mouseUp(with event: NSEvent) {
        let r = clickableLine(event)
        if r >= 0, r == pressed { onClick(r) }
        pressed = -1
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if !trackingAreas.contains(where: { $0.owner === self && $0.options.contains(.mouseMoved) && $0.options.contains(.activeAlways) }) {
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        }
    }
    override func mouseMoved(with event: NSEvent) { hot = clickableLine(event) }
    override func mouseExited(with event: NSEvent) { hot = -1 }
    func forgetMouse() { hot = -1; pressed = -1 }
}

/// Keeps the rows below the column titles. macOS scrolls them behind the titles, which here have nothing to hide them.
final class BelowHeaderScroll: NSScrollView {
    override func tile() {
        super.tile()
        guard let header = (documentView as? NSTableView)?.headerView?.superview else { return }
        contentView.automaticallyAdjustsContentInsets = false
        contentView.contentInsets = NSEdgeInsetsZero
        contentView.frame = NSRect(x: 0, y: header.frame.maxY, width: bounds.width, height: max(0, bounds.height - header.frame.maxY))
        if contentView.bounds.minY < 0 { contentView.scroll(to: .zero) }
    }
}

final class LineView: NSTableRowView {
    var isHot = false { didSet { needsDisplay = true } }
    override func draw(_ dirty: NSRect) {
        guard isHot else { return }
        NSColor.labelColor.withAlphaComponent(0.08).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 0), xRadius: 6, yRadius: 6).fill()
    }
}

/// A cell that VoiceOver can press, as a click would.
final class PressCell: NSView {
    var press: (() -> Void)?
    override func accessibilityPerformPress() -> Bool { press?(); return press != nil }
}

final class FloatingPanel: NSPanel { override var canBecomeKey: Bool { true } }

final class HistoryList: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    private(set) var rows: [Transfer]
    private let table = FirstClickTable()
    private(set) var lines: [Line] = []
    var onShow: ([URL]) -> Void = { _ in }
    let scroll = BelowHeaderScroll()
    private static func formatter(_ f: String) -> DateFormatter {
        let d = DateFormatter()
        d.locale = Locale(identifier: "en_US_POSIX")
        d.dateFormat = f
        d.amSymbol = "am"; d.pmSymbol = "pm"
        return d
    }
    private static let short = formatter("MMM d, h:mma"), long = formatter("MMM d, yyyy, h:mma")
    private static let day = formatter("MMM d"), time = formatter("h:mma"), timeAndYear = formatter("h:mma, yyyy")

    init(rows: [Transfer], who: String) {
        self.rows = rows
        super.init()
        let columns: [(String, String, Double, Bool)] = Self.layout == .stacked ? [("state", "", 30, false), ("who", who, 60, true), ("when", "Date", 74, false)]
            : (Self.layout.hasSymbol ? [("state", "", 16.0, false)] : []) + [("files", "Files", 38.0, false), ("who", who, Self.layout.hasSymbol ? 34.0 : 64.0, true), ("when", "Date", 104.0, false)]
        for (id, title, width, flexible) in columns {
            let c = NSTableColumn(identifier: .init(id))
            c.title = title
            c.width = width
            c.minWidth = width
            c.resizingMask = flexible ? [.autoresizingMask, .userResizingMask] : .userResizingMask
            c.sortDescriptorPrototype = id == "state" ? nil : NSSortDescriptor(key: id, ascending: id != "when")
            table.addTableColumn(c)
        }
        table.style = .fullWidth
        table.intercellSpacing = NSSize(width: Self.layout == .stacked ? 8 : 10, height: 4)
        table.headerView = FirstClickHeader()
        table.dataSource = self
        table.delegate = self
        table.selectionHighlightStyle = .none
        table.isClickable = { [weak self] line in
            guard let self, self.lines.indices.contains(line) else { return false }
            return self.lines[line].isClickable
        }
        table.onClick = { [weak self] in self?.click($0) }
        table.sortDescriptors = [NSSortDescriptor(key: "when", ascending: false)]
        scroll.automaticallyAdjustsContentInsets = false
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.drawsBackground = false
        table.backgroundColor = .clear
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        sort()
    }

    func sizeColumnsToFit() { table.sizeToFit() }
    func forgetMouse() { table.forgetMouse() }

    func rowTop(_ line: Int) -> CGFloat { table.rect(ofRow: line).minY }
    func rowBottom(_ line: Int) -> CGFloat { table.rect(ofRow: line).maxY }
    func sort(by d: NSSortDescriptor) { table.sortDescriptors = [d]; sort() }

    /// What the rows are drawn against; a test can move it.
    var clock: () -> Date = { Date() }
    private var drawnUnderWay: Set<String> = []
    private func underWayIDs(_ now: Date) -> Set<String> { Set(rows.filter { [.sending, .receiving].contains($0.status(at: now)) }.map(\.id)) }
    var hasUnderWay: Bool { !drawnUnderWay.isEmpty }
    /// Redraws if a transfer has passed the time a missing end counts as under way.
    func refreshUnderWay() {
        guard underWayIDs(clock()) != drawnUnderWay else { return }
        keepingInPlace(rows.first(where: \.isOpen)) { reload() }
    }
    func width(of column: String) -> CGFloat { table.tableColumn(withIdentifier: .init(column))?.width ?? 0 }
    /// Every column ends inside the pane, the date included.
    var fitsWidth: Bool { table.numberOfColumns > 0 && table.rect(ofColumn: table.numberOfColumns - 1).maxX <= scroll.contentView.bounds.width + 0.5 }
    /// For checks: the symbol a transfer's row shows, and the word on hovering over it.
    func statusSymbol(_ line: Int) -> (symbol: String?, tip: String?, color: NSColor?, spoken: String?) {
        guard case .transfer(let t) = lines[line] else { return (nil, nil, nil, nil) }
        let c = cell(t, "state")
        guard let v = c.subviews.first as? NSImageView else { return (nil, nil, nil, nil) }
        return (v.identifier?.rawValue, v.toolTip, v.contentTintColor, c.accessibilityLabel())
    }
    /// For checks: the word under a transfer's name, and its color.
    func statusWord(_ line: Int) -> (text: String, color: NSColor?)? {
        guard case .transfer(let t) = lines[line] else { return nil }
        let texts = cell(t, "who").subviews.compactMap { $0 as? NSTextField }
        return texts.count >= 2 ? (texts[1].stringValue, texts[1].textColor) : nil
    }
    /// For checks: each piece of text in a transfer's cell, and whether it is grayed.
    func texts(_ line: Int, _ column: String) -> [(String, Bool)] {
        guard case .transfer(let t) = lines[line] else { return [] }
        return cell(t, column).subviews.compactMap { $0 as? NSTextField }.map { ($0.stringValue, $0.textColor == .secondaryLabelColor) }
    }

    func reload() {
        drawnUnderWay = underWayIDs(clock())
        table.forgetMouse()
        lines = Line.fromTransfers(rows)
        table.reloadData()
    }

    func click(_ line: Int) {
        guard lines.indices.contains(line) else { return }
        switch lines[line] {
        case .transfer(let t): toggleOpen(t)
        case .item(let item): revealInFinder([item])
        case .showAll(let items): revealInFinder(items)
        case .note: break
        }
    }

    private func toggleOpen(_ t: Transfer) {
        guard t.hasItems else { return }
        let opening = !t.isOpen
        // Closing a row above would move this one from under the pointer.
        keepingInPlace(t) {
            for other in rows { other.isOpen = false }
            t.isOpen = opening
            reload()
        }
        if opening { checkFiles(for: t.items) }
    }

    /// Runs a change that reloads the list, then scrolls so that one transfer is where it was in the pane.
    private func keepingInPlace(_ t: Transfer?, _ change: () -> Void) {
        let clip = scroll.contentView
        let place = t.flatMap { lineIndex(of: $0) }.map { table.rect(ofRow: $0).minY - clip.bounds.minY }
        change()
        table.layoutSubtreeIfNeeded()
        let most = max(0, table.frame.height - clip.bounds.height)
        var y = clip.bounds.minY
        if let t, let place, let line = lineIndex(of: t) { y = table.rect(ofRow: line).minY - place }
        clip.scroll(to: NSPoint(x: 0, y: min(max(0, y), most)))
        scroll.reflectScrolledClipView(clip)
    }

    /// The transfers as they now stand. Keeps the open row, the sort, and what is in view where it is, except that a list
    /// at its top with nothing open stays at its top, so that a new transfer shows.
    func update(_ new: [Transfer]) {
        let old = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        guard new.count != rows.count || !new.allSatisfy({ n in old[n.id].map { $0.isSame(as: n) } ?? false }) else { return }
        var toLook: [Item] = []
        let next = new.map { n -> Transfer in
            guard let o = old[n.id] else { return n }
            if o.isSame(as: n) { return o }
            n.isOpen = o.isOpen && n.hasItems
            if n.isOpen { toLook = n.items }
            return n
        }
        let visible = table.rows(in: scroll.contentView.bounds)
        let inView = lines.indices.filter { NSLocationInRange($0, visible) }.compactMap { i -> Transfer? in
            if case .transfer(let t) = lines[i] { return t } else { return nil }
        }
        let open = rows.first(where: \.isOpen)
        let anchor = inView.first(where: \.isOpen) ?? (scroll.contentView.bounds.minY > 0 ? inView.first ?? open : open)
        keepingInPlace(anchor) {
            rows = next
            sort()
        }
        if !toLook.isEmpty { checkFiles(for: toLook) }
    }

    private func lineIndex(of t: Transfer) -> Int? {
        lines.firstIndex { if case .transfer(let other) = $0 { return other.id == t.id } else { return false } }
    }

    /// Only for a transfer someone opened, and off the main thread, in case macOS stops to ask about a folder.
    private func checkFiles(for items: [Item], then: @escaping () -> Void = {}) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let found = items.map { $0.checkOnDisk() }
            DispatchQueue.main.async {
                for (item, error) in zip(items, found) { item.recordCheck(error) }
                let errors = Set(found).subtracting([0, ENOENT]).sorted()
                log.notice("looked for \(items.filter { $0.path != nil }.count, privacy: .public) files: \(items.filter(\.isGone).count, privacy: .public) gone, other errors \(errors, privacy: .public)")
                self?.reload()
                then()
            }
        }
    }

    private func revealInFinder(_ items: [Item]) {
        checkFiles(for: items) { [weak self] in
            let urls = items.filter(\.canShow).compactMap(\.path).map { URL(fileURLWithPath: $0) }
            if !urls.isEmpty { self?.onShow(urls) }
        }
    }

    func clear() {
        rows = []
        reload()
    }

    private func sort() {
        guard let d = table.sortDescriptors.first else { return }
        rows.sort { a, b in
            let (x, y) = d.ascending ? (a, b) : (b, a)
            switch d.key {
            case "files": if x.files != y.files { return (x.files ?? -1) < (y.files ?? -1) }
            case "who":
                let order = x.shownName.localizedCaseInsensitiveCompare(y.shownName)
                if order != .orderedSame { return order == .orderedAscending }
            default: if x.when != y.when { return x.when < y.when }
            }
            // Equal rows keep one order, newest first, however often the list is read again.
            return a.when != b.when ? a.when > b.when : a.id < b.id
        }
        reload()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { lines.count }
    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange old: [NSSortDescriptor]) { sort() }
    /// A transfer has a cell in each column; the parts of an open one run across them all.
    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let view = LineView()
        let part: PressCell
        switch lines[row] {
        case .transfer: return view
        case .item(let item): part = cell(item)
        case .note(let text): part = cell(text, symbol: nil, color: .secondaryLabelColor)
        case .showAll(let items):
            part = cell(Line.showAllTitle(items), symbol: "folder", color: .controlAccentColor)
            part.press = { [weak self] in self?.revealInFinder(items) }
        }
        part.frame = view.bounds
        part.autoresizingMask = [.width, .height]
        view.addSubview(part)
        return view
    }
    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        switch lines[row] {
        case .item: return 34
        case .transfer: return Self.layout == .stacked ? 40 : Self.layout.hasWord ? 36 : 24
        default: return 24
        }
    }
    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        guard let column, case .transfer(let t) = lines[row] else { return nil }
        return cell(t, column.identifier.rawValue)
    }

    private func label(_ text: String, size: CGFloat = 13, color: NSColor = .labelColor) -> NSTextField {
        let l = NSTextField(labelWithString: text)
        l.font = .systemFont(ofSize: size)
        l.textColor = color
        l.lineBreakMode = .byTruncatingTail
        l.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        l.translatesAutoresizingMaskIntoConstraints = false
        return l
    }
    private func symbol(_ name: String, size: CGFloat, color: NSColor) -> NSImageView {
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: size < 10 ? .semibold : .regular)
        let v = NSImageView(image: NSImage(systemSymbolName: name, accessibilityDescription: nil)!.withSymbolConfiguration(config)!)
        v.contentTintColor = color
        v.translatesAutoresizingMaskIntoConstraints = false
        // Which symbol it draws, from the same name as the image, so a check reads what is drawn.
        v.identifier = NSUserInterfaceItemIdentifier(name)
        return v
    }

    /// A transfer's cell in the stacked layout.
    private func stackedCell(_ t: Transfer, _ column: String) -> PressCell {
        let cell = PressCell(), status = t.status(at: clock()), full = Self.long.string(from: t.when)
        let count = t.files.map { "\($0) file\($0 == 1 ? "" : "s")" }
        let spoken = "\(t.shownName), \(status.tip)" + (count.map { ", \($0)" } ?? "") + ", \(full)"
        func addTopAndUnder(_ top: NSView, _ under: NSView, from: CGFloat = 2) {
            for v in [top, under] { cell.addSubview(v) }
            NSLayoutConstraint.activate([top.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: from), top.topAnchor.constraint(equalTo: cell.topAnchor, constant: 3),
                                         top.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor),
                                         under.leadingAnchor.constraint(equalTo: top.leadingAnchor), under.topAnchor.constraint(equalTo: top.bottomAnchor, constant: 1)])
        }
        switch column {
        case "state":
            let mark = symbol(status.symbol, size: 13, color: status.color)
            mark.toolTip = status.tip
            cell.addSubview(mark)
            NSLayoutConstraint.activate([mark.centerXAnchor.constraint(equalTo: cell.trailingAnchor, constant: -9), mark.centerYAnchor.constraint(equalTo: cell.centerYAnchor)])
            if t.hasItems {
                let arrow = symbol(t.isOpen ? "chevron.down" : "chevron.right", size: 8, color: .secondaryLabelColor)
                cell.addSubview(arrow)
                NSLayoutConstraint.activate([arrow.centerXAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4), arrow.centerYAnchor.constraint(equalTo: cell.centerYAnchor)])
                cell.press = { [weak self] in self?.toggleOpen(t) }
            }
            cell.toolTip = status.tip
            cell.setAccessibilityElement(true)
            cell.setAccessibilityRole(t.hasItems ? .disclosureTriangle : .staticText)
            cell.setAccessibilityLabel(status.tip)
            cell.setAccessibilityHelp(spoken)
        case "who":
            let name = label(t.shownName)
            name.toolTip = t.who == nil ? "\(t.shownName): name not logged by macOS" : t.isNameLent ? "\(t.shownName): the name this device gave in another transfer" : t.shownName
            let word = label(status.word, size: 11, color: status.color)
            word.toolTip = status.tip
            addTopAndUnder(name, word)
            if let count {
                let n = label("\u{00B7} \(count)", size: 11, color: .secondaryLabelColor)
                cell.addSubview(n)
                NSLayoutConstraint.activate([n.leadingAnchor.constraint(equalTo: word.trailingAnchor, constant: 4), n.firstBaselineAnchor.constraint(equalTo: word.firstBaselineAnchor),
                                             n.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor)])
                word.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
            } else {
                word.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor).isActive = true
                word.toolTip = status.tip + "; number of files not logged by macOS"
            }
        default:
            let thisYear = Calendar.current.isDate(t.when, equalTo: Date(), toGranularity: .year)
            let top = label(Self.day.string(from: t.when)), under = label((thisYear ? Self.time : Self.timeAndYear).string(from: t.when), size: 11, color: .secondaryLabelColor)
            top.toolTip = full
            under.toolTip = full
            addTopAndUnder(top, under)
            under.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor).isActive = true
        }
        return cell
    }

    private func cell(_ t: Transfer, _ column: String) -> PressCell {
        if Self.layout == .stacked { return stackedCell(t, column) }
        let full = Self.long.string(from: t.when), cell = PressCell(), text: String, status = t.status(at: clock())
        var tip: String?, isKnown = true
        if column == "state" {
            let mark = symbol(status.symbol, size: 12, color: status.color)
            mark.toolTip = status.tip
            cell.addSubview(mark)
            NSLayoutConstraint.activate([mark.centerXAnchor.constraint(equalTo: cell.centerXAnchor), mark.centerYAnchor.constraint(equalTo: cell.centerYAnchor)])
            cell.toolTip = status.tip
            cell.setAccessibilityElement(true)
            cell.setAccessibilityRole(.staticText)
            cell.setAccessibilityLabel(status.tip)
            return cell
        }
        switch column {
        case "files":
            isKnown = t.files != nil
            text = t.files.map(String.init) ?? "\u{2013}"
            tip = isKnown ? nil : "Number of files not logged by macOS"
        case "who":
            isKnown = t.who != nil
            text = t.shownName
            tip = !isKnown ? "\(text): name not logged by macOS" : t.isNameLent ? "\(text): the name this device gave in another transfer" : text
        default:
            text = Calendar.current.isDate(t.when, equalTo: Date(), toGranularity: .year) ? Self.short.string(from: t.when) : full
            tip = full
        }
        // A value macOS did not log is said in words, not grayed; only a transfer that did not go through is, with its word.
        _ = isKnown
        let l = label(text, color: Self.layout == .word && status.isDim ? .secondaryLabelColor : .labelColor)
        l.toolTip = tip
        cell.addSubview(l)
        NSLayoutConstraint.activate([l.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                                     l.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor)])
        if column == "who", Self.layout.hasWord {
            let under = label(status.word, size: 11, color: Self.layout == .word && status.isDim ? .secondaryLabelColor : status.color)
            under.toolTip = status.tip
            cell.addSubview(under)
            NSLayoutConstraint.activate([l.topAnchor.constraint(equalTo: cell.topAnchor, constant: 3),
                                         under.leadingAnchor.constraint(equalTo: l.leadingAnchor), under.topAnchor.constraint(equalTo: l.bottomAnchor),
                                         under.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor)])
        } else {
            l.centerYAnchor.constraint(equalTo: cell.centerYAnchor).isActive = true
        }
        if column == "files", t.hasItems {
            let arrow = symbol(t.isOpen ? "chevron.down" : "chevron.right", size: 8, color: .secondaryLabelColor)
            cell.addSubview(arrow)
            NSLayoutConstraint.activate([arrow.centerXAnchor.constraint(equalTo: cell.leadingAnchor, constant: 33),
                                         arrow.centerYAnchor.constraint(equalTo: cell.centerYAnchor)])
            cell.press = { [weak self] in self?.toggleOpen(t) }
            cell.setAccessibilityElement(true)
            cell.setAccessibilityRole(.disclosureTriangle)
            cell.setAccessibilityLabel("\(t.files.map { "\($0) files" } ?? "Number of files not logged"), \(t.shownName), \(full)" + ", \(status.tip)")
        }
        return cell
    }

    private func cell(_ item: Item) -> PressCell {
        let cell = PressCell(), isLive = item.isLink || item.canShow
        let name = label(item.name, color: isLive ? .labelColor : .tertiaryLabelColor)
        let under = label(item.detail, size: 11, color: isLive ? .secondaryLabelColor : .tertiaryLabelColor)
        name.lineBreakMode = .byTruncatingMiddle
        // By the name's ending, never by looking at the file.
        let icon: NSImageView
        if item.isLink {
            icon = symbol("link", size: 13, color: .secondaryLabelColor)
        } else {
            let type = UTType(filenameExtension: (item.name as NSString).pathExtension) ?? .data
            icon = NSImageView(image: NSWorkspace.shared.icon(for: type))
            icon.translatesAutoresizingMaskIntoConstraints = false
        }
        under.lineBreakMode = .byTruncatingHead
        cell.toolTip = item.path ?? item.name
        for v in [icon, name, under] as [NSView] { cell.addSubview(v) }
        NSLayoutConstraint.activate([
            icon.centerXAnchor.constraint(equalTo: cell.leadingAnchor, constant: Self.indent - 17), icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 20), icon.heightAnchor.constraint(equalToConstant: 20),
            name.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: Self.indent), name.topAnchor.constraint(equalTo: cell.topAnchor, constant: 2),
            name.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -8),
            under.leadingAnchor.constraint(equalTo: name.leadingAnchor), under.topAnchor.constraint(equalTo: name.bottomAnchor),
            under.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -8)])
        icon.alphaValue = isLive ? 1 : 0.4
        if item.canShow { cell.press = { [weak self] in self?.revealInFinder([item]) } }
        cell.setAccessibilityElement(true)
        cell.setAccessibilityRole(item.canShow ? .button : .staticText)
        cell.setAccessibilityLabel("\(item.name), \(item.detail)")
        return cell
    }

    private func cell(_ text: String, symbol name: String?, color: NSColor) -> PressCell {
        let cell = PressCell(), l = label(text, size: 12, color: color)
        cell.addSubview(l)
        NSLayoutConstraint.activate([l.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: Self.indent), l.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                                     l.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -8)])
        if let name {
            let icon = symbol(name, size: 12, color: color)
            cell.addSubview(icon)
            NSLayoutConstraint.activate([icon.centerXAnchor.constraint(equalTo: cell.leadingAnchor, constant: Self.indent - 17), icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor)])
        }
        cell.setAccessibilityElement(true)
        cell.setAccessibilityRole(name == nil ? .staticText : .button)
        cell.setAccessibilityLabel(text)
        return cell
    }
    static var layout = Layout.stacked
    /// Where the names in an open transfer start: level with the Recipient(s) column.
    private static var indent: CGFloat { layout == .stacked ? 46 : layout.hasSymbol ? 82 : 56 }
}

final class HistoryView: NSViewController {
    let lists = [("Sent", HistoryList(rows: [], who: "Recipient(s)")), ("Received", HistoryList(rows: [], who: "Sender"))]

    static func samples() -> (sent: [Transfer], received: [Transfer]) {
        let now = Date()
        func sampleFile(_ path: String) -> Item { .file((Bundle.main.resourceURL ?? Bundle.main.bundleURL).appendingPathComponent("Samples/" + path).path) }
        return (sent: [
            Transfer(files: 1, who: "Sample person one", when: now - 3_600, items: [sampleFile("Photos/Beach.txt")]),
            Transfer(files: 2, who: "Sample person three", when: now - 30_000, outcome: .declined, items: ["Papers/Lease.txt", "Papers/Taxes.txt"].map(sampleFile)),
            Transfer(files: 12, who: "Sample person two", when: now - 90_000,
                     items: ["Photos/Beach.txt", "Photos/Sunset.txt", "Papers/Lease.txt", "Papers/Taxes.txt", "Papers/Deleted.txt"].map(sampleFile)),
            Transfer(files: 1, who: nil, model: "MacBook Pro", when: now - 200_000, outcome: .noAnswer),
            Transfer(files: nil, who: "Sample person one", when: now - 300_000, outcome: .unknown),
            Transfer(files: 3, who: "Sample person one", when: now - 400_000, items: ["Photos/Sunset.txt", "Papers/Lease.txt", "Music/Song.txt"].map(sampleFile)),
        ], received: [
            Transfer(files: 2, who: "Sample person three", when: now - 7_200, isReceived: true, items: [sampleFile("Papers/Taxes.txt"), .named("No location.pdf")]),
            Transfer(files: 1, who: "Sample person one", when: now - 50_000, isReceived: true, items: [.link("https://example.com/a-page")]),
            Transfer(files: 5, who: "Sample person two", when: now - 90_000, outcome: .canceled, isReceived: true),
            Transfer(files: 4, who: nil, when: now - 300_000, outcome: .failed, isReceived: true),
        ])
    }

    /// The history as it now stands.
    var hasUnderWay: Bool { lists.contains { $0.1.hasUnderWay } }
    func refreshUnderWay() { for (_, list) in lists { list.refreshUnderWay() } }
    func show(sent: [Transfer], received: [Transfer]) {
        lists[0].1.update(sent)
        lists[1].1.update(received)
        refreshControls()
    }
    /// A line along the pane's foot; nil is none.
    func show(notice text: String?) {
        if notice.stringValue != text ?? "" {
            notice.stringValue = text ?? ""
            noticeBar.isHidden = text == nil
            NSLayoutConstraint.deactivate(text == nil ? aboveNotice : toFoot)
            NSLayoutConstraint.activate(text == nil ? toFoot : aboveNotice)
        }
    }
    static func noticeText(profileMissing: Bool, error: String?) -> String? {
        error != nil ? "The last look for new transfers failed, so recent ones may be missing." : profileMissing ? Self.profileMissing : nil
    }
    static let profileMissing = "The logging profile isn\u{2019}t installed, so new transfers won\u{2019}t show names or file counts."
    private let notice = NSTextField(wrappingLabelWithString: ""), noticeBar = NSView()
    var noticeHeight: CGFloat { noticeBar.isHidden ? 0 : noticeBar.frame.height }
    private var aboveNotice: [NSLayoutConstraint] = [], toFoot: [NSLayoutConstraint] = []

    let tabs = FirstClickTabs()
    let close = CapsuleButton("", symbol: "xmark", spoken: "Close History")
    let clear = CapsuleButton("", symbol: "trash", spoken: "Clear History")
    let export = CapsuleButton("", symbol: "square.and.arrow.down", spoken: "Export History")
    let message = NSTextField(labelWithString: "")
    let cancel = CapsuleButton("Cancel")
    let confirm = CapsuleButton("Clear", color: .systemRed)
    let empty = NSTextField(labelWithString: "")

    /// What the bar along the top shows.
    private enum Bar { case usual, confirmClear, note(String) }
    private var bar = Bar.usual { didSet { refreshControls() } }
    private var noteTimer: Timer?
    func askToClear() { bar = .confirmClear }
    var isAsking: Bool { if case .confirmClear = bar { return true } else { return false } }
    /// Back to the usual bar: the question is answered, dismissed, or the pane has closed.
    func showUsualBar() {
        noteTimer?.invalidate()
        bar = .usual
    }
    var onShow: ([URL]) -> Void = { _ in } { didSet { for (_, list) in lists { list.onShow = onShow } } }
    func forgetMouse() {
        for (_, list) in lists { list.forgetMouse() }
        for b in [close, clear, export, cancel, confirm] { b.forgetMouse() }
    }

    override func loadView() {
        let root = PaneView(frame: NSRect(x: 0, y: 0, width: 634, height: 334))
        let rule = NSBox()
        rule.boxType = .separator
        notice.font = .systemFont(ofSize: 11)
        notice.textColor = .secondaryLabelColor
        notice.isSelectable = false
        for v in [noticeBar, rule, notice] as [NSView] { v.translatesAutoresizingMaskIntoConstraints = false }
        noticeBar.isHidden = true
        noticeBar.addSubview(rule)
        noticeBar.addSubview(notice)
        root.addSubview(noticeBar)
        NSLayoutConstraint.activate([
            noticeBar.leadingAnchor.constraint(equalTo: root.leadingAnchor), noticeBar.trailingAnchor.constraint(equalTo: root.trailingAnchor), noticeBar.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            rule.leadingAnchor.constraint(equalTo: noticeBar.leadingAnchor), rule.trailingAnchor.constraint(equalTo: noticeBar.trailingAnchor), rule.topAnchor.constraint(equalTo: noticeBar.topAnchor),
            notice.leadingAnchor.constraint(equalTo: noticeBar.leadingAnchor, constant: 14), notice.trailingAnchor.constraint(equalTo: noticeBar.trailingAnchor, constant: -14),
            notice.topAnchor.constraint(equalTo: noticeBar.topAnchor, constant: 8), notice.bottomAnchor.constraint(equalTo: noticeBar.bottomAnchor, constant: -8)])
        tabs.segmentCount = lists.count
        for (i, (name, list)) in lists.enumerated() {
            tabs.setLabel(name, forSegment: i)
            tabs.setWidth(ceil((name as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13)]).width) + 30, forSegment: i)
            list.scroll.translatesAutoresizingMaskIntoConstraints = false
            list.scroll.isHidden = i != 0
            root.addSubview(list.scroll)
            NSLayoutConstraint.activate([
                list.scroll.topAnchor.constraint(equalTo: root.topAnchor, constant: headerLine + 1 - 28),
                list.scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 6),
                list.scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -6)])
            toFoot.append(list.scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor))
            aboveNotice.append(list.scroll.bottomAnchor.constraint(equalTo: noticeBar.topAnchor))
        }
        tabs.selectedSegment = 0
        tabs.borderShape = .capsule
        tabs.target = self
        tabs.action = #selector(switchTab)
        tabs.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(tabs)
        for b in [close, clear, export, cancel, confirm] {
            b.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(b)
            NSLayoutConstraint.activate([b.widthAnchor.constraint(equalToConstant: b.frame.width),
                                         b.heightAnchor.constraint(equalToConstant: b.frame.height),
                                         b.centerYAnchor.constraint(equalTo: tabs.centerYAnchor)])
        }
        close.toolTip = "Close History"
        clear.toolTip = "Clear History"
        export.toolTip = "Export History"
        clear.onClick = { [weak self] in self?.askToClear() }
        cancel.onClick = { [weak self] in self?.showUsualBar() }
        confirm.onClick = { [weak self] in self?.clearHistory() }
        export.onClick = { [weak self] in self?.exportHistory() }
        empty.textColor = .secondaryLabelColor
        for label in [message, empty] {
            label.font = .systemFont(ofSize: 13)
            label.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(label)
        }
        NSLayoutConstraint.activate([
            export.trailingAnchor.constraint(equalTo: close.leadingAnchor, constant: -4),
            clear.trailingAnchor.constraint(equalTo: export.leadingAnchor),
            message.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            message.centerYAnchor.constraint(equalTo: tabs.centerYAnchor),
            // Cancel, not Clear, takes the trash can's place, so a double click on it clears nothing.
            cancel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            confirm.trailingAnchor.constraint(equalTo: cancel.leadingAnchor, constant: -6),
            empty.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            empty.topAnchor.constraint(equalTo: root.topAnchor, constant: headerLine + 40),
            tabs.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            tabs.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14),
            close.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -7)])
        NSLayoutConstraint.activate(toFoot)
        view = root
        refreshControls()
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        for (_, list) in lists { list.sizeColumnsToFit() }
    }

    @objc func switchTab() { refreshControls() }

    private func refreshControls() {
        for (i, (name, list)) in lists.enumerated() {
            list.scroll.isHidden = i != tabs.selectedSegment
            if i == tabs.selectedSegment {
                empty.stringValue = lists.allSatisfy { $0.1.rows.isEmpty } ? "No history yet" : "No files \(name.lowercased()) yet"
                empty.isHidden = !list.rows.isEmpty
            }
        }
        var isUsual = false
        switch bar {
        case .usual: isUsual = true
        case .confirmClear: message.stringValue = "Clear history?"
        case .note(let text): message.stringValue = text
        }
        for v in [tabs, clear, export] as [NSView] { v.isHidden = !isUsual }
        message.isHidden = isUsual
        cancel.isHidden = !isAsking
        confirm.isHidden = !isAsking
        close.isHidden = isAsking
        let hasHistory = lists.contains { !$0.1.rows.isEmpty }
        clear.isEnabled = hasHistory
        export.isEnabled = hasHistory
        forgetMouse()
    }

    var onClear: () throws -> Void = {}
    /// Both tabs.
    func clearHistory() {
        do { try onClear() } catch {
            log.error("not cleared: \(error, privacy: .public)")
            return showNote("Couldn\u{2019}t clear history")
        }
        for (_, list) in lists { list.clear() }
        log.notice("history cleared")
        showUsualBar()
    }

    /// The saved file, or nil when saving failed. Airchive's window uses it to show the file in Finder.
    var onExported: (URL?) -> Void = { _ in }
    func exportHistory() {
        let text = Export.csv(lists.map { ($0.0, $0.1.rows) })
        // Off the main thread: the first export waits while macOS asks to let the helper into Downloads.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result {
                guard let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else { throw CocoaError(.fileNoSuchFile) }
                return try Export.save(text, in: folder)
            }
            DispatchQueue.main.async {
                switch result {
                case .success(let file): log.notice("exported"); self?.showNote("Saved to Downloads"); self?.onExported(file)
                case .failure(let error): log.notice("not exported: \((error as NSError).code, privacy: .public)"); self?.showNote("Couldn\u{2019}t save to Downloads"); self?.onExported(nil)
                }
            }
        }
    }

    private func showNote(_ text: String) {
        bar = .note(text)
        noteTimer?.invalidate()
        noteTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: false) { [weak self] _ in self?.showUsualBar() }
    }
}

/// Blurred, so people AirDrop shows behind the pane can be seen to be there.
/// The text sits beside the glass, not inside it: inside, macOS would blend the text with whatever is behind.
final class PaneView: NSView {
    private let frost = NSVisualEffectView(), divider = NSBox(), line = NSBox()

    override init(frame: NSRect) {
        super.init(frame: frame)
        frost.material = .fullScreenUI
        frost.blendingMode = .behindWindow
        frost.state = .active
        for box in [divider, line] {
            box.boxType = .custom
            box.borderWidth = 0
            box.fillColor = .separatorColor
        }
        frost.frame = bounds
        frost.autoresizingMask = [.width, .height]
        divider.frame = NSRect(x: 0, y: 0, width: 1, height: bounds.height)
        divider.autoresizingMask = [.height]
        line.frame = NSRect(x: 0, y: bounds.height - headerLine - 1, width: bounds.width, height: 1)
        line.autoresizingMask = [.width, .minYMargin]
        for view in [frost, divider, line] as [NSView] { addSubview(view) }
    }
    required init?(coder: NSCoder) { nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// MARK: - The floating button

/// Drawn by hand: AppKit grays its own buttons in an app that is not in front, and this app never is.
final class CapsuleButton: NSView {
    var onClick: () -> Void = {}
    var isOn = false { didSet { if isOn != oldValue { needsDisplay = true } } }
    private var isHovered = false { didSet { needsDisplay = true } }
    private var isPressed = false { didSet { needsDisplay = true } }
    /// An icon alone: bare until the pointer is over it.
    private let isPlain: Bool
    private let icon = NSImageView()
    private let text = NSTextField(labelWithString: "")

    var isEnabled = true {
        didSet {
            alphaValue = isEnabled ? 1 : 0.35
            setAccessibilityEnabled(isEnabled)
        }
    }

    init(_ title: String, symbol: String? = nil, spoken: String? = nil, color: NSColor = .labelColor) {
        isPlain = title.isEmpty
        super.init(frame: .zero)
        icon.contentTintColor = .labelColor
        text.font = .systemFont(ofSize: 13)
        text.textColor = color
        addSubview(icon)
        addSubview(text)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        if let symbol {
            // A bare X is drawn smaller and heavier than the other icons, to look the same size.
            let config = symbol == "xmark" ? NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold) : .init(pointSize: 13, weight: .regular)
            icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)!.withSymbolConfiguration(config)
        }
        text.stringValue = title
        icon.sizeToFit()
        text.sizeToFit()
        setAccessibilityLabel(spoken ?? title)
        if title.isEmpty {
            text.isHidden = true
            setFrameSize(NSSize(width: 24, height: 24))
            icon.setFrameOrigin(NSPoint(x: (24 - icon.frame.width) / 2, y: (24 - icon.frame.height) / 2))
        } else if symbol == nil {
            icon.isHidden = true
            setFrameSize(NSSize(width: ceil(text.frame.width + 20), height: 24))
            text.setFrameOrigin(NSPoint(x: (frame.width - text.frame.width) / 2, y: (24 - text.frame.height) / 2))
        } else {
            let gap: CGFloat = 6, side: CGFloat = 12, height: CGFloat = 28
            setFrameSize(NSSize(width: ceil(side + icon.frame.width + gap + text.frame.width + side), height: height))
            icon.setFrameOrigin(NSPoint(x: side, y: (height - icon.frame.height) / 2))
            text.setFrameOrigin(NSPoint(x: side + icon.frame.width + gap, y: (height - text.frame.height) / 2))
        }
    }
    required init?(coder: NSCoder) { nil }

    override func draw(_ dirty: NSRect) {
        if isPlain && !isHovered && !isPressed { return }
        let strength = isPressed ? 0.32 : isOn ? (isHovered ? 0.28 : 0.24) : isHovered ? 0.2 : 0.12
        NSColor.labelColor.withAlphaComponent(strength).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
    }
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { isHovered = isEnabled }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    override func mouseDown(with event: NSEvent) { isPressed = isEnabled }
    override func mouseUp(with event: NSEvent) {
        isPressed = false
        if isEnabled, bounds.contains(convert(event.locationInWindow, from: nil)) { onClick() }
    }
    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        onClick()
        return true
    }
    /// The panel hides without the pointer leaving it, so nothing else clears these.
    func forgetMouse() { isHovered = false; isPressed = false }
}

/// Takes the Escape key while the pane is on screen. The pane is not the active app's, so it gets no keys of its own;
/// taking this one key, rather than watching the keyboard, means the helper never sees anything else typed.
final class EscapeKey {
    var onPress: () -> Void = {}
    private var key: EventHotKeyRef?
    private var handler: EventHandlerRef?

    var isOn: Bool {
        get { key != nil }
        set {
            guard newValue != isOn else { return }
            if let key {
                UnregisterEventHotKey(key)
                self.key = nil
                return
            }
            if handler == nil {
                var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
                InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
                    if let context { Unmanaged<EscapeKey>.fromOpaque(context).takeUnretainedValue().onPress() }
                    return noErr
                }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), &handler)
            }
            let id = EventHotKeyID(signature: 0x41_44_48_54, id: 1) // "ADHT"
            let result = RegisterEventHotKey(UInt32(kVK_Escape), 0, id, GetApplicationEventTarget(), 0, &key)
            if result != noErr { log.notice("could not take Escape: \(result, privacy: .public)") }
        }
    }
}

func floatingPanel() -> NSPanel {
    let p = FloatingPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    p.becomesKeyOnlyIfNeeded = true
    p.isOpaque = false
    p.backgroundColor = .clear
    p.hasShadow = false
    p.level = .floating
    p.hidesOnDeactivate = false
    p.allowsToolTipsWhenApplicationIsInactive = true
    p.ignoresMouseEvents = false
    p.animationBehavior = .none
    p.collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
    return p
}

final class Helper: NSObject, NSApplicationDelegate {
    private let panel = floatingPanel()
    private let pane = floatingPanel()
    private let button = CapsuleButton("History", symbol: "clock.arrow.circlepath")
    private let history = HistoryView()
    private var observer: AXObserver?
    private var finder: AXUIElement?
    private var settle: Timer?
    private let escape = EscapeKey()
    /// Showing a file puts another Finder window in front; the pane is still open on the way back to AirDrop.
    private enum Trip { case none, leaving, away }
    private var trip = Trip.none
    /// Finder menus now open. Escape is theirs until they close.
    private var openMenus = 0
    private var shown = false
    /// Set by a click on History; cleared by another, or when Finder's front window stops being AirDrop.
    /// It survives a switch to another app and a window move, both of which only hide the list.
    private var historyOpen = false {
        didSet {
            button.isOn = historyOpen
            if oldValue && !historyOpen { history.showUsualBar() }
            updateUnderWayTimer()
        }
    }
    /// While the pane is open and a transfer is under way, checks once a minute whether it has passed the time it counts
    /// as under way. It reads no log: the recorder notices the end itself and says so through onChange.
    private var watch: Timer?
    private func updateUnderWayTimer() {
        guard historyOpen, history.hasUnderWay else { watch?.invalidate(); watch = nil; return }
        guard watch == nil else { return }
        watch = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.history.refreshUnderWay()
            self?.updateUnderWayTimer()
        }
    }
    /// What the last scan of Finder's window found, and the window bounds it holds for.
    private var parts: (bounds: CGRect, parts: Parts)?

    struct Parts { var menu: CGRect?; var sidebarEdge: CGFloat?; var footerLeft: CGFloat?; var headerRight: CGFloat?; var toolbarBottom: CGFloat? }

    func applicationDidFinishLaunching(_ note: Notification) {
        button.onClick = { [weak self] in self?.toggleHistory() }
        history.close.onClick = { [weak self] in self?.toggleHistory() }
        _ = history.view
        startRecorder()
        history.onShow = { [weak self] in self?.showInFinder($0) }
        escape.onPress = { [weak self] in
            guard let self, self.pane.isVisible else { return }
            log.notice("Escape")
            if self.history.isAsking { self.history.showUsualBar() } else { self.toggleHistory() }
        }
        let menu = NSMenu()
        menu.addItem(withTitle: "Settings\u{2026}", action: #selector(showSetup), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Uninstall \(Identity.name)\u{2026}", action: #selector(showUninstall), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit \(Identity.name)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        button.menu = menu
        connectSetupWindow()
        panel.setContentSize(button.frame.size)
        panel.contentView = button
        pane.contentView = history.view
        waitForPermission()
    }
    private let setup = SetupWindow()
    @objc private func showSetup() { setup.show() }
    @objc private func showUninstall() { setup.view.state.step = .confirm; setup.show() }
    /// Opening Airchive again (from Applications, Spotlight, or Launchpad) shows its window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool { setup.show(); return false }

    private func connectSetupWindow() {
        let v = setup.view
        setup.read = { [weak self] in
            guard let self else { return SetupState() }
            // The count is read only for the uninstall question, from the rows already loaded when there are some.
            let count = v.state.step == .confirm ? self.loadedRows().map { $0.sent.count + $0.received.count } : nil
            return SetupState(accessibility: AXIsProcessTrusted(), profile: Identity.profileInstalled,
                              login: LoginItem.service.isOn, count: count)
        }
        v.onAccessibility = {
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)   // lists Airchive in Accessibility
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        }
        v.onProfile = {
            guard let file = Bundle.main.url(forResource: "Airchive logging", withExtension: "mobileconfig") else { return log.error("no profile in the app") }
            NSWorkspace.shared.open(file)
            v.state.profileOpened = true
        }
        v.onDeviceManagement = { NSWorkspace.shared.open(Identity.deviceManagement) }
        v.onLogin = { v.state.login = LoginItem.setOpenAtLogin($0) }
        v.onExport = { [weak self] in
            guard let self else { return }
            self.showRows()
            self.history.onExported = { [weak self] file in
                self?.history.onExported = { _ in }   // once: later exports from the pane stay in the pane
                if let file { NSWorkspace.shared.activateFileViewerSelecting([file]) }
            }
            self.history.exportHistory()
        }
        v.onUninstall = { [weak self] in
            guard let self else { return }
            let uninstaller = Uninstaller.forThisApp
            do { try uninstaller.checkCanUninstall() } catch {
                log.error("not uninstalled: \(String(describing: error), privacy: .public)")
                return Self.showAlert("Airchive could not be uninstalled", "Nothing was changed. Move Airchive into Applications, open it from there, and try again.")
            }
            let recorder = self.recorder
            self.recorder = nil      // the last strong hold: its log watcher stops with it
            self.historyOpen = false
            self.hide()
            do {
                let steps = try uninstaller.run()
                log.notice("uninstalled: \(steps.joined(separator: ", "), privacy: .public)")
                v.state = SetupState(accessibility: true, profile: Identity.profileInstalled, step: .finished)
            } catch let e as Uninstaller.Partly {
                log.error("partly uninstalled: \(e.done.joined(separator: ", "), privacy: .public); \(String(describing: e.error), privacy: .public)")
                if e.done.isEmpty {
                    self.recorder = recorder
                    Self.showAlert("Airchive could not be uninstalled", "Nothing was changed. Airchive could not move itself to the Trash.")
                } else {
                    Self.showAlert("Airchive was moved to the Trash", "Your history could not be moved. It is in your Library folder, in Application Support, in a folder named Airchive.")
                    NSApp.terminate(nil)
                }
            } catch {
                self.recorder = recorder
                log.error("not uninstalled: \(String(describing: error), privacy: .public)")
            }
        }
        v.onDone = { [weak self] in
            if v.state.step == .finished { NSApp.terminate(nil) } else { self?.setup.close() }
        }
        // Closing the window after uninstalling quits too, so Airchive does not keep running from the Trash.
        setup.onClosed = { if v.state.step == .finished { NSApp.terminate(nil) } }
    }
    private static func showAlert(_ title: String, _ body: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = body
        alert.runModal()
    }
    /// The saved rows, read now if the pane has not loaded them.
    private func loadedRows() -> (sent: [TransferRecord], received: [TransferRecord])? {
        guard let recorder else { return nil }
        if saved == nil {
            saved = (sent: recorder.rows(.sent), received: recorder.rows(.received))
            log.notice("rows read: \(self.saved?.sent.count ?? 0, privacy: .public) sent, \(self.saved?.received.count ?? 0, privacy: .public) received")
        }
        return saved
    }

    private var recorder: Recorder?
    private func startRecorder() {
        if CommandLine.arguments.contains("--samples") {
            let samples = HistoryView.samples()
            return history.show(sent: samples.sent, received: samples.received)
        }
        do {
            let recorder = try Recorder()
            self.recorder = recorder
            // Rows are only loaded for an open pane; opening it loads them.
            recorder.onChange = { [weak self] in
                self?.saved = nil
                if self?.historyOpen == true { self?.showRows() }
            }
            recorder.onStatus = { [weak self] in self?.showNotice() }
            history.onClear = { [weak recorder] in try recorder?.clear() }   // weak, so Uninstall can stop the recorder
            recorder.start()
            showNotice()
        } catch {
            log.error("no history file: \(error, privacy: .public)")
            history.show(notice: "The history file couldn\u{2019}t be opened, so transfers aren\u{2019}t being recorded.")
        }
    }
    /// The saved rows, read once and kept until the recorder says they changed: a year of them takes about 0.3 seconds to read.
    private var saved: (sent: [TransferRecord], received: [TransferRecord])?
    private func showRows() {
        guard let rows = loadedRows() else { return }
        let names = Transfer.deviceNames(rows.sent + rows.received)
        history.show(sent: Transfer.fromRecords(rows.sent, keeping: history.lists[0].1.rows, names: names),
                     received: Transfer.fromRecords(rows.received, keeping: history.lists[1].1.rows, names: names))
        updateUnderWayTimer()
        showNotice()
    }
    private func showNotice() {
        guard let recorder else { return }
        history.show(notice: HistoryView.noticeText(profileMissing: recorder.isProfileMissing, error: recorder.lastError))
    }

    private func waitForPermission() {
        if CommandLine.arguments.contains("--ask") {
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        }
        log.notice("started, permission \(AXIsProcessTrusted(), privacy: .public)")
        if !AXIsProcessTrusted() { setup.show() }
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] t in
            guard AXIsProcessTrusted() else { return }
            t.invalidate()
            self?.startWatchingFinder()
        }
    }

    private func startWatchingFinder() {
        log.notice("permission granted, watching Finder")
        LoginItem.turnOnOnce()
        setup.refresh()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didHideApplicationNotification] {
            center.addObserver(self, selector: #selector(refresh), name: name, object: nil)
        }
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(self, selector: #selector(appCameOrWent(_:)), name: name, object: nil)
        }
        attachToFinder()
        // Safety net for a notification Finder does not send; costs nothing while Finder is in the background.
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            if self?.settle == nil { self?.refresh() }
        }
    }

    @objc private func appCameOrWent(_ note: Notification) {
        let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        if app?.bundleIdentifier == finderID { attachToFinder() }
    }

    private func attachToFinder() {
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode) }
        observer = nil
        finder = nil
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: finderID).first else { return hide() }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.5)
        var made: AXObserver?
        let callback: AXObserverCallback = { _, _, name, refcon in
            guard let refcon else { return }
            Unmanaged<Helper>.fromOpaque(refcon).takeUnretainedValue().finderSaid(name as String)
        }
        guard AXObserverCreate(app.processIdentifier, callback, &made) == .success, let made else { return }
        for name in [kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification, kAXTitleChangedNotification,
                     kAXWindowMovedNotification, kAXWindowResizedNotification, kAXWindowMiniaturizedNotification, kAXUIElementDestroyedNotification,
                     kAXMenuOpenedNotification, kAXMenuClosedNotification] {
            let r = AXObserverAddNotification(made, element, name as CFString, Unmanaged.passUnretained(self).toOpaque())
            if r != .success { log.notice("no notification \(name, privacy: .public): \(r.rawValue, privacy: .public)") }
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(made), .defaultMode)
        observer = made
        finder = element
        refresh()
    }

    private func finderSaid(_ name: String) {
        if name == kAXMenuOpenedNotification || name == kAXMenuClosedNotification {
            openMenus = max(0, openMenus + (name == kAXMenuOpenedNotification ? 1 : -1))
            escape.isOn = pane.isVisible && openMenus == 0
            return
        }
        // Hide while the window moves, so the button never trails behind it.
        if name == kAXWindowMovedNotification || name == kAXWindowResizedNotification {
            if panel.isVisible || pane.isVisible { hide() }
            settle?.invalidate()
            settle = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: false) { [weak self] _ in
                self?.settle = nil
                self?.refresh()
            }
        } else if settle == nil {
            refresh()
        }
    }

    private func readAttribute(_ e: AXUIElement, _ name: String) -> AnyObject? {
        var v: AnyObject?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }

    private func elementFrame(_ e: AXUIElement) -> CGRect? {
        guard let p = readAttribute(e, kAXPositionAttribute), let s = readAttribute(e, kAXSizeAttribute) else { return nil }
        var point = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &point), AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: point, size: size)
    }

    /// Measures AirDrop's window: its "discovered by" menu, sidebar, footer text and toolbar. Skips the sidebar's and toolbar's contents.
    private func scan(_ window: AXUIElement, _ bounds: CGRect) -> Parts {
        var queue = [window], seen = 0, found = Parts()
        while !queue.isEmpty && seen < 400 {
            let e = queue.removeFirst()
            seen += 1
            let role = readAttribute(e, kAXRoleAttribute) as? String
            let f = elementFrame(e)
            let inFooter = f.map { $0.minY > bounds.maxY - 70 && $0.maxY <= bounds.maxY } ?? false
            switch role {
            case kAXOutlineRole: continue
            case kAXToolbarRole:
                found.toolbarBottom = f?.maxY
                continue
            case kAXSplitterRole:
                if let f, f.height > f.width, f.midX < bounds.midX { found.sidebarEdge = f.maxX }
            case kAXPopUpButtonRole:
                if let f, inFooter, f.maxY > (found.menu?.maxY ?? 0) { found.menu = f }
            case kAXStaticTextRole:
                if let f, inFooter { found.footerLeft = min(f.minX, found.footerLeft ?? f.minX) }
                if let f, f.minY > bounds.minY + 52, f.maxY < bounds.minY + 52 + headerLine, f.minX > (found.sidebarEdge ?? bounds.minX) {
                    found.headerRight = max(f.maxX, found.headerRight ?? f.maxX)
                }
            default: break
            }
            queue += readAttribute(e, kAXChildrenAttribute) as? [AXUIElement] ?? []
        }
        return found
    }

    private func layoutOverrides() -> [String: CGFloat] {
        var out: [String: CGFloat] = [:]
        for line in ((try? String(contentsOfFile: layoutPath, encoding: .utf8)) ?? "").split(separator: "\n") {
            let kv = line.split(separator: "=").map { $0.trimmingCharacters(in: .whitespaces) }
            if kv.count == 2, let n = Double(kv[1]) { out[kv[0]] = n }
        }
        return out
    }

    @objc private func refresh() {
        guard let finder, NSWorkspace.shared.frontmostApplication?.bundleIdentifier == finderID else { return hide() }
        guard let value = readAttribute(finder, kAXFocusedWindowAttribute) else { return leftAirDrop() }
        let window = value as! AXUIElement
        guard isAirDrop(title: readAttribute(window, kAXTitleAttribute) as? String,
                        document: readAttribute(window, kAXDocumentAttribute) as? String,
                        subrole: readAttribute(window, kAXSubroleAttribute) as? String),
              readAttribute(window, kAXMinimizedAttribute) as? Bool != true else { return leftAirDrop() }
        if trip == .away { trip = .none }
        guard let bounds = elementFrame(window), let primary = NSScreen.screens.first else { return hide() }
        // Scanning is the costly part: only for a new size or place, or while AirDrop is still drawing its footer.
        if parts?.bounds != bounds || parts?.parts.menu == nil {
            let p = scan(window, bounds)
            if parts?.bounds != bounds {
                log.notice("window \(Int(bounds.width), privacy: .public)x\(Int(bounds.height), privacy: .public); menu \(p.menu != nil, privacy: .public), sidebar edge \(p.sidebarEdge.map { Int($0 - bounds.minX) } ?? -1, privacy: .public), footer text \(p.footerLeft.map { Int($0 - bounds.minX) } ?? -1, privacy: .public), header right \(p.headerRight.map { Int($0 - bounds.minX) } ?? -1, privacy: .public), toolbar bottom \(p.toolbarBottom.map { Int($0 - bounds.minY) } ?? -1, privacy: .public)")
            }
            parts = (bounds, p)
        }
        let p = parts!.parts, tweak = layoutOverrides(), height = primary.frame.height
        let place = flipped(bounds, primaryHeight: height)
        let toolbar = p.toolbarBottom.map { $0 - bounds.minY }.flatMap { (30...120).contains($0) ? $0 : nil } ?? 52
        let left = p.sidebarEdge ?? p.footerLeft.map { $0 - 16 }
        var split = paneFrame(window: place, contentLeft: left, top: tweak["top"] ?? toolbar, headerRight: p.headerRight)
        if let f = split, let width = tweak["width"] { split = CGRect(x: f.maxX - width, y: f.minY, width: width, height: f.height) }
        if split == nil { historyOpen = false }
        if historyOpen, var f = split {
            f.size.width -= 1 // Finder's own hairline border, at the right
            show(pane, at: f)
        } else {
            pane.orderOut(nil)
            history.forgetMouse()
        }
        if let spot = buttonFrame(window: place, menu: p.menu.map { flipped($0, primaryHeight: height) }, size: button.frame.size) {
            show(panel, at: spot)
        } else {
            panel.orderOut(nil)
            button.forgetMouse()
        }
        escape.isOn = pane.isVisible && openMenus == 0
        if !shown { log.notice("shown"); shown = true }
    }

    private func leftAirDrop() {
        if trip == .none { historyOpen = false } else { trip = .away }
        hide()
    }

    private func showInFinder(_ urls: [URL]) {
        trip = .leaving
        let before = windowCount()
        NSWorkspace.shared.activateFileViewerSelecting(urls)
        let folders = Set(urls.map { $0.deletingLastPathComponent() }).count
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            log.notice("showed \(urls.count, privacy: .public) files in \(folders, privacy: .public) folders; Finder windows \(before, privacy: .public) then \(self?.windowCount() ?? -1, privacy: .public)")
        }
    }
    private func windowCount() -> Int { finder.flatMap { readAttribute($0, kAXWindowsAttribute) as? [AXUIElement] }?.count ?? -1 }

    private func show(_ p: NSPanel, at f: CGRect) {
        if p.frame != f { p.setFrame(f, display: true) }
        if !p.isVisible { p.orderFrontRegardless() }
    }

    private func hide() {
        escape.isOn = false
        openMenus = 0
        pane.orderOut(nil)
        panel.orderOut(nil)
        history.forgetMouse()
        button.forgetMouse()
        if shown { log.notice("hidden") }
        shown = false
    }

    private func toggleHistory() {
        historyOpen.toggle()
        openMenus = 0
        trip = .none
        if historyOpen {
            showRows()
            recorder?.update()
        }
        refresh()
        log.notice("history \(self.historyOpen ? "open" : "closed", privacy: .public), visible \(self.pane.isVisible, privacy: .public)")
    }
}

// MARK: - Start

let arguments = CommandLine.arguments
if arguments.contains("--selftest") { selftest() }
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
if let i = arguments.firstIndex(of: "--render"), i + 1 < arguments.count {
    if let k = arguments.firstIndex(of: "--setup").map({ arguments[$0 + 1] }) {
        if arguments.contains("--light") { app.appearance = NSAppearance(named: .aqua) }
        if arguments.contains("--dark") { app.appearance = NSAppearance(named: .darkAqua) }
        let v = SetupView()
        switch k {
        case "fresh": v.state = SetupState(login: false)
        case "partial": v.state = SetupState(accessibility: true)
        case "opened": v.state = SetupState(accessibility: true, profileOpened: true)
        case "done": v.state = SetupState(accessibility: true, profile: true)
        case "confirm": v.state = SetupState(accessibility: true, profile: true, step: .confirm, count: 12)
        case "finished": v.state = SetupState(accessibility: true, profile: true, step: .finished)
        case "finished-noprofile": v.state = SetupState(accessibility: true, step: .finished)
        default: fatalError("unknown setup state \(k)")
        }
        renderWindow(v, title: "\(Identity.name) Settings", to: arguments[i + 1])
    }
    if arguments.contains("--light") { app.appearance = NSAppearance(named: .aqua) }
    if arguments.contains("--dark") { app.appearance = NSAppearance(named: .darkAqua) }
    let width = arguments.firstIndex(of: "--width").flatMap { Double(arguments[$0 + 1]) } ?? 327
    if arguments.contains("--words") { HistoryList.layout = .word }
    if arguments.contains("--symbols") { HistoryList.layout = .symbol }
    if arguments.contains("--both") { HistoryList.layout = .both }
    let history = HistoryView()
    let v = history.view as! PaneView
    if let r = arguments.firstIndex(of: "--real").map({ try! Recorder(folder: URL(fileURLWithPath: arguments[$0 + 1])) }) {
        let names = Transfer.deviceNames(r.rows(.sent) + r.rows(.received))
        history.show(sent: Transfer.fromRecords(r.rows(.sent), keeping: [], names: names), received: Transfer.fromRecords(r.rows(.received), keeping: [], names: names))
    } else if !arguments.contains("--none") {
        let samples = HistoryView.samples()
        history.show(sent: samples.sent, received: samples.received)
    }
    if arguments.contains("--no-profile") { history.show(notice: HistoryView.profileMissing) }
    let shownList = history.lists[arguments.contains("--received") ? 1 : 0].1
    if arguments.contains("--received") { history.tabs.selectedSegment = 1; history.switchTab() }
    if let n = arguments.firstIndex(of: "--open").flatMap({ Int(arguments[$0 + 1]) }) {
        for item in shownList.rows[n].items { item.recordCheck(item.checkOnDisk()) }
        shownList.rows[n].isOpen = true
        shownList.reload()
    }
    if arguments.contains("--flat") { v.subviews.first { $0 is NSVisualEffectView }?.isHidden = true }
    if arguments.contains("--asking") { history.askToClear() }
    if arguments.contains("--cleared") { history.clearHistory() }
    v.frame = NSRect(x: 0, y: 0, width: width, height: 322)
    let w = NSWindow(contentRect: v.frame, styleMask: .borderless, backing: .buffered, defer: false)
    w.contentView = v
    v.wantsLayer = false
    v.layoutSubtreeIfNeeded()
    if let n = arguments.firstIndex(of: "--scroll").flatMap({ Double(arguments[$0 + 1]) }) {
        let clip = shownList.scroll.contentView
        clip.scroll(to: NSPoint(x: 0, y: clip.bounds.minY + n))
        shownList.scroll.reflectScrolledClipView(clip)
        v.layoutSubtreeIfNeeded()
    }
    let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
    v.cacheDisplay(in: v.bounds, to: rep)
    // Lay the drawing over the color Finder's content area has, as it would be on screen.
    let under = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: under)
    w.effectiveAppearance.performAsCurrentDrawingAppearance {
        NSColor.textBackgroundColor.setFill()
        v.bounds.fill()
        rep.draw(in: v.bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
    NSGraphicsContext.restoreGraphicsState()
    try! under.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: arguments[i + 1]))
    exit(0)
}
/// Draws a view as the content of a titled window, title bar included, to a PNG file, and quits.
func renderWindow(_ content: NSView, title: String, to path: String) -> Never {
    // Not put on screen, so it draws as a window behind others: gray main button and switch.
    let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: SetupView.width, height: 10), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
    w.title = title
    w.contentView = content

    content.layoutSubtreeIfNeeded()
    w.setContentSize(content.fittingSize)
    content.layoutSubtreeIfNeeded()
    let frame = w.contentView!.superview!
    frame.layoutSubtreeIfNeeded()
    let rep = frame.bitmapImageRepForCachingDisplay(in: frame.bounds)!
    frame.cacheDisplay(in: frame.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    exit(0)
}
let helper = Helper()
app.delegate = helper
app.run()
