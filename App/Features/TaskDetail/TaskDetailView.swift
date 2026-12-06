import DaylineCore
import DaylineModels
import DaylineRecurrence
import SwiftData
import SwiftUI

/// Edits one task (PROJECT.md §5.2). Every change goes through `TaskRepository`, which stamps `updatedAt`.
struct TaskDetailView: View {
    let task: TodoTask

    @Environment(AppState.self) private var appState
    @Environment(AppServices.self) private var services
    @Query(sort: \Folder.sortOrder) private var folders: [Folder]
    @Query(filter: #Predicate<TaskList> { $0.folder == nil && !$0.isArchived }, sort: \TaskList.sortOrder)
    private var looseLists: [TaskList]

    @FocusState private var focus: DetailField?
    @State private var isPickingDate = false
    @State private var isConfirmingDelete = false

    var body: some View {
        Form {
            Section {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    CompletionCheckbox(isCompleted: task.isCompleted, priority: task.priorityLevel) {
                        services.toggleCompletion([task.id])
                    }
                    TextField("Title", text: typingBinding(\.title), prompt: Text("Title"), axis: .vertical)
                        .labelsHidden()
                        .font(.title3.weight(.semibold))
                        .focused($focus, equals: .title)
                }
            }
            .themedRowBackground()

            // Date first: it's the field that changes most. The chips cover the common moves without the picker.
            Section {
                Button {
                    isPickingDate = true
                } label: {
                    LabeledContent {
                        Text(dateSummary).foregroundStyle(task.dueDay == nil ? .secondary : .primary)
                    } label: {
                        Label("Date", systemImage: "calendar")
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .schedulePicker(isPresented: $isPickingDate, taskIDs: [task.id])
                QuickDateChips(task: task)
            }
            .themedRowBackground()

            Section {
                Picker("List", selection: listBinding) {
                    Label("Inbox", systemImage: "tray").tag(UUID?.none)
                    ForEach(folders) { folder in
                        Section(NameIcon.split(folder.name).title) {
                            ForEach(folder.visibleLists) { list in
                                Text(list.name).tag(UUID?.some(list.id))
                            }
                        }
                    }
                    ForEach(looseLists) { list in
                        Text(list.name).tag(UUID?.some(list.id))
                    }
                }
                LabeledContent("Priority") {
                    PriorityButtons(selection: binding(\.priorityLevel))
                }
                TagTokenField(task: task, focus: $focus)
            }
            .themedRowBackground()

            SubtaskEditor(task: task, focus: $focus)
                .themedRowBackground()

            NotesEditor(task: task, focus: $focus)
                .themedRowBackground()

            Section {
                Group {
                    LabeledContent("Created", value: task.createdAt.formatted(date: .abbreviated, time: .shortened))
                    LabeledContent("Updated", value: task.updatedAt.formatted(date: .abbreviated, time: .shortened))
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                Button("Delete Task", systemImage: "trash", role: .destructive) { isConfirmingDelete = true }
                    .foregroundStyle(Color.danger)
            }
            .themedRowBackground()
        }
        .formStyle(.grouped)
        .themedBackground()
        #if os(iOS)
            // The title field is the first thing on screen; repeating it in the bar above was noise.
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
        #else
            // The Mac window title and inspector still name the task.
            .navigationTitle(task.title)
        #endif
        .confirmationDialog("Delete “\(task.title)”?", isPresented: $isConfirmingDelete) {
            Button("Delete Task", role: .destructive) { services.delete([task.id]) }
        }
        .onAppear(perform: consumeFocusRequest)
        .onChange(of: appState.titleFocusRequest) { consumeFocusRequest() }
    }

    private func consumeFocusRequest() {
        guard appState.titleFocusRequest == task.id else { return }
        appState.titleFocusRequest = nil
        focus = .title
    }

    private var dateSummary: String {
        guard let summary = DueText.summary(for: task, today: appState.today, calendar: appState.calendar) else {
            return String(localized: "None")
        }
        guard let rule = task.recurrenceRule else { return summary }
        return summary + " · "
            + RecurrenceFormatter.summary(for: rule, anchor: task.dueLocalDay, calendar: appState.calendar)
    }

    /// For typed text: written through the repository's debounced `edit` (saved when typing pauses).
    private func typingBinding(_ keyPath: ReferenceWritableKeyPath<TodoTask, String>) -> Binding<String> {
        Binding(
            get: { task[keyPath: keyPath] },
            set: { value in services.tasks.edit(task) { $0[keyPath: keyPath] = value } }
        )
    }

    /// A binding that writes through the repository.
    private func binding<Value>(_ keyPath: ReferenceWritableKeyPath<TodoTask, Value>) -> Binding<Value> {
        Binding(
            get: { task[keyPath: keyPath] },
            set: { value in
                services.perform("Edit task") { try services.tasks.update(task) { $0[keyPath: keyPath] = value } }
            }
        )
    }

    private var listBinding: Binding<UUID?> {
        Binding(
            get: { task.list?.id },
            set: { id in services.move([task.id], toListWithID: id) })
    }
}

/// Focusable fields in the editor.
enum DetailField: Hashable {
    case title
    case subtask(UUID)
    case newSubtask
    case tag
    case notes
}

/// Today / Tomorrow / Next Week / No Date in one tap; the chip matching the task's date is filled. Times, repeats
/// and anything else stay in the full picker (the Date row above).
private struct QuickDateChips: View {
    let task: TodoTask
    @Environment(AppState.self) private var appState
    @Environment(AppServices.self) private var services

    var body: some View {
        let current = QuickSchedule.matching(
            task.dueLocalDay, today: appState.today, firstWeekday: appState.calendar.firstWeekday)
        // Text-only chips in a FlowLayout: four with icons overflowed an iPhone row, and large text sizes wrap.
        FlowLayout(spacing: 6) {
            ForEach(QuickSchedule.menuChoices) { choice in
                let isCurrent = choice == current
                Button {
                    services.schedule([task.id], choice)
                } label: {
                    Text(choice == .noDate ? String(localized: "None") : choice.title)
                        .font(.footnote.weight(isCurrent ? .semibold : .regular))
                        .fixedSize()
                }
                // Bordered, not the default style: several default buttons in one Form row all fire on a tap.
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
                .tint(isCurrent ? Color.accentColor : .secondary)
                .accessibilityAddTraits(isCurrent ? .isSelected : [])
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// None / Low / Medium / High as four buttons; the chosen one is filled in its priority colour, which a segmented
/// control can't do per segment. Each keeps its glyph, so the choice never relies on colour alone.
private struct PriorityButtons: View {
    @Binding var selection: Priority

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Priority.allCases, id: \.self) { priority in
                let isSelected = priority == selection
                Button {
                    selection = priority
                } label: {
                    Image(systemName: priority.symbolName)
                        .font(.footnote.weight(.bold))
                        .frame(width: 28, height: 16)
                }
                // Bordered, not the default style: several default buttons in one Form row all fire on a tap.
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.small)
                .tint(
                    isSelected ? (priority == .none ? Color.secondary : priority.color) : Color.secondary.opacity(0.4)
                )
                .foregroundStyle(
                    isSelected
                        ? AnyShapeStyle(priority == .none ? .primary : priority.color) : AnyShapeStyle(.secondary)
                )
                .accessibilityLabel(priority.label)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }
}
