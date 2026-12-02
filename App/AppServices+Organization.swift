import DaylineCore
import DaylineModels
import Foundation
import SwiftData

/// Folder, list and tag management (PROJECT.md §5.8). Each write goes through `OrganizationRepository`.
extension AppServices {
    func folder(withID id: UUID) -> Folder? {
        try? context.fetch(FetchDescriptor<Folder>(predicate: #Predicate { $0.id == id })).first
    }

    @discardableResult
    func createFolder(name: String, colorHex: String?) -> Folder? {
        var created: Folder?
        perform("Create folder") { created = try organization.createFolder(name: name, colorHex: colorHex) }
        return created
    }

    @discardableResult
    func createList(
        name: String, folderID: UUID?, colorHex: String?, symbolName: String?, kind: ListKind = .tasks
    ) -> TaskList? {
        var created: TaskList?
        perform("Create list") {
            created = try organization.createList(
                name: name, folder: folderID.flatMap(folder(withID:)), colorHex: colorHex, symbolName: symbolName,
                kind: kind)
        }
        return created
    }

    @discardableResult
    func createTag(name: String, colorHex: String?) -> Tag? {
        var created: Tag?
        perform("Create tag") {
            let tag = try organization.tag(named: name)
            try organization.update(tag) { $0.colorHex = colorHex }
            created = tag
        }
        return created
    }

    func update(_ folder: Folder, name: String, colorHex: String?) {
        perform("Edit folder") {
            try organization.update(folder) {
                $0.name = name
                $0.colorHex = colorHex
            }
        }
    }

    func update(
        _ list: TaskList, name: String, folderID: UUID?, colorHex: String?, symbolName: String?, kind: ListKind
    ) {
        perform("Edit list") {
            try organization.update(list) {
                $0.name = name
                $0.colorHex = colorHex
                $0.symbolName = symbolName
                $0.listKind = kind
            }
            try organization.move(list, to: folderID.flatMap(folder(withID:)))
        }
    }

    func update(_ tag: Tag, name: String, colorHex: String?) {
        perform("Edit tag") {
            try organization.update(tag) {
                $0.name = name
                $0.colorHex = colorHex
            }
        }
    }

    func setColor(_ colorHex: String?, of item: OrganizationItem) {
        perform("Set color") {
            switch item {
            case .folder(let folder): try organization.update(folder) { $0.colorHex = colorHex }
            case .list(let list): try organization.update(list) { $0.colorHex = colorHex }
            case .tag(let tag): try organization.update(tag) { $0.colorHex = colorHex }
            }
        }
    }

    func move(_ list: TaskList, toFolder folder: Folder?, at index: Int? = nil) {
        perform("Move list") {
            try organization.move(list, to: folder)
            if let index {
                let siblings = (folder?.lists ?? (try? context.fetch(FetchDescriptor<TaskList>())) ?? [])
                    .filter { $0.folder?.id == folder?.id && !$0.isArchived }
                    .sorted { $0.sortOrder < $1.sortOrder }
                try organization.reorder(list, to: min(index, siblings.count - 1), in: siblings)
            }
        }
    }

    func duplicate(_ list: TaskList) {
        perform("Duplicate list") {
            let copy = try organization.duplicate(list, tasks: tasks)
            appState.selection = .list(copy.id)
        }
    }

    func setArchived(_ list: TaskList, _ archived: Bool) {
        if archived, appState.selection == .list(list.id) { appState.selection = .smart(.inbox) }
        perform(archived ? "Archive list" : "Restore list") { try organization.setArchived(list, archived) }
    }

    func delete(_ item: OrganizationItem) {
        switch item {
        case .folder(let folder):
            perform("Delete folder") { try organization.delete(folder) }
        case .list(let list):
            if appState.selection == .list(list.id) { appState.selection = .smart(.inbox) }
            appState.selectedTaskIDs = []
            perform("Delete list") { try organization.delete(list) }
        case .tag(let tag):
            if appState.selection == .tag(tag.id) { appState.selection = .smart(.inbox) }
            perform("Delete tag") { try organization.delete(tag) }
        }
    }

    /// Drag-to-reorder within one section, using SwiftUI's `onMove` index convention.
    func reorder(_ folders: [Folder], from source: IndexSet, to destination: Int) {
        guard let (item, index) = moved(folders, source, destination) else { return }
        perform("Reorder folders") { try organization.reorder(item, to: index, in: folders) }
    }

    func reorder(_ lists: [TaskList], from source: IndexSet, to destination: Int) {
        guard let (item, index) = moved(lists, source, destination) else { return }
        perform("Reorder lists") { try organization.reorder(item, to: index, in: lists) }
    }

    func reorder(_ tags: [Tag], from source: IndexSet, to destination: Int) {
        guard let (item, index) = moved(tags, source, destination) else { return }
        perform("Reorder tags") { try organization.reorder(item, to: index, in: tags) }
    }

    private func moved<Item>(_ items: [Item], _ source: IndexSet, _ destination: Int) -> (Item, Int)? {
        guard let from = source.first, source.count == 1, items.indices.contains(from) else { return nil }
        return (items[from], from < destination ? destination - 1 : destination)
    }
}

/// A folder, list or tag, for menus and confirmations.
enum OrganizationItem {
    case folder(Folder)
    case list(TaskList)
    case tag(Tag)

    var name: String {
        switch self {
        case .folder(let folder): folder.name
        case .list(let list): list.name
        case .tag(let tag): "@" + tag.name
        }
    }

    var colorHex: String? {
        switch self {
        case .folder(let folder): folder.colorHex
        case .list(let list): list.colorHex
        case .tag(let tag): tag.colorHex
        }
    }

    /// What deleting it does (PROJECT.md §4.2 delete rules).
    var deletionMessage: String {
        switch self {
        case .folder(let folder):
            switch (folder.lists ?? []).count {
            case 0: return String(localized: "The folder is empty.")
            case 1: return String(localized: "Its list moves out of the folder. No lists or tasks are deleted.")
            case let count:
                return String(localized: "Its \(count) lists move out of the folder. No lists or tasks are deleted.")
            }
        case .list(let list):
            switch (list.tasks ?? []).count {
            case 0: return String(localized: "The list is empty.")
            case 1: return String(localized: "Its task is deleted too. This can't be undone.")
            case let count: return String(localized: "Its \(count) tasks are deleted too. This can't be undone.")
            }
        case .tag(let tag):
            switch (tag.tasks ?? []).count {
            case 0: return String(localized: "No tasks have this tag.")
            case 1: return String(localized: "One task has it; the task stays.")
            case let count: return String(localized: "\(count) tasks have it; the tasks stay.")
            }
        }
    }
}
