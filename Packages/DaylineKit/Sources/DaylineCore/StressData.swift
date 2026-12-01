import DaylineModels
import DaylineRecurrence
import Foundation
import SwiftData

/// A large, deterministic data set for performance work (prompt 18): `lists` lists in 20 folders, `tasks` tasks
/// spread over them and the Inbox, about a third completed, dates within ±60 days of `today`, some timed, some
/// repeating, a few tags and subtasks. Inserted directly (not through the repositories) and saved in batches.
@MainActor
public enum StressData {
    public static func seed(
        _ context: ModelContext, tasks taskCount: Int = 10_000, lists listCount: Int = 300, today: LocalDay, now: Date
    ) throws {
        let folders = (0..<20).map { index in
            let folder = Folder(name: "Stress \(index + 1)", sortOrder: Double(1_000 + index), now: now)
            context.insert(folder)
            return folder
        }
        let tags = ["perf", "deep", "quick", "waiting", "home"].enumerated().map { index, name in
            let tag = Tag(name: "\(name)-stress", sortOrder: Double(1_000 + index))
            context.insert(tag)
            return tag
        }
        let lists = (0..<listCount).map { index in
            let list = TaskList(
                name: "List \(index + 1)", colorHex: DaylinePalette.allCases[index % DaylinePalette.allCases.count].key,
                folder: folders[index % folders.count], sortOrder: Double(index), now: now)
            context.insert(list)
            return list
        }
        var generator = SplitMix(seed: 42)
        for index in 0..<taskCount {
            let list: TaskList? = index % 10 == 0 ? nil : lists[Int(generator.next() % UInt64(lists.count))]
            let task = TodoTask(title: "Stress task \(index + 1)", list: list, sortOrder: Double(index), now: now)
            context.insert(task)
            task.priority = Int(generator.next() % 4)
            if generator.next() % 4 != 0 {
                task.dueLocalDay = today.adding(days: Int(generator.next() % 121) - 60)
                if generator.next() % 3 == 0 { task.dueMinute = Int(generator.next() % 48) * 30 }
            }
            if index % 25 == 0, let day = task.dueLocalDay {
                task.recurrenceRule = RecurrenceRule.weekly(on: [Weekday(day)])
            }
            if generator.next() % 3 == 0 {
                task.isCompleted = true
                task.completedAt = now.addingTimeInterval(-Double(generator.next() % 5_000_000))
            }
            if index % 7 == 0 { task.tags = [tags[index % tags.count]] }
            if index % 20 == 0 {
                task.subtasks = (0..<3).map { number in
                    let subtask = Subtask(title: "Step \(number + 1)", sortOrder: Double(number))
                    context.insert(subtask)
                    return subtask
                }
            }
            if index % 1_000 == 999 { try context.save() }
        }
        try context.save()
    }
}

/// Small deterministic PRNG so the data set is the same every run.
struct SplitMix {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
