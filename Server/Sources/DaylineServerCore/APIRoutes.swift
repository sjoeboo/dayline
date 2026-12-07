import DaylineWire
import Foundation
import Hummingbird

/// The JSON API the apps use (`/api/v1`): sign-in and sync (D47, PROJECT.md §9).
struct APIRoutes {
    let store: ServerStore
    let passwords: Passwords
    let throttle: LoginThrottle

    static let maxOperationsPerPush = 5000
    static let maxPullLimit = 5000

    struct ServerResponse: ResponseCodable {
        var product = "dayline-server"
        var version = ServerInfo.version
        var apiVersion = ServerInfo.apiVersion
        var mcpEnabled: Bool
    }

    struct LoginRequest: Decodable {
        var username: String
        var password: String
        var deviceName: String?
    }

    struct DeleteAccountRequest: Decodable {
        var password: String
    }

    struct RegisterRequest: Decodable {
        var invite: String
        var username: String
        var password: String
        var deviceName: String?
    }

    struct UserResponse: ResponseCodable {
        var id: String
        var username: String
        var isAdmin: Bool

        init(_ user: User) {
            id = user.id
            username = user.username
            isAdmin = user.isAdmin
        }
    }

    struct SessionResponse: ResponseCodable {
        var token: String
        var user: UserResponse
    }

    struct PushRequest: Decodable {
        var operations: [SyncOperation]
    }

    struct PushResponse: ResponseCodable {
        var accepted: Int
    }

    struct PullResponse: ResponseCodable {
        var operations: [SyncOperation]
        /// Pass back as `after` to continue.
        var cursor: Int64
        var hasMore: Bool
    }

    func add(to router: Router<AppContext>) {
        let api = router.group("api/v1")
        api.get("server") { _, _ in ServerResponse(mcpEnabled: try await store.mcpEnabled) }
        api.post("auth/login") { request, context in try await login(request, context) }
        api.post("auth/register") { request, context in try await register(request, context) }

        let signedIn = api.group().add(middleware: BearerAuth(store: store, kinds: [.device]))
        signedIn.get("me") { _, context in UserResponse(try context.requireAuth().user) }
        signedIn.post("auth/logout") { _, context in
            let auth = try context.requireAuth()
            try await store.revokeToken(id: auth.token.id, userID: auth.user.id)
            return HTTPResponse.Status.noContent
        }
        signedIn.post("account/delete") { request, context in try await deleteAccount(request, context) }
        signedIn.post("sync/push") { request, context in try await push(request, context) }
        signedIn.get("sync/pull") { request, context in try await pull(request, context) }
    }

    private func login(_ request: Request, _ context: AppContext) async throws -> SessionResponse {
        let body = try await request.decode(as: LoginRequest.self, context: context)
        let key = LoginThrottle.key(body.username)
        guard await !throttle.isLocked(key) else {
            throw HTTPError(.tooManyRequests, message: "Too many attempts. Try again in a few minutes.")
        }
        guard let found = try await store.credentials(username: body.username),
            try await passwords.verify(body.password, hash: found.passwordHash)
        else {
            await throttle.failed(key)
            throw HTTPError(.unauthorized, message: "Wrong username or password.")
        }
        await throttle.succeeded(key)
        return try await session(for: found.user, deviceName: body.deviceName)
    }

    /// Deletes the signed-in account and everything stored for it (App Store guideline 5.1.1(v): an app that can
    /// create accounts must be able to delete them). The password is asked again, and throttled like sign-in.
    private func deleteAccount(_ request: Request, _ context: AppContext) async throws -> HTTPResponse.Status {
        let auth = try context.requireAuth()
        let body = try await request.decode(as: DeleteAccountRequest.self, context: context)
        let key = LoginThrottle.key(auth.user.username)
        guard await !throttle.isLocked(key) else {
            throw HTTPError(.tooManyRequests, message: "Too many attempts. Try again in a few minutes.")
        }
        guard let found = try await store.credentials(username: auth.user.username),
            try await passwords.verify(body.password, hash: found.passwordHash)
        else {
            await throttle.failed(key)
            // Not 401: the token is fine, and apps read 401 as "signed out".
            throw HTTPError(.forbidden, message: "Wrong password.")
        }
        do {
            try await store.deleteUser(id: auth.user.id)
        } catch StoreError.lastAdmin {
            throw HTTPError(
                .conflict,
                message: "This is the server's only administrator. Make someone else an administrator first.")
        }
        return .noContent
    }

    private func register(_ request: Request, _ context: AppContext) async throws -> SessionResponse {
        let body = try await request.decode(as: RegisterRequest.self, context: context)
        do {
            // The invite first: hashing is slow on purpose, so an anonymous request shouldn't get one for free.
            guard try await store.invite(code: body.invite) != nil else { throw StoreError.inviteInvalid }
            let hash = try await passwords.hash(body.password)
            let user = try await store.redeemInvite(code: body.invite, username: body.username, passwordHash: hash)
            return try await session(for: user, deviceName: body.deviceName)
        } catch let error as StoreError {
            throw HTTPError(error == .inviteInvalid ? .forbidden : .badRequest, message: error.description)
        }
    }

    private func session(for user: User, deviceName: String?) async throws -> SessionResponse {
        let token = try await store.createToken(
            userID: user.id, kind: .device, scope: .write, name: deviceName ?? "Device")
        return SessionResponse(token: token.secret, user: UserResponse(user))
    }

    private func push(_ request: Request, _ context: AppContext) async throws -> PushResponse {
        let auth = try context.requireAuth()
        let body = try await request.decode(as: PushRequest.self, context: context)
        guard body.operations.count <= Self.maxOperationsPerPush else {
            throw HTTPError(.contentTooLarge, message: "Send at most \(Self.maxOperationsPerPush) operations at once.")
        }
        for operation in body.operations {
            guard operation.entity.id.count <= 100, (operation.field?.count ?? 0) <= 64,
                !(operation.field?.isEmpty ?? false), operation.stamp.node.count <= 64
            else { throw HTTPError(.badRequest, message: "Malformed operation for \(operation.entity).") }
            guard store.isPlausible(operation.stamp) else {
                throw HTTPError(
                    .badRequest,
                    message: "The clock stamp on \(operation.entity) is out of range. Check this device's date.")
            }
        }
        return PushResponse(accepted: try await store.append(body.operations, userID: auth.user.id))
    }

    private func pull(_ request: Request, _ context: AppContext) async throws -> PullResponse {
        let auth = try context.requireAuth()
        let after = request.uri.queryParameters.get("after", as: Int64.self) ?? 0
        let limit = min(max(request.uri.queryParameters.get("limit", as: Int.self) ?? 1000, 1), Self.maxPullLimit)
        let page = try await store.operations(userID: auth.user.id, after: after, limit: limit)
        return PullResponse(operations: page.operations, cursor: page.cursor, hasMore: page.hasMore)
    }
}
