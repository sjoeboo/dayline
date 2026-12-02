import DaylineModels
import Foundation
import SwiftData

/// Builds the app's `ModelContainer` (PROJECT.md D3, D4).
public enum ModelContainerFactory {
    public enum Storage: Sendable, Equatable {
        /// On-disk store in the app group, mirrored to the user's private CloudKit database.
        case cloudKit
        /// On-disk store in the app group, no sync. For a "local only" debug flag and builds without iCloud.
        case localOnly
        /// Throwaway store for tests and SwiftUI previews.
        case inMemory
    }

    public static let storeName = "Dayline"

    public static var schema: Schema { Schema(versionedSchema: CurrentSchema.self) }

    /// - Parameters:
    ///   - appGroupIdentifier: The shared app group, so the widget reads the same store. If the group container isn't
    ///     available (for example an unsigned build), the store falls back to the app's own container.
    ///   - cloudKitContainer: The iCloud container to mirror to (`DAYLINE_ICLOUD_CONTAINER`). Named explicitly so the
    ///     store never depends on which container happens to be first in the entitlements.
    public static func make(
        _ storage: Storage, appGroupIdentifier: String? = nil, cloudKitContainer: String? = nil
    ) throws -> ModelContainer {
        let configuration: ModelConfiguration
        switch storage {
        case .inMemory:
            // A unique name per container: in-memory stores that share a name can share state.
            configuration = ModelConfiguration(
                "\(storeName)-\(UUID().uuidString)", schema: schema, isStoredInMemoryOnly: true,
                groupContainer: .none, cloudKitDatabase: .none)
        case .localOnly:
            configuration = ModelConfiguration(
                storeName, schema: schema, groupContainer: groupContainer(appGroupIdentifier),
                cloudKitDatabase: .none)
        case .cloudKit:
            configuration = ModelConfiguration(
                storeName, schema: schema, groupContainer: groupContainer(appGroupIdentifier),
                cloudKitDatabase: cloudKitContainer.map { .private($0) } ?? .automatic)
        }
        return try ModelContainer(for: schema, migrationPlan: DaylineMigrationPlan.self, configurations: configuration)
    }

    /// Shorthand for `make(.inMemory)`.
    public static func inMemory() throws -> ModelContainer {
        try make(.inMemory)
    }

    private static func groupContainer(_ identifier: String?) -> ModelConfiguration.GroupContainer {
        guard let identifier,
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier) != nil
        else { return .none }
        return .identifier(identifier)
    }
}
