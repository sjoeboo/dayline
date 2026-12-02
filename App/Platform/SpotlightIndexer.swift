import AppIntents
import CoreSpotlight
import DaylineCore
import DaylineModels
import Foundation
import SwiftData
import os

#if canImport(UIKit)
    import UIKit
#elseif canImport(AppKit)
    import AppKit
#endif

/// Keeps Spotlight's copy of the open tasks and lists current (`IndexedEntity`, PROJECT.md D45), so they show up in
/// Spotlight and Siri / Apple Intelligence can find them by name. Completed tasks and archived lists are removed.
///
/// Runs after the app saves, after sync merges and when the app comes forward (debounced). Only what changed since
/// the last run is sent: the signatures already indexed are kept in Caches (`SpotlightIndex`, `IndexDiff`). If that
/// file is missing or from another `SpotlightIndex.version`, the app's index is dropped and rebuilt.
@MainActor
final class SpotlightIndexer {
    private struct State: Codable {
        var version = SpotlightIndex.version
        var today = ""
        var tasks: [String: String] = [:]
        var lists: [String: String] = [:]
    }

    private let context: ModelContext
    private var observers: [NSObjectProtocol] = []
    private var pending: Task<Void, Never>?
    private var isRunning = false
    private var runAgain = false
    private let logger = Logger(subsystem: "dev.dayline.Dayline", category: "Spotlight")
    private static let batchSize = 500

    private static var stateURL: URL {
        URL.cachesDirectory.appending(path: "SpotlightIndex.json")
    }

    init(context: ModelContext) {
        self.context = context
        guard CSSearchableIndex.isIndexingAvailable() else { return }
        var names: [(Notification.Name, AnyObject?)] = [
            (ModelContext.didSave, context), (.daylineRemoteChangesMerged, nil),
        ]
        #if canImport(UIKit)
            names.append((UIApplication.didBecomeActiveNotification, nil))
        #elseif canImport(AppKit)
            names.append((NSApplication.didBecomeActiveNotification, nil))
        #endif
        observers = names.map { name, object in
            NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.schedule() }
            }
        }
        // Out of the way of launch.
        schedule(after: .seconds(5))
    }

    private func schedule(after delay: Duration = .seconds(2)) {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.run()
        }
    }

    /// One pass at a time: a trigger during a pass runs another one after it, so a remove from an older pass can't
    /// land after a newer pass re-added the task.
    private func run() async {
        guard !isRunning else {
            runAgain = true
            return
        }
        isRunning = true
        repeat {
            runAgain = false
            await reconcile()
        } while runAgain
        isRunning = false
    }

    private func reconcile() async {
        let index = CSSearchableIndex.default()
        let today = SharedStore.today
        let calendar = SharedStore.calendar
        do {
            let tasks = try context.fetch(TaskQueries.allOpen())
            let lists = try context.fetch(FetchDescriptor<TaskList>(predicate: #Predicate { !$0.isArchived }))

            let old = loadState()
            if old == nil {
                // Unknown state: whatever is in the index can't be diffed against, so start clean.
                try await index.deleteAllSearchableItems()
            }
            let previous = old ?? State()
            var next = State(today: today.string)
            var tasksByKey: [String: TodoTask] = [:]
            for task in tasks {
                let key = task.id.uuidString
                guard tasksByKey[key] == nil else { continue }  // a sync duplicate, until dedupe merges it
                tasksByKey[key] = task
                next.tasks[key] = SpotlightIndex.signature(of: task)
            }
            var listsByKey: [String: TaskList] = [:]
            for list in lists {
                let key = list.id.uuidString
                guard listsByKey[key] == nil else { continue }
                listsByKey[key] = list
                next.lists[key] = SpotlightIndex.signature(of: list)
            }

            // Relative due text ("Tomorrow") in a task's subtitle goes stale at rollover.
            let taskDiff = IndexDiff(old: previous.tasks, new: next.tasks, refreshAll: previous.today != next.today)
            let listDiff = IndexDiff(old: previous.lists, new: next.lists)
            guard !taskDiff.isEmpty || !listDiff.isEmpty || old == nil else { return }

            let upserts = taskDiff.upsert.compactMap { tasksByKey[$0] }.map {
                TaskEntity($0, today: today, calendar: calendar)
            }
            for start in stride(from: 0, to: upserts.count, by: Self.batchSize) {
                try await index.indexAppEntities(Array(upserts[start..<min(start + Self.batchSize, upserts.count)]))
            }
            let removed = taskDiff.remove.compactMap(UUID.init(uuidString:))
            if !removed.isEmpty { try await index.deleteAppEntities(identifiedBy: removed, ofType: TaskEntity.self) }

            if !listDiff.isEmpty {
                let lists = listDiff.upsert.compactMap { listsByKey[$0] }.map { ListEntity(id: $0.id, name: $0.name) }
                if !lists.isEmpty { try await index.indexAppEntities(lists) }
                let removedLists = listDiff.remove.compactMap(UUID.init(uuidString:))
                if !removedLists.isEmpty {
                    try await index.deleteAppEntities(identifiedBy: removedLists, ofType: ListEntity.self)
                }
                // Siri's "What's in <list> in Dayline" / "Open <list> in Dayline" phrases learn the new names.
                DaylineShortcuts.updateAppShortcutParameters()
            }

            saveState(next)
            logger.notice(
                "Indexed \(upserts.count) tasks, removed \(removed.count); \(listDiff.upsert.count) lists changed")
        } catch {
            // The state isn't saved, so the next pass retries the same diff.
            logger.error("Spotlight indexing failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func loadState() -> State? {
        guard let data = try? Data(contentsOf: Self.stateURL),
            let state = try? JSONDecoder().decode(State.self, from: data),
            state.version == SpotlightIndex.version
        else { return nil }
        return state
    }

    private func saveState(_ state: State) {
        do {
            try JSONEncoder().encode(state).write(to: Self.stateURL, options: .atomic)
        } catch {
            logger.error("Couldn't save the Spotlight index state: \(error.localizedDescription, privacy: .public)")
        }
    }
}
