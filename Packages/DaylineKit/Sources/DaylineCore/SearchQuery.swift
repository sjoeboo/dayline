import DaylineModels
import DaylineParsing
import DaylineRecurrence
import Foundation

/// The search field's mini-language (D37). Plain words must all appear in the title or notes; tokens narrow further:
///
/// - `#list`, `@tag`: by name (normalized, prefix allowed: `#gro` finds Groceries).
/// - `!1` `!2` `!3` / `p3` `p2` `p1`: priority low/medium/high, as in quick add.
/// - `due:today`, `due:tomorrow`, `due:overdue`, `due:week` (today + 6 days), `due:none`.
/// - `is:done`, `is:open`, `is:repeating`.
///
/// Unknown `word:value` pairs are treated as plain words, so searching for "re:meeting" still works.
public struct SearchQuery: Equatable, Sendable {
    public enum Due: String, Sendable, CaseIterable { case today, tomorrow, overdue, week, none }

    public var words: [String] = []
    public var lists: [String] = []
    public var tags: [String] = []
    public var priority: Priority?
    public var due: Due?
    /// nil: either; true: completed only; false: open only.
    public var isDone: Bool?
    public var isRepeating = false

    public init(_ text: String) {
        for raw in text.split(whereSeparator: \.isWhitespace).map(String.init) {
            let lower = raw.lowercased()
            if lower.count > 1, lower.hasPrefix("#") {
                lists.append(NameNormalization.key(String(raw.dropFirst())))
            } else if lower.count > 1, lower.hasPrefix("@") {
                tags.append(NameNormalization.key(String(raw.dropFirst())))
            } else if let level = Self.priorities[lower] {
                priority = level
            } else if lower.hasPrefix("due:"), let due = Due(rawValue: String(lower.dropFirst(4))) {
                self.due = due
            } else if lower == "due:nodate" {
                due = Due.none
            } else if lower == "is:done" || lower == "is:completed" {
                isDone = true
            } else if lower == "is:open" {
                isDone = false
            } else if lower == "is:repeating" {
                isRepeating = true
            } else {
                words.append(raw)
            }
        }
    }

    private static let priorities: [String: Priority] = [
        "!1": .low, "!2": .medium, "!3": .high, "p3": .low, "p2": .medium, "p1": .high,
    ]

    public var isEmpty: Bool {
        words.isEmpty && lists.isEmpty && tags.isEmpty && priority == nil && due == nil && isDone == nil
            && !isRepeating
    }

    /// Whether completed tasks should be fetched for this search.
    public var wantsCompleted: Bool { isDone == true }

    public func matches(_ task: TodoTask, today: LocalDay) -> Bool {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
        for word in words
        where task.title.range(of: word, options: options) == nil
            && task.notesMarkdown.range(of: word, options: options) == nil
        {
            return false
        }
        if !lists.isEmpty {
            guard let name = task.list?.name else { return false }
            let key = NameNormalization.key(NameIcon.split(name).title)
            let full = NameNormalization.key(name)
            guard lists.allSatisfy({ key.hasPrefix($0) || full.hasPrefix($0) }) else { return false }
        }
        if !tags.isEmpty {
            let keys = (task.tags ?? []).map { NameNormalization.key($0.name) }
            guard tags.allSatisfy({ wanted in keys.contains { $0.hasPrefix(wanted) } }) else { return false }
        }
        if let priority, task.priorityLevel != priority { return false }
        if let isDone, task.isCompleted != isDone { return false }
        if isRepeating, !task.isRepeating { return false }
        if let due {
            let day = task.dueLocalDay
            switch due {
            case .today: if day != today { return false }
            case .tomorrow: if day != today.adding(days: 1) { return false }
            case .overdue: if !(day.map { $0 < today } ?? false) || task.isCompleted { return false }
            case .week: if !(day.map { $0 >= today && $0 <= today.adding(days: 6) } ?? false) { return false }
            case .none: if day != nil { return false }
            }
        }
        return true
    }
}
