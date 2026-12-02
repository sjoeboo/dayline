import DaylineParsing
import Foundation

/// Where an import came from.
public enum ImportSource: String, Sendable, CaseIterable {
    case dayline, todoist, ticktick

    public var displayName: String {
        switch self {
        case .dayline: "Dayline"
        case .todoist: "Todoist"
        case .ticktick: "TickTick"
        }
    }

    /// The folder other apps' data lands in, so an import is easy to find and to undo.
    public var importFolderName: String? {
        self == .dayline ? nil : "Imported from \(displayName)"
    }
}

/// Something the user should know before importing: a dropped field, a date that couldn't be read, and so on.
public struct ImportWarning: Hashable, Sendable {
    public var message: String
    /// 1-based line in the source file, when there is one.
    public var line: Int?

    public init(_ message: String, line: Int? = nil) {
        self.message = message
        self.line = line
    }

    public var description: String { line.map { "Line \($0): \(message)" } ?? message }
}

/// What an import would create, as plain values (PROJECT.md §5.11, D32). Nothing is written until
/// `ImportApplier.apply`. The records use the export format, so every source ends up in one shape.
public struct ImportPlan: Sendable, Equatable {
    public var source: ImportSource
    public var payload: DaylineExport
    public var warnings: [ImportWarning]

    public init(source: ImportSource, payload: DaylineExport, warnings: [ImportWarning] = []) {
        self.source = source
        self.payload = payload
        self.warnings = warnings
    }

    public struct Counts: Equatable, Sendable {
        public var folders = 0
        public var lists = 0
        public var tags = 0
        public var tasks = 0
        public var completedTasks = 0
        public var subtasks = 0
        public var dismissedEvents = 0
        public var completions = 0
        public var settings = 0
    }

    public var counts: Counts {
        var counts = Counts()
        counts.folders = payload.folders.count
        counts.lists = payload.lists.count
        counts.tags = payload.tags.count
        counts.tasks = payload.tasks.count
        counts.completedTasks = payload.tasks.count(where: \.isCompleted)
        counts.subtasks = payload.tasks.reduce(0) { $0 + $1.subtasks.count }
        counts.dismissedEvents = payload.dismissedEvents.count
        counts.completions = payload.completions.count
        counts.settings = payload.settings.count
        return counts
    }
}

public enum ImportError: Error, Equatable, Sendable, LocalizedError {
    case empty
    case unrecognizedFormat
    case notDaylineExport
    case unsupportedVersion(Int)
    case malformedJSON(String)
    case missingColumns([String])
    case notText

    public var errorDescription: String? {
        switch self {
        case .empty:
            "The file is empty."
        case .unrecognizedFormat:
            "This doesn't look like a Dayline export, a Todoist CSV or a TickTick backup."
        case .notDaylineExport:
            "This JSON file isn't a Dayline export."
        case .unsupportedVersion(let version):
            "This export uses format version \(version), which is newer than this version of Dayline understands. Update Dayline and try again."
        case .malformedJSON(let detail):
            "The export file is damaged: \(detail)"
        case .missingColumns(let columns):
            "The CSV file is missing the \(columns.joined(separator: ", ")) column\(columns.count == 1 ? "" : "s")."
        case .notText:
            "The file isn't UTF-8 text."
        }
    }
}

/// Clock, calendar and parser settings an importer may need. Injected, never read from the system (§3).
public struct ImportContext: Sendable {
    public var now: Date
    public var calendar: Calendar
    public var timeZone: TimeZone
    /// The file's name, which names the list for a Todoist project export.
    public var fileName: String?

    public init(now: Date, calendar: Calendar, timeZone: TimeZone? = nil, fileName: String? = nil) {
        self.now = now
        self.calendar = calendar
        self.timeZone = timeZone ?? calendar.timeZone
        self.fileName = fileName
    }

    var parserContext: ParserContext {
        ParserContext(now: now, calendar: calendar, timeZone: timeZone)
    }
}

/// Turns a file into an `ImportPlan`. Pure: no store access.
public protocol Importer: Sendable {
    var source: ImportSource { get }
    func plan(_ data: Data, context: ImportContext) throws -> ImportPlan
}

/// Picks the importer for a file by its name and contents.
public enum ImportDetector {
    public static func importer(for data: Data, fileName: String?) throws -> any Importer {
        guard !data.isEmpty else { throw ImportError.empty }
        let ext = fileName.map { ($0 as NSString).pathExtension.lowercased() } ?? ""
        let head = String(decoding: data.prefix(4096), as: UTF8.self)
        let trimmed = head.drop(while: { $0.isWhitespace || $0 == "\u{FEFF}" })
        if ext == "json" || trimmed.first == "{" { return DaylineJSONImporter() }
        let lowered = head.lowercased()
        if lowered.contains("list name") && lowered.contains("title") { return TickTickImporter() }
        if lowered.contains("type") && lowered.contains("content") { return TodoistImporter() }
        throw ImportError.unrecognizedFormat
    }

    public static func plan(_ data: Data, context: ImportContext) throws -> ImportPlan {
        try importer(for: data, fileName: context.fileName).plan(data, context: context)
    }
}

extension Data {
    func utf8Text() throws -> String {
        guard !isEmpty else { throw ImportError.empty }
        guard let text = String(data: self, encoding: .utf8) else { throw ImportError.notText }
        return text
    }
}
