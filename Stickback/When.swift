import Foundation

/// Reads a time from the end of a note: "invoice tomorrow 4pm", "call Sam in 20m".
/// Anything it does not understand stays in the note, untouched.
enum When {
    private static let fullDays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
    private static let shortDays = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
    private static let clock = #"(\d{1,2})(?::(\d{2}))?\s*(am|pm)?"#

    static func parse(_ raw: String, now: Date, calendar: Calendar = .current) -> (text: String, date: Date?) {
        let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // Longer notes keep every word: a time is only read from a single line.
        if line.contains("\n") { return (line, nil) }
        if let result = delay(line, now, calendar) { return result }
        if let result = day(line, now, calendar) { return result }
        if let (text, hour, minute) = time(line),
           let today = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now) {
            if today > now { return (text, today) }
            return (text, calendar.date(byAdding: .day, value: 1, to: today))
        }
        return (line, nil)
    }

    /// "in 20m", "in 2 hours", "in 3 days"
    private static func delay(_ line: String, _ now: Date, _ calendar: Calendar) -> (text: String, date: Date?)? {
        let pattern = #"^(.*?\S)\s+in\s+(\d{1,3})\s*(m|mins?|minutes?|h|hrs?|hours?|d|days?)$"#
        guard let found = match(pattern, line), let text = found[1],
              let amount = Int(found[2] ?? ""), amount > 0, let unit = found[3]?.lowercased() else { return nil }
        let component: Calendar.Component = unit.hasPrefix("m") ? .minute : unit.hasPrefix("h") ? .hour : .day
        return (text, calendar.date(byAdding: component, value: amount, to: now))
    }

    /// "tomorrow", "on friday", "thu 4pm", "at 5pm tomorrow"
    private static func day(_ line: String, _ now: Date, _ calendar: Calendar) -> (text: String, date: Date?)? {
        let names = (["today", "tonight", "tomorrow"] + fullDays + shortDays).joined(separator: "|")
        let pattern = #"^(.*?\S)\s+(?:(on|by|next)\s+)?("# + names + #")(?:\s+(?:at\s+)?"# + clock + ")?$"
        guard let found = match(pattern, line), var text = found[1], let name = found[3]?.lowercased() else { return nil }

        var hour = 10, minute = 0
        var hasTime = false
        if let digits = found[4] {
            guard let parsed = resolve(digits, found[5], found[6]) else { return nil }
            (hour, minute) = parsed
            hasTime = true
        } else if let earlier = time(text) {
            text = earlier.text
            (hour, minute) = (earlier.hour, earlier.minute)
            hasTime = true
        }

        // "Get some sun" is not a date. A short day name needs a time, or a word like "on".
        if shortDays.contains(name) && !hasTime && found[2] == nil { return nil }
        // "Finish the deck today" just means the next review.
        if name == "today" && !hasTime { return nil }
        if name == "tonight" {
            if !hasTime { hour = 20 } else if hour < 12 { hour += 12 }
        }

        var offset = name == "tomorrow" ? 1 : 0
        let weekday = fullDays.firstIndex(of: name) ?? shortDays.firstIndex(of: name)
        if let weekday = weekday {
            offset = (weekday + 1 - calendar.component(.weekday, from: now) + 7) % 7
        }
        guard let target = calendar.date(byAdding: .day, value: offset, to: now),
              let date = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: target) else { return nil }
        if date > now { return (text, date) }
        if weekday != nil { return (text, calendar.date(byAdding: .day, value: 7, to: date)) }
        return nil
    }

    /// "at 5", "5pm", "17:30". A bare number is never a time, so "Buy 5" stays as it is.
    private static func time(_ line: String) -> (text: String, hour: Int, minute: Int)? {
        guard let found = match(#"^(.*?\S)\s+(?:(at)\s+)?"# + clock + "$", line),
              let text = found[1], let digits = found[3],
              found[2] != nil || found[4] != nil || found[5] != nil,
              let parsed = resolve(digits, found[4], found[5]) else { return nil }
        return (text, parsed.0, parsed.1)
    }

    /// Without am or pm, 1 to 7 means the afternoon.
    private static func resolve(_ digits: String, _ minutes: String?, _ half: String?) -> (Int, Int)? {
        guard let hour = Int(digits), let minute = Int(minutes ?? "0"), minute < 60 else { return nil }
        if let half = half?.lowercased() {
            guard (1...12).contains(hour) else { return nil }
            return (hour % 12 + (half == "pm" ? 12 : 0), minute)
        }
        guard hour < 24 else { return nil }
        return ((1...7).contains(hour) ? hour + 12 : hour, minute)
    }

    static func match(_ pattern: String, _ line: String) -> [String?]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let found = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) else { return nil }
        return (0..<found.numberOfRanges).map { index in
            Range(found.range(at: index), in: line).map { String(line[$0]) }
        }
    }
}

struct TimeChoice: Equatable {
    var title: String
    var date: Date

    /// The quick times offered wherever a note's time can be changed.
    static func all(now: Date, calendar: Calendar = .current) -> [TimeChoice] {
        func at(_ hour: Int, days: Int) -> Date? {
            calendar.date(byAdding: .day, value: days, to: now).flatMap {
                calendar.date(bySettingHour: hour, minute: 0, second: 0, of: $0)
            }
        }
        var choices = [
            TimeChoice(title: "In 20 minutes", date: now.addingTimeInterval(20 * 60)),
            TimeChoice(title: "In 1 hour", date: now.addingTimeInterval(3600))
        ]
        if calendar.component(.hour, from: now) < 18, let evening = at(19, days: 0) {
            choices.append(TimeChoice(title: "This evening", date: evening))
        }
        if let tomorrow = at(10, days: 1) {
            choices.append(TimeChoice(title: "Tomorrow morning", date: tomorrow))
        }
        let toMonday = (2 - calendar.component(.weekday, from: now) + 7) % 7
        let days = toMonday == 0 ? 7 : toMonday
        if days > 1, let monday = at(10, days: days) {
            choices.append(TimeChoice(title: "Monday morning", date: monday))
        }
        return choices
    }
}
