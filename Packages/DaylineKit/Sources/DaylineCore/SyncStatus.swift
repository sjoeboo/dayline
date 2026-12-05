import Foundation

/// What the sync indicator shows (PROJECT.md D28), folded from CloudKit mirroring events and the iCloud account
/// status. Pure, so the rules are tested without CloudKit; the app's `CloudKitSyncBackend` feeds it.
public struct SyncStatus: Equatable, Sendable {
    public enum State: Equatable, Sendable {
        /// Sync is turned off in Settings (or the build has no iCloud).
        case disabled
        /// No iCloud account, or it's restricted.
        case noAccount
        case idle
        case syncing
        case error
    }

    public enum Activity: Equatable, Sendable { case setup, `import`, export }

    public enum Account: Equatable, Sendable { case available, noAccount, restricted, temporarilyUnavailable, unknown }

    public private(set) var state: State
    public private(set) var lastImport: Date?
    public private(set) var lastExport: Date?
    /// Human-readable, for Settings → Sync.
    public private(set) var lastError: String?
    private var running: Set<Activity> = []
    private var account: Account = .unknown

    /// - Parameter lastSync: When a backend that remembers it (the server's) last synced.
    public init(enabled: Bool, lastSync: Date? = nil) {
        state = enabled ? .idle : .disabled
        lastImport = enabled ? lastSync : nil
    }

    /// The latest successful import or export.
    public var lastSync: Date? { [lastImport, lastExport].compactMap { $0 }.max() }

    public mutating func accountChanged(_ account: Account) {
        guard state != .disabled else { return }
        self.account = account
        switch account {
        case .noAccount, .restricted:
            state = .noAccount
            lastError =
                account == .restricted
                ? String(localized: "iCloud is restricted on this device.")
                : String(localized: "Sign in to iCloud to sync.")
        case .available, .unknown, .temporarilyUnavailable:
            if state == .noAccount {
                state = running.isEmpty ? .idle : .syncing
                lastError = nil
            }
        }
    }

    /// A server account that isn't signed in (D46): shown like a missing iCloud account, with the server's reason.
    public mutating func needsSignIn(_ message: String) {
        guard state != .disabled else { return }
        running = []
        state = .noAccount
        lastError = message
    }

    public mutating func signedIn() {
        guard state == .noAccount else { return }
        state = .idle
        lastError = nil
    }

    public mutating func started(_ activity: Activity) {
        guard state != .disabled, state != .noAccount else { return }
        running.insert(activity)
        state = .syncing
    }

    /// - Parameter error: A description of the failure, or nil if it succeeded.
    public mutating func ended(_ activity: Activity, at date: Date, error: String?) {
        guard state != .disabled, state != .noAccount else { return }
        running.remove(activity)
        if let error {
            lastError = error
            state = .error
            return
        }
        switch activity {
        case .import: lastImport = date
        case .export: lastExport = date
        case .setup: break
        }
        lastError = nil
        state = running.isEmpty ? .idle : .syncing
    }
}
