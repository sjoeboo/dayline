import Foundation

/// Where the store syncs (D47): the user's iCloud (CloudKit, D4) or a Dayline Server they run.
public enum SyncBackendKind: String, Codable, CaseIterable, Sendable {
    case iCloud
    case server
}

/// A sync backend as the app sees it (D47): a status for the indicator and Settings, a hook that runs after other
/// devices' changes merge into the store, and a way to ask for a sync.
///
/// The CloudKit backend is SwiftData's own mirroring, watched; the server backend (prompt 29) pushes and pulls
/// `SyncOperation`s from DaylineWire.
@MainActor
public protocol SyncBackend: AnyObject {
    var kind: SyncBackendKind { get }
    var status: SyncStatus { get }
    /// Runs after another device's changes merged into the store (dedupe, logical day, widgets, …).
    var onRemoteChanges: () -> Void { get set }
    /// Asks for a sync soon: after local saves, and when the app comes to the foreground. Backends that schedule
    /// their own (CloudKit) may ignore it.
    func requestSync()
}

/// Where this device syncs (D47). Device-local and read at launch: the store opens with CloudKit only for `.iCloud`.
public enum SyncService: String, CaseIterable, Sendable {
    case iCloud
    case server
    /// Nothing leaves this device.
    case off

    /// The stored choice; before D47 there was only the iCloud switch, so a missing choice follows that.
    public static func resolve(stored: String?, legacyICloudEnabled: Bool?) -> SyncService {
        if let stored, let service = SyncService(rawValue: stored) { return service }
        return legacyICloudEnabled == false ? .off : .iCloud
    }
}
