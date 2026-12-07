import DaylineWire
import Foundation

/// One page of operations from the server.
public struct PullPage: Codable, Sendable, Equatable {
    public var operations: [SyncOperation]
    /// Pass back as `after` for the next page.
    public var cursor: Int64
    public var hasMore: Bool

    public init(operations: [SyncOperation], cursor: Int64, hasMore: Bool) {
        self.operations = operations
        self.cursor = cursor
        self.hasMore = hasMore
    }
}

/// How the engine reaches a server: the real `ServerClient`, or an in-memory one in tests.
public protocol SyncTransport: Sendable {
    /// Returns how many operations were new to the server.
    func push(_ operations: [SyncOperation]) async throws -> Int
    func pull(after cursor: Int64, limit: Int) async throws -> PullPage
}

/// Why talking to the server failed, in words for Settings.
public enum ServerError: Error, Equatable, LocalizedError {
    case invalidAddress
    case insecureAddress
    case notADaylineServer
    case unsupportedServer(apiVersion: Int)
    case signedOut
    case rejected(status: Int, message: String?)
    case offline
    case network(String)

    public var errorDescription: String? {
        switch self {
        case .invalidAddress: String(localized: "That isn't a web address.")
        case .insecureAddress:
            String(localized: "The server's address must start with https:// (plain http only works on this network).")
        case .notADaylineServer: String(localized: "No Dayline Server answered at that address.")
        case .unsupportedServer: String(localized: "This server needs a newer version of Dayline.")
        case .signedOut: String(localized: "Sign in to your Dayline Server again.")
        case .rejected(_, let message): message ?? String(localized: "The server refused the request.")
        case .offline: String(localized: "You're offline. Changes will sync later.")
        case .network(let detail): detail
        }
    }
}

/// The server's `/api/v1` (D47): sign-in and sync, over HTTPS.
public struct ServerClient: SyncTransport {
    public struct ServerInfo: Decodable, Sendable, Equatable {
        public var product: String
        public var version: String
        public var apiVersion: Int
        public var mcpEnabled: Bool
    }

    public struct Session: Decodable, Sendable, Equatable {
        public struct User: Decodable, Sendable, Equatable {
            public var id: String
            public var username: String
            public var isAdmin: Bool
        }

        public var token: String
        public var user: User
    }

    public static let supportedAPIVersion = 1

    public let baseURL: URL
    public var token: String?
    private let session: URLSession

    public init(baseURL: URL, token: String? = nil, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.token = token
        self.session = session
    }

    /// Turns what someone typed (`dayline.example.com`, a pasted invite link, …) into the server's base URL and,
    /// for an invite link, its code. Plain http is allowed only for local addresses (testing on this machine or
    /// network).
    public static func parse(_ input: String) throws -> (baseURL: URL, inviteCode: String?) {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.contains("://") { text = "https://" + text }
        guard var components = URLComponents(string: text), let host = components.host, !host.isEmpty,
            let scheme = components.scheme?.lowercased(), scheme == "https" || scheme == "http"
        else { throw ServerError.invalidAddress }
        if scheme == "http", !isLocal(host) { throw ServerError.insecureAddress }
        var invite: String?
        var path = components.path
        if let range = path.range(of: "/invite/") {
            invite = String(path[range.upperBound...]).split(separator: "/").first.map(String.init)
            path = String(path[..<range.lowerBound])
        }
        components.path = path.hasSuffix("/") ? String(path.dropLast()) : path
        components.query = nil
        components.fragment = nil
        guard let url = components.url else { throw ServerError.invalidAddress }
        return (url, invite)
    }

    static func isLocal(_ host: String) -> Bool {
        let host = host.lowercased()
        if ["localhost", "127.0.0.1", "::1", "[::1]"].contains(host) || host.hasSuffix(".local") { return true }
        let parts = host.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4 else { return false }
        return parts[0] == 10 || (parts[0] == 192 && parts[1] == 168)
            || (parts[0] == 172 && (16...31).contains(parts[1]))
    }

    // MARK: - Endpoints

    public func serverInfo() async throws -> ServerInfo {
        let info: ServerInfo
        do {
            info = try await send("GET", "server", as: ServerInfo.self)
        } catch ServerError.rejected, is DecodingError {
            throw ServerError.notADaylineServer
        }
        guard info.product == "dayline-server" else { throw ServerError.notADaylineServer }
        guard info.apiVersion <= Self.supportedAPIVersion else {
            throw ServerError.unsupportedServer(apiVersion: info.apiVersion)
        }
        return info
    }

    public func login(username: String, password: String, deviceName: String) async throws -> Session {
        try await send(
            "POST", "auth/login", body: ["username": username, "password": password, "deviceName": deviceName],
            as: Session.self)
    }

    public func register(invite: String, username: String, password: String, deviceName: String) async throws
        -> Session
    {
        try await send(
            "POST", "auth/register",
            body: ["invite": invite, "username": username, "password": password, "deviceName": deviceName],
            as: Session.self)
    }

    public func logout() async throws {
        _ = try await data("POST", "auth/logout", body: nil)
    }

    /// Deletes the signed-in account and its data on the server (asks for the password again).
    public func deleteAccount(password: String) async throws {
        struct Body: Encodable { var password: String }
        _ = try await data("POST", "account/delete", body: try WireCoding.encoder().encode(Body(password: password)))
    }

    public func push(_ operations: [SyncOperation]) async throws -> Int {
        struct Body: Encodable { var operations: [SyncOperation] }
        struct Response: Decodable { var accepted: Int }
        return try await send("POST", "sync/push", body: Body(operations: operations), as: Response.self).accepted
    }

    public func pull(after cursor: Int64, limit: Int) async throws -> PullPage {
        try await send("GET", "sync/pull?after=\(cursor)&limit=\(limit)", as: PullPage.self)
    }

    // MARK: - Plumbing

    private func send<T: Decodable>(
        _ method: String, _ path: String, body: (some Encodable)? = String?.none, as: T.Type
    )
        async throws -> T
    {
        let data = try await data(method, path, body: try body.map { try WireCoding.encoder().encode($0) })
        return try WireCoding.decoder().decode(T.self, from: data)
    }

    private func data(_ method: String, _ path: String, body: Data?) async throws -> Data {
        guard let url = URL(string: "api/v1/" + path, relativeTo: baseURL.appending(path: "/")) else {
            throw ServerError.invalidAddress
        }
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.httpMethod = method
        request.httpBody = body
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where [.notConnectedToInternet, .networkConnectionLost].contains(error.code) {
            throw ServerError.offline
        } catch {
            throw ServerError.network(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else { throw ServerError.network("No response.") }
        switch http.statusCode {
        case 200..<300: return data
        case 401 where token != nil: throw ServerError.signedOut
        default:
            struct Failure: Decodable {
                struct Detail: Decodable { var message: String? }
                var error: Detail?
            }
            let message = (try? JSONDecoder().decode(Failure.self, from: data))?.error?.message
            throw ServerError.rejected(status: http.statusCode, message: message)
        }
    }
}
