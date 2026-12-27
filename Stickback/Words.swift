import Foundation

// Turns plain typing into checklists, timers and short links. No UI, so Checks can test it.

struct NoteLine: Equatable {
    var text: String
    /// Nil for ordinary text, otherwise whether the box is ticked.
    var checked: Bool?
}

enum Checklist {
    static let empty = "☐ "
    static let ticked = "☑ "

    static func lines(_ text: String) -> [NoteLine] {
        text.components(separatedBy: "\n").map { line in
            if line.hasPrefix("☐") { return NoteLine(text: content(line), checked: false) }
            if line.hasPrefix("☑") { return NoteLine(text: content(line), checked: true) }
            return NoteLine(text: line, checked: nil)
        }
    }

    private static func content(_ line: String) -> String {
        String(line.dropFirst()).trimmingCharacters(in: .whitespaces)
    }

    /// "[ ] milk", "[] milk" and "- [x] milk" become boxes.
    static func normalize(_ text: String) -> String {
        text.components(separatedBy: "\n").map { line -> String in
            for (mark, box) in [("- [ ] ", empty), ("[ ] ", empty), ("[] ", empty), ("- [x] ", ticked), ("[x] ", ticked)]
            where line.lowercased().hasPrefix(mark) {
                return box + String(line.dropFirst(mark.count))
            }
            return line
        }.joined(separator: "\n")
    }

    /// Drops empty boxes and blank ends before saving.
    static func clean(_ text: String) -> String {
        normalize(text).components(separatedBy: "\n")
            .filter { line in !((line.hasPrefix("☐") || line.hasPrefix("☑")) && content(line).isEmpty) }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func toggle(_ text: String, line index: Int) -> String {
        var lines = text.components(separatedBy: "\n")
        guard lines.indices.contains(index) else { return text }
        if lines[index].hasPrefix("☐") {
            lines[index] = ticked + content(lines[index])
        } else if lines[index].hasPrefix("☑") {
            lines[index] = empty + content(lines[index])
        }
        return lines.joined(separator: "\n")
    }

    static func fromLines(_ text: String) -> String {
        lines(text).filter { !$0.text.isEmpty }
            .map { ($0.checked == true ? ticked : empty) + $0.text }
            .joined(separator: "\n")
    }

    static func append(_ addition: String, to text: String) -> String {
        guard lines(text).last?.checked != nil else { return text + "\n" + addition }
        return text + "\n" + fromLines(addition)
    }

    /// For the capture bar. "list: milk, eggs" is a finished list. "list" and
    /// "list: Groceries" start one that still needs its items.
    static func fromCapture(_ text: String) -> (text: String, needsItems: Bool)? {
        let lower = text.lowercased()
        if lower == "list" || lower == "list:" { return (empty, true) }
        guard lower.hasPrefix("list:") else { return nil }
        let rest = String(text.dropFirst(5)).trimmingCharacters(in: .whitespaces)
        let parts = rest.components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if parts.count > 1 { return (parts.map { empty + $0 }.joined(separator: "\n"), false) }
        return (rest + "\n" + empty, true)
    }

    enum ReturnKey: Equatable {
        case save
        case replace(text: String, caret: Int)
    }

    /// What Return does while editing. It adds the next box in a list, and saves otherwise.
    static func pressReturn(in text: String, caret: Int) -> ReturnKey {
        let whole = text as NSString
        let position = min(max(caret, 0), whole.length)
        var range = whole.lineRange(for: NSRange(location: position, length: 0))
        var line = whole.substring(with: range)
        if line.hasSuffix("\n") {
            line.removeLast()
            range.length -= 1
        }
        if let started = fromCapture(line.trimmingCharacters(in: .whitespaces)) {
            let result = whole.replacingCharacters(in: range, with: started.text)
            return .replace(text: result, caret: range.location + (started.text as NSString).length)
        }
        guard line.hasPrefix("☐") || line.hasPrefix("☑"), !content(line).isEmpty else { return .save }
        let next = "\n" + empty
        let result = whole.replacingCharacters(in: NSRange(location: position, length: 0), with: next)
        return .replace(text: result, caret: position + (next as NSString).length)
    }
}

struct Countdown: Codable, Equatable {
    var total: Double
    /// Set while running.
    var endsAt: Date?
    /// Seconds left while paused.
    var left: Double?
    var rang = false
    /// When the note was due before the timer started. Optional, so older files still open.
    var was: Date?

    func remaining(at now: Date) -> Double {
        max(0, endsAt.map { $0.timeIntervalSince(now) } ?? left ?? 0)
    }

    /// "timer 10m tea", "tea timer 10m", "timer 25". Just "timer" means 25 minutes.
    static func read(_ text: String) -> (text: String, seconds: Double)? {
        let lines = text.components(separatedBy: "\n")
        if lines.count == 1 { return readLine(text) }
        // In a longer note, a timer needs a line of its own.
        for (index, line) in lines.enumerated() {
            if let found = readLine(line), found.text == "Timer" {
                var rest = lines
                rest.remove(at: index)
                return (rest.joined(separator: "\n"), found.seconds)
            }
        }
        return nil
    }

    private static func readLine(_ raw: String) -> (text: String, seconds: Double)? {
        let line = raw.trimmingCharacters(in: .whitespaces)
        if line.lowercased() == "timer" { return ("Timer", 25 * 60) }
        let pattern = #"^(?:(.*?\S)\s+)?timer\s+(\d{1,3})(?:\s*(s|secs?|seconds?|m|mins?|minutes?|h|hrs?|hours?))?(?:\s+(.+))?$"#
        guard let found = When.match(pattern, line), let amount = Double(found[2] ?? ""), amount > 0 else { return nil }
        // "Egg timer 3 pack" is not a timer: without a unit, the number must come last.
        if found[3] == nil && found[4] != nil { return nil }
        let unit = found[3]?.lowercased() ?? "m"
        let seconds = amount * (unit.hasPrefix("s") ? 1 : unit.hasPrefix("h") ? 3600 : 60)
        let words = [found[1], found[4]].compactMap { $0 }.joined(separator: " ")
        return (words.isEmpty ? "Timer" : words, seconds)
    }
}

extension Item {
    mutating func startTimer(_ seconds: Double, now: Date) {
        let end = now.addingTimeInterval(seconds)
        countdown = Countdown(total: seconds, endsAt: end, was: countdown == nil ? dueAt : countdown?.was)
        dueAt = end
    }

    /// Removing a timer is not a way to put a note off: it goes back to when it was due.
    mutating func stopTimer(returnsAt date: Date) {
        guard let timer = countdown else { return }
        countdown = nil
        if !timer.rang { dueAt = timer.was ?? date }
    }

    mutating func pauseTimer(now: Date, returnsAt date: Date) {
        guard let left = countdown?.remaining(at: now) else { return }
        countdown?.left = left
        countdown?.endsAt = nil
        dueAt = date
    }

    mutating func resumeTimer(now: Date) {
        guard let timer = countdown else { return }
        let end = now.addingTimeInterval(timer.remaining(at: now))
        countdown?.endsAt = end
        countdown?.left = nil
        dueAt = end
    }

    /// Every web link in the note.
    var links: [URL] { Links.pieces(text).compactMap { $0.url } }

    /// The note with its links shortened.
    var displayText: String { Links.pieces(text).map { $0.text }.joined() }
}

enum Links {
    /// Splits a line into plain words and shortened links.
    static func pieces(_ line: String) -> [(text: String, url: URL?)] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return [(line, nil)]
        }
        var pieces: [(text: String, url: URL?)] = []
        var position = line.startIndex
        for found in detector.matches(in: line, range: NSRange(line.startIndex..., in: line)) {
            guard let url = found.url, ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
                  let range = Range(found.range, in: line) else { continue }
            if position < range.lowerBound { pieces.append((String(line[position..<range.lowerBound]), nil)) }
            pieces.append((short(url), url))
            position = range.upperBound
        }
        if position < line.endIndex { pieces.append((String(line[position...]), nil)) }
        return pieces
    }

    /// "https://www.acme.com/a/long/path/12345" becomes "acme.com/…/12345".
    static func short(_ url: URL) -> String {
        var host = url.host ?? url.absoluteString
        if host.hasPrefix("www.") { host = String(host.dropFirst(4)) }
        let path = url.path == "/" ? "" : url.path
        if path.count <= 12 && url.query == nil { return host + path }
        let last = url.lastPathComponent
        return last.isEmpty || last == "/" ? host + "/…" : host + "/…/" + String(last.suffix(8))
    }
}
