import DaylineCore
import DaylineModels
import DaylineParsing
import DaylineRecurrence
import SwiftData
import SwiftUI

/// One-line capture with live natural-language highlighting (PROJECT.md §5.4, D26).
///
/// This outer view owns the list and tag queries and builds the `QuickAddCatalog` only when they change; the editor
/// below re-renders per keystroke without touching the store, so typing stays smooth however many tasks there are.
/// Lets a container (the Quick Add sheet) see whether there's text and submit it from its own button.
@MainActor
@Observable
final class QuickAddHandle {
    fileprivate(set) var hasText = false
    @ObservationIgnored fileprivate var submitAction: () -> Void = {}

    func submit() { submitAction() }
}

struct QuickAddField: View {
    let placement: NewTaskPlacement
    var style: QuickAddStyle = .inline
    var handle: QuickAddHandle?
    /// Called after each add; `openDetail` is true for ⌘Return / ⇧Return.
    var onAdded: (_ task: TodoTask, _ openDetail: Bool) -> Void = { _, _ in }

    @Query(sort: \TaskList.sortOrder) private var lists: [TaskList]
    @Query(sort: \Tag.sortOrder) private var tags: [Tag]

    var body: some View {
        QuickAddEditor(
            catalog: .from(lists: lists, tags: tags), placement: placement, style: style, handle: handle,
            onAdded: onAdded)
    }
}

enum QuickAddStyle {
    /// The "New Task" row at the end of a list.
    case inline
    /// The ⌘N / "+" sheet: focused on appear.
    case sheet
}

private struct QuickAddEditor: View {
    let catalog: QuickAddCatalog
    let placement: NewTaskPlacement
    let style: QuickAddStyle
    let handle: QuickAddHandle?
    let onAdded: (TodoTask, Bool) -> Void

    @Environment(AppState.self) private var appState
    @Environment(AppServices.self) private var services
    @Environment(\.undoManager) private var undoManager

    @State private var draft = QuickAddDraft()
    /// What the editor shows: `draft.text` with token highlights.
    @State private var text = AttributedString()
    @State private var selection = AttributedTextSelection()
    @State private var ignored: Set<QuickAddContextDefault> = []
    /// The sheet's selectors (D26): between the typed text and the context defaults.
    @State private var picks = QuickAddPicks()
    @State private var isChoosingDate = false
    @State private var calendarMonth: CalendarMonth?
    @State private var receipt: Receipt?
    @FocusState private var isFocused: Bool

    private struct Receipt: Equatable {
        let id = UUID()
        let taskID: UUID
        let createdListID: UUID?
        let message: String
    }

    var body: some View {
        let parsed = draft.parse(context: parserContext)
        let plan = QuickAddPlan(
            parsed: parsed, placement: placement, catalog: catalog, ignoring: ignored, picks: picks)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "plus.circle")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    #if os(iOS)
                        .padding(.top, 6)  // centres it on the text view's first line, below its top inset
                    #endif
                    .accessibilityHidden(true)
                editor
            }
            Group {
                if !draft.text.isEmpty {
                    chips(parsed: parsed, plan: plan)
                }
                if let active = QuickAddCompletion.active(in: draft.text) {
                    suggestions(active)
                }
                if style == .sheet {
                    selectors(parsed: parsed, plan: plan)
                }
                if let receipt {
                    receiptLine(receipt)
                }
            }
            .padding(.leading, 34)  // under the text, past the plus icon
        }
        .onAppear {
            if style == .sheet { isFocused = true }
            handle?.submitAction = { submit(openDetail: false) }
        }
        .onChange(of: text) {
            textChanged()
            handle?.hasText = !String(text.characters).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        .task(id: draft) {
            // Highlights wait for a 40 ms pause: writing attributes back mid-keystroke can drop typed characters.
            try? await Task.sleep(for: .milliseconds(40))
            guard !Task.isCancelled else { return }
            highlight()
        }
        .task(id: receipt?.id) {
            guard receipt != nil else { return }
            try? await Task.sleep(for: .seconds(5))
            withAnimation { receipt = nil }
        }
    }

    /// With the known list names, so "#🏠 Home" and "#Side Projects" resolve without quotes (D27).
    private var parserContext: ParserContext {
        var context = appState.parserContext()
        context.knownListNames = catalog.lists.map(\.name)
        return context
    }

    // MARK: - Editor

    private var editor: some View {
        TextEditor(text: $text, selection: $selection)
            .font(.body)
            .scrollDisabled(true)
            .scrollContentBackground(.hidden)
            .textEditorStyle(.plain)
            .autocorrectionDisabled()
            #if os(iOS)
                .textInputAutocapitalization(.never)
            #endif
            .fixedSize(horizontal: false, vertical: true)
            .frame(minHeight: 22)
            .focused($isFocused)
            .overlay(alignment: .leading) {
                if draft.text.isEmpty {
                    // Only looked up while empty, so typing doesn't fetch the list on every keystroke.
                    Text(
                        placement.listID.flatMap(services.list(withID:))?.isChecklist == true ? "New Item" : "New Task"
                    )
                    .foregroundStyle(.tertiary)
                    #if os(iOS)
                        .padding(.leading, 5)  // the text view's line fragment padding
                    #endif
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .onKeyPress(.return, phases: .down) { press in
                submit(openDetail: !press.modifiers.isDisjoint(with: [.command, .shift]))
                return .handled
            }
            .onKeyPress(.tab, phases: .down) { _ in
                guard let active = QuickAddCompletion.active(in: draft.text),
                    let first = suggestionNames(active).first
                else { return .ignored }
                complete(active, with: first)
                return .handled
            }
            .accessibilityLabel("New Task")
            .accessibilityIdentifier("quickAddField")
    }

    private func textChanged() {
        let plain = String(text.characters)
        // A software keyboard's Return arrives as a newline: treat it as "add".
        if plain.contains(where: \.isNewline) {
            let cleaned = plain.filter { !$0.isNewline }
            draft.setText(cleaned)
            text = AttributedString(cleaned)
            submit(openDetail: false)
            return
        }
        draft.setText(plain)
    }

    /// Colors recognized tokens in place. Only attributes change, never characters, so the caret stays put; the
    /// comparison stops the `onChange` loop after one pass.
    private func highlight() {
        // Stale if the editor moved on since this pass was scheduled; the next pass will catch up.
        guard String(text.characters) == draft.text else { return }
        let parsed = draft.parse(context: parserContext)
        var styled = text
        let whole = styled.startIndex..<styled.endIndex
        // `.primary`, not nil: a cleared color falls back to a fixed default that's unreadable in dark mode.
        styled[whole][AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] = .primary
        styled[whole][AttributeScopes.SwiftUIAttributes.BackgroundColorAttribute.self] = nil
        for token in parsed.tokens {
            let range = token.id.utf16Range
            guard let bounds = Range(NSRange(location: range.lowerBound, length: range.count), in: styled) else {
                continue
            }
            let color = color(for: token)
            styled[bounds][AttributeScopes.SwiftUIAttributes.ForegroundColorAttribute.self] = color
            styled[bounds][AttributeScopes.SwiftUIAttributes.BackgroundColorAttribute.self] = color.opacity(0.14)
        }
        if styled != text { text = styled }
    }

    private func color(for token: ParsedToken) -> Color {
        let source = draft.text[token.range].dropFirst()
        switch token.kind {
        case .date, .time, .duration, .recurrence:
            return .accentColor
        case .list:
            let name = source.hasPrefix("\"") ? String(source.dropFirst().dropLast()) : String(source)
            return Color(dayline: catalog.list(named: name)?.colorHex) ?? .accentColor
        case .tag:
            return Color(dayline: catalog.tag(named: String(source))?.colorHex)
                ?? .dayline(.purple, fallback: .systemPurple)
        case .priority:
            let parsed = QuickAddParser.parse(String(draft.text[token.range]), context: parserContext)
            return parsed.priority.flatMap { Priority(rawValue: $0.rawValue) }?.color ?? .orange
        }
    }

    private func setText(_ plain: String) {
        draft.setText(plain)
        text = AttributedString(plain)
    }

    // MARK: - Adding

    private func submit(openDetail: Bool) {
        // The editor can report a fast burst's last keystroke late; add what it shows now.
        draft.setText(String(text.characters).filter { !$0.isNewline })
        let parsed = draft.parse(context: parserContext)
        let plan = QuickAddPlan(
            parsed: parsed, placement: placement, catalog: catalog, ignoring: ignored, picks: picks)
        guard plan.canAdd, let added = services.quickAdd(plan, undoManager: undoManager) else { return }
        let summary = DueText.summary(for: added.task, today: appState.today, calendar: appState.calendar)
        let message = [String(localized: "Added “\(added.task.title)”"), summary].compactMap { $0 }
            .joined(separator: ", ")
        withAnimation(.snappy) {
            receipt = Receipt(taskID: added.task.id, createdListID: added.createdListID, message: message)
        }
        draft.clear()
        text = AttributedString()
        ignored = []
        picks = QuickAddPicks()
        isFocused = true
        onAdded(added.task, openDetail)
    }

    private func undo(_ receipt: Receipt) {
        if let undoManager, undoManager.canUndo, undoManager.undoActionName == String(localized: "Add Task") {
            undoManager.undo()
        } else {
            services.undoQuickAdd(taskID: receipt.taskID, createdListID: receipt.createdListID)
        }
        withAnimation { self.receipt = nil }
    }

    private func receiptLine(_ receipt: Receipt) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.success)
            Text(receipt.message)
                .lineLimit(1)
                .accessibilityIdentifier("quickAddReceipt")
            Spacer(minLength: 4)
            Button("Undo") { undo(receipt) }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("quickAddUndo")
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .transition(.opacity)
    }

    // MARK: - Chips

    private func chips(parsed: ParsedTask, plan: QuickAddPlan) -> some View {
        FlowLayout(spacing: 6) {
            ForEach(parsed.tokens, id: \.id) { token in
                ParseChip(title: chipTitle(token, plan: plan), symbol: symbol(for: token), tint: color(for: token)) {
                    draft.disable(token)
                }
            }
            if style == .inline, plan.listFromContext, case .existing(let entry) = plan.list {
                ParseChip(title: entry.name, symbol: "list.bullet", tint: .secondary, isDefault: true) {
                    ignored.insert(.list)
                }
            }
            if style == .inline, let name = plan.contextTagName {
                ParseChip(title: "@\(name)", symbol: "tag", tint: .secondary, isDefault: true) { ignored.insert(.tag) }
            }
            if style == .inline, plan.dayFromContext, let day = plan.dueDay {
                let dayText = DueText.day(day, today: appState.today, calendar: appState.calendar)
                let timeText =
                    placement.dueMinute == nil
                    ? nil
                    : plan.dueTime.map {
                        DueText.time($0, on: day, calendar: appState.calendar)
                    }
                ParseChip(
                    title: [dayText, timeText].compactMap { $0 }.joined(separator: ", "), symbol: "calendar",
                    tint: .secondary, isDefault: true
                ) { ignored.insert(.day) }
            }
        }
    }

    private func chipTitle(_ token: ParsedToken, plan: QuickAddPlan) -> String {
        switch token.kind {
        case .list:
            switch plan.list {
            case .existing(let entry): return entry.name
            case .create(let name): return String(localized: "New list “\(name)”")
            case .inbox: return token.displayText
            }
        case .priority:
            return token.displayText.replacingOccurrences(of: " priority", with: "")
        default:
            return token.displayText
        }
    }

    private func symbol(for token: ParsedToken) -> String {
        switch token.kind {
        case .date: "calendar"
        case .time: "clock"
        case .duration: "timer"
        case .recurrence: "repeat"
        case .list: "list.bullet"
        case .tag: "tag"
        case .priority: "flag"
        }
    }

    // MARK: - Selectors

    /// List, date, priority and tags as menus, for the sheet. Each shows what the task will get, whether it was typed,
    /// picked or came from the view; picking replaces the typed token for that field.
    private func selectors(parsed: ParsedTask, plan: QuickAddPlan) -> some View {
        FlowLayout(spacing: 6) {
            listMenu(parsed: parsed, plan: plan)
            dateMenu(parsed: parsed, plan: plan)
            priorityMenu(parsed: parsed, plan: plan)
            tagsMenu(parsed: parsed, plan: plan)
        }
        .menuStyle(.button)
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .controlSize(.small)
        .padding(.top, 2)
    }

    private func listMenu(parsed: ParsedTask, plan: QuickAddPlan) -> some View {
        let current: QuickAddPicks.ListPick?
        let title: String
        let tint: Color
        switch plan.list {
        case .inbox:
            current = .inbox
            (title, tint) = (String(localized: "Inbox"), .secondary)
        case .existing(let entry):
            current = .list(entry.id)
            (title, tint) = (entry.name, Color(dayline: entry.colorHex) ?? .secondary)
        case .create(let name):
            current = nil
            (title, tint) = (String(localized: "New list “\(name)”"), .secondary)
        }
        return Menu {
            Picker(
                "List",
                selection: Binding<QuickAddPicks.ListPick?>(
                    get: { current },
                    set: { pick in
                        guard let pick else { return }
                        pickField([.list], parsed: parsed) { $0.list = pick }
                    })
            ) {
                Label("Inbox", systemImage: "tray").tag(QuickAddPicks.ListPick?.some(.inbox))
                ForEach(catalog.lists) { entry in
                    Text(entry.name).tag(QuickAddPicks.ListPick?.some(.list(entry.id)))
                }
            }
            .pickerStyle(.inline)
        } label: {
            selectorLabel(title, symbol: current == .inbox ? "tray" : "list.bullet", tint: tint)
        }
        .fixedSize()
        .accessibilityLabel("List: \(title)")
        .accessibilityIdentifier("quickAddListPicker")
    }

    private func dateMenu(parsed: ParsedTask, plan: QuickAddPlan) -> some View {
        let title: String? = plan.dueDay.map { day in
            let dayText = DueText.day(day, today: appState.today, calendar: appState.calendar)
            let timeText = plan.dueTime.map { DueText.time($0, on: day, calendar: appState.calendar) }
            return [dayText, timeText].compactMap { $0 }.joined(separator: ", ")
        }
        let today = appState.today
        // The parser's "next week" (D23), so the menu and the text agree.
        let nextWeek = QuickAddParser.parse("next week", context: parserContext).dueDay
        return Menu {
            Button("Today", systemImage: "star") { pickDay(.day(today), parsed: parsed) }
            Button("Tomorrow", systemImage: "sunrise") { pickDay(.day(today.adding(days: 1)), parsed: parsed) }
            if let nextWeek {
                Button("Next Week", systemImage: "arrow.right.circle") { pickDay(.day(nextWeek), parsed: parsed) }
            }
            Button("Choose Date…", systemImage: "calendar") {
                calendarMonth = CalendarMonth(containing: plan.dueDay ?? today)
                isChoosingDate = true
            }
            if plan.dueDay != nil {
                Divider()
                Button("No Date", systemImage: "xmark.circle") { pickDay(.noDate, parsed: parsed) }
            }
        } label: {
            selectorLabel(
                title ?? String(localized: "Date"), symbol: "calendar", tint: title == nil ? .secondary : .accentColor)
        }
        .fixedSize()
        .popover(isPresented: $isChoosingDate) {
            MonthCalendarView(
                selection: plan.dueDay,
                month: Binding(
                    get: { calendarMonth ?? CalendarMonth(containing: today) },
                    set: { calendarMonth = $0 }),
                today: today, calendar: appState.calendar
            ) { day in
                pickDay(.day(day), parsed: parsed)
                isChoosingDate = false
            }
            .frame(width: 300)
            .padding()
            .presentationCompactAdaptation(.popover)
        }
        .accessibilityLabel("Date: \(title ?? String(localized: "None"))")
        .accessibilityIdentifier("quickAddDatePicker")
    }

    private func priorityMenu(parsed: ParsedTask, plan: QuickAddPlan) -> some View {
        Menu {
            Picker(
                "Priority",
                selection: Binding(
                    get: { plan.priority },
                    set: { priority in pickField([.priority], parsed: parsed) { $0.priority = priority } })
            ) {
                ForEach(Priority.allCases.reversed(), id: \.self) { priority in
                    Label(priority.label, systemImage: priority.symbolName).tag(priority)
                }
            }
            .pickerStyle(.inline)
        } label: {
            selectorLabel(
                plan.priority == .none ? String(localized: "Priority") : plan.priority.label,
                symbol: plan.priority == .none ? "flag" : plan.priority.symbolName, tint: plan.priority.color)
        }
        .fixedSize()
        .accessibilityLabel("Priority: \(plan.priority.label)")
        .accessibilityIdentifier("quickAddPriorityPicker")
    }

    private func tagsMenu(parsed: ParsedTask, plan: QuickAddPlan) -> some View {
        let selectedIDs = Set(plan.tagNames.compactMap { catalog.tag(named: $0)?.id })
        let title: String =
            switch plan.tagNames.count {
            case 0: String(localized: "Tags")
            case 1: "@\(plan.tagNames[0])"
            default: "@\(plan.tagNames[0]) +\(plan.tagNames.count - 1)"
            }
        let singleTint = plan.tagNames.count == 1 ? Color(dayline: catalog.tag(named: plan.tagNames[0])?.colorHex) : nil
        return Menu {
            if catalog.tags.isEmpty {
                Text("No tags yet. Type @name to make one.")
            }
            ForEach(catalog.tags) { entry in
                Toggle(
                    "@\(entry.name)",
                    isOn: Binding(
                        get: { selectedIDs.contains(entry.id) },
                        set: { isOn in setTag(entry, isOn: isOn, parsed: parsed, plan: plan) }))
            }
        } label: {
            selectorLabel(
                title, symbol: "tag",
                tint: singleTint ?? (plan.tagNames.isEmpty ? .secondary : .dayline(.purple, fallback: .systemPurple)))
        }
        .fixedSize()
        .accessibilityLabel(
            "Tags: \(plan.tagNames.isEmpty ? String(localized: "None") : plan.tagNames.joined(separator: ", "))"
        )
        .accessibilityIdentifier("quickAddTagsPicker")
    }

    private func selectorLabel(_ title: String, symbol: String, tint: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).imageScale(.small)
            Text(title).lineLimit(1)
        }
        .foregroundStyle(tint)
    }

    /// Records a pick and takes out the typed tokens it replaces, so the text never says something else than the
    /// selectors.
    private func pickField(
        _ kinds: Set<ParsedToken.Kind>, parsed: ParsedTask, _ update: (inout QuickAddPicks) -> Void
    ) {
        let replaced = parsed.tokens.filter { kinds.contains($0.kind) }
        if !replaced.isEmpty { setText(removing: replaced) }
        update(&picks)
        isFocused = true
    }

    /// A day replaces only a typed date (a typed time or repeat carries on, on the picked day); "No Date" takes out
    /// everything about when.
    private func pickDay(_ pick: QuickAddPicks.DayPick, parsed: ParsedTask) {
        let kinds: Set<ParsedToken.Kind> = pick == .noDate ? [.date, .time, .duration, .recurrence] : [.date]
        pickField(kinds, parsed: parsed) { $0.day = pick }
    }

    private func setTag(_ entry: QuickAddCatalog.Entry, isOn: Bool, parsed: ParsedTask, plan: QuickAddPlan) {
        if isOn {
            if !picks.tagIDs.contains(entry.id) { picks.tagIDs.append(entry.id) }
            if placement.tagID == entry.id { ignored.remove(.tag) }
        } else {
            picks.tagIDs.removeAll { $0 == entry.id }
            let typed = parsed.tokens.filter { token in
                token.kind == .tag && catalog.tag(named: String(draft.text[token.range].dropFirst()))?.id == entry.id
            }
            if !typed.isEmpty { setText(removing: typed) }
            if placement.tagID == entry.id { ignored.insert(.tag) }
        }
        isFocused = true
    }

    private func setText(removing tokens: [ParsedToken]) {
        draft.remove(tokens)
        text = AttributedString(draft.text)
    }

    // MARK: - Autocomplete

    private func suggestionNames(_ active: QuickAddCompletion.Active) -> [String] {
        let kind = active.kind
        var names = catalog.suggestions(kind, matching: active.query).map(\.name)
        let query = active.query.trimmingCharacters(in: .whitespaces)
        if active.kind == .list, !query.isEmpty, catalog.list(named: query) == nil {
            names.append(query)
        }
        return names
    }

    private func suggestions(_ active: QuickAddCompletion.Active) -> some View {
        let kind = active.kind
        let entries = catalog.suggestions(kind, matching: active.query)
        let query = active.query.trimmingCharacters(in: .whitespaces)
        let offerCreate = active.kind == .list && !query.isEmpty && catalog.list(named: query) == nil
        return ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(entries) { entry in
                    Button {
                        complete(active, with: entry.name)
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(Color(dayline: entry.colorHex) ?? .secondary)
                                .frame(width: 8, height: 8)
                            Text(kind == .tag ? "@\(entry.name)" : entry.name)
                        }
                    }
                }
                if offerCreate {
                    Button {
                        complete(active, with: query)
                    } label: {
                        Label("Create list “\(query)”", systemImage: "plus")
                    }
                }
                if entries.isEmpty, !offerCreate {
                    Text(kind == .tag ? "New tag" : "No lists").foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.small)
            .fixedSize()
        }
        .scrollIndicators(.hidden)
        .accessibilityLabel(kind == .tag ? "Tag suggestions" : "List suggestions")
    }

    private func complete(_ active: QuickAddCompletion.Active, with name: String) {
        setText(QuickAddCompletion.complete(draft.text, active, with: name))
        selection = AttributedTextSelection(insertionPoint: text.endIndex)
        isFocused = true
    }
}

/// A summary chip for one interpretation; tapping it (or its ×) un-applies it.
private struct ParseChip: View {
    let title: String
    let symbol: String
    let tint: Color
    var isDefault = false
    let remove: () -> Void

    var body: some View {
        Button(action: remove) {
            HStack(spacing: 4) {
                Image(systemName: symbol).imageScale(.small)
                Text(title).lineLimit(1)
                Image(systemName: "xmark").imageScale(.small).foregroundStyle(.secondary)
            }
            .font(.caption)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .foregroundStyle(tint)
            .background(tint.opacity(isDefault ? 0.08 : 0.14), in: Capsule())
            .overlay {
                if isDefault { Capsule().strokeBorder(tint.opacity(0.3), style: StrokeStyle(dash: [3, 2])) }
            }
        }
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel(title)
        .accessibilityHint(isDefault ? "Removes this default" : "Keeps this text in the title")
    }
}
