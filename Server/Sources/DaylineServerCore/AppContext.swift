import Hummingbird

/// The request context: Hummingbird's core storage plus who is signed in.
public struct AppContext: RequestContext {
    public var coreContext: CoreRequestContextStorage
    public var auth: Authenticated?

    public init(source: ApplicationRequestContextSource) {
        coreContext = .init(source: source)
    }

    /// Sync pushes can be large on a first sync.
    public var maxUploadSize: Int { 32 * 1024 * 1024 }

    /// The signed-in user; throws 401 if there isn't one (routes behind `BearerAuth` always have one).
    func requireAuth() throws -> Authenticated {
        guard let auth else { throw HTTPError(.unauthorized) }
        return auth
    }
}

/// Requires `Authorization: Bearer <token>` with a token of one of `kinds`.
struct BearerAuth: RouterMiddleware {
    typealias Context = AppContext
    let store: ServerStore
    let kinds: Set<TokenKind>

    func handle(
        _ request: Request, context: AppContext, next: (Request, AppContext) async throws -> Response
    ) async throws -> Response {
        guard let header = request.headers[.authorization], header.lowercased().hasPrefix("bearer "),
            let auth = try await store.authenticate(String(header.dropFirst(7)), kinds: kinds)
        else {
            throw HTTPError(.unauthorized, headers: [.wwwAuthenticate: "Bearer"], message: "Sign in again.")
        }
        var context = context
        context.auth = auth
        return try await next(request, context)
    }
}
