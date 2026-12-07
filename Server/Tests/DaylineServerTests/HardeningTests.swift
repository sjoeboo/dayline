import DaylineWire
import Foundation
import Hummingbird
import HummingbirdTesting
import Testing

@testable import DaylineServerCore

@Suite struct HardeningTests {
    let jsonHeaders: HTTPFields = [.contentType: "application/json"]

    /// "admin ", "ADMIN" and "admin\n" all sign in as admin, so they share one throttle budget.
    @Test func usernameVariantsShareTheThrottle() async throws {
        let (app, _) = try await buildApplication(testConfig())
        try await app.test(.router) { client in
            for variant in [
                "admin ", " admin", "ADMIN", "admin\n", "\tadmin", "Admin", "admin  ", "aDmin", "adMin", "admiN",
            ] {
                try await client.execute(
                    uri: "/api/v1/auth/login", method: .post, headers: jsonHeaders,
                    body: try json(["username": variant, "password": "wrong password"])
                ) { #expect($0.status == .unauthorized) }
            }
            try await client.execute(
                uri: "/api/v1/auth/login", method: .post, headers: jsonHeaders,
                body: try json(["username": "admin", "password": "correct horse"])
            ) { #expect($0.status == .tooManyRequests) }
        }
    }

    @Test func pushRejectsImplausibleStamps() async throws {
        let (app, _) = try await buildApplication(testConfig())
        try await app.test(.router) { client in
            let token = try await login(client, "admin", "correct horse")
            let farFuture = HLC(millis: 999_999_999_999_999, counter: 0, node: "x")
            let hugeCounter = HLC(millis: t0.millis, counter: Int.max, node: "x")
            for stamp in [farFuture, hugeCounter, HLC(millis: -1, counter: 0, node: "x")] {
                let op = SyncOperation.set(task(), "title", .string("x"), at: stamp)
                try await client.execute(
                    uri: "/api/v1/sync/push", method: .post, headers: bearer(token),
                    body: try json(["operations": [op]])
                ) { #expect($0.status == .badRequest) }
            }
            let fine = SyncOperation.set(
                task(), "title", .string("x"), at: HLC(millis: t0.millis, counter: 3, node: "x"))
            try await client.execute(
                uri: "/api/v1/sync/push", method: .post, headers: bearer(token), body: try json(["operations": [fine]])
            ) { #expect($0.status == .ok) }
        }
    }

    @Test func stampsKeepLargeCountersIntact() {
        let stamp = HLC(millis: 5, counter: 999_999, node: "n")
        #expect(HLC(stamp.description) == stamp)
    }

    @Test func passwordsLongerThanBcryptReadsAreRefused() async throws {
        let (app, store) = try await buildApplication(testConfig())
        let invite = try await store.createInvite()
        try await app.test(.router) { client in
            try await client.execute(
                uri: "/api/v1/auth/register", method: .post, headers: jsonHeaders,
                body: try json([
                    "invite": invite.code, "username": "bob", "password": String(repeating: "a", count: 73),
                ])
            ) { #expect($0.status == .badRequest) }
        }
        #expect(try await store.invite(code: invite.code) != nil, "a refused password doesn't use up the invite")
    }

    @Test func peopleCanDeleteTheirOwnAccount() async throws {
        let (app, store) = try await buildApplication(testConfig())
        let invite = try await store.createInvite()
        try await app.test(.router) { client in
            let token = try await client.execute(
                uri: "/api/v1/auth/register", method: .post, headers: jsonHeaders,
                body: try json(["invite": invite.code, "username": "bob", "password": "long enough"])
            ) { try decode(SessionBody.self, $0).token }
            try await client.execute(
                uri: "/api/v1/account/delete", method: .post, headers: bearer(token),
                body: try json(["password": "wrong one"])
            ) { #expect($0.status == .forbidden, "not 401, which apps take as signed out") }
            try await client.execute(
                uri: "/api/v1/account/delete", method: .post, headers: bearer(token),
                body: try json(["password": "long enough"])
            ) { #expect($0.status == .noContent) }
            try await client.execute(uri: "/api/v1/me", method: .get, headers: bearer(token)) {
                #expect($0.status == .unauthorized, "its tokens went with it")
            }
        }
        #expect(try await store.credentials(username: "bob") == nil)
    }

    @Test func theOnlyAdminCantDeleteThemself() async throws {
        let (app, _) = try await buildApplication(testConfig())
        try await app.test(.router) { client in
            let token = try await login(client, "admin", "correct horse")
            try await client.execute(
                uri: "/api/v1/account/delete", method: .post, headers: bearer(token),
                body: try json(["password": "correct horse"])
            ) { #expect($0.status == .conflict) }
        }
    }
}
