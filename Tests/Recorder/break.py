#!/usr/bin/python3
"""Breaks each part of the recorder on purpose, one at a time, and checks that a test notices. Works on a copy."""
import pathlib, shutil, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor

root = pathlib.Path(__file__).resolve().parent.parent.parent
P, R, H, C, T = "LogParser.swift", "LogReader.swift", "HistoryStore.swift", "Recorder.swift", "Records.swift"
BREAKS = [
    (P, 'else if l.format.hasPrefix("Transfer %s was cancelled")', 'else if l.format.hasPrefix("NEVER")'),
    (P, 'l.format.hasPrefix("Canceling send transfer") ||', ''),
    (P, '{ $0.record == nil ? $0 : nil }', '{ $0 }'),
    (P, '(id.flatMap { early.removeValue(forKey: $0) } ?? [])', '[]'),
    (P, 'before.forEach { apply($0, to: slot) }', ''),
    (P, 'l.activity == 0 ? nil : process', 'process'),
    (P, 'let process = "\\(l.boot)/\\(l.process)/"', 'let process = "\\(l.boot)/"'),
    (P, 'state == .failed ? sign ?? .failed : state', 'state'),
    (P, 'if let state { return state == .failed ? sign ?? .failed : state }', 'if let sign { return sign }; if let state { return state }'),
    (P, 'uploaded ? .completed : .unknown', '.unknown'),
    (P, '(\\d+)\\)"#, m).flatMap { Int($0) }\n', '(\\d)"#, m).flatMap { Int($0) }\n'),
    (P, 'if !whole { urls.removeLast() }', ''),
    (P, 'if r.files.isEmpty, let at', 'if false, let at'),
    (P, 'r.name = Self.firstCapture(#"ASK response Nm "(.+?)", Md "#, m) ?? r.name', 'r.name = Self.firstCapture(#"ASK response Nm "(.+?)""#, m) ?? r.name'),
    (P, 'if let o = outcomeNamed(names) { return o }', 'if let o = outcomeNamed(state) { return o }'),
    (P, 'firstCapture(#"failure: \\.?(\\w+)"#, state).flatMap(outcomeNamed) ?? .failed', '.failed'),
    (P, 'error.contains("Code=3072 ")', 'false'),
    (P, 'formatStarts("ASK request timeout")', 'formatStarts("NEVER")'),
    (P, 'formatStarts("User did not accept request")', 'formatStarts("NEVER")'),
    (P, 'formatStarts("UPLOAD response timeout")', 'formatStarts("NEVER")'),
    (P, 'if found.count >= r.files.count { r.files = found }', ''),
    (P, 'if let n = Self.firstCapture(#"^\\.transferring', 'if false, let n = Self.firstCapture(#"^\\.transferring'),
    (P, 'if let n = Self.firstCapture(#"TotalBytes', 'if false, let n = Self.firstCapture(#"TotalBytes'),
    (R, '(end["finished"] as? NSNumber)?.intValue == 1', 'true'),
    (R, '* (u[26] == 45 ? -1 : 1)', '* (u[26] == 45 ? 1 : 1)'),
    (R, ') * 1_000_000 + us', ') * 1_000_000'),
    (T, 'if new.outcome != .unknown { r.outcome = new.outcome }', 'r.outcome = new.outcome'),
    (T, 'r.end = new.end ?? end', 'r.end = new.end'),
    (T, 'new.fileCount ?? fileCount', 'new.fileCount'),
    (T, 'new.name ?? name', 'new.name'),
    (T, 'new.size ?? size', 'new.size'),
    (T, 'if new.files.count >= files.count { r.files = new.files }', 'r.files = new.files'),
    (T, 'for real in ["/var/", "/tmp/"]', 'for real in [String]()'),
    (T, 'raw.removingPercentEncoding ?? raw', 'raw.removingPercentEncoding ?? ""'),
    (T, '(f.contains("/Library/Containers/") && f.contains("/Data/tmp/"))', 'f.contains("/tmp/")'),
    (H, '(now - Self.underWay).logMicroseconds', 'Int64.min'),
    (H, 'finish IS NULL AND', ''),
    (H, 'new.start.logMicroseconds > cleared &&', ''),
    (H, '&& new.start.logMicroseconds >= oldest', ''),
    (H, 'secure_delete = ON', 'secure_delete = OFF'),
    (H, 'DELETE FROM transfer; DELETE FROM gap', 'DELETE FROM gap'),
    (H, 'DELETE FROM transfer; DELETE FROM gap', 'DELETE FROM transfer'),
    (H, 'guard row != old else { continue }', ''),
    (H, 'try setMark("lastRead", readBegan)', ''),
    (H, 'max(last.logMicroseconds, cleared)', 'last.logMicroseconds'),
    (H, 'changed = true }\n                }', '}\n                }'),
    (C, 'if failed { return 3600 }', ''),
    (C, 'max(due, 60)', 'due'),
    (C, 'min($0, now)', '$0'),
    (H, 'ORDER BY start DESC', 'ORDER BY start'),
    (H, 'packs[last].f == file.folder {', 'true {'),
    (C, 'guard !isUpdating else { again = true; return }', 'guard !isUpdating else { return }'),
    (C, 'if again { again = false; update() }', ''),
    (C, 'if changed { onChange() }', 'onChange()'),
    (C, 'case .failure(let error): lastError = error.localizedDescription', 'case .failure: break'),
    (C, 'for key in ["AirDropNW", "DEFAULT-OPTIONS"]', 'for key in ["AirDropNW"]'),
    (C, 'for key in ["AirDropNW", "DEFAULT-OPTIONS"]', 'for key in ["DEFAULT-OPTIONS", "AirDropNW"]'),
    (P, 'if here.count == 1 {\n', 'if here.count >= 1 {\n'),
    (P, 'for place in slot.places { open[place]?.removeAll { $0 === slot } }', ''),
    (P, 'slot.places.insert(activity).inserted', 'true'),
    (P, 'openSlot(slot, in: activity)\n            return slot\n        }\n        if here', 'return nil\n        }\n        if here'),
    (P, 'if here[0].record != nil { return nil } ', ''),
    (P, 'if others.isEmpty { return here[0] }', 'return here[0]'),
    (P, '&& $0.message != line.message', ''),
    (P, '!(isStart && known.record?.end != nil)', 'true'),
    (P, 'while !ids.insert(row).inserted { row += "+" }', ''),
    (P, 'm.hasSuffix("]") || m.hasSuffix("]}")', 'true'),
    (P, ', m.components(separatedBy: " Nm ").count == 2', ', true'),
    (P, 'r.contactID = to[4].hasSuffix(":ABPerson") ? to[4] : nil', 'if to[4].hasSuffix(":ABPerson") { r.contactID = to[4] }'),
    (P, 'to[4].hasSuffix(":ABPerson") ? to[4] : nil', 'to[4]'),
    (P, 'to[1] == "nil" ? nil : to[1]', 'to[1]'),
    (P, '(?!nil,)', ''),
    (P, '$0 > 0 ? $0 : nil', '$0'),
    (P, '{ r.size = Self.sizeFromDigits(n) ?? r.size }\n        } else', '{ r.size = Self.sizeFromDigits(n) }\n        } else'),
    (P, 'String(state)) { r.size = Self.sizeFromDigits(n) ?? r.size }', 'String(state)) { r.size = Self.sizeFromDigits(n) }'),
    (P, '[n, r.fileCount].compactMap { $0 }.max()', 'n ?? r.fileCount'),
    (P, 'if found.count >= r.files.count { r.files = found }\n            }', 'r.files = found\n            }'),
    (P, 'if let o = Self.outcomeFromState(String(state)) { slot.state = Self.clearerOutcome(o, slot.state) }', 'if let o = Self.outcomeFromState(String(state)) { slot.state = o }'),
    (P, 'slot.state = Self.clearerOutcome(o ?? .failed, slot.state)', 'slot.state = o ?? .failed'),
    (P, '&& old != .completed', ''),
    (P, 'new == .failed && old', 'old'),
    (P, 'hidden ? .unknown :', ''),
    (P, 'if error.hasPrefix("<private>") || error.hasPrefix("<mask.hash") { slot.hidden = true; return }', ''),
    (P, 'return sign == .cancelled && uploaded ? .unknown : sign', 'return sign'),
    (P, 'if let sign { return sign == .cancelled', 'if let sign, state != nil { return sign == .cancelled'),
    (R, '.replacingOccurrences(of: "\\0", with: "")', ''),
    (R, 'Data(String(decoding: json, as: UTF8.self).utf8)', 'json'),
    (H, 'if let w = try earliestStart("finish IS NULL', 'if false, let w = try earliestStart("finish IS NULL'),
    (H, 'last - Self.overlap', 'last'),
    (H, 'guard let last = try readMark("lastRead", writer), last <= now else', 'guard let last = try readMark("lastRead", writer) else'),
    (H, 'if let line = try readMark("lastLine", writer) { from = min(from, line) }', ''),
    (H, 'while let w = try earliestStart("start < ? AND finish >= ?", [from.logMicroseconds, from.logMicroseconds]) { from = w }', ''),
    (H, 'try writer.query("DELETE FROM transfer WHERE start < ?", [oldest]) { _ in }', ''),
    (H, 'if last.map({ now.timeIntervalSince($0) < 60 * 86_400 }) ?? true {', 'do {'),
    (H, 'changed = changed || writer.changes > 0\n                    try writer.query("DELETE FROM gap', 'try writer.query("DELETE FROM gap'),
    (H, 'try writer.query("DELETE FROM gap WHERE finish < ?", [oldest]) { _ in }', ''),
    (H, 'try setMark("cleared", mark)', ''),
    (H, 'newest.map { Date(logMicroseconds: $0) }', 'nil'),
    (H, '[now, try readMark("cleared", writer),', '[now, nil,'),
    (H, 'lines.contains(seen) ||', 'false ||'),
    (H, '(seen <= promised && last >= promised)', 'false'),
    (H, '(seen <= promised && last >= promised)', 'seen <= promised'),
    (H, 'if seen == nil, last >= promised { return nil }', ''),
    (H, 'if seen == nil, last >= promised { return nil }', 'if seen == nil { return nil }'),
    (H, 'lines.filter { $0 > last }.min()', 'lines.min()'),
    (H, '.min() ?? now, promised)', '.min() ?? now, .min)'),
    (H, 'let from = max(last.logMicroseconds, cleared)', 'let from = last.logMicroseconds'),
    (H, 'if missed > from {', 'if missed < from {'),
    (H, '[from, missed]) { _ in }; changed = true }', '[from, missed]) { _ in } }'),
    (H, 'if let line = lines.max() { try setMark("lastLine", Date(logMicroseconds: line)) } else', 'if lines.max() != nil { } else'),
    (H, 'try Self.setPermissions(file, 0o600)', ''),
    (H, 'if now != mode {', 'do {'),
    (H, 'if version < 3 { ', 'do { '),
    (H, 'isDamage: code == SQLITE_CORRUPT || code == SQLITE_NOTADB', 'isDamage: false'),
    (H, 'code == SQLITE_CORRUPT ||', ''),
    (H, '|| code == SQLITE_NOTADB', ''),
    (H, 'for r in rows.values { try insert(r) }', ''),
    (H, 'for order in ["ASC", "DESC"]', 'for order in ["ASC"]'),
    (H, 'INSERT INTO gap VALUES (?,?)", [Self.yearBefore', 'INSERT OR IGNORE INTO gap SELECT ?, ? WHERE 0", [Self.yearBefore'),
    (H, 'if FileManager.default.fileExists(atPath: damaged.path) { try FileManager.default.removeItem(at: damaged) }\n        }\n    }', '}\n    }'),
    (H, 'try Database(file, wait: 1000)\n        try w.run', 'try Database(file, wait: 5000)\n        try w.run'),
    (H, 'try Database(file, wait: 250)', 'try Database(file, wait: 5000)'),
    (C, 'if lastError != error.localizedDescription { lastError = error.localizedDescription; onStatus() }', 'lastError = error.localizedDescription'),
    (C, 'last > now() { update() }', 'last < now() { update() }'),
    (C, 'max(due.timeIntervalSince(now), 1)', 'due.timeIntervalSince(now)'),
    (C, ', 1), 86_400)', ', 1), .infinity)'),
    (R, 'guard u.count >= 31,', 'guard u.count >= 1_000,'),
    (P, 'r.deviceID = to[3] == "nil" ? nil : to[3]', 'r.deviceID = to[3]'),
    (P, 'r.deviceID = to[3] == "nil" ? nil : to[3]', ''),
    (T, 'r.deviceID = new.deviceID ?? deviceID', 'r.deviceID = new.deviceID'),
    (H, 'try w.run("ALTER TABLE transfer ADD COLUMN device TEXT")', 'try w.run("SELECT 1")'),
    (H, 'r.deviceID = c.text(12)', 'r.deviceID = nil'),
    (C, 'watchWhileUnderWay()\n', '\n'),
    (C, 'if underWay, watcher?.isRunning() != true {', 'if underWay {'),
    (C, 'watcher?.isRunning() != true', 'watcher == nil'),
    (C, 'watcher?.stop()\n            watcher = nil', 'watcher = nil'),
    (C, 'watcher = watch { [weak self] in self?.update() }', 'watcher = watch { }'),
    (H, '"SELECT 1 FROM transfer WHERE finish IS NULL AND start > ? LIMIT 1"', '"SELECT 1 FROM transfer WHERE start > ? LIMIT 1"'),
    (H, '[(now - Self.underWay).logMicroseconds]) { _ in true }', '[Int64.min]) { _ in true }'),
    (H, 'try w.run("INSERT OR REPLACE INTO mark VALUES (\'reread\', 0)")', ''),
    (H, 'if try readMark("reread", writer) != nil { from = min(from, now - Self.firstRead) }', ''),
    (H, 'try writer.run("DELETE FROM mark WHERE key = \'reread\'")', ''),
    (C, 'watcher?.stop()                             // one that ended by itself', ''),
    (C, 'self?.watcher?.stop()\n            self?.watcher = nil', 'self?.watcher = nil'),
    (C, 'self?.watcher?.stop()\n            self?.watcher = nil', ''),
    (R, 'guard !data.isEmpty else { h.readabilityHandler = nil; return }', ''),
    (R, 'guard !data.isEmpty else { h.readabilityHandler = nil; return }', 'guard !data.isEmpty else { return }'),
    (R, 'if !stopped.on { ended() }', ''),
    (R, 'if !stopped.on { ended() }', 'ended()'),
    (R, 'stopped.on = true; ', ''),
]
if sys.argv[1:]:        # only the breaks whose text holds one of these
    BREAKS = [b for b in BREAKS if any(a in b[1] for a in sys.argv[1:])]


def attempt(n):
    name, old, new = BREAKS[n]
    with tempfile.TemporaryDirectory() as d:
        d = pathlib.Path(d)
        shutil.copytree(root / "Sources" / "Recorder", d / "Sources")
        f = d / "Sources" / name
        s = f.read_text()
        if s.count(old) < 1:
            return n, "NOT FOUND"
        f.write_text(s.replace(old, new, 1))
        b = subprocess.run(["swiftc", "-Onone", "-suppress-warnings", "-o", d / "t", *(d / "Sources").glob("*.swift"), root / "Tests/Recorder/main.swift"], capture_output=True, text=True)
        if b.returncode:
            return n, "DOES NOT COMPILE " + b.stderr.split("error:", 1)[-1][:120]
        try:
            r = subprocess.run([d / "t"], capture_output=True, text=True, timeout=60)
        except subprocess.TimeoutExpired:
            return n, "caught"
        return n, "caught" if r.returncode else "MISSED"


with ThreadPoolExecutor(4) as pool:
    results = list(pool.map(attempt, range(len(BREAKS))))
for n, what in results:
    if what != "caught":
        print(what, "|", BREAKS[n][0], "|", BREAKS[n][1][:90].replace("\n", " "), "->", BREAKS[n][2][:50])
missed = sum(w != "caught" for _, w in results)
print(f"{len(results) - missed} of {len(results)} breaks caught")
sys.exit(1 if missed else 0)
