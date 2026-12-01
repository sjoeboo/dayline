import Foundation

/// Dayline JSON: the export read back as-is. Merging by UUID happens in `ImportApplier`.
public struct DaylineJSONImporter: Importer {
    public init() {}
    public var source: ImportSource { .dayline }

    public func plan(_ data: Data, context: ImportContext) throws -> ImportPlan {
        guard !data.isEmpty else { throw ImportError.empty }
        let document = try DaylineExport.decode(data)
        var warnings: [ImportWarning] = []
        let listIDs = Set(document.lists.map(\.id))
        let tagIDs = Set(document.tags.map(\.id))
        let folderIDs = Set(document.folders.map(\.id))
        let orphanLists = document.lists.count { $0.folderID.map { !folderIDs.contains($0) } ?? false }
        if orphanLists > 0 { warnings.append(ImportWarning("\(orphanLists) list(s) refer to a missing folder.")) }
        let orphanTasks = document.tasks.count { $0.listID.map { !listIDs.contains($0) } ?? false }
        if orphanTasks > 0 {
            warnings.append(ImportWarning("\(orphanTasks) task(s) refer to a missing list and will go to the Inbox."))
        }
        let missingTags = document.tasks.contains { !Set($0.tagIDs).isSubset(of: tagIDs) }
        if missingTags { warnings.append(ImportWarning("Some tasks refer to tags that aren't in the file.")) }
        return ImportPlan(source: .dayline, payload: document, warnings: warnings)
    }
}
