import CloudKit
import CoreData
import DaylineCore
import Foundation
import Observation
import os

/// The iCloud sync backend (D4, D47): watches CloudKit mirroring and the iCloud account, and runs the remote-change
/// hooks (PROJECT.md D28). SwiftData does the syncing itself.
///
/// SwiftData's CloudKit store is an `NSPersistentCloudKitContainer` underneath, which posts `eventChangedNotification`
/// for setup, import and export. A finished import means other devices' changes have merged: dedupe, refresh the
/// logical day, reload widgets, and tell anything else listening (`.daylineRemoteChangesMerged`).
@MainActor
@Observable
final class CloudKitSyncBackend: SyncBackend {
    let kind = SyncBackendKind.iCloud
    private(set) var status: SyncStatus
    /// Whether the store opened with CloudKit (sync on and the build has the iCloud entitlement).
    let isCloudBacked: Bool
    /// Whether this build can sync at all (has the iCloud entitlements; not a NoSigning build).
    var isAvailable: Bool { containerIdentifier != nil }

    @ObservationIgnored private let containerIdentifier: String?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private let logger = Logger(subsystem: "dev.dayline.Dayline", category: "Sync")
    @ObservationIgnored var onRemoteChanges: () -> Void = {}

    /// CloudKit schedules its own imports and exports.
    func requestSync() {}

    init(isCloudBacked: Bool, containerIdentifier: String?) {
        self.isCloudBacked = isCloudBacked
        self.containerIdentifier = containerIdentifier
        status = SyncStatus(enabled: isCloudBacked)
        guard isCloudBacked else { return }
        let center = NotificationCenter.default
        observers.append(
            center.addObserver(
                forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: .main
            ) { [weak self] note in
                guard
                    let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                        as? NSPersistentCloudKitContainer.Event
                else { return }
                let activity: SyncStatus.Activity =
                    switch event.type {
                    case .import: .import
                    case .export: .export
                    default: .setup
                    }
                let ended = event.endDate
                let error = event.error.map(Self.describe)
                MainActor.assumeIsolated { self?.handle(activity, endedAt: ended, error: error) }
            })
        observers.append(
            center.addObserver(forName: .CKAccountChanged, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshAccount() }
            })
        refreshAccount()
    }

    private func handle(_ activity: SyncStatus.Activity, endedAt: Date?, error: String?) {
        guard let endedAt else {
            status.started(activity)
            return
        }
        status.ended(activity, at: endedAt, error: error)
        if let error {
            logger.error(
                "CloudKit \(String(describing: activity), privacy: .public) failed: \(error, privacy: .public)")
        }
        if activity == .import, error == nil { onRemoteChanges() }
    }

    func refreshAccount() {
        guard isCloudBacked, let containerIdentifier else { return }
        Task {
            let account: SyncStatus.Account
            do {
                account =
                    switch try await CKContainer(identifier: containerIdentifier).accountStatus() {
                    case .available: .available
                    case .noAccount: .noAccount
                    case .restricted: .restricted
                    case .temporarilyUnavailable: .temporarilyUnavailable
                    default: .unknown
                    }
            } catch {
                account = .unknown
            }
            status.accountChanged(account)
        }
    }

    /// Short, human-readable CloudKit errors.
    nonisolated static func describe(_ error: Error) -> String {
        guard let ckError = error as? CKError else { return error.localizedDescription }
        switch ckError.code {
        case .networkUnavailable, .networkFailure: return String(localized: "You're offline. Changes will sync later.")
        case .quotaExceeded: return String(localized: "Your iCloud storage is full.")
        case .notAuthenticated: return String(localized: "Sign in to iCloud to sync.")
        case .serviceUnavailable, .requestRateLimited, .zoneBusy:
            return String(localized: "iCloud is busy. Dayline will retry.")
        default: return ckError.localizedDescription
        }
    }
}

extension Notification.Name {
    /// Posted on the main queue after another device's changes merged (and dedupe ran).
    static let daylineRemoteChangesMerged = Notification.Name("DaylineRemoteChangesMerged")
}
