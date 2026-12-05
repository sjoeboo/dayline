// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "DaylineKit",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(
            name: "DaylineKit",
            targets: [
                "DaylineModels", "DaylineCore", "DaylineRecurrence", "DaylineParsing", "DaylineImport", "DaylineWire", "DaylineSync",
            ]
        ),
        // The Foundation-only modules, for the Linux sync server (D46): no SwiftData.
        .library(name: "DaylinePortable", targets: ["DaylineRecurrence", "DaylineParsing", "DaylineWire"]),
    ],
    targets: [
        // Pure-Swift leaf modules: no SwiftData, no `Date()`; callers inject now/Calendar/TimeZone.
        .target(name: "DaylineRecurrence"),
        .target(name: "DaylineParsing", dependencies: ["DaylineRecurrence"]),
        // Export records, operations, the hybrid logical clock and per-field merge (D46). Shared with the server.
        .target(name: "DaylineWire", dependencies: ["DaylineRecurrence"]),
        // SwiftData @Model types (CloudKit-compatible, see docs/PROJECT.md §4.1).
        .target(name: "DaylineModels", dependencies: ["DaylineRecurrence"]),
        // Repositories and services built on the models (and the parser, for typed schedules).
        .target(name: "DaylineCore", dependencies: ["DaylineModels", "DaylineRecurrence", "DaylineParsing"]),
        .target(
            name: "DaylineImport", dependencies: ["DaylineModels", "DaylineParsing", "DaylineRecurrence", "DaylineWire"]),

        // Sync with a Dayline Server (D46): the HTTP client, the engine and the store applier.
        .target(name: "DaylineSync", dependencies: ["DaylineImport", "DaylineModels", "DaylineWire"]),

        .testTarget(name: "DaylineModelsTests", dependencies: ["DaylineModels"]),
        .testTarget(name: "DaylineCoreTests", dependencies: ["DaylineCore", "DaylineParsing"]),
        .testTarget(name: "DaylineRecurrenceTests", dependencies: ["DaylineRecurrence"]),
        .testTarget(name: "DaylineParsingTests", dependencies: ["DaylineParsing"]),
        .testTarget(name: "DaylineSyncTests", dependencies: ["DaylineSync", "DaylineCore"]),
        .testTarget(name: "DaylineWireTests", dependencies: ["DaylineWire", "DaylineRecurrence"]),
        .testTarget(
            name: "DaylineImportTests", dependencies: ["DaylineImport", "DaylineModels", "DaylineRecurrence"],
            resources: [.copy("Fixtures")]),
    ],
    swiftLanguageModes: [.v6]
)
