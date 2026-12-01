import DaylineModels
import Foundation
import SwiftData

/// The single write path for folders, lists and tags.
@MainActor
public final class OrganizationRepository {
    public let context: ModelContext
    private let now: () -> Date

    public init(context: ModelContext, now: @escaping () -> Date) {
        self.context = context
        self.now = now
    }

    // MARK: - Folders

    @discardableResult
    public func createFolder(name: String, colorHex: String? = nil) throws -> Folder {
        let existing = try context.fetch(FetchDescriptor<Folder>())
        let folder = Folder(
            name: name, colorHex: colorHex, sortOrder: SortOrder.after(existing.map(\.sortOrder)), now: now())
        context.insert(folder)
        try context.save()
        return folder
    }

    public func update(_ folder: Folder, _ change: (Folder) -> Void) throws {
        change(folder)
        folder.updatedAt = now()
        try context.save()
    }

    public func reorder(_ folder: Folder, to index: Int, in siblings: [Folder]) throws {
        let stamp = now()
        for changed in SortOrder.move(folder, to: index, in: siblings) { changed.updatedAt = stamp }
        try context.save()
    }

    /// Deletes a folder. Its lists survive with no folder (nullify); the UI confirms first (PROJECT.md §4.2).
    public func delete(_ folder: Folder) throws {
        let stamp = now()
        for list in folder.lists ?? [] { list.updatedAt = stamp }
        context.delete(folder)
        try context.save()
    }

    // MARK: - Lists

    @discardableResult
    public func createList(
        name: String, folder: Folder? = nil, colorHex: String? = nil, symbolName: String? = nil
    ) throws -> TaskList {
        let siblings = try lists(in: folder)
        let list = TaskList(
            name: name, colorHex: colorHex, symbolName: symbolName, folder: folder,
            sortOrder: SortOrder.after(siblings.map(\.sortOrder)), now: now())
        context.insert(list)
        try context.save()
        return list
    }

    public func update(_ list: TaskList, _ change: (TaskList) -> Void) throws {
        change(list)
        list.updatedAt = now()
        try context.save()
    }

    /// Moves a list into a folder (nil = no folder), placing it last there.
    public func move(_ list: TaskList, to folder: Folder?) throws {
        guard list.folder?.persistentModelID != folder?.persistentModelID else { return }
        let sortOrder = SortOrder.after(try lists(in: folder).map(\.sortOrder))
        list.folder = folder
        list.sortOrder = sortOrder
        list.updatedAt = now()
        try context.save()
    }

    public func reorder(_ list: TaskList, to index: Int, in siblings: [TaskList]) throws {
        let stamp = now()
        for changed in SortOrder.move(list, to: index, in: siblings) { changed.updatedAt = stamp }
        try context.save()
    }

    /// Deletes a list and (by cascade) all its tasks.
    public func delete(_ list: TaskList) throws {
        context.delete(list)
        try context.save()
    }

    // MARK: - Tags

    /// Returns the tag whose normalized name matches, creating it if needed (unknown `@tags` are created
    /// automatically, PROJECT.md §5.4). Names are stored without a leading `@`.
    @discardableResult
    public func tag(named rawName: String, colorHex: String? = nil) throws -> Tag {
        let name = Self.normalizedTagName(rawName)
        let existing = try context.fetch(FetchDescriptor<Tag>())
        if let match = existing.first(where: { Self.matchKey($0.name) == Self.matchKey(name) }) {
            return match
        }
        let tag = Tag(name: name, colorHex: colorHex, sortOrder: SortOrder.after(existing.map(\.sortOrder)))
        context.insert(tag)
        try context.save()
        return tag
    }

    public func update(_ tag: Tag, _ change: (Tag) -> Void) throws {
        change(tag)
        try context.save()
    }

    public func reorder(_ tag: Tag, to index: Int, in siblings: [Tag]) throws {
        SortOrder.move(tag, to: index, in: siblings)
        try context.save()
    }

    /// Deletes a tag; tasks keep existing without it.
    public func delete(_ tag: Tag) throws {
        let stamp = now()
        for task in tag.tasks ?? [] { task.updatedAt = stamp }
        context.delete(tag)
        try context.save()
    }

    /// Trims whitespace and a leading `@`.
    public nonisolated static func normalizedTagName(_ raw: String) -> String {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while name.hasPrefix("@") { name.removeFirst() }
        return name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Case- and diacritic-insensitive key, so `Work` and `work` are the same tag.
    nonisolated static func matchKey(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    // MARK: - Helpers

    private func lists(in folder: Folder?) throws -> [TaskList] {
        if let folder { return folder.lists ?? [] }
        return try context.fetch(FetchDescriptor<TaskList>(predicate: #Predicate { $0.folder == nil }))
    }
}
