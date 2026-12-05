import Foundation
import Hummingbird
import Logging

/// Builds the server: opens the store, makes the first admin (or a setup link) on first run, and wires the routes.
public func buildApplication(
    _ config: ServerConfig, now: @escaping @Sendable () -> Date = Date.init, logger: Logger? = nil
) async throws -> (application: some ApplicationProtocol, store: ServerStore) {
    var logger = logger ?? Logger(label: "dayline-server")
    if logger.logLevel > .info, ProcessInfo.processInfo.environment["LOG_LEVEL"] == nil { logger.logLevel = .info }
    if config.dataDirectory != ":memory:" {
        try FileManager.default.createDirectory(atPath: config.dataDirectory, withIntermediateDirectories: true)
    }
    let store = try ServerStore(path: config.databasePath, now: now)
    let passwords = Passwords(cost: config.bcryptCost)
    try await bootstrap(store: store, passwords: passwords, config: config, logger: logger)

    let router = Router(context: AppContext.self)
    router.add(middleware: LogRequestsMiddleware(.debug))
    router.get("health") { _, _ in "ok" }
    let throttle = LoginThrottle(now: now)
    APIRoutes(store: store, passwords: passwords, throttle: throttle).add(to: router)
    WebRoutes(store: store, passwords: passwords, throttle: throttle, config: config).add(to: router)
    MCPRoutes(store: store, config: config).add(to: router)

    let application = Application(
        router: router,
        configuration: .init(address: .hostname(config.host, port: config.port), serverName: "Dayline"),
        logger: logger)
    return (application, store)
}

/// First run: with no accounts, create the admin from the environment, or log a one-time link that creates one.
func bootstrap(store: ServerStore, passwords: Passwords, config: ServerConfig, logger: Logger) async throws {
    guard try await store.userCount == 0 else { return }
    if let username = config.adminUsername, let password = config.adminPassword {
        let user = try await store.createUser(
            username: username, passwordHash: try await passwords.hash(password), isAdmin: true)
        logger.notice("Created administrator \(user.username).")
        return
    }
    let invite = try await store.createInvite(makesAdmin: true, validFor: 86400)
    let base = config.publicURL ?? "http://localhost:\(config.port)"
    logger.notice("No accounts yet. Create the administrator within 24 hours at: \(base)/invite/\(invite.code)")
}
