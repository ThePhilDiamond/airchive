// Airchive's own window: the two approvals, Open at login, and Uninstall. Kept apart from main.swift, which draws
// the History button and pane over Finder.
import Cocoa
import ServiceManagement

enum Identity {
    static let name = "Airchive"
    static let line = "Transfer history for AirDrop"
    /// Read from the built app, so the identifier lives in one place (Info.plist).
    static var id: String { Bundle.main.bundleIdentifier ?? "com.firstdogood.airchive" }
    /// Where the recorder keeps the history file.
    static var support: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Airchive", isDirectory: true)
    }
    /// Whether a profile has turned on AirDrop's names in the log, read from the setting macOS writes, so any profile
    /// that does it counts (an older one too), and no recorder is needed.
    static var profileInstalled: Bool {
        Recorder.unmasksAirDrop(NSDictionary(contentsOfFile: "/Library/Preferences/Logging/Subsystems/com.apple.sharing.plist") as? [String: Any] ?? [:])
    }
    /// System Settings, General, Device Management, where macOS lists every profile.
    static let deviceManagement = URL(string: "x-apple.systempreferences:com.apple.Profiles-Settings.extension")!
}

// MARK: - Open at login

/// macOS's login item service, behind a protocol so the rules can be tested without changing this Mac's login items.
protocol LoginService: AnyObject {
    var isOn: Bool { get }
    /// Known to macOS at all, on or switched off in Login Items.
    var isRegistered: Bool { get }
    func register() throws
    func unregister() throws
}

final class MainAppLogin: LoginService {
    var isOn: Bool { SMAppService.mainApp.status == .enabled }
    var isRegistered: Bool { ![.notRegistered, .notFound].contains(SMAppService.mainApp.status) }
    func register() throws { try SMAppService.mainApp.register() }
    func unregister() throws { try SMAppService.mainApp.unregister() }
}

/// Lifetime of the one stored fact, `offeredKey`: set the first time Accessibility is allowed, when Airchive turns
/// Open at login on once, or earlier if the person uses the switch first; cleared only by Uninstall. Read only by
/// `turnOnOnce`. After that the switch and System Settings' Login Items are the only ways it changes, so turning it off
/// anywhere stays off.
enum LoginItem {
    static let offeredKey = "openAtLoginOffered"
    static var service: LoginService = MainAppLogin()
    static func turnOnOnce(_ defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: offeredKey) else { return }
        defaults.set(true, forKey: offeredKey)
        do { try service.register() } catch { log.error("open at login: \(error, privacy: .public)") }
    }
    /// Returns what macOS reports afterward, which is what the switch shows.
    @discardableResult static func setOpenAtLogin(_ on: Bool, _ defaults: UserDefaults = .standard) -> Bool {
        defaults.set(true, forKey: offeredKey)
        do { if on { try service.register() } else { try service.unregister() } } catch { log.error("open at login: \(error, privacy: .public)") }
        return service.isOn
    }
}

// MARK: - Uninstall

/// Removes Airchive from this Mac. Everything that can go to the Trash goes there, so it can be taken back until the
/// Trash is emptied. The logging profile is a system setting that only the person can remove, with their password.
struct Uninstaller {
    var app: URL
    var support: URL
    var identifier: String
    var defaults: UserDefaults
    var login: LoginService
    var trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    /// Removes Airchive's own line from Accessibility. tccutil resets only the identifier it is given.
    var resetAccessibility: (String) -> Void = { id in
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        p.arguments = ["reset", "Accessibility", id]
        try? p.run()
        p.waitUntilExit()
    }

    static var forThisApp: Uninstaller {
        Uninstaller(app: Bundle.main.bundleURL, support: Identity.support, identifier: Identity.id, defaults: .standard, login: LoginItem.service)
    }

    enum Refusal: Error, Equatable { case notThisApp(String), notTheHistoryFolder(String), cannotMove(String) }
    /// A step failed after others were done: `done` says which, so nothing claims less or more than happened.
    struct Partly: Error { var done: [String]; var error: Error }

    /// Only the bundle this code runs from, and only Application Support/Airchive, are ever moved, and only when the
    /// app can be moved at all (not on a disk image, not run from a quarantine copy macOS made, not in a folder this
    /// account cannot change).
    func checkCanUninstall() throws {
        guard app.pathExtension == "app", Bundle(url: app)?.bundleIdentifier == identifier else { throw Refusal.notThisApp(app.path) }
        let parent = app.deletingLastPathComponent()
        let readOnly = (try? parent.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly ?? true
        guard !readOnly, !app.path.contains("/AppTranslocation/"), FileManager.default.isWritableFile(atPath: parent.path) else { throw Refusal.cannotMove(app.path) }
        guard support.lastPathComponent == "Airchive", support.deletingLastPathComponent().lastPathComponent == "Application Support" else {
            throw Refusal.notTheHistoryFolder(support.path)
        }
    }

    /// What it did, in order, for the log and the tests. Stops before touching anything if `checkCanUninstall` fails. The app
    /// goes first: if it cannot be moved, nothing else has changed.
    @discardableResult func run() throws -> [String] {
        try checkCanUninstall()
        var done: [String] = []
        do {
            try trash(app)
            done.append("app to Trash")
            if FileManager.default.fileExists(atPath: support.path) { try trash(support); done.append("history to Trash") }
        } catch { throw Partly(done: done, error: error) }
        resetAccessibility(identifier)
        done.append("Accessibility reset")
        if login.isRegistered { try? login.unregister(); done.append("login item off") }
        defaults.removePersistentDomain(forName: identifier)   // every setting Airchive keeps, Open at login's record included
        done.append("settings removed")
        return done
    }
}

// MARK: - The window

struct SetupState: Equatable {
    enum Step: Equatable { case main, confirm, finished }
    var accessibility = false
    var profile = false
    var profileOpened = false   // Get the Profile was pressed; macOS now waits for it in Device Management
    var login = true
    var step = Step.main
    var count: Int?        // transfers in the history, for the confirmation
}

/// The window's content, rebuilt from `state` on every change, so what it shows is a function of the state alone.
final class SetupView: NSView {
    var state = SetupState() { didSet { if state != oldValue { rebuild() } } }
    var onAccessibility: () -> Void = {}
    var onProfile: () -> Void = {}
    var onLogin: (Bool) -> Void = { _ in }
    var onExport: () -> Void = {}
    var onUninstall: () -> Void = {}
    var onDeviceManagement: () -> Void = {}
    var onDone: () -> Void = {}
    static let width: CGFloat = 460
    private let stack = NSStackView()

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: 10))
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.edgeInsets = NSEdgeInsets(top: 22, left: 24, bottom: 20, right: 24)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo: leadingAnchor), stack.trailingAnchor.constraint(equalTo: trailingAnchor),
                                     stack.topAnchor.constraint(equalTo: topAnchor), stack.bottomAnchor.constraint(equalTo: bottomAnchor),
                                     widthAnchor.constraint(equalToConstant: Self.width)])
        rebuild()
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Every piece of text shown, top to bottom, for the tests and the reading-level check.
    var texts: [String] {
        func collectTexts(_ v: NSView) -> [String] {
            if let t = v as? NSTextField { return t.isHidden ? [] : [t.stringValue] }
            if let b = v as? NSButton, !(v is NSSwitch) { return [b.title] }
            return v.subviews.flatMap(collectTexts)
        }
        return collectTexts(stack)
    }
    func button(_ title: String) -> NSButton? {
        func findButton(_ v: NSView) -> NSButton? { (v as? NSButton).flatMap { $0.title == title ? $0 : nil } ?? v.subviews.lazy.compactMap(findButton).first }
        return findButton(stack)
    }
    var loginSwitch: NSSwitch? {
        func findSwitch(_ v: NSView) -> NSSwitch? { v as? NSSwitch ?? v.subviews.lazy.compactMap(findSwitch).first }
        return findSwitch(stack)
    }

    private func rebuild() {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        switch state.step {
        case .main, .confirm: buildMainScreen()
        case .finished: buildFinishedScreen()
        }
        window?.setContentSize(fittingSize)
    }

    // MARK: Pieces

    private func wrappingLabel(_ s: String, size: CGFloat = 13, weight: NSFont.Weight = .regular, color: NSColor = .labelColor) -> NSTextField {
        let t = NSTextField(wrappingLabelWithString: s)
        t.font = .systemFont(ofSize: size, weight: weight)
        t.textColor = color
        t.preferredMaxLayoutWidth = Self.width - 48
        t.isSelectable = false
        return t
    }
    private func pushButton(_ title: String, primary: Bool = false, red: Bool = false, _ action: Selector) -> NSButton {
        let b = NSButton(title: title, target: self, action: action)
        b.bezelStyle = .push
        b.controlSize = .large
        if primary { b.keyEquivalent = "\r"; b.bezelColor = .controlAccentColor }
        if red { b.hasDestructiveAction = true; b.attributedTitle = NSAttributedString(string: title, attributes: [.foregroundColor: NSColor.systemRed, .font: NSFont.systemFont(ofSize: NSFont.systemFontSize(for: .large))]) }
        return b
    }
    private func linkButton(_ title: String, red: Bool = false, _ action: Selector) -> NSButton {
        let b = NSButton(title: title, target: self, action: action)
        b.isBordered = false
        b.font = .systemFont(ofSize: 13)
        b.contentTintColor = red ? .systemRed : .linkColor
        b.attributedTitle = NSAttributedString(string: title, attributes: [.foregroundColor: red ? NSColor.systemRed : NSColor.linkColor, .font: NSFont.systemFont(ofSize: 13)])
        if red { b.hasDestructiveAction = true }
        return b
    }
    private func addFullWidth(_ v: NSView) { stack.addArrangedSubview(v); v.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -48).isActive = true }
    private func addSeparator() { let line = NSBox(); line.boxType = .separator; addFullWidth(line) }
    private func row(_ views: [NSView], spacing: CGFloat = 8) -> NSStackView {
        let r = NSStackView(views: views)
        r.orientation = .horizontal
        r.alignment = .firstBaseline
        r.spacing = spacing
        return r
    }
    /// Right-aligned buttons, the main one last.
    private func addButtonRow(_ views: [NSView]) {
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        addFullWidth(row([spacer] + views))
    }

    /// How a step is marked: numbered, never an empty circle, which reads as a choice to select.
    enum Mark { case next, later, done }

    /// The step's marker: its number on a filled disc, blue for the step to do next and gray for one after it; a filled
    /// green check once done.
    static func markView(_ mark: Mark, number: Int, of total: Int) -> NSView {
        let spoken = "Step \(number) of \(total), " + (mark == .done ? "done" : "not done")
        if mark == .done {
            let v = NSImageView(image: NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: spoken)!
                .withSymbolConfiguration(.init(pointSize: 19, weight: .regular))!)
            v.contentTintColor = .systemGreen
            v.identifier = .init("done")
            return v
        }
        let disc = NumberDisc(number, isNext: mark == .next)
        disc.setAccessibilityElement(true)
        disc.setAccessibilityRole(.image)
        disc.setAccessibilityLabel(spoken)
        disc.identifier = .init(mark == .next ? "next" : "later")
        return disc
    }

    /// One step: its marker, "Step 1 of 2" in words, a heading, and, while not done, what it is for and its button.
    /// The step to do next shows all of that; a later one shows its first line, so the window is not a wall of text.
    private func addStep(_ number: Int, of total: Int, mark: Mark, title: String, optional: Bool, lines: [String], button: NSButton?, doneWord: String) {
        let markView = Self.markView(mark, number: number, of: total)
        let done = mark == .done
        let caption = wrappingLabel("Step \(number) of \(total)" + (optional ? ", optional" : ""), size: 11, weight: mark == .next ? .semibold : .regular,
                           color: mark == .next ? .labelColor : .secondaryLabelColor)
        let heading = wrappingLabel(title, weight: .semibold)
        var right: [NSView] = [caption, heading]
        if done { right.append(wrappingLabel(doneWord, color: .secondaryLabelColor)) } else {
            right += (mark == .next ? lines : Array(lines.prefix(1))).map { wrappingLabel($0, color: .secondaryLabelColor) }
            if let button { right.append(button) }
        }
        let mark = markView
        let column = NSStackView(views: right)
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 5
        for t in right.compactMap({ $0 as? NSTextField }) { t.preferredMaxLayoutWidth = Self.width - 48 - 28 }
        column.setCustomSpacing(1, after: caption)
        let r = NSStackView(views: [mark, column])
        r.orientation = .horizontal
        r.alignment = .top
        r.spacing = 10
        addFullWidth(r)
    }

    // MARK: Screens

    static let accessibilityLines = [
        "This adds a History button to the AirDrop window in Finder. Accessibility lets an app see and use the windows of other apps. Airchive uses it only for the AirDrop window.",
    ]
    static let profileLines = [
        "macOS hides these names in its AirDrop log. This profile shows them for AirDrop only. Without it, you still see when each transfer happened and how it ended.",
        "The profile cannot manage your Mac, though macOS lists it under Device Management. Other apps that read the log can see these names too. You can remove it at any time.",
    ]
    /// The line over the steps: what they are for, then that Airchive is ready.
    static func intro(_ s: SetupState) -> String {
        if !s.accessibility { return "To start using Airchive, finish these steps." }
        return s.profile ? "Airchive is ready to use." : "Airchive is ready to use. Step 2 is optional."
    }
    static let profileNext = "macOS now shows it in Device Management. Select Airchive logging there, then select Install."

    private func buildMainScreen() {
        let name = wrappingLabel(Identity.name, size: 22, weight: .semibold)
        name.setAccessibilityRole(.staticText)
        stack.addArrangedSubview(name)
        stack.setCustomSpacing(2, after: name)
        stack.addArrangedSubview(wrappingLabel(Identity.line, color: .secondaryLabelColor))
        addFullWidth(wrappingLabel("Airchive keeps a list of what you send and receive with AirDrop. The list stays on this Mac."))
        addSeparator()
        addFullWidth(wrappingLabel(Self.intro(state), weight: .semibold))
        addStep(1, of: 2, mark: state.accessibility ? .done : .next, title: "Allow Airchive in Accessibility", optional: false, lines: Self.accessibilityLines,
             button: pushButton("Open Accessibility Settings", primary: true, #selector(openAccessibilitySettings)), doneWord: "Allowed")
        addStep(2, of: 2, mark: state.profile ? .done : state.accessibility ? .next : .later, title: "Show device names and file names", optional: true,
             lines: Self.profileLines + (state.profileOpened ? [Self.profileNext] : []),
             button: state.profileOpened ? pushButton("Open Device Management", #selector(openDeviceManagement)) : pushButton("Get the Profile", #selector(getProfile)), doneWord: "Installed")
        addSeparator()
        let toggle = NSSwitch()
        toggle.state = state.login ? .on : .off
        toggle.target = self
        toggle.action = #selector(switchOpenAtLogin(_:))
        toggle.controlSize = .small
        toggle.setAccessibilityLabel("Open at login")
        let words = NSStackView(views: [wrappingLabel("Open at login"), wrappingLabel("Airchive records transfers only while it is open.", size: 11, color: .secondaryLabelColor)])
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 2
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let loginRow = NSStackView(views: [words, spacer, toggle])
        loginRow.orientation = .horizontal
        loginRow.alignment = .centerY
        addFullWidth(loginRow)
        if state.step == .confirm { addUninstallQuestion() } else {
            stack.addArrangedSubview(linkButton("Uninstall Airchive\u{2026}", red: true, #selector(askUninstall)))
            if state.accessibility { addButtonRow([pushButton("Done", primary: true, #selector(finish))]) }
        }
    }

    /// Opens in place, under Open at login, in place of the Uninstall link.
    private func addUninstallQuestion() {
        let box = NSBox()
        box.boxType = .custom
        box.cornerRadius = 8
        box.borderColor = .separatorColor
        box.fillColor = .quaternarySystemFill
        box.contentViewMargins = NSSize(width: 14, height: 12)
        let inner = NSStackView()
        inner.orientation = .vertical
        inner.alignment = .leading
        inner.spacing = 8
        let width = Self.width - 48 - 28
        func boxLabel(_ s: String, weight: NSFont.Weight = .regular, color: NSColor = .labelColor) -> NSTextField {
            let f = wrappingLabel(s, weight: weight, color: color)
            f.preferredMaxLayoutWidth = width
            return f
        }
        inner.addArrangedSubview(boxLabel("Uninstall Airchive?", weight: .semibold))
        inner.addArrangedSubview(boxLabel(Self.uninstallBody(count: state.count)))
        inner.addArrangedSubview(linkButton("Export History First", #selector(exportHistoryFirst)))
        if state.profile { inner.addArrangedSubview(boxLabel(Self.profileStays, color: .secondaryLabelColor)) }
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let cancel = pushButton("Cancel", #selector(cancelUninstall))
        cancel.keyEquivalent = "\u{1b}"
        let go = pushButton("Uninstall", red: true, #selector(uninstall))   // no Return key: a reflex press cannot uninstall
        let r = NSStackView(views: [spacer, cancel, go])
        r.orientation = .horizontal
        inner.addArrangedSubview(r)
        r.widthAnchor.constraint(equalTo: inner.widthAnchor).isActive = true
        box.contentView = inner
        addFullWidth(box)
    }

    static func uninstallBody(count: Int?) -> String {
        let history = count.map { "your AirDrop history (\($0) transfer\($0 == 1 ? "" : "s"))" } ?? "your AirDrop history"
        return "This moves Airchive and \(history) to the Trash, stops Airchive opening at login, and removes it from Accessibility."
    }
    static let profileStays = "The logging profile stays until you remove it. You can do that next."

    private func buildFinishedScreen() {
        addFullWidth(wrappingLabel("Airchive is uninstalled", size: 17, weight: .semibold))
        addFullWidth(wrappingLabel("Airchive and your history are in the Trash. You can restore them from the Trash until you empty it."))
        if state.profile {
            addFullWidth(wrappingLabel("One step is left: remove the logging profile. In Device Management, select Airchive logging, then select the Remove button."))
            addButtonRow([pushButton("Done", #selector(finish)), pushButton("Open Device Management", primary: true, #selector(openDeviceManagement))])
        } else {
            addButtonRow([pushButton("Done", primary: true, #selector(finish))])
        }
    }

    // MARK: Actions

    @objc private func openAccessibilitySettings() { onAccessibility() }
    @objc private func getProfile() { onProfile() }
    @objc private func switchOpenAtLogin(_ s: NSSwitch) { onLogin(s.state == .on) }
    @objc private func askUninstall() { state.step = .confirm }
    @objc private func cancelUninstall() { state.step = .main }
    @objc private func exportHistoryFirst() { onExport() }
    @objc private func uninstall() { onUninstall() }
    @objc private func openDeviceManagement() { onDeviceManagement() }
    @objc private func finish() { onDone() }
}

// MARK: - Window and tests

/// Shows the window, and keeps its state matched to this Mac while it is open.
final class SetupWindow: NSObject, NSWindowDelegate {
    let view = SetupView()
    private lazy var window: NSWindow = {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: SetupView.width, height: 10), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: true)
        w.title = "\(Identity.name) Settings"
        w.isReleasedWhenClosed = false
        w.contentView = view
        w.delegate = self
        return w
    }()
    /// Reads Accessibility, the profile, and the login item every 2 seconds, only while the window is open.
    private var poll: Timer?
    var read: () -> SetupState = { SetupState() }
    /// Called when the window closes by any way; Airchive quits if it has just been uninstalled.
    var onClosed: () -> Void = {}
    var isOpen: Bool { window.isVisible }

    func show() {
        refresh()
        window.setContentSize(view.fittingSize)
        if !window.isVisible { window.center() }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        poll?.invalidate()
        poll = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() }
    }
    func refresh() {
        guard view.state.step != .finished else { return }
        var s = read()
        s.step = view.state.step
        s.profileOpened = view.state.profileOpened && !s.profile
        view.state = s
    }
    func close() { window.orderOut(nil); cleanUpAfterClose() }
    func windowWillClose(_ note: Notification) { cleanUpAfterClose() }
    /// Closing ends an unanswered uninstall question, so the window opens next time on its main view.
    private func cleanUpAfterClose() {
        poll?.invalidate(); poll = nil
        if view.state.step == .confirm { view.state.step = .main }
        onClosed()
    }
}

final class FakeLogin: LoginService {
    var isOn = false, registers = 0, switchedOffInSettings = false
    var isRegistered: Bool { isOn || switchedOffInSettings }
    var fails = false
    func register() throws { if fails { throw CocoaError(.featureUnsupported) }; registers += 1; isOn = true }
    func unregister() throws { isOn = false; switchedOffInSettings = false }
}

func setupSelftest(_ check: (Bool, String) -> Void) {
    // Open at login: once, on the first allowed run, and never again after it is turned off.
    let before = UserDefaults.standard.object(forKey: LoginItem.offeredKey) as? Bool
    defer { check(UserDefaults.standard.object(forKey: LoginItem.offeredKey) as? Bool == before, "the tests leave the app's own settings as they were") }
    let suite = "airchive.selftest"
    let d = UserDefaults(suiteName: suite)!
    d.removePersistentDomain(forName: suite)
    defer { removeTestSettings(suite) }
    let fake = FakeLogin()
    let real = LoginItem.service
    LoginItem.service = fake
    LoginItem.turnOnOnce(d)
    check(fake.isOn && fake.registers == 1, "open at login: turned on at the first allowed run")
    LoginItem.setOpenAtLogin(false, d)
    LoginItem.turnOnOnce(d)
    check(!fake.isOn && fake.registers == 1, "open at login: once off, a later run leaves it off")
    check(LoginItem.setOpenAtLogin(true, d) && fake.isOn, "open at login: the switch turns it back on")
    let failing = FakeLogin()
    failing.fails = true
    LoginItem.service = failing
    check(!LoginItem.setOpenAtLogin(true, d), "open at login: the switch shows what macOS reports when turning on fails")
    let twice = FakeLogin()
    LoginItem.service = twice
    d.removePersistentDomain(forName: suite)
    LoginItem.turnOnOnce(d)
    try? twice.unregister()
    LoginItem.turnOnOnce(d)
    check(twice.registers == 1 && !twice.isOn, "open at login: the first run is remembered, so a second launch does not turn it on again")
    let early = FakeLogin()
    LoginItem.service = early
    d.removePersistentDomain(forName: suite)
    LoginItem.setOpenAtLogin(true, d)
    LoginItem.setOpenAtLogin(false, d)
    LoginItem.turnOnOnce(d)
    check(!early.isOn, "open at login: turned off before Accessibility is allowed, it stays off")
    LoginItem.service = real

    // Uninstall, in a folder made for the test
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("airchive-uninstall-\(UUID().uuidString)")
    let app = root.appendingPathComponent("Airchive.app"), contents = app.appendingPathComponent("Contents")
    let support = root.appendingPathComponent("Application Support/Airchive")
    try! FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
    try! FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
    try! "x".write(to: support.appendingPathComponent("history.sqlite"), atomically: true, encoding: .utf8)
    let plist: NSDictionary = ["CFBundleIdentifier": "test.airchive", "CFBundlePackageType": "APPL"]
    plist.write(to: contents.appendingPathComponent("Info.plist"), atomically: true)
    let ud = UserDefaults(suiteName: "test.airchive")!
    defer { removeTestSettings("test.airchive") }
    ud.set(true, forKey: LoginItem.offeredKey)
    ud.set("x", forKey: "anotherSetting")
    var trashed: [String] = [], reset: [String] = []
    let login = FakeLogin()
    login.isOn = true
    var u = Uninstaller(app: app, support: support, identifier: "test.airchive", defaults: ud, login: login)
    u.trash = { trashed.append($0.lastPathComponent) }
    u.resetAccessibility = { reset.append($0) }
    let steps = (try? u.run()) ?? []
    check(trashed == ["Airchive.app", "Airchive"], "uninstall: the app, then the history folder, go to the Trash")
    check(reset == ["test.airchive"], "uninstall: Accessibility is reset for this identifier only")
    check(!login.isOn, "uninstall: open at login is turned off")
    check(!ud.bool(forKey: LoginItem.offeredKey) && ud.string(forKey: "anotherSetting") == nil, "uninstall: every setting is removed, so a reinstall starts fresh")
    check(steps.count == 5, "uninstall: reports each step it did")
    var other = u
    other.identifier = "someone.else"
    trashed = []
    check((try? other.run()) == nil && trashed.isEmpty, "uninstall: refuses an app that is not this one, and moves nothing")
    var wrong = u
    wrong.support = root.appendingPathComponent("Application Support")
    check((try? wrong.run()) == nil && trashed.isEmpty, "uninstall: refuses any folder but Application Support/Airchive")
    var none = u
    none.support = root.appendingPathComponent("Library/Application Support/Airchive")
    _ = try? none.run()
    check(trashed == ["Airchive.app"], "uninstall: with no history yet, only the app goes")
    // The app cannot be moved: nothing else changes, and the error says nothing was done.
    let stuck = FakeLogin()
    stuck.isOn = true
    var cannot = u
    cannot.login = stuck
    trashed = []; reset = []
    ud.set(true, forKey: LoginItem.offeredKey)
    cannot.trash = { (url: URL) throws in if url.pathExtension == "app" { throw CocoaError(.fileWriteVolumeReadOnly) }; trashed.append(url.lastPathComponent) }
    var partly: [String]?
    do { try cannot.run() } catch let e as Uninstaller.Partly { partly = e.done } catch {}
    check(partly == [] && trashed.isEmpty && reset.isEmpty && stuck.isOn && ud.bool(forKey: LoginItem.offeredKey),
          "uninstall: when the app cannot be moved, nothing else changes and it says nothing was done")
    // The history cannot be moved after the app was: it says the app went.
    cannot.trash = { (url: URL) throws in if url.pathExtension != "app" { throw CocoaError(.fileWriteNoPermission) }; trashed.append(url.lastPathComponent) }
    try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
    partly = nil
    do { try cannot.run() } catch let e as Uninstaller.Partly { partly = e.done } catch {}
    check(partly == ["app to Trash"] && reset.isEmpty, "uninstall: when the history cannot be moved, it says the app went and stops")
    // Switched off in Login Items, but still known to macOS: it is removed.
    let off = FakeLogin()
    off.switchedOffInSettings = true
    var offU = u
    offU.login = off
    offU.trash = { _ in }
    _ = try? offU.run()
    check(!off.isRegistered, "uninstall: a login item switched off in System Settings is removed too")
    // An app on a read-only disk, such as the downloaded disk image, is refused before anything moves.
    var ro = u
    ro.app = URL(fileURLWithPath: "/System/Applications/Calculator.app")
    ro.identifier = Bundle(url: ro.app)?.bundleIdentifier ?? "com.apple.calculator"
    trashed = []
    do { try ro.run(); check(false, "uninstall: refuses an app it cannot move") } catch { check((error as? Uninstaller.Refusal) == .cannotMove(ro.app.path) && trashed.isEmpty, "uninstall: refuses an app it cannot move, before anything moves") }
    try? FileManager.default.removeItem(at: root)
    ud.removePersistentDomain(forName: "test.airchive")

    // Closing the window
    let sw = SetupWindow()
    var closes = 0
    sw.onClosed = { closes += 1 }
    sw.view.state.step = .confirm
    sw.close()
    check(sw.view.state.step == .main && closes == 1, "window: closing ends an unanswered uninstall question")
    sw.view.state.step = .finished
    sw.close()
    check(sw.view.state.step == .finished && closes == 2, "window: closing after uninstalling keeps that state and tells Airchive, which quits")

    // The window, state by state
    let v = SetupView()
    func returnKeyCount(_ v: SetupView) -> Int {
        func countReturnKeys(_ x: NSView) -> Int { ((x as? NSButton)?.keyEquivalent == "\r" ? 1 : 0) + x.subviews.map(countReturnKeys).reduce(0, +) }
        return countReturnKeys(v)
    }
    v.state = SetupState(login: false)
    var t = v.texts
    check(t.contains("Open Accessibility Settings") && t.contains("Get the Profile") && !t.contains("Done"), "window, first run: both steps, no Done yet")
    check(t.contains(SetupView.accessibilityLines[0]) && t.contains(SetupView.profileLines[0]) && !t.contains(SetupView.profileLines[1]),
          "window, first run: the next step says all it is for; the later step its first line")
    check(t.contains("To start using Airchive, finish these steps.") && t.contains("Step 1 of 2") && t.contains("Step 2 of 2, optional"),
          "window, first run: says these are the steps to start, numbered in words, the second optional")
    func stepMarks(_ v: SetupView) -> [String] {
        func collectMarks(_ x: NSView) -> [String] { (x.identifier.map { ["next", "later", "done"].contains($0.rawValue) ? [$0.rawValue] : [] } ?? []) + x.subviews.flatMap(collectMarks) }
        return collectMarks(v)
    }
    func spokenStepLabels(_ v: SetupView) -> [String] {
        func collectSpoken(_ x: NSView) -> [String] {
            let mine = x.identifier.map { ["next", "later"].contains($0.rawValue) ? [x.accessibilityLabel() ?? ""] : ["done"].contains($0.rawValue) ? [(x as? NSImageView)?.image?.accessibilityDescription ?? ""] : [] } ?? []
            return mine + x.subviews.flatMap(collectSpoken)
        }
        return collectSpoken(v)
    }
    check(stepMarks(v) == ["next", "later"], "window, first run: step 1 marked next, step 2 later")
    func discs(_ x: NSView) -> [(Int, Bool)] { ((x as? NumberDisc).map { [($0.number, $0.isNext)] } ?? []) + x.subviews.flatMap(discs) }
    check(discs(v).map(\.0) == [1, 2] && discs(v).map(\.1) == [true, false], "window, first run: each step not done shows its number on a filled disc, not an empty circle")
    check(spokenStepLabels(v) == ["Step 1 of 2, not done", "Step 2 of 2, not done"], "window, first run: VoiceOver hears each step's number and that it is not done")
    check(v.loginSwitch?.state == .off, "window, first run: Open at login shows off until macOS has it on")
    check(returnKeyCount(v) == 1 && v.button("Open Accessibility Settings")?.keyEquivalent == "\r", "window, first run: one main button, Accessibility")
    v.state = SetupState(accessibility: true)
    t = v.texts
    check(t.contains("Allowed") && !t.contains("Open Accessibility Settings") && t.contains("Get the Profile") && t.contains("Done"), "window, allowed: done, the profile offered, and Done")
    check(returnKeyCount(v) == 1 && v.button("Done")?.keyEquivalent == "\r", "window, allowed: one main button, Done")
    check(stepMarks(v) == ["done", "next"] && spokenStepLabels(v) == ["Step 1 of 2, done", "Step 2 of 2, not done"], "window, allowed: step 1 a check, step 2 now next")
    check(v.texts.contains("Airchive is ready to use. Step 2 is optional.") && v.texts.contains(SetupView.profileLines[1]), "window, allowed: ready, step 2 optional and shown in full")
    check(v.loginSwitch?.state == .on, "window: the switch shows Open at login on")
    v.state = SetupState(accessibility: true, profileOpened: true)
    t = v.texts
    check(t.contains(SetupView.profileNext) && t.contains("Open Device Management") && !t.contains("Get the Profile"), "window, profile opened: says where to install it")
    v.state = SetupState(accessibility: true, profile: true)
    t = v.texts
    check(t.contains("Installed") && !t.contains(SetupView.profileLines[1]), "window, all done: the profile shows Installed, its words folded away")
    check(stepMarks(v) == ["done", "done"] && t.contains("Airchive is ready to use."), "window, all done: two checks, and ready")
    func luminance(_ c: NSColor) -> Double {
        let r = c.usingColorSpace(.sRGB)!
        func linearize(_ x: CGFloat) -> Double { let x = Double(x); return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
        return 0.2126 * linearize(r.redComponent) + 0.7152 * linearize(r.greenComponent) + 0.0722 * linearize(r.blueComponent)
    }
    for name in [NSAppearance.Name.aqua, .darkAqua] {
        NSAppearance(named: name)!.performAsCurrentDrawingAppearance {
            let blue = luminance(NumberDisc.blue)
            check((1.05) / (blue + 0.05) >= 4.5, "window: the white number on the next step's blue disc reads at 4.5 to 1 or more (\(name == .aqua ? "light" : "dark"))")
        }
    }
    v.state = SetupState(accessibility: true, profile: true, step: .confirm, count: 8)
    t = v.texts
    check(t.contains("Uninstall Airchive?") && t.contains(SetupView.uninstallBody(count: 8)) && t.contains(SetupView.profileStays) && !t.contains("Uninstall Airchive\u{2026}"),
          "window, uninstall: asks in place, says what goes, and that the profile stays")
    check(v.button("Uninstall")?.keyEquivalent == "" && v.button("Cancel")?.keyEquivalent == "\u{1b}" && returnKeyCount(v) == 0,
          "window, uninstall: Return cannot uninstall; Escape cancels")
    v.state.profile = false
    check(!v.texts.contains(SetupView.profileStays), "window, uninstall: no profile line when none is installed")
    check(SetupView.uninstallBody(count: 1).contains("(1 transfer)") && SetupView.uninstallBody(count: 8).contains("(8 transfers)") && !SetupView.uninstallBody(count: nil).contains("("),
          "window, uninstall: the count of transfers, one or many, or none when not read")
    v.state = SetupState(accessibility: true, profile: true, step: .finished)
    t = v.texts
    check(t.contains("Airchive is uninstalled") && t.contains("Open Device Management") && v.button("Open Device Management")?.keyEquivalent == "\r", "window, uninstalled: the profile step is the main button")
    v.state.profile = false
    check(!v.texts.contains("Open Device Management") && v.button("Done")?.keyEquivalent == "\r", "window, uninstalled with no profile: Done alone")
}

/// Removes a test's settings file, which emptying the domain leaves behind.
func removeTestSettings(_ suite: String) {
    UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
    let file = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0].appendingPathComponent("Preferences/\(suite).plist")
    try? FileManager.default.removeItem(at: file)
}

/// A step's number on a filled disc: blue with a white number for the step to do next, gray for a later one. Filled,
/// never an empty ring, so it does not look like a choice to select.
final class NumberDisc: NSView {
    let number: Int, isNext: Bool
    init(_ number: Int, isNext: Bool) {
        self.number = number
        self.isNext = isNext
        super.init(frame: NSRect(x: 0, y: 0, width: 21, height: 21))
        widthAnchor.constraint(equalToConstant: 21).isActive = true
        heightAnchor.constraint(equalToConstant: 21).isActive = true
    }
    required init?(coder: NSCoder) { fatalError() }
    override var intrinsicContentSize: NSSize { NSSize(width: 21, height: 21) }
    /// A fixed blue, not the person's accent color, so the white number keeps its contrast (4.5 to 1 or more) whatever
    /// accent they chose: 0A5BC4 in light mode, 1F6FE5 in dark.
    static let blue = NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        ? NSColor(srgbRed: 0x1F / 255.0, green: 0x6F / 255.0, blue: 0xE5 / 255.0, alpha: 1)
        : NSColor(srgbRed: 0x0A / 255.0, green: 0x5B / 255.0, blue: 0xC4 / 255.0, alpha: 1) }
    var fill: NSColor { isNext ? Self.blue : .quaternaryLabelColor }
    var ink: NSColor { isNext ? .white : .secondaryLabelColor }
    override func draw(_ dirty: NSRect) {
        fill.setFill()
        NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1)).fill()
        let s = NSAttributedString(string: "\(number)", attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .bold), .foregroundColor: ink])
        let size = s.size()
        s.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2))
    }
}
