import DaylineWire
import Foundation
import Hummingbird
import HummingbirdTesting
import Testing

@testable import DaylineServerCore

let t0 = Date(timeIntervalSince1970: 1_780_000_000)

func testConfig(admin: Bool = true) -> ServerConfig {
    ServerConfig(
        dataDirectory: ":memory:", port: 0, publicURL: "https://dayline.example", secureCookies: false,
        adminUsername: admin ? "admin" : nil, adminPassword: admin ? "correct horse" : nil, bcryptCost: 4)
}

func json(_ value: some Encodable) throws -> ByteBuffer {
    ByteBuffer(data: try WireCoding.encoder().encode(value))
}

func decode<T: Decodable>(_ type: T.Type, _ response: TestResponse) throws -> T {
    try WireCoding.decoder().decode(T.self, from: Data(buffer: response.body))
}

struct SessionBody: Decodable {
    var token: String
}

struct PullBody: Decodable {
    var operations: [SyncOperation]
    var cursor: Int64
    var hasMore: Bool
}

func bearer(_ token: String) -> HTTPFields { [.authorization: "Bearer \(token)", .contentType: "application/json"] }

/// Signs in through the API and returns the device token.
func login(_ client: some TestClientProtocol, _ username: String, _ password: String) async throws -> String {
    try await client.execute(
        uri: "/api/v1/auth/login", method: .post, headers: [.contentType: "application/json"],
        body: try json(["username": username, "password": password, "deviceName": "Test"])
    ) { response in
        #expect(response.status == .ok)
        return try decode(SessionBody.self, response).token
    }
}

/// A settable clock the store can read from any thread.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var date: Date
    init(_ date: Date) { self.date = date }
    var now: Date {
        get { lock.withLock { date } }
        set { lock.withLock { date = newValue } }
    }
}

func task(_ id: String = UUID().uuidString) -> EntityKey { EntityKey(.task, id) }

@Suite struct StoreTests {
    func store() throws -> ServerStore { try ServerStore(path: ":memory:", now: { t0 }) }

    @Test func appendIsIdempotentAndPagesInOrder() async throws {
        let store = try store()
        let user = try await store.createUser(username: "Ann", passwordHash: "x", isAdmin: false)
        #expect(user.username == "ann")
        let key = task()
        let ops = (0..<5).map {
            SyncOperation.set(key, "title", .string("v\($0)"), at: HLC(millis: Int64($0), counter: 0, node: "a"))
        }
        #expect(try await store.append(ops, userID: user.id) == 5)
        #expect(try await store.append(ops, userID: user.id) == 0)
        let first = try await store.operations(userID: user.id, after: 0, limit: 3)
        #expect(first.operations == Array(ops.prefix(3)) && first.hasMore)
        let rest = try await store.operations(userID: user.id, after: first.cursor, limit: 3)
        #expect(rest.operations == Array(ops.suffix(2)) && !rest.hasMore)
        #expect(try await store.replica(userID: user.id).snapshot.entities[key]?["title"] == .string("v4"))
    }

    @Test func accountsAreIsolated() async throws {
        let store = try store()
        let ann = try await store.createUser(username: "ann", passwordHash: "x", isAdmin: true)
        let bob = try await store.createUser(username: "bob", passwordHash: "x", isAdmin: false)
        try await store.append(
            [.set(task(), "title", .string("secret"), at: HLC(millis: 1, counter: 0, node: "a"))], userID: ann.id)
        #expect(try await store.operations(userID: bob.id, after: 0, limit: 10).operations.isEmpty)
        #expect(try await store.replica(userID: bob.id).entities.isEmpty)
    }

    @Test func invitesWorkOnceAndExpire() async throws {
        let clock = TestClock(t0)
        let store = try ServerStore(path: ":memory:", now: { clock.now })
        let invite = try await store.createInvite(validFor: 60)
        _ = try await store.redeemInvite(code: invite.code, username: "ann", passwordHash: "x")
        await #expect(throws: StoreError.inviteInvalid) {
            try await store.redeemInvite(code: invite.code, username: "bob", passwordHash: "x")
        }
        let late = try await store.createInvite(validFor: 60)
        clock.now = t0.addingTimeInterval(120)
        await #expect(throws: StoreError.inviteInvalid) {
            try await store.redeemInvite(code: late.code, username: "bob", passwordHash: "x")
        }
        // A taken username doesn't use up the invite.
        let third = try await store.createInvite()
        await #expect(throws: StoreError.usernameTaken) {
            try await store.redeemInvite(code: third.code, username: "ANN", passwordHash: "x")
        }
        #expect(try await store.invite(code: third.code) != nil)
    }

    @Test func tokensAuthenticateByKindAndRevoke() async throws {
        let store = try store()
        let user = try await store.createUser(username: "ann", passwordHash: "x", isAdmin: false)
        let device = try await store.createToken(userID: user.id, kind: .device, scope: .write, name: "Phone")
        #expect(try await store.authenticate(device.secret, kinds: [.device])?.user.id == user.id)
        #expect(try await store.authenticate(device.secret, kinds: [.mcp]) == nil)
        try await store.revokeToken(id: device.info.id, userID: user.id)
        #expect(try await store.authenticate(device.secret, kinds: [.device]) == nil)
    }

    @Test func theLastAdminStays() async throws {
        let store = try store()
        let admin = try await store.createUser(username: "admin", passwordHash: "x", isAdmin: true)
        await #expect(throws: StoreError.lastAdmin) { try await store.setAdmin(false, userID: admin.id) }
        await #expect(throws: StoreError.lastAdmin) { try await store.deleteUser(id: admin.id) }
    }

    @Test func deletingAnAccountDeletesItsData() async throws {
        let store = try store()
        _ = try await store.createUser(username: "admin", passwordHash: "x", isAdmin: true)
        let bob = try await store.createUser(username: "bob", passwordHash: "x", isAdmin: false)
        try await store.append(
            [.set(task(), "title", .string("x"), at: HLC(millis: 1, counter: 0, node: "a"))], userID: bob.id)
        try await store.deleteUser(id: bob.id)
        #expect(try await store.operations(userID: bob.id, after: 0, limit: 10).operations.isEmpty)
    }

    @Test func serverStampsComeAfterEverythingSeen() async throws {
        let store = try store()
        let user = try await store.createUser(username: "ann", passwordHash: "x", isAdmin: false)
        let future = HLC(millis: t0.millis + 86_400_000, counter: 7, node: "phone")
        try await store.append([.set(task(), "title", .string("x"), at: future)], userID: user.id)
        #expect(await store.nextStamp() > future)
    }

    @Test func dataSurvivesReopening() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appending(path: "dayline.sqlite").path
        let key = task()
        do {
            let store = try ServerStore(path: path, now: { t0 })
            let user = try await store.createUser(username: "ann", passwordHash: "x", isAdmin: true)
            try await store.append(
                [.set(key, "title", .string("kept"), at: HLC(millis: 5, counter: 0, node: "a"))], userID: user.id)
        }
        let reopened = try ServerStore(path: path, now: { t0 })
        let user = try #require(try await reopened.credentials(username: "ann")?.user)
        #expect(try await reopened.replica(userID: user.id).snapshot.entities[key]?["title"] == .string("kept"))
    }
}

@Suite struct APITests {
    @Test func serverInfoIsPublic() async throws {
        let (app, _) = try await buildApplication(testConfig())
        try await app.test(.router) { client in
            try await client.execute(uri: "/api/v1/server", method: .get) { response in
                #expect(response.status == .ok)
                #expect(String(buffer: response.body).contains("\"apiVersion\":1"))
            }
            try await client.execute(uri: "/health", method: .get) { #expect($0.status == .ok) }
        }
    }

    @Test func syncNeedsADeviceToken() async throws {
        let (app, _) = try await buildApplication(testConfig())
        try await app.test(.router) { client in
            try await client.execute(uri: "/api/v1/sync/pull", method: .get) { #expect($0.status == .unauthorized) }
            try await client.execute(uri: "/api/v1/sync/pull", method: .get, headers: bearer("dl_nope")) {
                #expect($0.status == .unauthorized)
            }
        }
    }

    @Test func wrongPasswordsAreThrottled() async throws {
        let (app, _) = try await buildApplication(testConfig())
        try await app.test(.router) { client in
            for _ in 0..<10 {
                try await client.execute(
                    uri: "/api/v1/auth/login", method: .post, headers: [.contentType: "application/json"],
                    body: try json(["username": "admin", "password": "wrong password"])
                ) { #expect($0.status == .unauthorized) }
            }
            try await client.execute(
                uri: "/api/v1/auth/login", method: .post, headers: [.contentType: "application/json"],
                body: try json(["username": "admin", "password": "correct horse"])
            ) { #expect($0.status == .tooManyRequests) }
        }
    }

    /// Two devices: one pushes edits made offline, the other pulls them and its replica matches.
    @Test func twoDevicesConverge() async throws {
        let (app, _) = try await buildApplication(testConfig())
        try await app.test(.router) { client in
            let phone = try await login(client, "admin", "correct horse")
            let mac = try await login(client, "admin", "correct horse")

            let id = UUID()
            let export = DaylineExport(
                exportedAt: t0,
                tasks: [TaskRecord(id: id, title: "Call mom", dueDay: "2026-12-06", createdAt: t0, updatedAt: t0)],
                settings: ["rolloverHour": .int(4)])
            var phoneClock = HybridClock(node: "phone")
            let ops = ChangeDetector.operations(
                from: WireSnapshot(), to: try WireSnapshot(export), clock: &phoneClock, now: t0)
            try await client.execute(
                uri: "/api/v1/sync/push", method: .post, headers: bearer(phone), body: try json(["operations": ops])
            ) { response in
                #expect(response.status == .ok)
                #expect(String(buffer: response.body).contains("\"accepted\":\(ops.count)"))
            }
            let pulled = try await client.execute(uri: "/api/v1/sync/pull?after=0", method: .get, headers: bearer(mac))
            {
                try decode(PullBody.self, $0)
            }
            var replica = Replica()
            replica.apply(contentsOf: pulled.operations)
            #expect(replica.snapshot.export(exportedAt: t0) == export)
            try await client.execute(
                uri: "/api/v1/sync/pull?after=\(pulled.cursor)", method: .get, headers: bearer(mac)
            ) { response in
                let page = try decode(PullBody.self, response)
                #expect(page.operations.isEmpty)
            }
        }
    }

    @Test func registeringNeedsAnInvite() async throws {
        let (app, store) = try await buildApplication(testConfig())
        let invite = try await store.createInvite()
        try await app.test(.router) { client in
            let body = ["invite": invite.code, "username": "bob", "password": "long enough"]
            try await client.execute(
                uri: "/api/v1/auth/register", method: .post, headers: [.contentType: "application/json"],
                body: try json(body)
            ) { #expect($0.status == .ok) }
            try await client.execute(
                uri: "/api/v1/auth/register", method: .post, headers: [.contentType: "application/json"],
                body: try json(body.merging(["username": "carol"]) { $1 })
            ) { #expect($0.status == .forbidden) }
        }
    }
}

@Suite struct WebTests {
    /// The session cookie a sign-in response sets.
    func sessionCookie(_ response: TestResponse) -> String? {
        response.headers[values: .setCookie].first { $0.hasPrefix("dayline_session=") }
            .map { String($0.split(separator: ";")[0]) }
    }

    func signIn(_ client: some TestClientProtocol) async throws -> String {
        try await client.execute(
            uri: "/login", method: .post, headers: [.contentType: "application/x-www-form-urlencoded"],
            body: ByteBuffer(string: "username=admin&password=correct+horse")
        ) { response in
            #expect(response.status == .seeOther)
            #expect(response.headers[.location] == "/admin")
            return try #require(sessionCookie(response))
        }
    }

    func csrf(in html: String) -> String? {
        guard let range = html.range(of: #"name="csrf" value=""#) else { return nil }
        return String(html[range.upperBound...].prefix { $0 != "\"" })
    }

    @Test func adminCanInviteAndTheInviteCreatesAnAccount() async throws {
        let (app, store) = try await buildApplication(testConfig())
        try await app.test(.router) { client in
            let cookie = try await signIn(client)
            let page = try await client.execute(uri: "/admin", method: .get, headers: [.cookie: cookie]) { response in
                #expect(response.status == .ok)
                return String(buffer: response.body)
            }
            let token = try #require(csrf(in: page))
            // Without the CSRF token, nothing happens.
            try await client.execute(
                uri: "/admin/invites", method: .post,
                headers: [.cookie: cookie, .contentType: "application/x-www-form-urlencoded"],
                body: ByteBuffer(string: "")
            ) { #expect($0.status == .forbidden) }
            let created = try await client.execute(
                uri: "/admin/invites", method: .post,
                headers: [.cookie: cookie, .contentType: "application/x-www-form-urlencoded"],
                body: ByteBuffer(string: "csrf=\(token)")
            ) { String(buffer: $0.body) }
            let link = try #require(created.range(of: "https://dayline.example/invite/"))
            let code = String(created[link.upperBound...].prefix { $0 != "<" })

            try await client.execute(uri: "/invite/\(code)", method: .get) { #expect($0.status == .ok) }
            try await client.execute(
                uri: "/invite/\(code)", method: .post, headers: [.contentType: "application/x-www-form-urlencoded"],
                body: ByteBuffer(string: "username=bob&password=long+enough")
            ) { response in
                #expect(response.status == .seeOther)
                #expect(response.headers[.location] == "/account")
                let bob = try #require(sessionCookie(response))
                try await client.execute(uri: "/admin", method: .get, headers: [.cookie: bob]) {
                    #expect($0.status == .forbidden)
                }
            }
            #expect(try await store.users().map(\.username) == ["admin", "bob"])
        }
    }

    @Test func assistantTokensNeedMCPTurnedOn() async throws {
        let (app, store) = try await buildApplication(testConfig())
        try await app.test(.router) { client in
            let cookie = try await signIn(client)
            let page = try await client.execute(uri: "/account", method: .get, headers: [.cookie: cookie]) {
                String(buffer: $0.body)
            }
            #expect(page.contains("turned on assistant (MCP) access"))
            let token = try #require(csrf(in: page))
            let headers: HTTPFields = [.cookie: cookie, .contentType: "application/x-www-form-urlencoded"]
            try await client.execute(
                uri: "/account/tokens", method: .post, headers: headers,
                body: ByteBuffer(string: "csrf=\(token)&name=Claude")
            ) { #expect($0.status == .forbidden) }
            try await store.setMCPEnabled(true)
            try await client.execute(
                uri: "/account/tokens", method: .post, headers: headers,
                body: ByteBuffer(string: "csrf=\(token)&name=Claude&scope=write")
            ) { response in
                let html = String(buffer: response.body)
                #expect(html.contains("dlm_"))
                #expect(html.contains("https://dayline.example/mcp"))
            }
        }
    }

    @Test func firstRunWithoutAnAdminLogsASetupInvite() async throws {
        let (_, store) = try await buildApplication(testConfig(admin: false))
        let invites = try await store.invites()
        #expect(invites.count == 1 && invites[0].makesAdmin)
    }
}
