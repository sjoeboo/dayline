import Foundation
import Testing

/// Every screen takes the theme (D50): scans the app's sources for the ways a view comes out in system colors under a
/// named theme. Like `EventKitReadOnlyTests`, it reads the files, since the views themselves aren't testable here.
struct ThemeConsistencyTests {
    struct Rule {
        let pattern: String
        let why: String
        /// Files that may use it: where the themed replacement is defined, or a screen that themes it another way.
        var allowedIn: Set<String> = []
    }

    static let rules: [Rule] = [
        Rule(
            pattern: #"(^|[^A-Za-z])Form \{"#,
            why: "use ThemedForm, so the form takes the theme's canvas and card colors",
            // Task detail themes each section itself (cards with their own spacing).
            allowedIn: ["Theming.swift", "TaskDetailView.swift"]),
        Rule(
            pattern: #"(foregroundStyle|fill|tint|AnyShapeStyle)\(\.(red|orange|green|yellow)\)"#,
            why: "use .danger / .warning / .success, which follow the theme"),
        Rule(
            pattern: #"(secondarySystemGroupedBackground|systemGroupedBackground)"#,
            why: "use .daylineCanvas / .daylineCard", allowedIn: ["Color+Dayline.swift"]),
        Rule(
            pattern: #"\.background\(\.bar\)"#, why: "use .themedBar()", allowedIn: ["Theming.swift"]),
    ]

    @Test func screensUseThemedColors() throws {
        let packageRoot = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let repoRoot = packageRoot.deletingLastPathComponent().deletingLastPathComponent()
        var offenders: [String] = []
        var scanned = 0
        let rules = try Self.rules.map { (rule: $0, regex: try Regex($0.pattern)) }
        for folder in ["App", "Shared", "Widgets", "Share"] {
            let url = repoRoot.appending(path: folder)
            guard let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil) else { continue }
            for case let file as URL in files where file.pathExtension == "swift" {
                scanned += 1
                let lines = try String(contentsOf: file, encoding: .utf8).split(
                    separator: "\n", omittingEmptySubsequences: false)
                for (index, line) in lines.enumerated() where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//")
                {
                    for (rule, regex) in rules where !rule.allowedIn.contains(file.lastPathComponent) {
                        if line.contains(regex) {
                            offenders.append("\(file.lastPathComponent):\(index + 1): \(rule.why)")
                        }
                    }
                }
            }
        }
        #expect(scanned > 50, "found the app's sources")
        #expect(offenders.isEmpty, "Unthemed: \(offenders.joined(separator: "\n"))")
    }
}
