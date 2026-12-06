import DaylineCore
import DaylineModels
import DaylineRecurrence
import SwiftData
import SwiftUI

/// Smart lists → folders (collapsible) → lists without a folder → tags → archived lists (PROJECT.md §5.1, §5.8).
///
/// Management: the add menu, context menus (edit, color, move, duplicate, archive, delete with a summary of what
/// happens), drag to reorder within a section, and dragging a list onto a folder (or into another folder's lists)
/// to move it. On iPhone, reordering uses Edit mode.
struct SidebarView: View {
    @Environment(AppState.self) private var appState
    @Environment(AppServices.self) private var services
    @Environment(\.openWindow) private var openWindow
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows

    @Query(sort: \Folder.sortOrder) private var folders: [Folder]
    @Query(
        filter: #Predicate<TaskList> { $0.folder == nil && !$0.isArchived },
        sort: \TaskList.sortOrder
    ) private var looseLists: [TaskList]
    @Query(filter: #Predicate<TaskList> { $0.isArchived }, sort: \TaskList.name) private var archivedLists: [TaskList]
    @Query(sort: \Tag.sortOrder) private var tags: [Tag]

    @AppStorage(SettingsKey.sidebarArchivedExpanded) private var showsArchived = false
    @Environment(SettingsStore.self) private var settings
    #if os(iOS)
        @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    /// iPhone (compact width): smart lists as a grid of tiles, like Reminders, so folders and lists start on the
    /// first screen. Mac and iPad keep sidebar rows.
    private var usesTiles: Bool {
        #if os(iOS)
            sizeClass == .compact
        #else
            false
        #endif
    }
    @State private var pendingDeletion: OrganizationItem?

    var body: some View {
        @Bindable var appState = appState
        List(selection: $appState.selection) {
            Section {
                if usesTiles {
                    SmartListGrid(today: appState.today)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .selectionDisabled()
                } else {
                    ForEach(SmartList.allCases) { smart in
                        SmartListRow(smart: smart, today: appState.today)
                            .tag(SidebarSelection.smart(smart))
                    }
                    Label("Agenda", systemImage: "calendar.day.timeline.left")
                        .tag(SidebarSelection.agenda)
                }
            }
            if !folders.isEmpty {
                Section("Folders") {
                    ForEach(folders) { folder in
                        folderRow(folder)
                    }
                    .onMove { services.reorder(folders, from: $0, to: $1) }
                }
                .themedRowBackground(usesTiles)
            }
            if !looseLists.isEmpty {
                Section("Lists") {
                    listRows(looseLists, in: nil)
                }
                .themedRowBackground(usesTiles)
            }
            if !tags.isEmpty {
                Section("Tags") {
                    ForEach(tags) { tag in
                        TagRow(tag: tag)
                            .tag(SidebarSelection.tag(tag.id))
                            .contextMenu { menu(for: .tag(tag)) }
                    }
                    .onMove { services.reorder(tags, from: $0, to: $1) }
                }
                .themedRowBackground(usesTiles)
            }
            if !archivedLists.isEmpty {
                Section {
                    DisclosureGroup(isExpanded: $showsArchived) {
                        ForEach(archivedLists) { list in
                            ListRow(list: list)
                                .foregroundStyle(.secondary)
                                .tag(SidebarSelection.list(list.id))
                                .contextMenu {
                                    Button("Restore", systemImage: "arrow.uturn.backward") {
                                        services.setArchived(list, false)
                                    }
                                    Button("Delete…", systemImage: "trash", role: .destructive) {
                                        pendingDeletion = .list(list)
                                    }
                                }
                        }
                    } label: {
                        Label("Archived", systemImage: "archivebox").badge(archivedLists.count)
                    }
                }
            }
        }
        .navigationTitle("Dayline")
        .themedBackground()
        .confirmationDialog(
            deletionTitle, isPresented: isConfirmingDeletion, titleVisibility: .visible, presenting: pendingDeletion
        ) { item in
            Button("Delete", role: .destructive) { services.delete(item) }
        } message: { item in
            Text(item.deletionMessage)
        }
        #if os(macOS)
            .navigationSplitViewColumnWidth(min: 200, ideal: 230)
            .safeAreaInset(edge: .bottom, alignment: .leading) {
                SyncStatusLabel().padding(.horizontal, 12).padding(.vertical, 8)
            }
            .toolbar {
                ToolbarItem { addMenu }
            }
        #endif
        #if os(iOS)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { addMenu }
                ToolbarItem(placement: .topBarTrailing) { EditButton() }
                ToolbarItem(placement: .bottomBar) {
                    Button("Settings", systemImage: "gearshape") { appState.isSettingsPresented = true }
                }
                ToolbarItem(placement: .bottomBar) {
                    SyncStatusLabel().labelStyle(.iconOnly)
                }
                // Bottom bar, not the top: on iPad the sidebar's top bar is narrow and the title got squeezed.
                #if DEBUG
                    ToolbarItem(placement: .bottomBar) {
                        Menu("Debug", systemImage: "ladybug") {
                            Button("Seed Sample Data") { services.seedSampleData() }
                            Button("Seed 10,000 Tasks") { services.seedStressData() }
                            Button("Erase All Data", role: .destructive) { services.eraseAllData() }
                            Button("Advance Logical Day") { services.debugAdvanceLogicalDay() }
                        }
                    }
                #endif
                // Same spot as the task list's "+", so adding a task is one tap from anywhere.
                ToolbarItem(placement: .bottomBar) { Spacer() }
                ToolbarItem(placement: .bottomBar) {
                    // On iPhone this bar can stay up over a pushed list, so add to the list on screen (D46).
                    Button("New Task", systemImage: "plus.circle.fill") {
                        appState.presentQuickAdd(
                            placement: .sidebarButton(appState.selection, settings: settings.settings))
                    }
                }
            }
        #endif
    }

    private var addMenu: some View {
        Menu("Add", systemImage: "folder.badge.plus") {
            Button("New List", systemImage: "list.bullet") { appState.organizationEditor = .newList(folderID: nil) }
            Button("New Folder", systemImage: "folder") { appState.organizationEditor = .newFolder }
            Button("New Tag", systemImage: "tag") { appState.organizationEditor = .newTag }
        }
        .help("New List, Folder or Tag")
    }

    // MARK: - Rows

    private func folderRow(_ folder: Folder) -> some View {
        DisclosureGroup(isExpanded: expanded(folder)) {
            listRows(folder.visibleLists, in: folder)
        } label: {
            Label {
                Text(NameIcon.split(folder.name).title)
            } icon: {
                NameIconView(name: folder.name, colorHex: folder.colorHex, fallbackSymbol: "folder")
            }
            // Collapsed, the lists' counts are hidden, so the folder shows their total (0 hides the badge).
            .badge(folder.isCollapsed ? folder.visibleLists.reduce(0) { $0 + $1.openTaskCount } : 0)
            .dropDestination(for: String.self) { items, _ in
                let ids = items.compactMap(ListDrag.listID)
                for id in ids { if let list = services.list(withID: id) { services.move(list, toFolder: folder) } }
                return !ids.isEmpty
            }
            // On the label only: on the DisclosureGroup it would also cover the list rows inside the folder, and
            // their "Delete" would delete the folder.
            .contextMenu { menu(for: .folder(folder)) }
        }
    }

    private func listRows(_ lists: [TaskList], in folder: Folder?) -> some View {
        ForEach(lists) { list in
            ListRow(list: list)
                .tag(SidebarSelection.list(list.id))
                .contextMenu { menu(for: .list(list)) }
                .itemProvider { NSItemProvider(object: ListDrag.payload(list.id) as NSString) }
        }
        .onMove { services.reorder(lists, from: $0, to: $1) }
        .onInsert(of: [.plainText]) { index, providers in
            insertLists(from: providers, into: folder?.id, at: index)
        }
    }

    /// Collapsing is a synced folder property, written through the repository.
    private func expanded(_ folder: Folder) -> Binding<Bool> {
        Binding(
            get: { !folder.isCollapsed },
            set: { isExpanded in try? services.organization.update(folder) { $0.isCollapsed = !isExpanded } })
    }

    private func insertLists(from providers: [NSItemProvider], into folderID: UUID?, at index: Int) {
        let services = services
        for provider in providers {
            _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                guard let text = object as? String, let id = ListDrag.listID(text) else { return }
                Task { @MainActor in
                    guard let list = services.list(withID: id) else { return }
                    services.move(list, toFolder: folderID.flatMap(services.folder(withID:)), at: index)
                }
            }
        }
    }

    // MARK: - Menus

    @ViewBuilder
    private func menu(for item: OrganizationItem) -> some View {
        Button("Edit…", systemImage: "pencil") {
            switch item {
            case .folder(let folder): appState.organizationEditor = .folder(folder.id)
            case .list(let list): appState.organizationEditor = .list(list.id)
            case .tag(let tag): appState.organizationEditor = .tag(tag.id)
            }
        }
        Menu("Color", systemImage: "paintpalette") {
            Button("None") { services.setColor(nil, of: item) }
            Divider()
            ForEach(DaylinePalette.allCases) { entry in
                Button {
                    services.setColor(entry.key, of: item)
                } label: {
                    if DaylineColor(stored: item.colorHex) == .palette(entry) {
                        Label(entry.name, systemImage: "checkmark")
                    } else {
                        Text(entry.name)
                    }
                }
            }
        }
        switch item {
        case .folder(let folder):
            Button("New List in Folder", systemImage: "plus") {
                appState.organizationEditor = .newList(folderID: folder.id)
            }
        case .list(let list):
            if supportsMultipleWindows {
                Button("Open in New Window", systemImage: "macwindow.badge.plus") {
                    openWindow(id: ListWindow.sceneID, value: list.id)
                }
            }
            Menu("Move to", systemImage: "folder") {
                Button("No Folder") { services.move(list, toFolder: nil) }
                ForEach(folders) { folder in
                    Button(folder.name) { services.move(list, toFolder: folder) }
                }
            }
            Button("Duplicate", systemImage: "plus.square.on.square") { services.duplicate(list) }
            Button("Archive", systemImage: "archivebox") { services.setArchived(list, true) }
        case .tag:
            EmptyView()
        }
        Divider()
        Button("Delete…", systemImage: "trash", role: .destructive) { pendingDeletion = item }
    }

    private var deletionTitle: String {
        pendingDeletion.map { String(localized: "Delete “\($0.name)”?") } ?? ""
    }

    private var isConfirmingDeletion: Binding<Bool> {
        Binding(get: { pendingDeletion != nil }, set: { if !$0 { pendingDeletion = nil } })
    }
}

/// The text a list row carries when dragged: `dayline-list:<uuid>`.
enum ListDrag {
    static func payload(_ id: UUID) -> String { "dayline-list:\(id.uuidString)" }

    static func listID(_ text: String) -> UUID? {
        guard text.hasPrefix("dayline-list:") else { return nil }
        return UUID(uuidString: String(text.dropFirst("dayline-list:".count)))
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

struct ListRow: View {
    let list: TaskList

    var body: some View {
        Label {
            // With a symbol icon, a leading emoji stays part of the name.
            Text(list.symbolName == nil ? NameIcon.split(list.name).title : list.name)
        } icon: {
            if let symbol = list.symbolName {
                Image(systemName: symbol).foregroundStyle(Color(dayline: list.colorHex) ?? .accentColor)
            } else {
                NameIconView(name: list.name, colorHex: list.colorHex, fallbackSymbol: list.listKind.defaultSymbol)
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
            Image(systemName: "tag").foregroundStyle(Color(dayline: tag.colorHex) ?? .secondary)
        }
    }
}

/// A leading emoji in the name becomes the icon; otherwise a tinted SF Symbol.
struct NameIconView: View {
    let name: String
    let colorHex: String?
    let fallbackSymbol: String

    var body: some View {
        if let emoji = NameIcon.split(name).emoji {
            Text(emoji)
        } else {
            Image(systemName: fallbackSymbol).foregroundStyle(Color(dayline: colorHex) ?? .accentColor)
        }
    }
}

// MARK: - iPhone tiles

/// Inbox, Today, Upcoming, All, Completed and Agenda as two columns of tiles. Tapping one selects it, which the
/// collapsed split view turns into a push, the same as tapping a row.
private struct SmartListGrid: View {
    let today: LocalDay

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(SmartList.allCases) { smart in
                SmartListTile(
                    selection: .smart(smart), title: smart.title, symbol: smart.symbolName, color: smart.tileColor,
                    counts: smart.tileCounts ? smart : nil, today: today)
            }
            SmartListTile(
                selection: .agenda, title: String(localized: "Agenda"), symbol: "calendar.day.timeline.left",
                color: .dayline(.purple, fallback: .systemPurple), counts: nil, today: today)
        }
        .padding(.vertical, 4)
    }
}

private struct SmartListTile: View {
    let selection: SidebarSelection
    let title: String
    let symbol: String
    let color: Color
    /// The smart list to count, or nil for no count (All, Completed, Agenda).
    let counts: SmartList?
    let today: LocalDay
    @Environment(AppState.self) private var appState

    var body: some View {
        Button {
            appState.selection = selection
        } label: {
            if let counts {
                CountedTileLabel(smart: counts, today: today) { count, late in label(count: count, late: late) }
            } else {
                label(count: nil, late: 0)
            }
        }
        .buttonStyle(.plain)
    }

    /// Icon and count on top, title (and "N late") below: two lines for every tile, so the grid rows line up.
    private func label(count: Int?, late: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center) {
                Image(systemName: symbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(color, in: Circle())
                Spacer(minLength: 4)
                if let count {
                    Text("\(count)")
                        .font(.title2.weight(.bold))
                        .fontDesign(.rounded)
                        .monospacedDigit()
                }
            }
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if late > 0 {
                    Text("\(late) late").font(.caption.weight(.semibold)).foregroundStyle(Color.danger)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        #if os(iOS)
            .background(Color.daylineCard, in: .rect(cornerRadius: 14))
        #endif
        .contentShape(.rect(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }
}

/// Owns the count query, so only counted tiles fetch; hands the open and overdue counts to the tile's layout.
private struct CountedTileLabel<Content: View>: View {
    let today: LocalDay
    let content: (_ count: Int, _ late: Int) -> Content
    @Query private var tasks: [TodoTask]

    init(smart: SmartList, today: LocalDay, @ViewBuilder content: @escaping (Int, Int) -> Content) {
        self.today = today
        self.content = content
        _tasks = Query(TaskQueries.descriptor(for: .smart(smart), today: today))
    }

    var body: some View {
        content(tasks.count, tasks.count { $0.dueLocalDay.map { $0 < today } ?? false })
    }
}

extension SmartList {
    /// Each smart list's tile colour (iPhone sidebar).
    fileprivate var tileColor: Color {
        switch self {
        case .inbox: .info
        case .today: .warning
        case .upcoming: .danger
        case .all: .dayline(.gray, fallback: .systemGray)
        case .completed: .success
        }
    }

    /// Counted tiles. All is left out: counting it means loading every task, and 10k is a supported size.
    fileprivate var tileCounts: Bool { self == .inbox || self == .today || self == .upcoming }
}
