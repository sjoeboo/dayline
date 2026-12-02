#if DEBUG
    import CoreData
    import DaylineModels
    import Foundation
    import SwiftData
    import os

    /// `-DaylineInitializeCloudKitSchema`: pushes the SwiftData schema to the CloudKit Development environment, so
    /// every record type and field exists before the first sync (docs/SYNC.md). SwiftData has no API for this; the
    /// documented route is a throwaway `NSPersistentCloudKitContainer` built from the same models.
    enum CloudKitSchema {
        static func initializeIfRequested(containerIdentifier: String?) {
            guard ProcessInfo.processInfo.arguments.contains("-DaylineInitializeCloudKitSchema"),
                let containerIdentifier
            else { return }
            let logger = Logger(subsystem: "dev.dayline.Dayline", category: "Sync")
            let url = FileManager.default.temporaryDirectory.appending(path: "dayline-schema-init.store")
            let description = NSPersistentStoreDescription(url: url)
            description.cloudKitContainerOptions = NSPersistentCloudKitContainerOptions(
                containerIdentifier: containerIdentifier)
            description.shouldAddStoreAsynchronously = false
            guard let model = NSManagedObjectModel.makeManagedObjectModel(for: CurrentSchema.models) else {
                logger.error("Could not build a Core Data model from the current schema")
                return
            }
            let container = NSPersistentCloudKitContainer(name: "DaylineSchema", managedObjectModel: model)
            container.persistentStoreDescriptions = [description]
            container.loadPersistentStores { _, error in
                if let error {
                    logger.error("Schema store failed to load: \(error.localizedDescription, privacy: .public)")
                }
            }
            do {
                try container.initializeCloudKitSchema()
                logger.info("CloudKit schema initialized in \(containerIdentifier, privacy: .public)")
            } catch {
                logger.error("initializeCloudKitSchema failed: \(error.localizedDescription, privacy: .public)")
            }
            for store in container.persistentStoreCoordinator.persistentStores {
                try? container.persistentStoreCoordinator.remove(store)
            }
            try? FileManager.default.removeItem(at: url)
        }
    }
#endif
