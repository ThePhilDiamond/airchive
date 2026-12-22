#!/usr/bin/python3
"""Breaks each mechanism of the settings window, Open at login, and Uninstall (Sources/Airchive/Setup.swift), and of
the export's formula guard (main.swift), on purpose, one at a time, and checks that the app's selftest notices. Works on a copy. One at a time, because the selftest uses
fixed names for its test settings."""
import pathlib, shutil, subprocess, sys, tempfile

root = pathlib.Path(__file__).resolve().parent.parent
BREAKS = [  # (what it breaks, the text, what it becomes[, the file in Sources/Airchive, if not Setup.swift])
    ("first run every time", 'guard !defaults.bool(forKey: offeredKey) else { return }', 'guard true else { return }'),
    ("first run not remembered", '        defaults.set(true, forKey: offeredKey)\n        do { try service.register() }', '        do { try service.register() }'),
    ("switch does not record", '        defaults.set(true, forKey: offeredKey)\n        do { if on', '        do { if on'),
    ("switch shows the wish, not macOS", '        return service.isOn\n    }', '        return on\n    }'),
    ("uninstall any app", 'guard app.pathExtension == "app", Bundle(url: app)?.bundleIdentifier == identifier else', 'guard app.pathExtension == "app" else'),
    ("uninstall any folder", 'guard support.lastPathComponent == "Airchive", support.deletingLastPathComponent().lastPathComponent == "Application Support" else', 'guard true else'),
    ("no writable check", 'guard !readOnly, !app.path.contains("/AppTranslocation/"), FileManager.default.isWritableFile(atPath: parent.path) else', 'guard true else'),
    ("app left", '            try trash(app)\n', ''),
    ("history left", 'try trash(support); done.append("history to Trash")', 'done.append("history to Trash")'),
    ("history before app", '            try trash(app)\n            done.append("app to Trash")\n            if FileManager.default.fileExists(atPath: support.path) { try trash(support); done.append("history to Trash") }',
     '            if FileManager.default.fileExists(atPath: support.path) { try trash(support); done.append("history to Trash") }\n            try trash(app)\n            done.append("app to Trash")'),
    ("steps after a failed move", '        } catch { throw Partly(done: done, error: error) }', '        } catch {}'),
    ("Accessibility left", '        resetAccessibility(identifier)\n', ''),
    ("login item left on", 'if login.isRegistered { try? login.unregister(); done.append("login item off") }', 'if login.isRegistered { done.append("login item off") }'),
    ("only an enabled item removed", 'if login.isRegistered { try? login.unregister()', 'if login.isOn { try? login.unregister()'),
    ("settings left", "        defaults.removePersistentDomain(forName: identifier)   // every setting Airchive keeps, Open at login's record included\n", ''),
    ("Return uninstalls", 'let go = pushButton("Uninstall", red: true, #selector(uninstall))', 'let go = pushButton("Uninstall", primary: true, red: true, #selector(uninstall))'),
    ("Escape does not cancel", '        cancel.keyEquivalent = "\\u{1b}"\n', ''),
    ("profile line always", 'if state.profile { inner.addArrangedSubview(boxLabel(Self.profileStays', 'if true { inner.addArrangedSubview(boxLabel(Self.profileStays'),
    ("finished ignores profile", 'until you empty it."))\n        if state.profile {', 'until you empty it."))\n        if true {'),
    ("switch always on", 'toggle.state = state.login ? .on : .off', 'toggle.state = .on'),
    ("Done before allowed", 'if state.accessibility { addButtonRow([pushButton("Done"', 'if true { addButtonRow([pushButton("Done"'),
    ("always plural", '\\($0 == 1 ? "" : "s")', 's'),
    ("profile opened ignored", 'lines: Self.profileLines + (state.profileOpened ? [Self.profileNext] : []),', 'lines: Self.profileLines,'),
    ("profile words not folded", 'if done { right.append(wrappingLabel(doneWord, color: .secondaryLabelColor)) } else {', 'if done { right.append(wrappingLabel(doneWord, color: .secondaryLabelColor)); right += lines.map { wrappingLabel($0) } } else {'),
    ("no Accessibility button primary", 'button: pushButton("Open Accessibility Settings", primary: true, #selector(openAccessibilitySettings))', 'button: pushButton("Open Accessibility Settings", #selector(openAccessibilitySettings))'),
    ("question survives close", '        if view.state.step == .confirm { view.state.step = .main }\n', ''),
    ("close not told", '        onClosed()\n    }', '    }'),
    ("later step in full", '(mark == .next ? lines : Array(lines.prefix(1)))', 'lines'),
    ("no intro", 'if !s.accessibility { return "To start using Airchive, finish these steps." }', 'if !s.accessibility { return "" }'),
    ("empty circle for a step not done", 'let disc = NumberDisc(number, isNext: mark == .next)', 'let disc = NSImageView(image: NSImage(systemSymbolName: "circle", accessibilityDescription: nil)!)'),
    ("number not spoken", 'let spoken = "Step \\(number) of \\(total), " + (mark == .done ? "done" : "not done")', 'let spoken = mark == .done ? "done" : "not done"'),
    ("pale blue", '? NSColor(srgbRed: 0x1F / 255.0, green: 0x6F / 255.0, blue: 0xE5 / 255.0, alpha: 1)', '? NSColor(srgbRed: 0x5A / 255.0, green: 0x9B / 255.0, blue: 0xFF / 255.0, alpha: 1)'),
    ("step 2 never next", 'mark: state.profile ? .done : state.accessibility ? .next : .later', 'mark: state.profile ? .done : .later'),
    ("optional unsaid", '"Step \\(number) of \\(total)" + (optional ? ", optional" : "")', '"Step \\(number) of \\(total)"'),
    ("done not a check", '            v.identifier = .init("done")', '            v.identifier = .init("next")'),
    ("formula guard on Characters", 'head.map({ "=+-@".unicodeScalars.contains($0) }) == true', 's.first.map({ "=+-@".contains($0) }) == true', "main.swift"),
    ("formula guard stops at invisible characters", 'head = s.unicodeScalars.first { !skipped.contains($0) }', 'head = s.unicodeScalars.first', "main.swift"),
    ("leading tab or return let through", 'lead == "\\t" || lead == "\\r" || ', '', "main.swift"),
]
if sys.argv[1:]:        # only the breaks whose name holds one of these
    BREAKS = [b for b in BREAKS if any(a in b[0] for a in sys.argv[1:])]

FRAMEWORKS = [x for f in ["Cocoa", "ApplicationServices", "Carbon", "ServiceManagement"] for x in ("-framework", f)]


def attempt(name, old, new, file="Setup.swift"):
    with tempfile.TemporaryDirectory() as d:
        d = pathlib.Path(d)
        shutil.copytree(root / "Sources", d / "Sources")
        f = d / "Sources" / "Airchive" / file
        s = f.read_text()
        if s.count(old) != 1:
            return f"NOT FOUND ({s.count(old)} matches)"
        f.write_text(s.replace(old, new))
        sources = [*(d / "Sources" / "Airchive").glob("*.swift"), *(d / "Sources" / "Recorder").glob("*.swift")]
        b = subprocess.run(["swiftc", "-Onone", "-suppress-warnings", *FRAMEWORKS, "-o", d / "t", *sources], capture_output=True, text=True)
        if b.returncode:
            return "DOES NOT COMPILE " + b.stderr.split("error:", 1)[-1][:120]
        try:
            r = subprocess.run([d / "t", "--selftest"], capture_output=True, text=True, timeout=120, cwd=d)
        except subprocess.TimeoutExpired:
            return "caught"
        return "caught" if r.returncode else "MISSED"


results = []
for name, *rest in BREAKS:
    what = attempt(name, *rest)
    results.append(what)
    print(what, "|", name, flush=True)
missed = sum(w != "caught" for w in results)
print(f"{len(results) - missed} of {len(results)} breaks caught")
sys.exit(1 if missed else 0)
