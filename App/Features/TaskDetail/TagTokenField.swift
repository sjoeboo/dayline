import DaylineCore
import DaylineModels
import SwiftData
import SwiftUI

/// Tags as removable chips plus a field with autocomplete; Return picks the first match or creates a new tag.
struct TagTokenField: View {
    let task: TodoTask
    var focus: FocusState<DetailField?>.Binding
    @Environment(AppServices.self) private var services
    @Query(sort: \Tag.sortOrder) private var allTags: [Tag]
    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // One row: the icon, the task's tags as removable chips, then the field (it wraps when full). Before,
            // a "Tags" label row sat above a separate "Add tag" row.
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "tag")
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                FlowLayout(spacing: 6) {
                    ForEach(task.orderedTags) { tag in
                        Button {
                            services.toggleTag(tag, on: [task.id])
                        } label: {
                            HStack(spacing: 3) {
                                Text("@\(tag.name)")
                                Image(systemName: "xmark").font(.caption2)
                            }
                            .font(.caption)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background((Color(dayline: tag.colorHex) ?? .secondary).opacity(0.15), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove tag \(tag.name)")
                    }
                    TextField("Tags", text: $query, prompt: Text(task.orderedTags.isEmpty ? "Add tags" : "Add"))
                        .labelsHidden()
                        .frame(minWidth: 90)
                        .fixedSize()
                        .focused(focus, equals: .tag)
                        .onSubmit(commit)
                        #if os(iOS)
                            .textInputAutocapitalization(.never)
                        #endif
                        .autocorrectionDisabled()
                }
            }
            if focus.wrappedValue == .tag, !suggestions.isEmpty || creatableName != nil {
                FlowLayout {
                    ForEach(suggestions) { tag in
                        Button("@\(tag.name)") { add(tag) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .fixedSize()
                    }
                    if let name = creatableName {
                        Button("Create “@\(name)”", systemImage: "plus") { create(name) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .labelStyle(.titleAndIcon)
                            .fixedSize()
                    }
                }
            }
        }
    }

    private var suggestions: [Tag] {
        TagSuggestions.suggestions(for: query, in: allTags, excluding: Set(task.orderedTags.map(\.id)))
    }

    private var creatableName: String? { TagSuggestions.creatableName(for: query, in: allTags) }

    private func commit() {
        if let first = suggestions.first, !query.isEmpty {
            add(first)
        } else if let name = creatableName {
            create(name)
        }
        focus.wrappedValue = .tag
    }

    private func add(_ tag: Tag) {
        if !task.hasTag(tag) { services.toggleTag(tag, on: [task.id]) }
        query = ""
    }

    private func create(_ name: String) {
        services.perform("Create tag") {
            let tag = try services.organization.tag(named: name)
            if !task.hasTag(tag) { try services.tasks.toggleTag(tag, on: [task]) }
        }
        query = ""
    }
}
