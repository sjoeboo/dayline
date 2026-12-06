import DaylineCore
import DaylineModels
import SwiftData
import SwiftUI

/// Create or edit a folder, list or tag (PROJECT.md §5.8): name (emoji welcome), color, and for lists an icon and a
/// folder. A list whose name starts with an emoji can use it as its icon; otherwise it takes an SF Symbol.
struct OrganizationEditor: View {
    let request: OrganizationEditRequest

    @Environment(AppServices.self) private var services
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Folder.sortOrder) private var folders: [Folder]

    @State private var name = ""
    @State private var colorHex: String?
    @State private var symbolName: String?
    @State private var folderID: UUID?
    @State private var listKind: ListKind = .tasks
    @State private var useEmojiAsIcon = true
    @State private var loaded = false
    @FocusState private var nameFocused: Bool

    private enum Kind { case folder, list, tag }

    private var kind: Kind {
        switch request {
        case .newFolder, .folder: .folder
        case .newList, .list: .list
        case .newTag, .tag: .tag
        }
    }

    private var isNew: Bool {
        switch request {
        case .newFolder, .newList, .newTag: true
        default: false
        }
    }

    private var title: String {
        switch (kind, isNew) {
        case (.folder, true): String(localized: "New Folder")
        case (.list, true): String(localized: "New List")
        case (.tag, true): String(localized: "New Tag")
        case (.folder, false): String(localized: "Edit Folder")
        case (.list, false): String(localized: "Edit List")
        case (.tag, false): String(localized: "Edit Tag")
        }
    }

    private var leadingEmoji: String? { NameIcon.split(name).emoji }
    /// The list shows its leading emoji as the icon (rather than a symbol).
    private var usesEmojiIcon: Bool { leadingEmoji != nil && useEmojiAsIcon }

    /// The emoji field edits the name's leading emoji; typing one makes it the icon, clearing it removes it.
    private var emojiField: Binding<String> {
        Binding(
            get: { usesEmojiIcon ? leadingEmoji ?? "" : "" },
            set: { typed in
                let emoji = NameIcon.lastEmoji(in: typed)
                if typed.isEmpty || emoji != nil {
                    name = NameIcon.replacingEmoji(in: name, with: emoji)
                    useEmojiAsIcon = emoji != nil
                }
            })
    }

    /// For a list using its emoji as the icon, the name field shows the rest of the name (the emoji has its own
    /// field); otherwise the whole name.
    private var nameField: Binding<String> {
        Binding(
            get: { kind == .list && usesEmojiIcon ? NameIcon.split(name).title : name },
            set: { typed in
                if kind == .list, usesEmojiIcon, let emoji = leadingEmoji, NameIcon.split(typed).emoji == nil {
                    name = typed.isEmpty ? emoji : "\(emoji) \(typed)"
                } else {
                    name = typed
                    if kind == .list, leadingEmoji != nil, NameIcon.split(typed).emoji != nil { useEmojiAsIcon = true }
                }
            })
    }

    /// Picking a symbol switches the icon to it.
    private var symbolChoice: Binding<String?> {
        Binding(
            get: { symbolName },
            set: {
                // The emoji was the icon; a new icon replaces it rather than leaving it in the name.
                if usesEmojiIcon { name = NameIcon.replacingEmoji(in: name, with: nil) }
                symbolName = $0
                useEmojiAsIcon = false
            })
    }
    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            ThemedForm {
                Section {
                    HStack(spacing: 10) {
                        preview
                        TextField(kind == .tag ? "Tag name" : "Name", text: nameField, prompt: Text(namePrompt))
                            .labelsHidden()
                            .focused($nameFocused)
                            .onSubmit(save)
                    }
                    if kind == .list {
                        Picker("Folder", selection: $folderID) {
                            Text("No Folder").tag(UUID?.none)
                            ForEach(folders) { folder in
                                Text(folder.name).tag(UUID?.some(folder.id))
                            }
                        }
                    }
                }
                if kind == .list {
                    Section {
                        Picker("Type", selection: $listKind) {
                            Text("Tasks").tag(ListKind.tasks)
                            Text("Checklist").tag(ListKind.checklist)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    } header: {
                        Text("Type")
                    } footer: {
                        Text(
                            listKind == .checklist
                                ? "For things to check off without dates, like groceries or gift ideas. Stays out of the agenda's Unscheduled drawer and your stats, and checked items stay in the list until you uncheck or clear them."
                                : "For things to do, usually with a date. Undated tasks wait in the agenda's Unscheduled drawer."
                        )
                    }
                }
                Section("Color") {
                    ColorChooser(colorHex: $colorHex)
                }
                if kind == .list {
                    // Always available: an emoji (kept at the start of the name) or a symbol. Choosing one switches
                    // away from the other.
                    Section {
                        LabeledContent("Emoji") {
                            TextField("Emoji", text: emojiField, prompt: Text("Type one"))
                                .labelsHidden()
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: 120)
                        }
                        SymbolPicker(
                            symbolName: symbolChoice, tint: Color(dayline: colorHex) ?? .accentColor,
                            isActive: !usesEmojiIcon)
                    } header: {
                        Text("Icon")
                    } footer: {
                        Text("An emoji goes at the start of the name. Pick a symbol to use that instead.")
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(title)
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Create" : "Save", action: save).disabled(trimmedName.isEmpty)
                }
            }
        }
        #if os(macOS)
            .frame(width: 420, height: kind == .list ? 680 : 340)
        #endif
        .onAppear(perform: load)
    }

    private var namePrompt: String {
        switch kind {
        case .folder: String(localized: "e.g. 📁 Personal")
        case .list: String(localized: "e.g. 🏠 Home")
        case .tag: String(localized: "e.g. work")
        }
    }

    @ViewBuilder
    private var preview: some View {
        let tint = Color(dayline: colorHex) ?? (kind == .tag ? .secondary : .accentColor)
        Group {
            if kind == .tag {
                Image(systemName: "tag").foregroundStyle(tint)
            } else if let emoji = leadingEmoji, kind == .folder || useEmojiAsIcon {
                Text(emoji)
            } else {
                Image(systemName: symbolName ?? (kind == .folder ? "folder" : listKind.defaultSymbol))
                    .foregroundStyle(tint)
            }
        }
        .font(.title3)
        .frame(width: 28)
        .accessibilityHidden(true)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        switch request {
        case .newList(let folder): folderID = folder
        case .folder(let id):
            if let folder = services.folder(withID: id) {
                name = folder.name
                colorHex = folder.colorHex
            }
        case .list(let id):
            if let list = services.list(withID: id) {
                name = list.name
                colorHex = list.colorHex
                symbolName = list.symbolName
                folderID = list.folder?.id
                listKind = list.listKind
                useEmojiAsIcon = list.symbolName == nil
            }
        case .tag(let id):
            if let tag = services.tag(withID: id) {
                name = tag.name
                colorHex = tag.colorHex
            }
        default: break
        }
        nameFocused = true
    }

    private func save() {
        guard !trimmedName.isEmpty else { return }
        // An emoji used as the icon means no symbol; a symbol shows next to the full name, emoji included.
        let symbol = kind == .list && leadingEmoji != nil && useEmojiAsIcon ? nil : symbolName
        switch request {
        case .newFolder:
            services.createFolder(name: trimmedName, colorHex: colorHex)
        case .newList:
            if let list = services.createList(
                name: trimmedName, folderID: folderID, colorHex: colorHex, symbolName: symbol, kind: listKind)
            {
                appState.selection = .list(list.id)
            }
        case .newTag:
            services.createTag(name: trimmedName, colorHex: colorHex)
        case .folder(let id):
            if let folder = services.folder(withID: id) {
                services.update(folder, name: trimmedName, colorHex: colorHex)
            }
        case .list(let id):
            if let list = services.list(withID: id) {
                services.update(
                    list, name: trimmedName, folderID: folderID, colorHex: colorHex, symbolName: symbol, kind: listKind)
            }
        case .tag(let id):
            if let tag = services.tag(withID: id) { services.update(tag, name: trimmedName, colorHex: colorHex) }
        }
        dismiss()
    }
}

/// Palette swatches, "none", and a custom color.
struct ColorChooser: View {
    @Binding var colorHex: String?
    @Environment(\.self) private var environment

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 7), spacing: 10) {
            swatch(nil)
            ForEach(DaylinePalette.allCases) { swatch($0) }
        }
        .padding(.vertical, 4)
        ColorPicker("Custom Color", selection: customColor, supportsOpacity: false)
    }

    private func swatch(_ entry: DaylinePalette?) -> some View {
        let isSelected = entry.map { DaylineColor(stored: colorHex) == .palette($0) } ?? (colorHex == nil)
        return Button {
            colorHex = entry?.key
        } label: {
            ZStack {
                if let entry {
                    Circle().fill(Color(entry))
                } else {
                    Circle().strokeBorder(.secondary, lineWidth: 1)
                    Image(systemName: "slash.circle").foregroundStyle(.secondary)
                }
                if isSelected {
                    Circle().strokeBorder(.primary, lineWidth: 2).padding(-4)
                }
            }
            .frame(width: 26, height: 26)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(entry?.name ?? String(localized: "No Color"))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var customColor: Binding<Color> {
        Binding(
            get: { Color(dayline: colorHex) ?? .gray },
            set: { colorHex = $0.hexString(in: environment) })
    }
}

extension ListKind {
    /// The icon a list of this kind shows when it has no emoji or symbol of its own.
    var defaultSymbol: String {
        switch self {
        case .tasks: "list.bullet"
        case .checklist: "checklist"
        }
    }
}
