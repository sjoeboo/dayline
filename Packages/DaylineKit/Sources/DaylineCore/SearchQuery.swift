import DaylineModels
import DaylineParsing
import DaylineRecurrence

extension SearchQuery {
    public func matches(_ task: TodoTask, today: LocalDay) -> Bool {
        matches(
            Facts(
                title: task.title, notes: task.notesMarkdown, listName: task.list?.name,
                tagNames: (task.tags ?? []).map(\.name), priority: task.priorityLevel.rawValue,
                isCompleted: task.isCompleted, isRepeating: task.isRepeating, dueDay: task.dueLocalDay),
            today: today)
    }
}
