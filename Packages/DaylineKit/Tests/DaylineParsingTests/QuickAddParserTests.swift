import DaylineRecurrence
import Foundation
import Testing

@testable import DaylineParsing

/// One row of the parser table. Every field is checked: nil/empty means "must be absent".
struct ParseCase: Sendable, CustomTestStringConvertible {
    var input: String
    var title: String
    var due: String? = nil
    var time: String? = nil
    var duration: Int? = nil
    var rule: RecurrenceRule? = nil
    var list: String? = nil
    var tags: [String] = []
    var priority: ParsedPriority? = nil
    var now: String = baseNow
    var locale: String = "en_US"
    var weekStart: Weekday = .sunday

    var testDescription: String { input }
}

private let mwf: Set<Weekday> = [.monday, .wednesday, .friday]

struct QuickAddParserTests {
    static func rule(
        _ frequency: RecurrenceRule.Frequency, every interval: Int, weekdays: Set<Weekday>? = nil,
        mode: RecurrenceRule.Mode
    ) -> RecurrenceRule {
        var rule = RecurrenceRule(frequency: frequency, interval: interval, weekdays: weekdays)
        rule.mode = mode
        return rule
    }

    static func ended(_ rule: RecurrenceRule, _ end: RecurrenceRule.End) -> RecurrenceRule {
        var rule = rule
        rule.end = end
        return rule
    }

    static let specExamples: [ParseCase] = [
        ParseCase(input: "make coffee 6am tomorrow", title: "make coffee", due: "2026-12-02", time: "06:00"),
        ParseCase(
            input: "pay rent every month on the 1st #Home !3", title: "pay rent", due: "2026-12-01",
            rule: .monthly(.dayOfMonth(1)), list: "Home", priority: .high),
        ParseCase(
            input: "standup every weekday 9:30 for 15m @work", title: "standup", due: "2026-12-01", time: "09:30",
            duration: 15, rule: .everyWeekday, tags: ["work"]),
        ParseCase(
            input: "gym every mon, wed, fri 7pm", title: "gym", due: "2026-12-02", time: "19:00",
            rule: .weekly(on: mwf)),
        ParseCase(
            input: "water plants every other week", title: "water plants", due: "2026-12-01",
            rule: .weekly(on: [.tuesday], every: 2)),
        // Repeat after completion, and end conditions (D35).
        ParseCase(
            input: "water ferns every! 3 days", title: "water ferns", due: "2026-12-01",
            rule: Self.rule(.daily, every: 3, mode: .fromCompletion)),
        ParseCase(
            input: "haircut every! 6 weeks", title: "haircut", due: "2026-12-01",
            rule: Self.rule(.weekly, every: 6, weekdays: [.tuesday], mode: .fromCompletion)),
        ParseCase(
            input: "standup every weekday until dec 31", title: "standup", due: "2026-12-01",
            rule: Self.ended(.everyWeekday, .until(LocalDay(year: 2026, month: 12, day: 31)!))),
        ParseCase(
            input: "antibiotics every day for 10 times", title: "antibiotics", due: "2026-12-01",
            rule: Self.ended(.daily, .count(10))),
        ParseCase(
            input: "stretch daily 5 times", title: "stretch", due: "2026-12-01", rule: Self.ended(.daily, .count(5))),
        ParseCase(input: "call mom next sunday", title: "call mom", due: "2026-12-06"),
        ParseCase(input: "renew passport in 3 weeks", title: "renew passport", due: "2026-12-22"),
        ParseCase(
            input: "birthday dec 12 every year @🎉", title: "birthday", due: "2026-12-12",
            rule: .yearly(month: 12, day: 12), tags: ["🎉"]),
        ParseCase(input: "review 🍕 menu", title: "review 🍕 menu"),
    ]

    static let relative: [ParseCase] = [
        ParseCase(input: "call bank today", title: "call bank", due: "2026-12-01"),
        ParseCase(input: "party tonight", title: "party", due: "2026-12-01", time: "19:00"),
        ParseCase(input: "dentist tomorrow", title: "dentist", due: "2026-12-02"),
        ParseCase(input: "dentist tmr", title: "dentist", due: "2026-12-02"),
        ParseCase(input: "dentist tmrw", title: "dentist", due: "2026-12-02"),
        ParseCase(input: "pay yesterday", title: "pay yesterday"),
        ParseCase(input: "plan next week", title: "plan", due: "2026-12-06"),
        ParseCase(input: "plan next week", title: "plan", due: "2026-12-07", weekStart: .monday),
        ParseCase(input: "budget next month", title: "budget", due: "2027-01-01"),
        ParseCase(input: "taxes next year", title: "taxes", due: "2027-01-01"),
        ParseCase(input: "follow up in 2 days", title: "follow up", due: "2026-12-03"),
        ParseCase(input: "follow up in a week", title: "follow up", due: "2026-12-08"),
        ParseCase(input: "dentist in 3 months", title: "dentist", due: "2027-03-01"),
        ParseCase(input: "check in two weeks", title: "check", due: "2026-12-15"),
        ParseCase(input: "renew in 1 year", title: "renew", due: "2027-12-01"),
        ParseCase(input: "hike this weekend", title: "hike", due: "2026-12-05"),
        ParseCase(input: "call mom sunday", title: "call mom", due: "2026-12-06"),
        ParseCase(input: "report tuesday", title: "report", due: "2026-12-01"),
        ParseCase(input: "report next tuesday", title: "report", due: "2026-12-08"),
        ParseCase(input: "meet on fri", title: "meet", due: "2026-12-04"),
        ParseCase(input: "sun cream", title: "sun cream"),
        ParseCase(input: "sat exam prep", title: "sat exam prep"),
        ParseCase(input: "drinks this friday", title: "drinks", due: "2026-12-04"),
        ParseCase(input: "finish report by thursday", title: "finish report", due: "2026-12-03"),
        ParseCase(input: "submit form due friday", title: "submit form", due: "2026-12-04"),
        ParseCase(input: "submit form due on monday", title: "submit form", due: "2026-12-07"),
        ParseCase(input: "Monday meeting notes", title: "meeting notes", due: "2026-12-07"),
    ]

    static let absolute: [ParseCase] = [
        ParseCase(input: "dentist dec 12", title: "dentist", due: "2026-12-12"),
        ParseCase(input: "dentist 12 dec", title: "dentist", due: "2026-12-12"),
        ParseCase(input: "dentist december 12th", title: "dentist", due: "2026-12-12"),
        ParseCase(input: "dentist 12th of december", title: "dentist", due: "2026-12-12"),
        ParseCase(input: "dentist on dec 12", title: "dentist", due: "2026-12-12"),
        ParseCase(input: "conference dec 12 2027", title: "conference", due: "2027-12-12"),
        ParseCase(input: "conference dec 12, 2027", title: "conference", due: "2027-12-12"),
        ParseCase(input: "vote nov 3", title: "vote", due: "2027-11-03"),
        ParseCase(input: "party 12/24", title: "party", due: "2026-12-24"),
        ParseCase(input: "party 24/12", title: "party", due: "2026-12-24", locale: "en_GB"),
        ParseCase(input: "pay 1/2", title: "pay", due: "2027-01-02"),
        ParseCase(input: "pay 1/2", title: "pay", due: "2027-02-01", locale: "en_GB"),
        ParseCase(input: "party 12/24/2027", title: "party", due: "2027-12-24"),
        ParseCase(input: "pay 1/2/27", title: "pay", due: "2027-01-02"),
        ParseCase(input: "launch 2026-12-12", title: "launch", due: "2026-12-12"),
        ParseCase(input: "pay on the 15th", title: "pay", due: "2026-12-15"),
        ParseCase(input: "renew the 1st", title: "renew", due: "2026-12-01"),
        ParseCase(input: "close books the 31st", title: "close books", due: "2026-12-31"),
        ParseCase(input: "leap day feb 29", title: "leap day", due: "2028-02-29"),
        ParseCase(input: "invoice 2/30", title: "invoice 2/30"),
        ParseCase(input: "may need milk", title: "may need milk"),
        ParseCase(input: "trip may 5", title: "trip", due: "2027-05-05"),
        ParseCase(input: "trip 5th may", title: "trip", due: "2027-05-05"),
        ParseCase(input: "dentist the 12th of december", title: "dentist", due: "2026-12-12"),
    ]

    static let times: [ParseCase] = [
        ParseCase(input: "call 6pm", title: "call", due: "2026-12-01", time: "18:00"),
        ParseCase(input: "call 6:30pm", title: "call", due: "2026-12-01", time: "18:30"),
        ParseCase(input: "call 18:00", title: "call", due: "2026-12-01", time: "18:00"),
        ParseCase(input: "call 8am", title: "call", due: "2026-12-02", time: "08:00"),
        ParseCase(input: "lunch at noon", title: "lunch", due: "2026-12-01", time: "12:00"),
        ParseCase(input: "lunch at midnight", title: "lunch", due: "2026-12-02", time: "00:00"),
        ParseCase(input: "call 6 pm", title: "call", due: "2026-12-01", time: "18:00"),
        ParseCase(input: "call 6 p.m.", title: "call", due: "2026-12-01", time: "18:00"),
        ParseCase(input: "call at 7", title: "call at 7"),
        ParseCase(input: "dinner tomorrow at 7pm", title: "dinner", due: "2026-12-02", time: "19:00"),
        ParseCase(input: "run tomorrow morning", title: "run", due: "2026-12-02", time: "09:00"),
        ParseCase(input: "run tomorrow in the morning", title: "run", due: "2026-12-02", time: "09:00"),
        ParseCase(input: "review this afternoon", title: "review", due: "2026-12-01", time: "15:00"),
        ParseCase(input: "read in the evening", title: "read", due: "2026-12-01", time: "19:00"),
        ParseCase(input: "morning run", title: "morning run"),
        ParseCase(input: "evening walk", title: "evening walk"),
        ParseCase(input: "call 12am", title: "call", due: "2026-12-02", time: "00:00"),
        ParseCase(input: "call 12pm", title: "call", due: "2026-12-01", time: "12:00"),
        ParseCase(input: "call 25:00", title: "call 25:00"),
        ParseCase(input: "standup 9:30", title: "standup", due: "2026-12-02", time: "09:30"),
        ParseCase(input: "6AM coffee TOMORROW", title: "coffee", due: "2026-12-02", time: "06:00"),
        ParseCase(input: "call friday 4pm", title: "call", due: "2026-12-04", time: "16:00"),
        ParseCase(input: "call tonight at 9pm", title: "call", due: "2026-12-01", time: "21:00"),
    ]

    static let durations: [ParseCase] = [
        ParseCase(input: "meeting 3pm for 1h", title: "meeting", due: "2026-12-01", time: "15:00", duration: 60),
        ParseCase(input: "meeting 3pm for 1.5 hours", title: "meeting", due: "2026-12-01", time: "15:00", duration: 90),
        ParseCase(
            input: "meeting 3pm for 90 minutes", title: "meeting", due: "2026-12-01", time: "15:00", duration: 90),
        ParseCase(input: "meeting 3pm for an hour", title: "meeting", due: "2026-12-01", time: "15:00", duration: 60),
        ParseCase(input: "meeting 3pm for 1h30m", title: "meeting", due: "2026-12-01", time: "15:00", duration: 90),
        ParseCase(
            input: "meeting 3pm for 1 hour 30 minutes", title: "meeting", due: "2026-12-01", time: "15:00",
            duration: 90),
        ParseCase(
            input: "meeting 3pm for 1 hour and 15 minutes", title: "meeting", due: "2026-12-01", time: "15:00",
            duration: 75),
        ParseCase(input: "nap 2pm for half an hour", title: "nap", due: "2026-12-01", time: "14:00", duration: 30),
        ParseCase(input: "study for 2 hours", title: "study", duration: 120),
        ParseCase(input: "workshop 9-10am tomorrow", title: "workshop", due: "2026-12-02", time: "09:00", duration: 60),
        ParseCase(input: "workshop 9am-10:30am", title: "workshop", due: "2026-12-02", time: "09:00", duration: 90),
        ParseCase(input: "lunch 11-1pm", title: "lunch", due: "2026-12-01", time: "11:00", duration: 120),
        ParseCase(input: "class 2pm to 3pm", title: "class", due: "2026-12-01", time: "14:00", duration: 60),
        ParseCase(
            input: "class from 9 to 10am tomorrow", title: "class", due: "2026-12-02", time: "09:00", duration: 60),
        ParseCase(input: "read pages 2-3", title: "read pages 2-3"),
        ParseCase(input: "call 13:30–14:15", title: "call", due: "2026-12-01", time: "13:30", duration: 45),
        ParseCase(input: "keep it for good", title: "keep it for good"),
        ParseCase(
            input: "workshop 9 - 10am tomorrow", title: "workshop", due: "2026-12-02", time: "09:00", duration: 60),
    ]

    static let recurrences: [ParseCase] = [
        ParseCase(input: "stretch every day", title: "stretch", due: "2026-12-01", rule: .daily),
        ParseCase(input: "stretch daily", title: "stretch", due: "2026-12-01", rule: .daily),
        ParseCase(
            input: "clean every weekend", title: "clean", due: "2026-12-05", rule: .weekly(on: [.saturday, .sunday])),
        ParseCase(input: "clean every weekends", title: "clean", due: "2026-12-05", rule: .everyWeekend),
        ParseCase(
            input: "long run weekends 8am", title: "long run", due: "2026-12-05", time: "08:00", rule: .everyWeekend),
        ParseCase(input: "pancakes on weekends", title: "pancakes", due: "2026-12-05", rule: .everyWeekend),
        ParseCase(
            input: "standup weekdays 9:30", title: "standup", due: "2026-12-01", time: "09:30", rule: .everyWeekday),
        ParseCase(
            input: "commute on weekdays @work", title: "commute", due: "2026-12-01", rule: .everyWeekday, tags: ["work"]
        ),
        ParseCase(
            input: "yoga every other weekend", title: "yoga", due: "2026-12-05",
            rule: .weekly(on: Weekday.weekend, every: 2)),
        // A bare singular stays in the title; "this weekend" is still a date.
        ParseCase(input: "plan weekend trip", title: "plan weekend trip"),
        ParseCase(input: "plan trip this weekend", title: "plan trip", due: "2026-12-05"),
        // Weekend dates need a cue; "next weekend" skips the coming one.
        ParseCase(input: "paint fence on the weekend", title: "paint fence", due: "2026-12-05"),
        ParseCase(input: "paint fence on weekend", title: "paint fence", due: "2026-12-05"),
        ParseCase(input: "taxes by the weekend", title: "taxes", due: "2026-12-05"),
        ParseCase(input: "visit mom next weekend", title: "visit mom", due: "2026-12-12"),
        ParseCase(input: "plan the weekend", title: "plan the weekend"),
        // Weekday ranges repeat on every day in them, wrapping past the weekend.
        ParseCase(input: "gym mon-fri", title: "gym", due: "2026-12-01", rule: .everyWeekday),
        ParseCase(input: "gym M-F 7am", title: "gym", due: "2026-12-01", time: "07:00", rule: .everyWeekday),
        ParseCase(input: "gym monday through friday", title: "gym", due: "2026-12-01", rule: .everyWeekday),
        ParseCase(input: "gym mon – fri", title: "gym", due: "2026-12-01", rule: .everyWeekday),
        ParseCase(input: "gym every mon-fri", title: "gym", due: "2026-12-01", rule: .everyWeekday),
        ParseCase(
            input: "on call fri thru mon", title: "on call", due: "2026-12-04",
            rule: .weekly(on: [.friday, .saturday, .sunday, .monday])),
        ParseCase(
            input: "lab every other tue-thu", title: "lab", due: "2026-12-01",
            rule: .weekly(on: [.tuesday, .wednesday, .thursday], every: 2)),
        ParseCase(input: "x mon-mon", title: "x mon-mon"),
        ParseCase(input: "school monday to friday", title: "school", due: "2026-12-01", rule: .everyWeekday),
        ParseCase(
            input: "swim every tuesday until friday", title: "swim", due: "2026-12-01",
            rule: Self.ended(.weekly(on: [.tuesday]), .until(LocalDay("2026-12-04")!))),
        // A part of day right after a repeat is its time; elsewhere it stays in the title.
        ParseCase(
            input: "gym every weekday morning", title: "gym", due: "2026-12-01", time: "09:00", rule: .everyWeekday),
        ParseCase(input: "run weekends evening", title: "run", due: "2026-12-05", time: "19:00", rule: .everyWeekend),
        ParseCase(input: "morning pages daily", title: "morning pages", due: "2026-12-01", rule: .daily),
        ParseCase(input: "bins every mon", title: "bins", due: "2026-12-07", rule: .weekly(on: [.monday])),
        ParseCase(
            input: "gym every monday and thursday", title: "gym", due: "2026-12-03",
            rule: .weekly(on: [.monday, .thursday])),
        ParseCase(
            input: "gym every tue & thu", title: "gym", due: "2026-12-01", rule: .weekly(on: [.tuesday, .thursday])),
        ParseCase(input: "gym every mon wed fri", title: "gym", due: "2026-12-02", rule: .weekly(on: mwf)),
        ParseCase(
            input: "review every 2 weeks on tue", title: "review", due: "2026-12-01",
            rule: .weekly(on: [.tuesday], every: 2)),
        ParseCase(
            input: "payroll every other monday", title: "payroll", due: "2026-12-07",
            rule: .weekly(on: [.monday], every: 2)),
        ParseCase(
            input: "water every 3 days", title: "water", due: "2026-12-01",
            rule: RecurrenceRule(frequency: .daily, interval: 3)),
        ParseCase(
            input: "water every other day", title: "water", due: "2026-12-01",
            rule: RecurrenceRule(frequency: .daily, interval: 2)),
        ParseCase(
            input: "invoice every month on the 15th", title: "invoice", due: "2026-12-15",
            rule: .monthly(.dayOfMonth(15))),
        ParseCase(
            input: "backup every month on the last day", title: "backup", due: "2026-12-31",
            rule: .monthly(.dayOfMonth(31))),
        ParseCase(
            input: "book club every 2nd tuesday", title: "book club", due: "2026-12-08",
            rule: .monthly(.ordinalWeekday(ordinal: 2, weekday: .tuesday))),
        ParseCase(
            input: "drinks every last friday", title: "drinks", due: "2026-12-25",
            rule: .monthly(.ordinalWeekday(ordinal: -1, weekday: .friday))),
        ParseCase(
            input: "report every first monday of the month", title: "report", due: "2026-12-07",
            rule: .monthly(.ordinalWeekday(ordinal: 1, weekday: .monday))),
        ParseCase(input: "pay every 15th", title: "pay", due: "2026-12-15", rule: .monthly(.dayOfMonth(15))),
        ParseCase(input: "review every year", title: "review", due: "2026-12-01", rule: .yearly(month: 12, day: 1)),
        ParseCase(input: "gift every dec 12", title: "gift", due: "2026-12-12", rule: .yearly(month: 12, day: 12)),
        ParseCase(input: "gift every 12 dec", title: "gift", due: "2026-12-12", rule: .yearly(month: 12, day: 12)),
        ParseCase(input: "sync weekly", title: "sync", due: "2026-12-01", rule: .weekly(on: [.tuesday])),
        ParseCase(input: "rent monthly", title: "rent", due: "2026-12-01", rule: .monthly(.dayOfMonth(1))),
        ParseCase(input: "audit yearly", title: "audit", due: "2026-12-01", rule: .yearly(month: 12, day: 1)),
        ParseCase(
            input: "tree annually on dec 25", title: "tree", due: "2026-12-25", rule: .yearly(month: 12, day: 25)),
        ParseCase(
            input: "club every month on the 2nd tuesday", title: "club", due: "2026-12-08",
            rule: .monthly(.ordinalWeekday(ordinal: 2, weekday: .tuesday))),
        ParseCase(
            input: "sync biweekly", title: "sync", due: "2026-12-01", rule: .weekly(on: [.tuesday], every: 2)),
        ParseCase(
            input: "filter every 3 months", title: "filter", due: "2026-12-01",
            rule: .monthly(.dayOfMonth(1), every: 3)),
        ParseCase(
            input: "1:1 every week on mon, thu", title: "1:1", due: "2026-12-03",
            rule: .weekly(on: [.monday, .thursday])),
        ParseCase(
            input: "standup every weekday at 9am", title: "standup", due: "2026-12-01", time: "09:00",
            rule: .everyWeekday),
        // The first matching day is the clamped Feb 28, 2027 (PROJECT.md §5.5), which then anchors the series.
        ParseCase(
            input: "leap party every 2 years on feb 29", title: "leap party", due: "2027-02-28",
            rule: .yearly(month: 2, day: 29, every: 2)),
        ParseCase(
            input: "pay bills dec 15 every month", title: "pay bills", due: "2026-12-15",
            rule: .monthly(.dayOfMonth(15))),
        ParseCase(
            input: "date night every friday 7pm @home", title: "date night", due: "2026-12-04", time: "19:00",
            rule: .weekly(on: [.friday]), tags: ["home"]),
        ParseCase(input: "Gym EVERY Monday", title: "Gym", due: "2026-12-07", rule: .weekly(on: [.monday])),
    ]

    static let symbols: [ParseCase] = [
        ParseCase(input: "plan trip #Travel", title: "plan trip", list: "Travel"),
        ParseCase(input: "#\"Side Projects\" plan launch", title: "plan launch", list: "Side Projects"),
        ParseCase(input: "plan launch #\u{201C}Side Projects\u{201D}", title: "plan launch", list: "Side Projects"),
        ParseCase(input: "email boss @work @urgent", title: "email boss", tags: ["work", "urgent"]),
        ParseCase(input: "email boss @work @work", title: "email boss", tags: ["work"]),
        ParseCase(input: "email foo@bar.com", title: "email foo@bar.com"),
        ParseCase(input: "buy `#2 pencils`", title: "buy #2 pencils"),
        ParseCase(input: "buy #2 pencils", title: "buy #2 pencils"),
        ParseCase(input: "read `next monday` notes", title: "read next monday notes"),
        ParseCase(
            input: "read \"tomorrow never dies\" tonight", title: "read \"tomorrow never dies\"", due: "2026-12-01",
            time: "19:00"),
        ParseCase(input: "fix bug !1", title: "fix bug", priority: .low),
        ParseCase(input: "fix bug !2", title: "fix bug", priority: .medium),
        ParseCase(input: "fix bug !3", title: "fix bug", priority: .high),
        ParseCase(input: "fix bug p1", title: "fix bug", priority: .high),
        ParseCase(input: "fix bug P2", title: "fix bug", priority: .medium),
        ParseCase(input: "fix bug p3", title: "fix bug", priority: .low),
        ParseCase(input: "fix bug !3 !1", title: "fix bug !3", priority: .low),
        ParseCase(input: "file #home #work", title: "file #home", list: "work"),
        ParseCase(input: "hello!", title: "hello!"),
        ParseCase(input: "@café meetup", title: "meetup", tags: ["café"]),
        ParseCase(input: "ship it @🚀 !3 #Work", title: "ship it", list: "Work", tags: ["🚀"], priority: .high),
        ParseCase(input: "#Home", title: "", list: "Home"),
    ]

    static let punctuationAndMixed: [ParseCase] = [
        ParseCase(input: "call mom monday or tuesday", title: "call mom monday or", due: "2026-12-01"),
        ParseCase(input: "trip (tomorrow)", title: "trip", due: "2026-12-02"),
        ParseCase(input: "buy milk, eggs tomorrow.", title: "buy milk, eggs.", due: "2026-12-02"),
        ParseCase(input: "Buy Milk Tomorrow!", title: "Buy Milk!", due: "2026-12-02"),
        ParseCase(
            input: "🎂 cake for mom tomorrow @🎉", title: "🎂 cake for mom", due: "2026-12-02", tags: ["🎉"]),
        ParseCase(input: "☕️ coffee 6am", title: "☕️ coffee", due: "2026-12-02", time: "06:00"),
        ParseCase(input: "  spaced   out   tomorrow  ", title: "spaced out", due: "2026-12-02"),
        ParseCase(input: "tomorrow, call mom", title: "call mom", due: "2026-12-02"),
        ParseCase(input: "", title: ""),
        ParseCase(input: "tomorrow", title: "", due: "2026-12-02"),
        ParseCase(
            input: "Dentist tomorrow 3pm for 45m #Health @kids !2", title: "Dentist", due: "2026-12-02",
            time: "15:00", duration: 45, list: "Health", tags: ["kids"], priority: .medium),
    ]

    static let yearBoundary: [ParseCase] = [
        ParseCase(input: "x tomorrow", title: "x", due: "2026-12-31", now: yearEndNow),
        ParseCase(input: "x in 2 days", title: "x", due: "2027-01-01", now: yearEndNow),
        ParseCase(input: "x next week", title: "x", due: "2027-01-03", now: yearEndNow),
        ParseCase(input: "x jan 2", title: "x", due: "2027-01-02", now: yearEndNow),
        ParseCase(input: "x every weekday", title: "x", due: "2026-12-30", rule: .everyWeekday, now: yearEndNow),
        ParseCase(input: "x next monday", title: "x", due: "2027-01-04", now: yearEndNow),
        ParseCase(input: "x dec 25", title: "x", due: "2027-12-25", now: yearEndNow),
        ParseCase(
            input: "x every month on the 31st", title: "x", due: "2026-12-31", rule: .monthly(.dayOfMonth(31)),
            now: yearEndNow),
        ParseCase(input: "x next month", title: "x", due: "2027-01-01", now: yearEndNow),
        ParseCase(input: "x this weekend", title: "x", due: "2027-01-02", now: yearEndNow),
        ParseCase(input: "x the 1st", title: "x", due: "2027-01-01", now: yearEndNow),
    ]

    static let dst: [ParseCase] = [
        ParseCase(input: "x tomorrow 9am", title: "x", due: "2026-03-08", time: "09:00", now: dstEveNow),
        ParseCase(input: "x 1am", title: "x", due: "2026-03-08", time: "01:00", now: dstEveNow),
        ParseCase(
            input: "x every sunday 2:30am", title: "x", due: "2026-03-08", time: "02:30",
            rule: .weekly(on: [.sunday]), now: dstEveNow),
        ParseCase(input: "x today", title: "x", due: "2026-03-07", now: dstNightNow),
        ParseCase(input: "x tomorrow", title: "x", due: "2026-03-08", now: dstNightNow),
        ParseCase(input: "x tonight", title: "x", due: "2026-03-07", time: "19:00", now: dstNightNow),
        ParseCase(input: "x 3am", title: "x", due: "2026-03-08", time: "03:00", now: dstNightNow),
        ParseCase(input: "x every day", title: "x", due: "2026-03-07", rule: .daily, now: dstNightNow),
    ]

    static let all =
        specExamples + relative + absolute + times + durations + recurrences + symbols + punctuationAndMixed
        + yearBoundary + dst

    @Test func tableHasAtLeast120Cases() {
        #expect(Self.all.count >= 120)
    }

    @Test(arguments: all)
    func parses(_ row: ParseCase) {
        let parsed = QuickAddParser.parse(
            row.input, context: context(row.now, locale: row.locale, weekStart: row.weekStart))
        #expect(parsed.title == row.title)
        #expect(parsed.dueDay?.string == row.due)
        #expect(parsed.dueMinute == row.time.map(minutes))
        #expect(parsed.durationMinutes == row.duration)
        #expect(parsed.recurrence == row.rule)
        #expect(parsed.listName == row.list)
        #expect(parsed.tagNames == row.tags)
        #expect(parsed.priority == row.priority)
    }

    /// Out-of-range numbers leave the words in the title instead of trapping (every keystroke and Todoist import
    /// parse).
    @Test(arguments: [
        "x for 1e400 hours", "x for nan min", "x for inf minutes", "x for 99999999999999999999 min",
        "call in 9999 years", "call in 8000 years",
    ])
    func outOfRangeNumbersDontTrap(_ input: String) {
        let parsed = QuickAddParser.parse(input, context: context(baseNow))
        #expect(parsed.durationMinutes == nil)
        #expect(parsed.dueDay == nil)
        #expect(parsed.title == input)
    }

    /// Every token's range maps exactly onto the source text, in order, without overlaps, and is gone from the title.
    @Test(arguments: all)
    func tokenRangesMapToTheSource(_ row: ParseCase) {
        let parsed = QuickAddParser.parse(
            row.input, context: context(row.now, locale: row.locale, weekStart: row.weekStart))
        var previousEnd = row.input.startIndex
        for token in parsed.tokens {
            #expect(token.range.lowerBound >= previousEnd, "tokens overlap or are out of order")
            previousEnd = token.range.upperBound
            let text = String(row.input[token.range])
            #expect(!text.isEmpty)
            #expect(text.trimmingWhitespace() == text, "token \(text.debugDescription) has edge whitespace")
            let utf16 = token.id.utf16Range
            let start = String.Index(utf16Offset: utf16.lowerBound, in: row.input)
            let end = String.Index(utf16Offset: utf16.upperBound, in: row.input)
            #expect(String(row.input[start..<end]) == text)
            #expect(token.id.kind == token.kind)
            #expect(!token.displayText.isEmpty)
        }
    }
}
