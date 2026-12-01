import DaylineCore
import DaylineModels
import SwiftUI

/// Markdown notes with an Edit / Preview toggle.
struct NotesEditor: View {
    let task: TodoTask
    var focus: FocusState<DetailField?>.Binding
    @Environment(AppServices.self) private var services
    @State private var mode: Mode = .preview

    enum Mode: String, CaseIterable, Identifiable {
        case edit = "Edit"
        case preview = "Preview"
        var id: String { rawValue }
    }

    var body: some View {
        Section {
            if mode == .edit || task.notesMarkdown.isEmpty {
                TextEditor(text: notes)
                    .focused(focus, equals: .notes)
                    .font(.body.monospaced())
                    .frame(minHeight: 120)
                    .scrollContentBackground(.hidden)
            } else {
                MarkdownView(source: task.notesMarkdown)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { mode = .edit }
            }
        } header: {
            HStack {
                Text("Notes")
                Spacer()
                Picker("Mode", selection: $mode) {
                    ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
        }
        .onChange(of: focus.wrappedValue) { _, field in
            if field == .notes { mode = .edit }
        }
    }

    private var notes: Binding<String> {
        Binding(
            get: { task.notesMarkdown },
            set: { value in
                services.perform("Edit notes") { try services.tasks.update(task) { $0.notesMarkdown = value } }
            })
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
