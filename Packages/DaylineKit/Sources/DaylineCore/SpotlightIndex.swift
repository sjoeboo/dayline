import DaylineModels
import Foundation

/// What Spotlight holds for tasks and lists (App Intents `IndexedEntity`, PROJECT.md D45), so the app indexes only
/// what changed. The app keeps the last-indexed signatures; a new signature, or a missing one, is an update.
public enum SpotlightIndex {
    /// Bump to make the app drop and rebuild its index (e.g. when the indexed fields change).
    public static let version = 1

    /// Everything Spotlight shows or searches for a task. The list and tag *names* are in it, so renaming a list
    /// re-indexes its tasks even though their `updatedAt` didn't move.
    public static func signature(of task: TodoTask) -> String {
        [
            task.title,
            task.notesMarkdown,
            task.dueDay ?? "",
            task.dueMinute.map(String.init) ?? "",
            String(task.priority),
            task.isRepeating ? "r" : "",
            task.list?.name ?? "",
            task.orderedTags.map(\.name).joined(separator: ","),
        ].joined(separator: "\u{1F}")
    }

    public static func signature(of list: TaskList) -> String { list.name }
}

/// The difference between what was indexed and what should be.
public struct IndexDiff<Key: Hashable & Sendable>: Equatable, Sendable {
    /// New or changed: index these.
    public var upsert: Set<Key>
    /// Gone (deleted, completed, archived): remove these.
    public var remove: Set<Key>

    /// - Parameter refreshAll: Re-index every current key, changed or not (the day rolled over, so relative due
    ///   text like "Tomorrow" is stale).
    public init(old: [Key: String], new: [Key: String], refreshAll: Bool = false) {
        upsert = Set(new.compactMap { key, signature in refreshAll || old[key] != signature ? key : nil })
        remove = Set(old.keys).subtracting(new.keys)
    }

    public var isEmpty: Bool { upsert.isEmpty && remove.isEmpty }
}
