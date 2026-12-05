import DaylineRecurrence
import Foundation

/// Dayline JSON v1: the full export, and the record shapes the sync wire format is built from (PROJECT.md §9, D32,
/// D47).
/// Documented in `docs/EXPORT_FORMAT.md`; change both together, and only additively within a version.
public struct DaylineExport: Codable, Equatable, Sendable {
    public static let formatName = "dayline-export"
    public static let currentVersion = 1

    public var format: String = Self.formatName
    public var version: Int = Self.currentVersion
    public var exportedAt: Date
    /// Free text, e.g. "Dayline 1.0 (macOS)". Informational only.
    public var generator: String?
    public var folders: [FolderRecord] = []
    public var lists: [ListRecord] = []
    public var tags: [TagRecord] = []
    public var tasks: [TaskRecord] = []
    public var dismissedEvents: [DismissedEventRecord] = []
    /// Completion history (D36). Added in v1 as an optional key; files without it import with no history.
    public var completions: [CompletionRecord] = []
    /// Synced preferences only, keyed by their stored key (device-local ones never leave the device).
    public var settings: [String: SettingValue] = [:]

    public init(
        exportedAt: Date, generator: String? = nil, folders: [FolderRecord] = [], lists: [ListRecord] = [],
        tags: [TagRecord] = [], tasks: [TaskRecord] = [], dismissedEvents: [DismissedEventRecord] = [],
        completions: [CompletionRecord] = [], settings: [String: SettingValue] = [:]
    ) {
        self.completions = completions
        self.exportedAt = exportedAt
        self.generator = generator
        self.folders = folders
        self.lists = lists
        self.tags = tags
        self.tasks = tasks
        self.dismissedEvents = dismissedEvents
        self.settings = settings
    }

    private enum CodingKeys: String, CodingKey {
        case format, version, exportedAt, generator, folders, lists, tags, tasks, dismissedEvents, completions, settings
    }

    /// Missing collections decode as empty; unknown keys are ignored, so later v1 additions stay readable.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        format = try c.decode(String.self, forKey: .format)
        version = try c.decode(Int.self, forKey: .version)
        exportedAt = try c.decode(Date.self, forKey: .exportedAt)
        generator = try c.decodeIfPresent(String.self, forKey: .generator)
        folders = try c.decodeIfPresent([FolderRecord].self, forKey: .folders) ?? []
        lists = try c.decodeIfPresent([ListRecord].self, forKey: .lists) ?? []
        tags = try c.decodeIfPresent([TagRecord].self, forKey: .tags) ?? []
        tasks = try c.decodeIfPresent([TaskRecord].self, forKey: .tasks) ?? []
        dismissedEvents = try c.decodeIfPresent([DismissedEventRecord].self, forKey: .dismissedEvents) ?? []
        completions = try c.decodeIfPresent([CompletionRecord].self, forKey: .completions) ?? []
        settings = try c.decodeIfPresent([String: SettingValue].self, forKey: .settings) ?? [:]
    }

    // MARK: - Encoding

    /// Pretty-printed, keys sorted, dates as UTC ISO 8601 with milliseconds: stable and diffable.
    public func encoded() throws -> Data {
        try WireCoding.encoder(pretty: true).encode(self)
    }

    /// Decodes and checks `format` and `version`.
    public static func decode(_ data: Data) throws -> DaylineExport {
        let decoder = WireCoding.decoder()
        struct Header: Decodable {
            var format: String?
            var version: Int?
        }
        let header: Header
        do {
            header = try decoder.decode(Header.self, from: data)
        } catch {
            throw ImportError.malformedJSON(Self.describe(error))
        }
        guard header.format == formatName, let version = header.version else { throw ImportError.notDaylineExport }
        guard version <= currentVersion else { throw ImportError.unsupportedVersion(version) }
        do {
            return try decoder.decode(DaylineExport.self, from: data)
        } catch {
            throw ImportError.malformedJSON(Self.describe(error))
        }
    }

    private static func describe(_ error: any Error) -> String {
        switch error {
        case DecodingError.dataCorrupted(let context):
            return context.debugDescription
        case DecodingError.keyNotFound(let key, let context):
            return "Missing \"\(key.stringValue)\" at \(path(context.codingPath))."
        case DecodingError.typeMismatch(_, let context), DecodingError.valueNotFound(_, let context):
            return "\(context.debugDescription) At \(path(context.codingPath))."
        default:
            return error.localizedDescription
        }
    }

    private static func path(_ keys: [any CodingKey]) -> String {
        keys.isEmpty ? "the top level" : keys.map { $0.intValue.map { "[\($0)]" } ?? ".\($0.stringValue)" }.joined()
    }
}

// MARK: - Records

public struct FolderRecord: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var colorHex: String?
    public var sortOrder: Double
    public var isCollapsed: Bool
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID, name: String, colorHex: String? = nil, sortOrder: Double = 0, isCollapsed: Bool = false,
        createdAt: Date, updatedAt: Date
    ) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
        self.sortOrder = sortOrder
        self.isCollapsed = isCollapsed
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct ListRecord: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var colorHex: String?
    public var symbolName: String?
    /// nil = not in a folder.
    public var folderID: UUID?
    public var sortOrder: Double
    public var isArchived: Bool
    /// `"tasks"` or `"checklist"` (D42); absent = tasks. Unknown values import as tasks.
    public var kind: String?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID, name: String, colorHex: String? = nil, symbolName: String? = nil, folderID: UUID? = nil,
        sortOrder: Double = 0, isArchived: Bool = false, kind: String? = nil, createdAt: Date, updatedAt: Date
    ) {
        self.kind = kind
        self.id = id
        self.name = name
        self.colorHex = colorHex
        self.symbolName = symbolName
        self.folderID = folderID
        self.sortOrder = sortOrder
        self.isArchived = isArchived
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct TagRecord: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    /// Without the leading `@`.
    public var name: String
    public var colorHex: String?
    public var sortOrder: Double

    public init(id: UUID, name: String, colorHex: String? = nil, sortOrder: Double = 0) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
        self.sortOrder = sortOrder
    }
}

public struct TaskRecord: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var notes: String
    /// 0 none, 1 low, 2 medium, 3 high.
    public var priority: Int
    /// Floating `yyyy-MM-dd`; no time zone.
    public var dueDay: String?
    /// Minutes after midnight; nil = all day.
    public var dueMinute: Int?
    public var durationMinutes: Int?
    /// Minutes before the due time.
    public var reminderOffsets: [Int]
    public var recurrence: RecurrenceRule?
    public var isCompleted: Bool
    public var completedAt: Date?
    /// nil = Inbox.
    public var listID: UUID?
    public var tagIDs: [UUID]
    public var subtasks: [SubtaskRecord]
    public var sortOrder: Double
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID, title: String, notes: String = "", priority: Int = 0, dueDay: String? = nil, dueMinute: Int? = nil,
        durationMinutes: Int? = nil, reminderOffsets: [Int] = [], recurrence: RecurrenceRule? = nil,
        isCompleted: Bool = false, completedAt: Date? = nil, listID: UUID? = nil, tagIDs: [UUID] = [],
        subtasks: [SubtaskRecord] = [], sortOrder: Double = 0, createdAt: Date, updatedAt: Date
    ) {
        self.id = id
        self.title = title
        self.notes = notes
        self.priority = priority
        self.dueDay = dueDay
        self.dueMinute = dueMinute
        self.durationMinutes = durationMinutes
        self.reminderOffsets = reminderOffsets
        self.recurrence = recurrence
        self.isCompleted = isCompleted
        self.completedAt = completedAt
        self.listID = listID
        self.tagIDs = tagIDs
        self.subtasks = subtasks
        self.sortOrder = sortOrder
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, notes, priority, dueDay, dueMinute, durationMinutes, reminderOffsets, recurrence
        case isCompleted, completedAt, listID, tagIDs, subtasks, sortOrder, createdAt, updatedAt
    }

    /// Lenient where a hand-written file might leave things out.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        priority = min(max(try c.decodeIfPresent(Int.self, forKey: .priority) ?? 0, 0), 3)
        // Validated on the way in (m11): an unreadable day, an out-of-range time or a negative reminder is dropped
        // rather than stored as something the app would misread.
        dueDay = try c.decodeIfPresent(String.self, forKey: .dueDay).flatMap { LocalDay($0)?.string }
        dueMinute =
            dueDay == nil
            ? nil
            : try c.decodeIfPresent(Int.self, forKey: .dueMinute).flatMap {
                (0..<(24 * 60)).contains($0) ? $0 : nil
            }
        durationMinutes =
            dueMinute == nil
            ? nil
            : try c.decodeIfPresent(Int.self, forKey: .durationMinutes).flatMap {
                $0 > 0 ? min($0, 24 * 60) : nil
            }
        reminderOffsets = Array(
            Set((try c.decodeIfPresent([Int].self, forKey: .reminderOffsets) ?? []).filter { $0 >= 0 })
        ).sorted()
        recurrence = try c.decodeIfPresent(RecurrenceRule.self, forKey: .recurrence)
        isCompleted = try c.decodeIfPresent(Bool.self, forKey: .isCompleted) ?? false
        completedAt = try c.decodeIfPresent(Date.self, forKey: .completedAt)
        listID = try c.decodeIfPresent(UUID.self, forKey: .listID)
        tagIDs = try c.decodeIfPresent([UUID].self, forKey: .tagIDs) ?? []
        subtasks = try c.decodeIfPresent([SubtaskRecord].self, forKey: .subtasks) ?? []
        sortOrder = try c.decodeIfPresent(Double.self, forKey: .sortOrder) ?? 0
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
    }
}

public struct SubtaskRecord: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var isCompleted: Bool
    public var sortOrder: Double

    public init(id: UUID, title: String, isCompleted: Bool = false, sortOrder: Double = 0) {
        self.id = id
        self.title = title
        self.isCompleted = isCompleted
        self.sortOrder = sortOrder
    }
}

public struct DismissedEventRecord: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var eventExternalID: String
    public var occurrenceDay: String
    public var dismissedAt: Date

    public init(id: UUID, eventExternalID: String, occurrenceDay: String, dismissedAt: Date) {
        self.id = id
        self.eventExternalID = eventExternalID
        self.occurrenceDay = occurrenceDay
        self.dismissedAt = dismissedAt
    }
}

public struct CompletionRecord: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var taskID: UUID?
    public var title: String
    public var listID: UUID?
    public var completedAt: Date
    public var wasRepeating: Bool

    public init(
        id: UUID, taskID: UUID?, title: String, listID: UUID? = nil, completedAt: Date, wasRepeating: Bool = false
    ) {
        self.id = id
        self.taskID = taskID
        self.title = title
        self.listID = listID
        self.completedAt = completedAt
        self.wasRepeating = wasRepeating
    }
}

/// A preference value: JSON bool, integer, number or string.
public enum SettingValue: Codable, Equatable, Sendable {
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)

    /// From a stored `UserDefaults` / key-value-store value; nil for anything else.
    public init?(_ value: Any) {
        switch value {
        case let bool as Bool where type(of: value) == Bool.self: self = .bool(bool)
        case let int as Int: self = .int(int)
        case let double as Double: self = .double(double)
        case let string as String: self = .string(string)
        default: return nil
        }
    }

    public var value: Any {
        switch self {
        case .bool(let bool): bool
        case .int(let int): int
        case .double(let double): double
        case .string(let string): string
        }
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let bool = try? c.decode(Bool.self) {
            self = .bool(bool)
        } else if let int = try? c.decode(Int.self) {
            self = .int(int)
        } else if let double = try? c.decode(Double.self) {
            self = .double(double)
        } else {
            self = .string(try c.decode(String.self))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .bool(let bool): try c.encode(bool)
        case .int(let int): try c.encode(int)
        case .double(let double): try c.encode(double)
        case .string(let string): try c.encode(string)
        }
    }
}

/// UTC ISO 8601 with exactly three fractional digits. Dates are rounded to the millisecond on the way out, so
/// export → import → export is byte-identical.
public enum ExportDate {
    private static let style = Date.ISO8601FormatStyle(timeZone: .gmt)

    public static func milliseconds(_ date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1000).rounded())
    }

    public static func rounded(_ date: Date) -> Date {
        Date(timeIntervalSince1970: Double(milliseconds(date)) / 1000)
    }

    public static func string(_ date: Date) -> String {
        let ms = milliseconds(date)
        let seconds = ms >= 0 ? ms / 1000 : (ms - 999) / 1000
        let fraction = ms - seconds * 1000
        let base = Date(timeIntervalSince1970: Double(seconds)).formatted(style)
        return String(base.dropLast()) + "." + String(format: "%03lld", fraction) + "Z"
    }

    public static func date(_ string: String) -> Date? {
        var base = string
        var fraction = 0.0
        if let dot = string.firstIndex(of: "."),
            let zone = string[dot...].firstIndex(where: { $0 == "Z" || $0 == "+" || $0 == "-" })
        {
            let digits = string[string.index(after: dot)..<zone]
            guard !digits.isEmpty, digits.allSatisfy(\.isNumber) else { return nil }
            fraction = Double("0." + digits) ?? 0
            base = String(string[..<dot] + string[zone...])
        }
        guard let date = try? Date(base, strategy: .iso8601) else { return nil }
        return rounded(date.addingTimeInterval(fraction))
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
