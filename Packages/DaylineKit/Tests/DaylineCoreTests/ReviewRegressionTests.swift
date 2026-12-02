import DaylineModels
import DaylineParsing
import DaylineRecurrence
import Foundation
import SwiftData
import Testing

@testable import DaylineCore

/// Regressions from the post-v1 deep-dive review.
struct ReviewRegressionTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    let dec1 = LocalDay("2026-12-01")!  // Tuesday

    /// C1: picking only a day for several tasks must not copy the first task's repeat onto the others.
    @Test func bulkDayChangeKeepsEachTasksOwnRepeat() {
        let weekly = ScheduleDraft(dueDay: LocalDay("2026-11-30")!, recurrence: .weekly(on: [.monday]))  // first
        let oneOff = ScheduleDraft(dueDay: LocalDay("2026-12-05")!)
        let monthly = ScheduleDraft(dueDay: LocalDay("2026-12-05")!, recurrence: .monthly(.dayOfMonth(5)))
        var edited = weekly
        edited.setDay(LocalDay("2026-12-09")!)  // Wednesday

        let a = edited.merged(into: weekly, editedFrom: weekly)
        #expect(a.recurrence == .weekly(on: [.wednesday]))  // the first task's own preset follows the day
        let b = edited.merged(into: oneOff, editedFrom: weekly)
        #expect(b.dueDay == LocalDay("2026-12-09"))
        #expect(b.recurrence == nil)
        let c = edited.merged(into: monthly, editedFrom: weekly)
        #expect(c.recurrence == .monthly(.dayOfMonth(9)))  // its own monthly preset, moved to the 9th
    }

    @Test func explicitRepeatEditsStillApplyToAll() {
        let first = ScheduleDraft(dueDay: dec1)
        let other = ScheduleDraft(dueDay: dec1.adding(days: 2))
        var edited = first
        edited.setRecurrence(.daily, today: dec1, calendar: calendar)
        #expect(edited.merged(into: other, editedFrom: first).recurrence == .daily)
    }

    /// M1: custom pattern edits keep "repeat from" and the end.
    @Test func customEditsKeepModeAndEnd() {
        var rule = RecurrenceRule.weekly(on: [.tuesday], every: 2)
        rule.mode = .fromCompletion
        rule.end = .count(5)
        for frequency in RecurrenceRule.Frequency.allCases {
            let changed = rule.with(frequency: frequency, interval: 3, anchor: dec1)
            #expect(changed.mode == .fromCompletion)
            #expect(changed.end == .count(5))
        }
    }

    /// M4: absurd intervals are bounded and date maths saturates instead of crashing.
    @Test func hugeIntervalsDoNotCrash() throws {
        #expect(RecurrenceRule(frequency: .yearly, interval: 9999).interval == RecurrenceRule.maxInterval)
        let decoded = try JSONDecoder().decode(
            RecurrenceRule.self, from: Data(#"{"frequency":"daily","interval":3000000}"#.utf8))
        #expect(decoded.interval == RecurrenceRule.maxInterval)

        let parsed = QuickAddParser.parse(
            "thing every 9999 years",
            context: ParserContext(now: Date(timeIntervalSince1970: 1_796_126_400), calendar: calendar))
        if let rule = parsed.recurrence { #expect(rule.interval <= RecurrenceRule.maxInterval) }

        // Many completions of a 999-year rule pile up to the end of the calendar without trapping.
        var day = dec1
        let rule = RecurrenceRule.yearly(month: 12, day: 1, every: 999)
        for _ in 0..<20 { day = RecurrenceEngine.advance(dueDay: day, rule: rule, today: dec1, calendar: calendar) }
        #expect(day.year <= 9999)
        #expect(LocalDay(ordinal: .max).year == 9999)
        #expect(LocalDay("9999-12-31")!.adding(months: 5).string == "9999-12-31")
        #expect(LocalDay("0001-01-01")!.adding(days: -10).string == "0001-01-01")
        let draft = ScheduleDraft(dueDay: LocalDay("9990-01-01")!, recurrence: .yearly(month: 1, day: 1, every: 999))
        #expect(draft.upcomingOccurrences(calendar: calendar).count <= 3)
    }
}

/// M6: the app never creates the same-named siblings that DedupeService would merge away.
@MainActor
struct UniqueNameTests {
    @Test func duplicatesAndNewListsGetFreeNames() throws {
        let f = try Fixture()
        let packing = try f.organization.createList(name: "Packing")
        let first = try f.organization.duplicate(packing, tasks: f.tasks)
        let second = try f.organization.duplicate(packing, tasks: f.tasks)
        #expect(first.name == "Packing copy")
        #expect(second.name == "Packing copy 2")
        #expect(try f.organization.createList(name: "packing").name == "packing 2")

        let folder = try f.organization.createFolder(name: "Home")
        #expect(try f.organization.createFolder(name: "home").name == "home 2")
        // A same name in another folder is fine.
        #expect(try f.organization.createList(name: "Packing", folder: folder).name == "Packing")

        // Renaming onto a sibling's name, or moving next to one, also gets a free name.
        try f.organization.update(first) { $0.name = "Packing" }
        #expect(first.name == "Packing 3")  // "Packing" and "packing 2" are taken
        try f.organization.update(second) { $0.name = "Packing" }
        #expect(second.name == "Packing 4")
        try f.organization.move(second, to: folder)  // next to the folder's own "Packing"
        #expect(second.name == "Packing 4")
        let other = try f.organization.createList(name: "Packing 4")
        #expect(other.name == "Packing 4")  // free again at the top level once `second` moved

        let report = try DedupeService(context: f.context, now: { .now }).run()
        #expect(report.lists == 0)
        #expect(report.folders == 0)
    }
}

/// m3: typing saves once it pauses, not per keystroke.
@MainActor
struct DebouncedEditTests {
    @Test func editsCoalesceIntoOneSave() async throws {
        let f = try Fixture()
        let task = try f.tasks.create(title: "T")
        f.tasks.saveDelay = .milliseconds(50)
        var saves = 0
        let observer = NotificationCenter.default.addObserver(
            forName: ModelContext.didSave, object: f.context, queue: nil
        ) { _ in saves += 1 }
        defer { NotificationCenter.default.removeObserver(observer) }
        for text in ["N", "No", "Not", "Note"] { f.tasks.edit(task) { $0.notesMarkdown = text } }
        #expect(task.notesMarkdown == "Note")  // applied immediately
        #expect(saves == 0)
        for _ in 0..<40 where saves == 0 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(saves == 1)
        #expect(!f.context.hasChanges)
    }
}
