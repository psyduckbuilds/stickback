import Foundation

// The rules of the app. No UI in here, so Checks/main.swift can test it.

enum Status: String, Codable {
    case open, done, dropped
}

struct Item: Codable, Identifiable, Equatable {
    /// How many times an item can be put off before it needs an answer.
    static let freeSnoozes = 2

    var id = UUID()
    var text: String
    var createdAt: Date
    var dueAt: Date
    var snoozeCount = 0
    var status = Status.open
    var closedAt: Date?

    // Optional, so files saved before these existed still open.
    var pinned: Bool?
    var place: Place?
    var colorIndex: Int?
    var pattern: Int?
    /// Set once the note has been resized by hand. Otherwise it fits its words.
    var size: NoteSize?
    var countdown: Countdown?
    /// Notes with the same group name share one stack.
    var group: String?

    var isPinned: Bool { pinned ?? false }
    var mustCommit: Bool { snoozeCount >= Item.freeSnoozes }

    /// It came back and is still waiting, even while a timer runs on it.
    func hasReturned(by now: Date) -> Bool {
        dueAt <= now || (countdown?.was.map { $0 <= now } ?? false)
    }

    /// Any new time given to a note that came back counts as putting it off, up to twice.
    /// Changing the time before it is due does not.
    mutating func move(to date: Date, now: Date) {
        if hasReturned(by: now) && !mustCommit { snoozeCount += 1 }
        dueAt = date
        countdown = nil
    }

    mutating func close(as newStatus: Status, at now: Date) {
        status = newStatus
        closedAt = now
        countdown = nil
    }

    mutating func reopen(dueAt date: Date) {
        status = .open
        closedAt = nil
        dueAt = date
    }
}

/// Where a sticky note sits on the screen.
struct Place: Codable, Equatable {
    var x: Double
    var y: Double
}

struct NoteSize: Codable, Equatable {
    var width: Double
    var height: Double
}

struct Schedule: Codable, Equatable {
    /// Review times as minutes after midnight: 1 pm and 6 pm.
    var minutes = [13 * 60, 18 * 60]
    var weekdaysOnly = false

    private func slots(on day: Date, _ calendar: Calendar) -> [Date] {
        if weekdaysOnly && calendar.isDateInWeekend(day) { return [] }
        return minutes.sorted().compactMap {
            calendar.date(bySettingHour: $0 / 60, minute: $0 % 60, second: 0, of: day)
        }
    }

    func next(after date: Date, calendar: Calendar = .current) -> Date {
        for offset in 0...7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: date) else { continue }
            if let slot = slots(on: day, calendar).first(where: { $0 > date }) { return slot }
        }
        return date.addingTimeInterval(24 * 3600)
    }

    func previous(atOrBefore date: Date, calendar: Calendar = .current) -> Date {
        for offset in 0...7 {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: date) else { continue }
            if let slot = slots(on: day, calendar).last(where: { $0 <= date }) { return slot }
        }
        return .distantPast
    }

    /// Where a new or put-off item goes. Skips a review that is about to start,
    /// so something you just wrote does not bounce straight back.
    func nextReturn(from now: Date, calendar: Calendar = .current) -> Date {
        next(after: now.addingTimeInterval(30 * 60), calendar: calendar)
    }
}

enum Groups {
    static func names(_ items: [Item]) -> [String] {
        Array(Set(items.filter { $0.status == .open }.compactMap { $0.group })).sorted()
    }

    /// "Group 1", or the next number that is free.
    static func freeName(_ items: [Item]) -> String {
        let taken = Set(names(items))
        var number = 1
        while taken.contains("Group \(number)") { number += 1 }
        return "Group \(number)"
    }

    /// The position after a swipe. Going past either end wraps around.
    static func step(from index: Int, by change: Int, count: Int) -> Int {
        count == 0 ? 0 : ((index + change) % count + count) % count
    }
}

enum Rules {
    static func due(_ items: [Item], now: Date) -> [Item] {
        items.filter { $0.status == .open && $0.dueAt <= now }
            .sorted { $0.createdAt < $1.createdAt }
    }

    /// Prompt when something newly came due, or when a review time has passed
    /// and older items are still waiting. Ignored items therefore keep returning.
    static func shouldPrompt(_ items: [Item], now: Date, lastPromptedAt: Date,
                             schedule: Schedule, calendar: Calendar = .current) -> Bool {
        let waiting = due(items, now: now)
        if waiting.isEmpty { return false }
        if waiting.contains(where: { $0.dueAt > lastPromptedAt }) { return true }
        return schedule.previous(atOrBefore: now, calendar: calendar) > lastPromptedAt
    }
}
