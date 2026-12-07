import DaylineCore
import DaylineImport
import DaylineSync
import Foundation
import Observation
import SwiftData
import os

#if canImport(UIKit)
    import UIKit
#endif

/// Syncs with a Dayline Server (D47, PROJECT.md §9). `ServerSyncEngine` does the work; this type keeps the account
/// (address and username in the defaults, the token in the keychain, the sync state in a file), decides when to sync
/// and reports the status.
///
/// When: at launch, when the app comes to the front, a couple of seconds after the user saves, every few minutes
/// while it runs, and from iOS background refresh. Only while this device's sync service is the server (`isActive`,
/// fixed at launch); otherwise it can still sign in, ready for the next launch.
@MainActor
@Observable
final class ServerSyncBackend: SyncBackend {
    struct Account: Equatable {
        var url: URL
        var username: String
        var userID: String
        var host: String { url.host(percentEncoded: false) ?? url.absoluteString }
    }

    let kind = SyncBackendKind.server
    let isActive: Bool
    private(set) var status: SyncStatus
    private(set) var account: Account?
    /// Signed in with a token this device still holds.
    private(set) var isSignedIn: Bool

    @ObservationIgnored var onRemoteChanges: () -> Void = {}
    /// Writes synced preferences that another device changed.
    @ObservationIgnored var applySettings: ([String: SettingValue]) -> Void = { _ in }

    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let currentSettings: () -> [String: SettingValue]
    @ObservationIgnored private var engine: ServerSyncEngine?
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var saveObserver: NSObjectProtocol?
    @ObservationIgnored private var isApplyingSettings = false
    @ObservationIgnored private var stateFile: SyncStateFile { .shared }
    @ObservationIgnored private let logger = Logger(subsystem: "dev.dayline.Dayline", category: "ServerSync")

    static let debounce = Duration.seconds(2)
    static let interval = Duration.seconds(5 * 60)

    init(
        isActive: Bool, context: ModelContext, defaults: UserDefaults = .standard, now: @escaping () -> Date,
        settings: @escaping () -> [String: SettingValue]
    ) {
        self.isActive = isActive
        self.context = context
        self.defaults = defaults
        self.now = now
        currentSettings = settings
        let account = Self.storedAccount(defaults)
        self.account = account
        isSignedIn = account != nil && ServerTokenKeychain.read() != nil
        let state = isActive ? SyncStateFile.shared.load() : nil
        status = SyncStatus(enabled: isActive, lastSync: state?.userID == account?.userID ? state?.lastSync : nil)
        guard isActive else { return }
        if isSignedIn { makeEngine(state: state) } else { status.needsSignIn(Self.signInMessage) }

        saveObserver = NotificationCenter.default.addObserver(
            forName: ModelContext.didSave, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.engine?.isApplying != true else { return }
                self.requestSync()
            }
        }
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.interval)
                await self?.syncNow()
            }
        }
    }

    private static let signInMessage = String(localized: "Sign in to your Dayline Server to sync.")

    // MARK: Syncing

    /// Syncs after a short pause, so a burst of saves makes one sync.
    func requestSync() {
        guard engine != nil else { return }
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: Self.debounce)
            guard !Task.isCancelled else { return }
            await self?.syncNow()
        }
    }

    /// Settings changed on this device. Ignores the change when it came from the server.
    func settingsChanged() {
        if !isApplyingSettings { requestSync() }
    }

    func syncNow() async {
        guard let engine else { return }
        status.started(.import)
        do {
            let result = try await engine.sync()
            if !result.changes.settings.isEmpty {
                isApplyingSettings = true
                applySettings(result.changes.settings)
                isApplyingSettings = false
            }
            status.ended(.import, at: now(), error: nil)
            stateFile.save(engine.state)
            if !result.changes.isEmpty { onRemoteChanges() }
            if result.pushed + result.pulled > 0 {
                logger.notice("Synced: pushed \(result.pushed), pulled \(result.pulled)")
            }
        } catch ServerError.signedOut {
            logger.notice("The server signed this device out")
            forgetSession()
            status.needsSignIn(ServerError.signedOut.localizedDescription)
        } catch {
            logger.error("Sync failed: \(error.localizedDescription, privacy: .public)")
            status.ended(.import, at: now(), error: error.localizedDescription)
        }
    }

    // MARK: Account

    /// Signs in, or creates an account when `address` is an invite link. Throws `ServerError` with a message to show.
    func signIn(address: String, username: String, password: String) async throws {
        let (url, invite) = try ServerClient.parse(address)
        let client = ServerClient(baseURL: url)
        _ = try await client.serverInfo()
        let session =
            if let invite {
                try await client.register(
                    invite: invite, username: username, password: password, deviceName: Self.deviceName)
            } else {
                try await client.login(username: username, password: password, deviceName: Self.deviceName)
            }
        guard ServerTokenKeychain.save(session.token) else {
            throw ServerError.network(String(localized: "Dayline couldn't save the sign-in to the keychain."))
        }
        let account = Account(url: url, username: session.user.username, userID: session.user.id)
        defaults.set(url.absoluteString, forKey: SettingsKey.serverURL)
        defaults.set(account.username, forKey: SettingsKey.serverUsername)
        defaults.set(account.userID, forKey: SettingsKey.serverUserID)
        self.account = account
        isSignedIn = true
        guard isActive else { return }
        // Another account's state would diff against the wrong data: start over.
        let state = stateFile.load()
        makeEngine(state: state?.userID == account.userID ? state : nil)
        status.signedIn()
        await syncNow()
    }

    /// Deletes the account and its data on the server, then signs out here. Tasks stay on this device. Throws
    /// `ServerError` with a message to show (a wrong password, the server's only administrator).
    func deleteAccount(password: String) async throws {
        guard let account, let token = ServerTokenKeychain.read() else { throw ServerError.signedOut }
        do {
            try await ServerClient(baseURL: account.url, token: token).deleteAccount(password: password)
        } catch ServerError.rejected(status: 404, _) {
            throw ServerError.rejected(
                status: 404,
                message: String(
                    localized:
                        "This server can't delete accounts from the app yet. Ask whoever runs it to update it or delete the account."
                ))
        }
        forgetSession()
        stateFile.delete()
        defaults.removeObject(forKey: SettingsKey.serverUsername)
        defaults.removeObject(forKey: SettingsKey.serverUserID)
        self.account = nil
        if isActive { status.needsSignIn(Self.signInMessage) }
    }

    /// Signs out and forgets the sync state. Tasks stay on this device.
    func signOut() async {
        if let account, let token = ServerTokenKeychain.read() {
            try? await ServerClient(baseURL: account.url, token: token).logout()
        }
        forgetSession()
        stateFile.delete()
        if isActive { status.needsSignIn(Self.signInMessage) }
    }

    private func forgetSession() {
        ServerTokenKeychain.delete()
        engine = nil
        pending?.cancel()
        isSignedIn = false
    }

    private func makeEngine(state: ServerSyncState?) {
        guard let account, let token = ServerTokenKeychain.read() else { return }
        let client = ServerClient(baseURL: account.url, token: token)
        let state = state ?? ServerSyncState(userID: account.userID, deviceID: deviceID)
        engine = ServerSyncEngine(
            context: context, transport: client, state: state, now: now, settings: currentSettings)
    }

    private var deviceID: String {
        if let id = defaults.string(forKey: SettingsKey.syncDeviceID) { return id }
        let id = UUID().uuidString.lowercased()
        defaults.set(id, forKey: SettingsKey.syncDeviceID)
        return id
    }

    private static func storedAccount(_ defaults: UserDefaults) -> Account? {
        guard let url = defaults.string(forKey: SettingsKey.serverURL).flatMap(URL.init(string:)),
            let username = defaults.string(forKey: SettingsKey.serverUsername),
            let userID = defaults.string(forKey: SettingsKey.serverUserID)
        else { return nil }
        return Account(url: url, username: username, userID: userID)
    }

    /// The address last signed in to, to prefill the form.
    var lastAddress: String? { defaults.string(forKey: SettingsKey.serverURL) }

    private static var deviceName: String {
        #if os(macOS)
            Host.current().localizedName ?? "Mac"
        #else
            UIDevice.current.name
        #endif
    }
}

/// `ServerSyncState` in Application Support. Written off the main thread: with many tasks the replica is large.
private final class SyncStateFile: Sendable {
    static let shared = SyncStateFile()
    private let url: URL? = try? FileManager.default
        .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        .appending(path: "Dayline/ServerSync.json")
    private let queue = DispatchQueue(label: "dev.dayline.ServerSyncState")

    func load() -> ServerSyncState? {
        guard let url else { return nil }
        return queue.sync {
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? JSONDecoder().decode(ServerSyncState.self, from: data)
        }
    }

    func save(_ state: ServerSyncState) {
        guard let url else { return }
        queue.async {
            guard let data = try? JSONEncoder().encode(state) else { return }
            try? FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    func delete() {
        guard let url else { return }
        queue.async { try? FileManager.default.removeItem(at: url) }
    }
}
