import DaylineCore
import DaylineModels
import SwiftUI

/// Markdown notes, shown formatted. Tapping them (or the pencil) edits the source; leaving the field shows them
/// formatted again. Empty notes are always an editor, so there's somewhere to type.
struct NotesEditor: View {
    let task: TodoTask
    var focus: FocusState<DetailField?>.Binding
    @Environment(AppServices.self) private var services
    @State private var isEditing = false

    private var showsEditor: Bool { isEditing || task.notesMarkdown.isEmpty }

    var body: some View {
        Section {
            if showsEditor {
                TextEditor(text: notes)
                    .focused(focus, equals: .notes)
                    .font(.body.monospaced())
                    .frame(minHeight: 120)
                    .scrollContentBackground(.hidden)
            } else {
                MarkdownView(source: task.notesMarkdown)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    // Links in the text still open on tap; anywhere else starts editing.
                    .onTapGesture(perform: startEditing)
                    .accessibilityAction(named: "Edit Notes", startEditing)
            }
        } header: {
            HStack {
                Text("Notes")
                Spacer()
                if !task.notesMarkdown.isEmpty {
                    Button(isEditing ? "Done" : "Edit", systemImage: isEditing ? "checkmark" : "pencil") {
                        if isEditing { focus.wrappedValue = nil } else { startEditing() }
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help(isEditing ? "Show formatted" : "Edit notes")
                }
            }
        }
        .onChange(of: focus.wrappedValue) { _, field in
            // Back to formatted once the cursor leaves the notes.
            if field == .notes { isEditing = true } else { isEditing = false }
        }
    }

    private func startEditing() {
        isEditing = true
        // The editor appears with this state change; focus it on the next pass, once it exists.
        Task { @MainActor in focus.wrappedValue = .notes }
    }

    private var notes: Binding<String> {
        Binding(
            get: { task.notesMarkdown },
            // Debounced: saved when typing pauses (m3).
            set: { value in services.tasks.edit(task) { $0.notesMarkdown = value } })
    }
}

/// Renders notes: blocks from `MarkdownReader`, inline styles and links via `AttributedString(markdown:)`.
struct MarkdownView: View {
    let source: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(MarkdownReader.blocks(from: source).enumerated()), id: \.offset) { _, block in
                view(for: block)
            }
        }
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func view(for block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            Text(inline(text)).font(level == 1 ? .title2.bold() : level == 2 ? .title3.bold() : .headline)
        case .paragraph(let text):
            Text(inline(text))
        case .listItem(let item):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Group {
                    if let checked = item.isChecked {
                        Image(systemName: checked ? "checkmark.square" : "square")
                    } else {
                        switch item.marker {
                        case .bullet: Text("•")
                        case .number(let number): Text("\(number).").monospacedDigit()
                        }
                    }
                }
                .foregroundStyle(.secondary)
                Text(inline(item.text))
                    .strikethrough(item.isChecked == true)
            }
            .padding(.leading, CGFloat(item.depth) * 16)
        case .code(_, let text):
            Text(text)
                .font(.callout.monospaced())
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
        case .quote(let text):
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 1).fill(.secondary).frame(width: 3)
                Text(inline(text)).italic().foregroundStyle(.secondary)
            }
        case .rule:
            Divider()
        }
    }

    private func inline(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}
