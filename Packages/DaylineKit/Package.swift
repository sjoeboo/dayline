// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "DaylineKit",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(
            name: "DaylineKit",
            targets: [
                "DaylineModels", "DaylineCore", "DaylineRecurrence", "DaylineParsing", "DaylineImport",
            ]
        )
    ],
    targets: [
        // Pure-Swift leaf modules: no SwiftData, no `Date()`; callers inject now/Calendar/TimeZone.
        .target(name: "DaylineRecurrence"),
        .target(name: "DaylineParsing", dependencies: ["DaylineRecurrence"]),
        // SwiftData @Model types (CloudKit-compatible, see docs/PROJECT.md §4.1).
        .target(name: "DaylineModels", dependencies: ["DaylineRecurrence"]),
        // Repositories and services built on the models.
        .target(name: "DaylineCore", dependencies: ["DaylineModels", "DaylineRecurrence"]),
        .target(name: "DaylineImport", dependencies: ["DaylineModels", "DaylineParsing"]),

        .testTarget(name: "DaylineModelsTests", dependencies: ["DaylineModels"]),
        .testTarget(name: "DaylineCoreTests", dependencies: ["DaylineCore"]),
        .testTarget(name: "DaylineRecurrenceTests", dependencies: ["DaylineRecurrence"]),
        .testTarget(name: "DaylineParsingTests", dependencies: ["DaylineParsing"]),
        .testTarget(name: "DaylineImportTests", dependencies: ["DaylineImport"]),
    ],
    swiftLanguageModes: [.v6]
)
