// swift-tools-version: 6.2
import PackageDescription

// Dayline Server (PROJECT.md D47, §9): sync, accounts, the admin UI and MCP, for Linux containers (and macOS for
// development). Reuses the Foundation-only DaylineKit modules, so server-side rules match the apps'.
let package = Package(
    name: "DaylineServer",
    platforms: [.macOS(.v26)],
    products: [.executable(name: "dayline-server", targets: ["DaylineServer"])],
    dependencies: [
        .package(path: "../Packages/DaylineKit"),
        .package(url: "https://github.com/hummingbird-project/hummingbird.git", from: "2.0.0"),
        .package(url: "https://github.com/hummingbird-project/hummingbird-auth.git", from: "2.0.0"),
        .package(url: "https://github.com/apple/swift-crypto.git", "3.0.0"..<"5.0.0"),
    ],
    targets: [
        // The system SQLite (libsqlite3-dev on Linux).
        .systemLibrary(name: "CSQLite", pkgConfig: "sqlite3", providers: [.apt(["libsqlite3-dev"])]),
        .target(
            name: "DaylineServerCore",
            dependencies: [
                "CSQLite",
                .product(name: "DaylinePortable", package: "DaylineKit"),
                .product(name: "Hummingbird", package: "hummingbird"),
                .product(name: "HummingbirdBcrypt", package: "hummingbird-auth"),
                .product(name: "Crypto", package: "swift-crypto"),
            ]),
        .executableTarget(name: "DaylineServer", dependencies: ["DaylineServerCore"]),
        .testTarget(
            name: "DaylineServerTests",
            dependencies: [
                "DaylineServerCore",
                .product(name: "HummingbirdTesting", package: "hummingbird"),
            ]),
    ],
    swiftLanguageModes: [.v6]
)
