import Crypto
import DaylineWire
import Foundation

/// Everything the server stores, in one SQLite file (D47): accounts, tokens, invites, server settings and each
/// account's append-only operation log. Each account's merged `Replica` is rebuilt from its log on first use and kept
/// in memory.
public actor ServerStore {
    private let db: Database
    private let now: @Sendable () -> Date
    private var replicas: [String: Replica] = [:]
    /// The server's own clock, for changes it makes itself (MCP writes). Always later than every stamp it has seen.
    private var clock: HybridClock

    static let schemaVersion: Int64 = 2

    /// - Parameter path: The database file, or `:memory:`.
    public init(path: String, now: @escaping @Sendable () -> Date = Date.init) throws {
        let db = try Database(path: path)
        try Self.migrate(db)
        self.db = db
        self.now = now
        var clock = HybridClock(node: "server")
        if let latest = try db.query("SELECT MAX(stamp) AS stamp FROM ops").first?.text("stamp").flatMap(HLC.init) {
            clock.observe(latest)
        }
        self.clock = clock
    }

    private static func migrate(_ db: Database) throws {
        let version = try db.query("PRAGMA user_version").first?.int("user_version") ?? 0
        guard version < schemaVersion else { return }
        if version < 1 { try createVersion1(db) }
        // 2: changes made by assistants over MCP, for undo (prompt 30).
        if version < 2 {
            try db.transaction {
                try db.execute(
                    """
                    CREATE TABLE assistant_changes (
                        id TEXT PRIMARY KEY, user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                        token_name TEXT NOT NULL, summary TEXT NOT NULL, entities TEXT NOT NULL,
                        created_at INTEGER NOT NULL, undone_at INTEGER)
                    """)
                try db.execute("CREATE INDEX assistant_changes_by_user ON assistant_changes (user_id, created_at)")
                try db.execute("PRAGMA user_version = 2")
            }
        }
    }

    private static func createVersion1(_ db: Database) throws {
        try db.transaction {
            try db.execute(
                """
                CREATE TABLE users (
                    id TEXT PRIMARY KEY, username TEXT NOT NULL UNIQUE, password_hash TEXT NOT NULL,
                    is_admin INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL)
                """)
            try db.execute(
                """
                CREATE TABLE tokens (
                    id TEXT PRIMARY KEY, user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                    kind TEXT NOT NULL, scope TEXT NOT NULL, name TEXT NOT NULL, token_hash TEXT NOT NULL UNIQUE,
                    created_at INTEGER NOT NULL, last_used_at INTEGER)
                """)
            try db.execute(
                """
                CREATE TABLE invites (
                    id TEXT PRIMARY KEY, code_hash TEXT NOT NULL UNIQUE, makes_admin INTEGER NOT NULL DEFAULT 0,
                    created_at INTEGER NOT NULL, expires_at INTEGER NOT NULL)
                """)
            try db.execute("CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)")
            // `field` is '' for a delete, so the unique index also makes repeated deletes idempotent.
            try db.execute(
                """
                CREATE TABLE ops (
                    seq INTEGER PRIMARY KEY AUTOINCREMENT,
                    user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                    kind TEXT NOT NULL, entity_id TEXT NOT NULL, field TEXT NOT NULL, value TEXT,
                    stamp TEXT NOT NULL, received_at INTEGER NOT NULL)
                """)
            try db.execute("CREATE UNIQUE INDEX ops_identity ON ops (user_id, kind, entity_id, field, stamp)")
            try db.execute("CREATE INDEX ops_by_user ON ops (user_id, seq)")
            try db.execute("PRAGMA user_version = 1")
        }
    }

    // MARK: - Users

    public var userCount: Int {
        get throws { Int(try db.query("SELECT COUNT(*) AS n FROM users").first?.int("n") ?? 0) }
    }

    /// Whether a client's clock stamp is one the server should take. The server's clock observes every pushed stamp
    /// and is shared by all accounts, so one far in the future (or with a huge counter) would push every later
    /// server-made change there, and a counter near `Int.max` would trap on the next `+ 1`.
    public nonisolated func isPlausible(_ stamp: HLC) -> Bool {
        let latest = now().millis + Self.maxClockSkew
        return stamp.millis > 0 && stamp.millis <= latest && (0...Self.maxCounter).contains(stamp.counter)
    }

    /// How far ahead of the server a device's clock may be.
    static let maxClockSkew: Int64 = 24 * 60 * 60 * 1000
    /// Stamps print the counter in six digits; more would break their sort order.
    static let maxCounter = 999_999

    /// Lowercased; nil if it isn't a valid username.
    public nonisolated static func normalizedUsername(_ raw: String) -> String? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789._-")
        guard (1...32).contains(name.count), name.allSatisfy(allowed.contains) else { return nil }
        return name
    }

    public func createUser(username raw: String, passwordHash: String, isAdmin: Bool) throws -> User {
        guard let username = Self.normalizedUsername(raw) else { throw StoreError.invalidUsername }
        let user = User(id: UUID().uuidString.lowercased(), username: username, isAdmin: isAdmin, createdAt: now())
        do {
            try db.execute(
                "INSERT INTO users (id, username, password_hash, is_admin, created_at) VALUES (?, ?, ?, ?, ?)",
                [
                    .text(user.id), .text(username), .text(passwordHash), .int(isAdmin ? 1 : 0),
                    .int(user.createdAt.millis),
                ])
        } catch let error as SQLiteError where error.isConstraint {
            throw StoreError.usernameTaken
        }
        return user
    }

    /// The user and their password hash, for signing in.
    public func credentials(username raw: String) throws -> (user: User, passwordHash: String)? {
        guard let username = Self.normalizedUsername(raw),
            let row = try db.query("SELECT * FROM users WHERE username = ?", [.text(username)]).first,
            let user = Self.user(row), let hash = row.text("password_hash")
        else { return nil }
        return (user, hash)
    }

    public func user(id: String) throws -> User? {
        try db.query("SELECT * FROM users WHERE id = ?", [.text(id)]).first.flatMap(Self.user)
    }

    public func users() throws -> [User] {
        try db.query("SELECT * FROM users ORDER BY username").compactMap(Self.user)
    }

    public func setPasswordHash(_ hash: String, userID: String) throws {
        try db.execute("UPDATE users SET password_hash = ? WHERE id = ?", [.text(hash), .text(userID)])
        guard db.changes == 1 else { throw StoreError.notFound }
    }

    public func setAdmin(_ isAdmin: Bool, userID: String) throws {
        if !isAdmin, try adminIDs() == [userID] { throw StoreError.lastAdmin }
        try db.execute("UPDATE users SET is_admin = ? WHERE id = ?", [.int(isAdmin ? 1 : 0), .text(userID)])
        guard db.changes == 1 else { throw StoreError.notFound }
    }

    /// Deletes an account with its tokens and all its data.
    public func deleteUser(id: String) throws {
        if try adminIDs() == [id] { throw StoreError.lastAdmin }
        try db.execute("DELETE FROM users WHERE id = ?", [.text(id)])
        guard db.changes == 1 else { throw StoreError.notFound }
        replicas[id] = nil
    }

    private func adminIDs() throws -> [String] {
        try db.query("SELECT id FROM users WHERE is_admin = 1").compactMap { $0.text("id") }
    }

    private static func user(_ row: Row) -> User? {
        guard let id = row.text("id"), let username = row.text("username"), let created = row.date("created_at")
        else { return nil }
        return User(id: id, username: username, isAdmin: row.bool("is_admin"), createdAt: created)
    }

    // MARK: - Tokens

    /// Creates a token and returns its secret, which is stored only as a hash and can't be shown again.
    public func createToken(userID: String, kind: TokenKind, scope: TokenScope, name: String) throws -> (
        secret: String, info: TokenInfo
    ) {
        let secret = Secrets.token(prefix: kind == .mcp ? "dlm_" : "dl_")
        let info = TokenInfo(
            id: UUID().uuidString.lowercased(), userID: userID, kind: kind, scope: scope,
            name: String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80)), createdAt: now())
        try db.execute(
            """
            INSERT INTO tokens (id, user_id, kind, scope, name, token_hash, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)
            """,
            [
                .text(info.id), .text(userID), .text(kind.rawValue), .text(scope.rawValue), .text(info.name),
                .text(Secrets.hash(secret)), .int(info.createdAt.millis),
            ])
        return (secret, info)
    }

    /// The account and token a secret belongs to, if it's one of `kinds`. Records when it was last used (at most every
    /// few minutes, to keep reads cheap).
    public func authenticate(_ secret: String, kinds: Set<TokenKind>) throws -> Authenticated? {
        guard
            let row = try db.query(
                """
                SELECT tokens.*, users.username, users.is_admin, users.created_at AS user_created_at
                FROM tokens JOIN users ON users.id = tokens.user_id WHERE token_hash = ?
                """, [.text(Secrets.hash(secret))]
            ).first,
            let token = Self.token(row), kinds.contains(token.kind),
            let username = row.text("username"), let userCreated = row.date("user_created_at")
        else { return nil }
        let stamp = now()
        if token.lastUsedAt.map({ stamp.timeIntervalSince($0) > 300 }) ?? true {
            try db.execute("UPDATE tokens SET last_used_at = ? WHERE id = ?", [.int(stamp.millis), .text(token.id)])
        }
        let user = User(id: token.userID, username: username, isAdmin: row.bool("is_admin"), createdAt: userCreated)
        return Authenticated(user: user, token: token)
    }

    public func tokens(userID: String, kinds: Set<TokenKind>) throws -> [TokenInfo] {
        try db.query("SELECT * FROM tokens WHERE user_id = ? ORDER BY created_at DESC", [.text(userID)])
            .compactMap(Self.token).filter { kinds.contains($0.kind) }
    }

    public func revokeToken(id: String, userID: String) throws {
        try db.execute("DELETE FROM tokens WHERE id = ? AND user_id = ?", [.text(id), .text(userID)])
    }

    /// Signs out everywhere else, e.g. after a password change.
    public func revokeTokens(userID: String, kinds: Set<TokenKind>, except keep: String? = nil) throws {
        for token in try tokens(userID: userID, kinds: kinds) where token.id != keep {
            try revokeToken(id: token.id, userID: userID)
        }
    }

    private static func token(_ row: Row) -> TokenInfo? {
        guard let id = row.text("id"), let userID = row.text("user_id"),
            let kind = row.text("kind").flatMap(TokenKind.init), let scope = row.text("scope").flatMap(TokenScope.init),
            let created = row.date("created_at")
        else { return nil }
        return TokenInfo(
            id: id, userID: userID, kind: kind, scope: scope, name: row.text("name") ?? "", createdAt: created,
            lastUsedAt: row.date("last_used_at"))
    }

    // MARK: - Invites

    /// Creates an invite and returns its code (stored only as a hash).
    public func createInvite(makesAdmin: Bool = false, validFor: TimeInterval = 7 * 86400) throws -> (
        code: String, info: InviteInfo
    ) {
        let code = Secrets.token(prefix: "")
        let created = now()
        let info = InviteInfo(
            id: String(Secrets.hash(code).prefix(8)), createdAt: created,
            expiresAt: created.addingTimeInterval(validFor), makesAdmin: makesAdmin)
        try db.execute(
            "INSERT INTO invites (id, code_hash, makes_admin, created_at, expires_at) VALUES (?, ?, ?, ?, ?)",
            [
                .text(info.id), .text(Secrets.hash(code)), .int(makesAdmin ? 1 : 0), .int(created.millis),
                .int(info.expiresAt.millis),
            ])
        return (code, info)
    }

    /// Unexpired invites, newest first.
    public func invites() throws -> [InviteInfo] {
        try db.query("SELECT * FROM invites WHERE expires_at > ? ORDER BY created_at DESC", [.int(now().millis)])
            .compactMap(Self.invite)
    }

    public func invite(code: String) throws -> InviteInfo? {
        try db.query(
            "SELECT * FROM invites WHERE code_hash = ? AND expires_at > ?",
            [.text(Secrets.hash(code)), .int(now().millis)]
        ).first.flatMap(Self.invite)
    }

    public func revokeInvite(id: String) throws {
        try db.execute("DELETE FROM invites WHERE id = ?", [.text(id)])
    }

    /// Creates the account and uses up the invite, together.
    public func redeemInvite(code: String, username: String, passwordHash: String) throws -> User {
        try db.transaction {
            guard let invite = try invite(code: code) else { throw StoreError.inviteInvalid }
            let user = try createUser(username: username, passwordHash: passwordHash, isAdmin: invite.makesAdmin)
            try db.execute("DELETE FROM invites WHERE id = ?", [.text(invite.id)])
            return user
        }
    }

    private static func invite(_ row: Row) -> InviteInfo? {
        guard let id = row.text("id"), let created = row.date("created_at"), let expires = row.date("expires_at")
        else { return nil }
        return InviteInfo(id: id, createdAt: created, expiresAt: expires, makesAdmin: row.bool("makes_admin"))
    }

    // MARK: - Server settings

    public func setting(_ key: String) throws -> String? {
        try db.query("SELECT value FROM settings WHERE key = ?", [.text(key)]).first?.text("value")
    }

    public func setSetting(_ key: String, _ value: String) throws {
        try db.execute(
            "INSERT INTO settings (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
            [.text(key), .text(value)])
    }

    public var mcpEnabled: Bool {
        get throws { try setting("mcp.enabled") == "true" }
    }

    public func setMCPEnabled(_ enabled: Bool) throws {
        try setSetting("mcp.enabled", enabled ? "true" : "false")
    }

    // MARK: - Operations

    /// Appends operations to an account's log, skipping ones it already has (pushing again after a lost response is
    /// safe), and merges them. Returns how many were new.
    @discardableResult
    public func append(_ operations: [SyncOperation], userID: String) throws -> Int {
        guard !operations.isEmpty else { return 0 }
        var replica = try replica(userID: userID)
        let received = now().millis
        let encoder = WireCoding.encoder()
        let accepted = try db.transaction {
            var accepted = 0
            for operation in operations {
                let value = try operation.value.map { String(decoding: try encoder.encode($0), as: UTF8.self) }
                try db.execute(
                    """
                    INSERT OR IGNORE INTO ops (user_id, kind, entity_id, field, value, stamp, received_at)
                    VALUES (?, ?, ?, ?, ?, ?, ?)
                    """,
                    [
                        .text(userID), .text(operation.entity.kind.rawValue), .text(operation.entity.id),
                        .text(operation.field ?? ""), value.map(SQLValue.text) ?? .null,
                        .text(operation.stamp.description), .int(received),
                    ])
                if db.changes == 1 { accepted += 1 }
            }
            return accepted
        }
        for operation in operations {
            replica.apply(operation)
            clock.observe(operation.stamp)
        }
        replicas[userID] = replica
        return accepted
    }

    /// Operations after `cursor` (a sequence number from an earlier pull; 0 for everything), oldest first.
    public func operations(userID: String, after cursor: Int64, limit: Int) throws -> (
        operations: [SyncOperation], cursor: Int64, hasMore: Bool
    ) {
        let rows = try db.query(
            "SELECT * FROM ops WHERE user_id = ? AND seq > ? ORDER BY seq LIMIT ?",
            [.text(userID), .int(cursor), .int(Int64(limit + 1))])
        let page = rows.prefix(limit)
        return (page.compactMap(Self.operation), page.last?.int("seq") ?? cursor, rows.count > limit)
    }

    /// An account's merged state.
    public func replica(userID: String) throws -> Replica {
        if let replica = replicas[userID] { return replica }
        var replica = Replica()
        for row in try db.query("SELECT * FROM ops WHERE user_id = ? ORDER BY seq", [.text(userID)]) {
            if let operation = Self.operation(row) { replica.apply(operation) }
        }
        replicas[userID] = replica
        return replica
    }

    /// A stamp for a change the server makes itself (MCP), later than everything it has seen.
    public func nextStamp() -> HLC {
        clock.next(physical: now())
    }

    private static func operation(_ row: Row) -> SyncOperation? {
        guard let kind = row.text("kind").flatMap(EntityKind.init), let id = row.text("entity_id"),
            let field = row.text("field"), let stamp = row.text("stamp").flatMap(HLC.init)
        else { return nil }
        let entity = EntityKey(kind, id)
        guard !field.isEmpty else { return .delete(entity, at: stamp) }
        let value = row.text("value").flatMap { try? WireCoding.decoder().decode(JSONValue.self, from: Data($0.utf8)) }
        return .set(entity, field, value ?? .null, at: stamp)
    }

    // MARK: - Assistant changes (MCP)

    /// Reads an account's tasks as an assistant sees them.
    public func readTasks<R: Sendable>(
        userID: String, timeZone: TimeZone, _ body: @Sendable (AssistantTasks) throws -> R
    ) throws -> R {
        let export = try replica(userID: userID).snapshot.export(exportedAt: now())
        return try body(AssistantTasks(export: export, now: now(), timeZone: timeZone))
    }

    /// Runs an assistant's edit and stores it as operations, stamped by the server's clock (so it wins over everything
    /// the server has seen), and records it so the account's owner can undo it. Only the entities the edit changed
    /// are written; fields this server doesn't know are left alone. Returns the change's id, or nil if nothing
    /// changed.
    public func editTasks<R: Sendable>(
        userID: String, tokenName: String, timeZone: TimeZone,
        _ body: @Sendable (inout AssistantTasks) throws -> (result: R, summary: String)
    ) throws -> (result: R, changeID: String?) {
        let base = try replica(userID: userID).snapshot
        let time = now()
        let before = base.export(exportedAt: time)
        var tasks = AssistantTasks(export: before, now: time, timeZone: timeZone)
        let (result, summary) = try body(&tasks)
        let old = try WireSnapshot(before)
        let new = try WireSnapshot(tasks.export)
        var target = base
        var changed: [ChangedEntity] = []
        for key in Set(old.entities.keys).union(new.entities.keys).sorted()
        where old.entities[key] != new.entities[key] {
            target.entities[key] = new.entities[key]
            changed.append(ChangedEntity(entity: key, before: base.entities[key], after: new.entities[key]))
        }
        guard !changed.isEmpty else { return (result, nil) }
        try append(ChangeDetector.operations(from: base, to: target, clock: &clock, now: time), userID: userID)
        let id = UUID().uuidString.lowercased()
        let entities = String(decoding: try WireCoding.encoder().encode(changed), as: UTF8.self)
        try db.execute(
            """
            INSERT INTO assistant_changes (id, user_id, token_name, summary, entities, created_at)
            VALUES (?, ?, ?, ?, ?, ?)
            """, [.text(id), .text(userID), .text(tokenName), .text(summary), .text(entities), .int(time.millis)])
        return (result, id)
    }

    /// Takes back an assistant's change: each field it set goes back to what it was, unless someone has changed that
    /// field since (their edit stays). Entities it created go, unless they were edited since. Returns false if
    /// there's no such change for this account or it was already undone.
    @discardableResult
    public func undoAssistantChange(id: String, userID: String) throws -> Bool {
        guard
            let row = try db.query(
                "SELECT entities FROM assistant_changes WHERE id = ? AND user_id = ? AND undone_at IS NULL",
                [.text(id), .text(userID)]
            ).first,
            let json = row.text("entities")
        else { return false }
        let changed = try WireCoding.decoder().decode([ChangedEntity].self, from: Data(json.utf8))
        let time = now()
        let stamp = try JSONValue(encoding: time)
        let base = try replica(userID: userID).snapshot
        var target = base
        for change in changed {
            // Deleted since: deletes are final.
            guard let current = base.entities[change.entity] else { continue }
            guard let before = change.before else {
                if current == change.after { target.entities[change.entity] = nil }
                continue
            }
            let after = change.after ?? [:]
            var fields = current
            var restored = false
            for field in Set(before.keys).union(after.keys) where field != "updatedAt" && current[field] == after[field]
            {
                fields[field] = before[field]
                restored = true
            }
            if restored, fields["updatedAt"] != nil { fields["updatedAt"] = stamp }
            target.entities[change.entity] = fields
        }
        try append(ChangeDetector.operations(from: base, to: target, clock: &clock, now: time), userID: userID)
        try db.execute(
            "UPDATE assistant_changes SET undone_at = ? WHERE id = ?", [.int(time.millis), .text(id)])
        return true
    }

    /// An account's recent assistant changes, newest first.
    public func assistantChanges(userID: String, limit: Int = 30) throws -> [AssistantChange] {
        try db.query(
            "SELECT * FROM assistant_changes WHERE user_id = ? ORDER BY created_at DESC LIMIT ?",
            [.text(userID), .int(Int64(limit))]
        ).compactMap { row in
            guard let id = row.text("id"), let created = row.int("created_at") else { return nil }
            return AssistantChange(
                id: id, tokenName: row.text("token_name") ?? "", summary: row.text("summary") ?? "",
                createdAt: Date(millis: created), undoneAt: row.int("undone_at").map(Date.init(millis:)))
        }
    }
}

/// One entity an assistant changed: its fields before (nil: it created it) and after.
struct ChangedEntity: Codable {
    var entity: EntityKey
    var before: [String: JSONValue]?
    var after: [String: JSONValue]?
}

/// Random secrets and their stored hashes.
enum Secrets {
    /// 32 random bytes, base64url, with a recognisable prefix.
    static func token(prefix: String) -> String {
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        let base64 = Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return prefix + base64
    }

    /// SHA-256, hex. Tokens are random, so a fast hash is enough (passwords use bcrypt).
    static func hash(_ secret: String) -> String {
        SHA256.hash(data: Data(secret.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
