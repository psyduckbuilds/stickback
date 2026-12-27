import Foundation

// Checks for the rules in Core.swift. ./run.sh runs these before starting the app.

var failures = 0
func check(_ name: String, _ passed: Bool) {
    print((passed ? "  ok    " : "  FAIL  ") + name)
    if !passed { failures += 1 }
}

var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
}

// 21 December 2026 is a Monday, the 25th a Friday.
let schedule = Schedule()
check("morning note returns at 1 pm", schedule.nextReturn(from: at(21, 10), calendar: calendar) == at(21, 13))
check("12:50 note skips to 6 pm", schedule.nextReturn(from: at(21, 12, 50), calendar: calendar) == at(21, 18))
check("evening note returns tomorrow", schedule.nextReturn(from: at(21, 20), calendar: calendar) == at(22, 13))

var weekdays = Schedule()
weekdays.weekdaysOnly = true
check("weekdays only: Friday night to Monday", weekdays.nextReturn(from: at(25, 20), calendar: calendar) == at(28, 13))
check("weekdays only: looks back past weekend", weekdays.previous(atOrBefore: at(27, 12), calendar: calendar) == at(25, 18))

var item = Item(text: "Send the invoice", createdAt: at(21, 10), dueAt: at(21, 13))
item.move(to: at(21, 18), now: at(21, 11))
check("changing the time before it is due is free", item.dueAt == at(21, 18) && item.snoozeCount == 0)
item.move(to: at(21, 18, 20), now: at(21, 18))
check("any new time after it came back is a put-off", item.dueAt == at(21, 18, 20) && item.snoozeCount == 1)
check("one put-off is not a decision yet", !item.mustCommit)
item.move(to: at(22, 13), now: at(21, 19))
check("twice needs a decision", item.snoozeCount == 2 && item.mustCommit)
item.move(to: at(23, 9), now: at(22, 13))
check("a date can still be set, with no more folds", item.dueAt == at(23, 9) && item.snoozeCount == 2)

let waiting = Item(text: "Reply to Sam", createdAt: at(21, 10), dueAt: at(21, 13))
func prompts(_ items: [Item], now: Date, last: Date) -> Bool {
    Rules.shouldPrompt(items, now: now, lastPromptedAt: last, schedule: schedule, calendar: calendar)
}
check("quiet before it is due", !prompts([waiting], now: at(21, 12, 59), last: .distantPast))
check("prompts when due", prompts([waiting], now: at(21, 13), last: .distantPast))
check("does not repeat straight away", !prompts([waiting], now: at(21, 13, 5), last: at(21, 13)))
check("ignored item returns at next review", prompts([waiting], now: at(21, 18), last: at(21, 13)))
check("missed review shows after waking", prompts([waiting], now: at(22, 9), last: .distantPast))
var closed = waiting
closed.close(as: .done, at: at(21, 13))
check("finished item stays quiet", !prompts([closed], now: at(22, 13), last: .distantPast))

func reads(_ line: String, _ text: String, _ date: Date?) {
    let result = When.parse(line, now: at(21, 10), calendar: calendar)
    check("reads \"\(line)\"", result.text == text && result.date == date)
}
reads("Send invoice tomorrow 4pm", "Send invoice", at(22, 16))
reads("Call Sam in 20m", "Call Sam", at(21, 10, 20))
reads("Renew domain on friday", "Renew domain", at(25, 10))
reads("Ship notes thu 16:30", "Ship notes", at(24, 16, 30))
reads("Standup notes at 5", "Standup notes", at(21, 17))
reads("Pay rent 9am", "Pay rent", at(22, 9))
reads("Call at 5pm tomorrow", "Call", at(22, 17))
reads("Read tonight", "Read", at(21, 20))
reads("Buy 5", "Buy 5", nil)
reads("Get some sun", "Get some sun", nil)
reads("Finish deck today", "Finish deck today", nil)
reads("tomorrow", "tomorrow", nil)

let linked = Item(text: "Reply https://acme.slack.com/archives/C1/p2", createdAt: at(21, 10), dueAt: at(21, 13))
check("finds the link", linked.links.first?.host == "acme.slack.com")
check("shortens a long link", linked.displayText == "Reply acme.slack.com/…/p2")
check("keeps a short link", Links.short(URL(string: "https://www.acme.com/docs")!) == "acme.com/docs")
check("no link in plain text", waiting.links.isEmpty && waiting.displayText == "Reply to Sam")
check("quick times on a Monday morning", TimeChoice.all(now: at(21, 10), calendar: calendar).map { $0.date }
    == [at(21, 10, 20), at(21, 11), at(21, 19), at(22, 10), at(28, 10)])
check("no evening choice at night, no repeat of Monday", TimeChoice.all(now: at(27, 21), calendar: calendar).map { $0.date }
    == [at(27, 21, 20), at(27, 22), at(28, 10)])

let list = Checklist.fromCapture("list: milk, eggs")
check("list: milk, eggs makes a checklist", list?.text == "☐ milk\n☐ eggs" && list?.needsItems == false)
check("list alone asks for items", Checklist.fromCapture("list")?.needsItems == true)
check("ordinary words are not a list", Checklist.fromCapture("list the bugs") == nil)
check("typed boxes become boxes", Checklist.normalize("[ ] a\n- [x] b") == "☐ a\n☑ b")
check("ticking a box", Checklist.toggle("☐ a\n☐ b", line: 1) == "☐ a\n☑ b")
check("empty boxes are dropped", Checklist.clean("☐ a\n☐ ") == "☐ a")
check("Return adds a box", Checklist.pressReturn(in: "☐ a", caret: 3) == .replace(text: "☐ a\n☐ ", caret: 6))
check("Return on an empty box saves", Checklist.pressReturn(in: "☐ a\n☐ ", caret: 6) == .save)
check("Return saves plain text", Checklist.pressReturn(in: "Call Sam", caret: 8) == .save)
check("Return after list starts one", Checklist.pressReturn(in: "list", caret: 4) == .replace(text: "☐ ", caret: 2))
check("a list keeps its times", When.parse("☐ a\n☐ b at 5pm", now: at(21, 10), calendar: calendar).date == nil)

func times(_ line: String, _ text: String?, _ seconds: Double?) {
    let result = Countdown.read(line)
    check("timer: \"\(line)\"", result?.text == text && result?.seconds == seconds)
}
times("timer", "Timer", 1500)
times("timer 10m", "Timer", 600)
times("timer 5", "Timer", 300)
times("tea timer 90s", "tea", 90)
times("timer 1h deep work", "deep work", 3600)
times("egg timer 3 pack", nil, nil)
times("buy a timer", nil, nil)

var timed = Item(text: "Tea", createdAt: at(21, 10), dueAt: at(21, 13))
timed.startTimer(600, now: at(21, 10))
check("a timer returns the note when it ends", timed.dueAt == at(21, 10, 10))
timed.pauseTimer(now: at(21, 10, 4), returnsAt: at(21, 13))
check("pausing keeps the time left", timed.countdown?.remaining(at: at(21, 11)) == 360 && timed.dueAt == at(21, 13))
timed.resumeTimer(now: at(21, 11))
check("resuming carries on", timed.dueAt == at(21, 11, 6))
timed.move(to: at(22, 10), now: at(21, 11))
check("choosing a time removes the timer", timed.countdown == nil && timed.snoozeCount == 0)

var working = Item(text: "Cancel the gym", createdAt: at(21, 10), dueAt: at(21, 13), snoozeCount: 1)
working.startTimer(600, now: at(21, 13))
var dodged = working
dodged.move(to: at(22, 10), now: at(21, 13, 5))
check("a timer does not hide a put-off", dodged.snoozeCount == 2)
var stopped = working
stopped.stopTimer(returnsAt: at(21, 18))
check("removing a timer leaves the note waiting", stopped.countdown == nil && stopped.dueAt == at(21, 13))
working.countdown?.rang = true
working.startTimer(300, now: at(21, 13, 10))
check("five more minutes remembers when it was due", working.countdown?.was == at(21, 13))
var tea = Item(text: "Tea", createdAt: at(21, 10), dueAt: at(21, 13))
tea.startTimer(180, now: at(21, 10))
tea.stopTimer(returnsAt: at(21, 18))
check("removing a timer early keeps the review", tea.dueAt == at(21, 13))

var first = Item(text: "A", createdAt: at(21, 10), dueAt: at(21, 13))
first.group = "Group 1"
check("finds a free group name", Groups.freeName([first, waiting]) == "Group 2")
check("swiping past the end wraps", Groups.step(from: 2, by: 1, count: 3) == 0 && Groups.step(from: 0, by: -1, count: 3) == 2)

let old = """
{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","text":"Old note","createdAt":0,"dueAt":60,"snoozeCount":1,"status":"open"}
"""
let opened = try? JSONDecoder().decode(Item.self, from: Data(old.utf8))
check("opens notes saved by older versions", opened?.text == "Old note" && opened?.isPinned == false)
let oldTimer = """
{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","text":"Tea","createdAt":0,"dueAt":60,"snoozeCount":2,"status":"dropped","countdown":{"total":60,"left":30,"rang":false}}
"""
let openedTimer = try? JSONDecoder().decode(Item.self, from: Data(oldTimer.utf8))
check("opens timers and dropped notes from older versions", openedTimer?.countdown?.left == 30 && openedTimer?.status == .dropped)

print(failures == 0 ? "All checks passed." : "\(failures) check(s) failed.")
exit(failures == 0 ? 0 : 1)
