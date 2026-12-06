import DaylineImport
import SwiftUI

/// Settings → Import & Export (§5.11): export everything as Dayline JSON; import a Dayline export, a Todoist
/// project CSV or a TickTick backup, after a preview.
struct DataSettings: View {
    @Environment(AppServices.self) private var services
    @Environment(SettingsStore.self) private var settings
    @State private var exportFile: ExportFile?
    @State private var exportName = ""
    @State private var isExporting = false
    @State private var isImporting = false
    @State private var pending: PendingImport?
    @State private var lastImport: CompletedImport?
    @State private var message: String?

    var body: some View {
        ThemedForm {
            Section {
                Button("Export All Data…", systemImage: "square.and.arrow.up") { export() }
            } header: {
                Text("Export")
            } footer: {
                Text("A JSON file with every folder, list, tag and task, plus your synced settings.")
            }
            Section {
                Button("Import…", systemImage: "square.and.arrow.down") { isImporting = true }
                if let lastImport {
                    LabeledContent(lastImport.summary) {
                        Button("Undo Import") {
                            services.undoImport(lastImport.result)
                            self.lastImport = nil
                        }
                        .disabled(lastImport.result.createdCount == 0)
                    }
                }
            } header: {
                Text("Import")
            } footer: {
                Text(
                    "A Dayline export (.json), a Todoist project exported as CSV, or a TickTick backup (.csv). You'll see what will be imported before anything changes."
                )
            }
        }
        .formStyle(.grouped)
        .fileExporter(
            isPresented: $isExporting, document: exportFile, contentType: .json, defaultFilename: exportName
        ) { result in
            if case .failure(let error) = result { message = error.localizedDescription }
            exportFile = nil
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json, .commaSeparatedText, .plainText]) {
            result in
            switch result {
            case .success(let url):
                do {
                    pending = PendingImport(plan: try services.planImport(from: url), fileName: url.lastPathComponent)
                } catch {
                    message = error.localizedDescription
                }
            case .failure(let error):
                message = error.localizedDescription
            }
        }
        .sheet(item: $pending) { pending in
            ImportPreviewSheet(pending: pending) { conflict, restoreSettings in
                do {
                    let result = try services.applyImport(
                        pending.plan, conflict: conflict, restoreSettings: restoreSettings, settings: settings)
                    lastImport = CompletedImport(result: result, plan: pending.plan)
                } catch {
                    message = error.localizedDescription
                }
            }
            .sheetGrabber()
        }
        .alert(
            "Couldn't Import or Export",
            isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })
        ) {
            Button("OK") { message = nil }
        } message: {
            Text(message ?? "")
        }
    }

    private func export() {
        do {
            exportFile = ExportFile(data: try services.exportDocument(settings: settings).encoded())
            exportName = services.exportFileName()
            isExporting = true
        } catch {
            message = error.localizedDescription
        }
    }
}

struct PendingImport: Identifiable {
    let id = UUID()
    let plan: ImportPlan
    let fileName: String
}

private struct CompletedImport {
    let result: ImportApplier.Result
    let plan: ImportPlan

    var summary: String {
        let tasks = result.taskIDs.count
        let base = "Imported \(tasks) task\(tasks == 1 ? "" : "s") from \(plan.source.displayName)"
        return result.skipped > 0 ? "\(base), skipped \(result.skipped)" : base
    }
}

/// What the file contains, the warnings, and (for Dayline exports) how to treat items that already exist.
struct ImportPreviewSheet: View {
    let pending: PendingImport
    let onImport: (ImportApplier.Conflict, Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var conflict: ImportApplier.Conflict = .skip
    @State private var restoreSettings = true

    private var plan: ImportPlan { pending.plan }
    private var counts: ImportPlan.Counts { plan.counts }

    var body: some View {
        NavigationStack {
            ThemedForm {
                Section {
                    LabeledContent("File", value: pending.fileName)
                    LabeledContent("Format", value: plan.source.displayName)
                    if let folder = plan.source.importFolderName, counts.lists > 0 {
                        LabeledContent("Into folder", value: folder)
                    }
                }
                Section("Will Import") {
                    row(
                        "Tasks", counts.tasks,
                        detail: counts.completedTasks > 0 ? "\(counts.completedTasks) completed" : nil)
                    row("Sub-tasks", counts.subtasks)
                    row("Lists", counts.lists)
                    row("Folders", counts.folders)
                    row("Tags", counts.tags)
                    row("Dismissed events", counts.dismissedEvents)
                    row("Completion history", counts.completions)
                }
                if plan.source == .dayline {
                    Section {
                        Picker("Items that already exist", selection: $conflict) {
                            Text("Keep mine").tag(ImportApplier.Conflict.skip)
                            Text("Replace with the file's").tag(ImportApplier.Conflict.overwrite)
                        }
                        if counts.settings > 0 {
                            Toggle("Restore settings", isOn: $restoreSettings)
                        }
                    } footer: {
                        Text("Items are matched by their ID. Replacing can't be undone; new items can.")
                    }
                }
                if !plan.warnings.isEmpty {
                    Section("Warnings") {
                        ForEach(plan.warnings, id: \.self) { warning in
                            Label(warning.description, systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Import")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import") {
                        onImport(conflict, restoreSettings)
                        dismiss()
                    }
                    .disabled(
                        counts.tasks + counts.lists + counts.tags + counts.dismissedEvents + counts.completions
                            + counts.settings == 0)
                }
            }
        }
        #if os(macOS)
            .frame(minWidth: 420, minHeight: 440)
        #endif
    }

    @ViewBuilder
    private func row(_ title: LocalizedStringKey, _ count: Int, detail: String? = nil) -> some View {
        if count > 0 {
            LabeledContent(title) {
                Text(detail.map { "\(count) (\($0))" } ?? "\(count)").monospacedDigit()
            }
        }
    }
}
