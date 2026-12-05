import Foundation

/// Server settings, from environment variables (docs/SELF_HOSTING.md).
public struct ServerConfig: Sendable {
    /// Where `dayline.sqlite` lives (`DAYLINE_DATA_DIR`, default `/data`). `:memory:` for a throwaway store.
    public var dataDirectory: String
    public var host: String
    public var port: Int
    /// The address people reach the server at (`DAYLINE_PUBLIC_URL`), for invite links. Without it, links use the
    /// request's Host header.
    public var publicURL: String?
    /// Mark cookies Secure (`DAYLINE_SECURE_COOKIES`, default true). Turn off only for plain-HTTP testing.
    public var secureCookies: Bool
    /// The first administrator, created on first run if there are no accounts (`DAYLINE_ADMIN_USERNAME`,
    /// `DAYLINE_ADMIN_PASSWORD`). Without them the server logs a one-time setup link instead.
    public var adminUsername: String?
    public var adminPassword: String?
    /// bcrypt cost; tests lower it.
    public var bcryptCost: UInt8

    public init(
        dataDirectory: String = "/data", host: String = "0.0.0.0", port: Int = 8080, publicURL: String? = nil,
        secureCookies: Bool = true, adminUsername: String? = nil, adminPassword: String? = nil, bcryptCost: UInt8 = 12
    ) {
        self.dataDirectory = dataDirectory
        self.host = host
        self.port = port
        self.publicURL = publicURL
        self.secureCookies = secureCookies
        self.adminUsername = adminUsername
        self.adminPassword = adminPassword
        self.bcryptCost = bcryptCost
    }

    public static func fromEnvironment(_ env: [String: String] = ProcessInfo.processInfo.environment) -> ServerConfig {
        func nonEmpty(_ key: String) -> String? { env[key].flatMap { $0.isEmpty ? nil : $0 } }
        return ServerConfig(
            dataDirectory: nonEmpty("DAYLINE_DATA_DIR") ?? "/data",
            host: nonEmpty("DAYLINE_HOST") ?? "0.0.0.0",
            port: nonEmpty("DAYLINE_PORT").flatMap(Int.init) ?? 8080,
            publicURL: nonEmpty("DAYLINE_PUBLIC_URL").map { $0.hasSuffix("/") ? String($0.dropLast()) : $0 },
            secureCookies: nonEmpty("DAYLINE_SECURE_COOKIES").map { !["0", "false", "no"].contains($0.lowercased()) }
                ?? true,
            adminUsername: nonEmpty("DAYLINE_ADMIN_USERNAME"),
            adminPassword: nonEmpty("DAYLINE_ADMIN_PASSWORD"))
    }

    var databasePath: String {
        dataDirectory == ":memory:"
            ? ":memory:" : URL(fileURLWithPath: dataDirectory).appending(path: "dayline.sqlite").path
    }
}

public enum ServerInfo {
    public static let version = "0.1.0"
    /// Bumped only for breaking API changes; clients check it.
    public static let apiVersion = 1
}
