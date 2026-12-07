import Foundation
import HummingbirdBcrypt
import NIOPosix

/// bcrypt, run off the event loops (it is deliberately slow).
struct Passwords: Sendable {
    let cost: UInt8

    func hash(_ password: String) async throws -> String {
        guard password.count >= 8 else { throw StoreError.weakPassword }
        // bcrypt reads at most 72 bytes and stops at a NUL, so longer passwords would only seem to count in full.
        guard password.utf8.count <= 72, !password.utf8.contains(0) else { throw StoreError.longPassword }
        let cost = cost
        return try await NIOThreadPool.singleton.runIfActive { Bcrypt.hash(password, cost: cost) }
    }

    func verify(_ password: String, hash: String) async throws -> Bool {
        try await NIOThreadPool.singleton.runIfActive { Bcrypt.verify(password, hash: hash) }
    }
}

/// Slows down password guessing: after `limit` failures for one username within `window`, sign-in is refused until
/// the oldest failure ages out.
actor LoginThrottle {
    private let limit: Int
    private let window: TimeInterval
    private let now: @Sendable () -> Date
    private var failures: [String: [Date]] = [:]

    init(limit: Int = 10, window: TimeInterval = 15 * 60, now: @escaping @Sendable () -> Date) {
        self.limit = limit
        self.window = window
        self.now = now
    }

    /// The throttle's key for a typed username: normalized as sign-in does, so "alice", "Alice " and "alice\n",
    /// which all sign in as alice, share one budget. Names that can't exist share one key.
    static func key(_ username: String) -> String { ServerStore.normalizedUsername(username) ?? "" }

    func isLocked(_ username: String) -> Bool {
        prune(username)
        return (failures[username]?.count ?? 0) >= limit
    }

    func failed(_ username: String) {
        prune(username)
        failures[username, default: []].append(now())
    }

    func succeeded(_ username: String) {
        failures[username] = nil
    }

    private func prune(_ username: String) {
        let cutoff = now().addingTimeInterval(-window)
        failures[username]?.removeAll { $0 < cutoff }
        if failures[username]?.isEmpty == true { failures[username] = nil }
    }
}
