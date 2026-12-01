import DaylineCore
import DaylineModels
import DaylineRecurrence
import Foundation
import Observation
import SwiftData

/// The write layer for views: repositories wired to the main context, plus the few actions that combine state
/// and storage (new task, deep links, debug seeding).
@MainActor
@Observable
final class AppServices {
    @ObservationIgnored let tasks: TaskRepository
    @ObservationIgnored let organization: OrganizationRepository
    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let appState: AppState

    init(context: ModelContext, appState: AppState) {
        self.context = context
        self.appState = appState
        tasks = TaskRepository(
            context: context, now: Date.init,
            recurrence: ScheduleRecurrenceAdvancer(
                calendar: .autoupdatingCurrent, dayEndsAtHour: appState.dayEndsAtHour))
        organization = OrganizationRepository(context: context, now: Date.init)
    }

    /// Creates an untitled task where the current selection suggests and selects it.
    func newTask() {
        let placement = NewTaskPlacement.for(appState.selection, today: appState.today)
        do {
            let task = try tasks.create(
                title: String(localized: "New Task"),
                list: placement.listID.flatMap(list(withID:)),
                dueDay: placement.dueDay,
                tags: placement.tagID.flatMap(tag(withID:)).map { [$0] } ?? [])
            appState.selectedTaskID = task.id
        } catch {
            assertionFailure("Could not create task: \(error)")
        }
    }

    func open(_ link: DeepLink) {
        switch link {
        case .today:
            appState.selection = .smart(.today)
            appState.selectedTaskID = nil
        case .list(let id):
            guard list(withID: id) != nil else { return }
            appState.selection = .list(id)
            appState.selectedTaskID = nil
        case .task(let id):
            guard let task = task(withID: id) else { return }
            appState.selection = task.list.map { .list($0.id) } ?? .smart(task.isCompleted ? .completed : .inbox)
            appState.selectedTaskID = id
        }
    }

    func list(withID id: UUID) -> TaskList? {
        try? context.fetch(FetchDescriptor<TaskList>(predicate: #Predicate { $0.id == id })).first
    }

    func tag(withID id: UUID) -> Tag? {
        try? context.fetch(FetchDescriptor<Tag>(predicate: #Predicate { $0.id == id })).first
    }

    func task(withID id: UUID) -> TodoTask? {
        try? context.fetch(FetchDescriptor<TodoTask>(predicate: #Predicate { $0.id == id })).first
    }

    #if DEBUG
        func seedSampleData() {
            try? PreviewData.seed(context, now: Date(), calendar: .autoupdatingCurrent)
        }

        func eraseAllData() {
            appState.selectedTaskID = nil
            for model in [TodoTask.self, Subtask.self, TaskList.self, Folder.self, Tag.self]
                as [any PersistentModel.Type]
            {
                try? context.delete(model: model)
            }
            try? context.save()
        }
    #endif
}
