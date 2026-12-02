import DaylineModels
import DaylineRecurrence
import Foundation
import SwiftData

/// Sample content for SwiftUI previews: emoji folders, colored lists, tags, and tasks with dates, priorities and
/// subtasks, dated relative to the given `now`.
@MainActor
public enum PreviewData {
    /// An in-memory container seeded with sample data.
    public static func container(now: Date, calendar: Calendar) throws -> ModelContainer {
        let container = try ModelContainerFactory.inMemory()
        try seed(container.mainContext, now: now, calendar: calendar)
        return container
    }

    public static func seed(_ context: ModelContext, now: Date, calendar: Calendar) throws {
        let organization = OrganizationRepository(context: context, now: { now })
        let tasks = TaskRepository(
            context: context, now: { now }, recurrence: ScheduleRecurrenceAdvancer(calendar: calendar))
        let today = LogicalDay.today(now: now, calendar: calendar)

        let home = try organization.createFolder(name: "🏠 Home", colorHex: DaylinePalette.orange.key)
        let work = try organization.createFolder(name: "💼 Work", colorHex: DaylinePalette.blue.key)
        let errands = try organization.createList(
            name: "Errands", folder: home, colorHex: DaylinePalette.green.key, symbolName: "cart")
        let chores = try organization.createList(name: "🧹 Chores", folder: home, colorHex: DaylinePalette.teal.key)
        let projects = try organization.createList(
            name: "Projects", folder: work, colorHex: DaylinePalette.indigo.key, symbolName: "hammer")
        let reading = try organization.createList(name: "📚 Reading", colorHex: DaylinePalette.purple.key)
        let shopping = try organization.createList(
            name: "🛒 Groceries", folder: home, colorHex: DaylinePalette.yellow.key, kind: .checklist)

        let urgent = try organization.tag(named: "urgent", colorHex: DaylinePalette.red.key)
        let party = try organization.tag(named: "🎉")
        let workTag = try organization.tag(named: "work", colorHex: DaylinePalette.blue.key)

        try tasks.create(title: "Process inbox")
        try tasks.create(title: "Call the dentist", dueDay: today, priority: .medium)
        try tasks.create(
            title: "Pay rent", list: chores, dueDay: today.adding(days: -2), priority: .high, tags: [urgent])
        let groceries = try tasks.create(
            title: "Groceries", list: errands, dueDay: today, dueTime: TimeOfDay(hour: 17, minute: 30),
            durationMinutes: 45)
        for item in ["Milk", "Eggs", "Coffee beans"] { try tasks.addSubtask(item, to: groceries) }
        try tasks.setSubtask(groceries.orderedSubtasks[0], completed: true)
        try tasks.create(
            title: "Standup", list: projects, dueDay: today.adding(days: 1), dueTime: TimeOfDay(hour: 9, minute: 30),
            durationMinutes: 15, tags: [workTag], recurrence: .everyWeekday)
        let launch = try tasks.create(
            title: "Ship v1 beta", list: projects, dueDay: today.adding(days: 5), priority: .high,
            tags: [workTag, urgent], notesMarkdown: "- [ ] TestFlight\n- [ ] Release notes")
        for step in ["Freeze features", "QA pass"] { try tasks.addSubtask(step, to: launch) }
        try tasks.create(
            title: "Plan birthday party 🎂", dueDay: today.adding(days: 10), tags: [party],
            recurrence: .yearly(month: today.adding(days: 10).month, day: today.adding(days: 10).day))
        try tasks.create(title: "Finish the novel", list: reading, priority: .low)
        try tasks.create(
            title: "Write the release notes", list: projects, dueDay: today, dueTime: TimeOfDay(hour: 10, minute: 0),
            durationMinutes: 90, tags: [workTag])
        try tasks.create(
            title: "Gym", dueDay: today, dueTime: TimeOfDay(hour: 7, minute: 0), durationMinutes: 60,
            recurrence: .daily)
        try tasks.create(title: "Book flights for spring", priority: .medium)
        for item in ["Avocados", "Oat milk", "Sourdough", "Lemons", "Basil", "Parmesan"] {
            try tasks.create(title: item, list: shopping)
        }
        for item in (shopping.tasks ?? []).filter({ ["Lemons", "Basil"].contains($0.title) }) {
            try tasks.complete(item)
        }
        let done = try tasks.create(title: "Water plants", list: chores, dueDay: today.adding(days: -1))
        try tasks.complete(done)
        // Two weeks of history for the Completed stats (D36): a few completions a day, skipping the odd day.
        let history = ["Gym", "Standup", "Inbox zero", "Water plants", "Read 20 pages", "Laundry"]
        for daysAgo in 1...13 where daysAgo % 6 != 0 {
            for index in 0..<(1 + (daysAgo * 7) % 4) {
                let title = history[(daysAgo + index) % history.count]
                context.insert(
                    Completion(
                        taskID: nil, title: title, listID: nil,
                        completedAt: now.addingTimeInterval(-Double(daysAgo) * 86_400 + Double(index) * 3_600),
                        wasRepeating: index % 2 == 0))
            }
        }
        try context.save()
    }
}
