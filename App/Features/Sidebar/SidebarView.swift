import DaylineCore
import DaylineModels
import DaylineRecurrence
import SwiftData
import SwiftUI

/// Smart lists → folders (collapsible) → lists without a folder → tags (PROJECT.md §5.1).
struct SidebarView: View {
    @Environment(AppState.self) private var appState
    @Environment(AppServices.self) private var services

    @Query(sort: \Folder.sortOrder) private var folders: [Folder]
    @Query(
        filter: #Predicate<TaskList> { $0.folder == nil && !$0.isArchived },
        sort: \TaskList.sortOrder
    ) private var looseLists: [TaskList]
    @Query(sort: \Tag.sortOrder) private var tags: [Tag]

    var body: some View {
        @Bindable var appState = appState
        List(selection: $appState.selection) {
            Section {
                ForEach(SmartList.allCases) { smart in
                    SmartListRow(smart: smart, today: appState.today)
                        .tag(SidebarSelection.smart(smart))
                }
            }
            if !folders.isEmpty {
                Section("Folders") {
                    ForEach(folders) { folder in
                        FolderRow(folder: folder)
                    }
                }
            }
            if !looseLists.isEmpty {
                Section("Lists") {
                    ForEach(looseLists) { list in
                        ListRow(list: list).tag(SidebarSelection.list(list.id))
                    }
                }
            }
            if !tags.isEmpty {
                Section("Tags") {
                    ForEach(tags) { tag in
                        TagRow(tag: tag).tag(SidebarSelection.tag(tag.id))
                    }
                }
            }
        }
        .navigationTitle("Dayline")
        #if os(macOS)
            .navigationSplitViewColumnWidth(min: 200, ideal: 230)
        #endif
        #if os(iOS)
            .toolbar {
                // Same spot as the task list's "+", so adding a task is one tap from anywhere.
                ToolbarItem(placement: .bottomBar) { Spacer() }
                ToolbarItem(placement: .bottomBar) {
                    Button("New Task", systemImage: "plus.circle.fill") {
                        appState.presentQuickAdd(placement: NewTaskPlacement())
                    }
                    .accessibilityHint("Adds to the Inbox")
                }
                #if DEBUG
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu("Debug", systemImage: "ladybug") {
                            Button("Seed Sample Data") { services.seedSampleData() }
                            Button("Erase All Data", role: .destructive) { services.eraseAllData() }
                        }
                    }
                #endif
            }
        #endif
    }
}

private struct SmartListRow: View {
    let smart: SmartList
    let today: LocalDay

    var body: some View {
        if smart.showsCount {
            CountedSmartListRow(smart: smart, today: today)
        } else {
            Label(smart.title, systemImage: smart.symbolName)
        }
    }
}

private struct CountedSmartListRow: View {
    let smart: SmartList
    @Query private var tasks: [TodoTask]

    init(smart: SmartList, today: LocalDay) {
        self.smart = smart
        _tasks = Query(TaskQueries.descriptor(for: .smart(smart), today: today))
    }

    var body: some View {
        Label(smart.title, systemImage: smart.symbolName)
            .badge(tasks.count)
    }
}

private struct FolderRow: View {
    let folder: Folder
    @Environment(AppServices.self) private var services

    var body: some View {
        DisclosureGroup(isExpanded: expanded) {
            ForEach(folder.visibleLists) { list in
                ListRow(list: list).tag(SidebarSelection.list(list.id))
            }
        } label: {
            Label {
                Text(NameIcon.split(folder.name).title)
            } icon: {
                NameIconView(name: folder.name, colorHex: folder.colorHex, fallbackSymbol: "folder")
            }
        }
    }

    /// Collapsing is a synced folder property, written through the repository.
    private var expanded: Binding<Bool> {
        Binding(
            get: { !folder.isCollapsed },
            set: { isExpanded in try? services.organization.update(folder) { $0.isCollapsed = !isExpanded } })
    }
}

struct ListRow: View {
    let list: TaskList

    var body: some View {
        Label {
            Text(NameIcon.split(list.name).title)
        } icon: {
            if let symbol = list.symbolName {
                Image(systemName: symbol).foregroundStyle(Color(hex: list.colorHex) ?? .accentColor)
            } else {
                NameIconView(name: list.name, colorHex: list.colorHex, fallbackSymbol: "list.bullet")
            }
        }
        .badge(list.openTaskCount)
    }
}

private struct TagRow: View {
    let tag: Tag

    var body: some View {
        Label {
            Text(tag.name)
        } icon: {
            Image(systemName: "tag").foregroundStyle(Color(hex: tag.colorHex) ?? .secondary)
        }
    }
}

/// A leading emoji in the name becomes the icon; otherwise a tinted SF Symbol.
private struct NameIconView: View {
    let name: String
    let colorHex: String?
    let fallbackSymbol: String

    var body: some View {
        if let emoji = NameIcon.split(name).emoji {
            Text(emoji)
        } else {
            Image(systemName: fallbackSymbol).foregroundStyle(Color(hex: colorHex) ?? .accentColor)
        }
    }
}
