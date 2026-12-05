import DaylineCore
import Observation

/// The sync service this device launched with and its backend (D46). Views read status and settings through this
/// rather than a concrete backend. Both backends exist so Settings can show and prepare either; only the active one
/// syncs.
@MainActor
@Observable
final class SyncController {
    let service: SyncService
    let iCloud: CloudKitSyncBackend
    let server: ServerSyncBackend

    init(service: SyncService, iCloud: CloudKitSyncBackend, server: ServerSyncBackend) {
        self.service = service
        self.iCloud = iCloud
        self.server = server
    }

    var active: any SyncBackend { service == .server ? server : iCloud }

    /// Runs after another device's changes merged, whichever backend brought them.
    var onRemoteChanges: () -> Void {
        get { active.onRemoteChanges }
        set {
            iCloud.onRemoteChanges = newValue
            server.onRemoteChanges = newValue
        }
    }

    /// Whether this device's data is shared with other devices right now, so resetting it would delete it there too.
    var isSharingData: Bool {
        switch service {
        case .iCloud: iCloud.isCloudBacked
        case .server: server.isSignedIn
        case .off: false
        }
    }

    func requestSync() { active.requestSync() }
}
