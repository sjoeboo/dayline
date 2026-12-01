import DaylineCore
import DaylineImport
import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// Import and export (PROJECT.md §5.11, D32). The pure work is in `DaylineImport`; this wires it to the store and
/// the settings.
extension AppServices {
    /// Everything, plus the synced preferences (device-local ones never leave the device).
    func exportDocument(settings: SettingsStore) throws -> DaylineExport {
        let synced = settings.settings.values()
            .filter { SettingsRegistry.scopes[$0.key] == .synced }
            .compactMapValues(SettingValue.init)
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        #if os(macOS)
            let platform = "macOS"
        #else
            let platform = "iOS"
        #endif
        return try DaylineExporter.document(
            from: context, settings: synced, exportedAt: appState.now(), generator: "Dayline \(version) (\(platform))")
    }

    func exportFileName() -> String {
        DaylineExporter.fileName(for: appState.now(), calendar: appState.calendar)
    }

    /// Reads a picked file and plans the import; nothing is written.
    func planImport(from url: URL) throws -> ImportPlan {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        let context = ImportContext(now: appState.now(), calendar: appState.calendar, fileName: url.lastPathComponent)
        return try ImportDetector.plan(data, context: context)
    }

    /// Writes the plan in one save. Imported synced settings replace the current ones when `restoreSettings`.
    func applyImport(
        _ plan: ImportPlan, conflict: ImportApplier.Conflict, restoreSettings: Bool, settings: SettingsStore
    ) throws -> ImportApplier.Result {
        let result = try ImportApplier.apply(plan, to: context, conflict: conflict, now: appState.now())
        if restoreSettings, !plan.payload.settings.isEmpty {
            let current = settings.settings.values()
            let imported = plan.payload.settings.filter { SettingsRegistry.scopes[$0.key] == .synced }
            settings.settings = DaylineSettings(values: { imported[$0]?.value ?? current[$0] })
        }
        return result
    }

    func undoImport(_ result: ImportApplier.Result) {
        perform("Undo import") { try ImportApplier.undo(result, in: context) }
    }
}

/// The export as a file for `fileExporter`.
struct ExportFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
