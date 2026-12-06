import Foundation

/// The fixed lists at the top of the sidebar (PROJECT.md §5.1).
public enum SmartList: String, CaseIterable, Codable, Sendable, Identifiable {
    case inbox, today, upcoming, all, completed

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .inbox: "Inbox"
        case .today: "Today"
        case .upcoming: "Upcoming"
        case .all: "All"
        case .completed: "Completed"
        }
    }

    public var symbolName: String {
        switch self {
        case .inbox: "tray"
        case .today: "sun.max"
        case .upcoming: "calendar"
        case .all: "tray.full"
        case .completed: "checkmark.circle"
        }
    }

    /// Whether the sidebar shows an open-task count badge.
    public var showsCount: Bool { self == .inbox || self == .today }
}

/// What the sidebar has selected. Lists and tags are referenced by their stable `id`, never a
/// `PersistentIdentifier` (PROJECT.md §4.2), so selections survive sync and can be restored or deep-linked.
public enum SidebarSelection: Hashable, Codable, Sendable {
    case smart(SmartList)
    case list(UUID)
    case tag(UUID)
    /// The agenda (§5.7): tasks and calendar events by day.
    case agenda
}

/// `dayline://` URLs, used by widgets, notifications and Shortcuts.
///
/// - `dayline://today`
/// - `dayline://timeline` (the agenda's Timeline, on today)
/// - `dayline://list/<uuid>`
/// - `dayline://task/<uuid>`
public enum DeepLink: Hashable, Sendable {
    case today
    /// The agenda's Timeline on today (the Timeline widget).
    case timeline
    case list(UUID)
    case task(UUID)
    /// Opens Quick Add (the "New Task" shortcut, e.g. on the Action button).
    case newTask

    public static let scheme = "dayline"

    public init?(url: URL) {
        guard url.scheme?.lowercased() == Self.scheme, let host = url.host()?.lowercased() else { return nil }
        let path = url.pathComponents.filter { $0 != "/" }
        switch (host, path.count) {
        case ("today", 0):
            self = .today
        case ("timeline", 0):
            self = .timeline
        case ("new", 0):
            self = .newTask
        case ("list", 1):
            guard let id = UUID(uuidString: path[0]) else { return nil }
            self = .list(id)
        case ("task", 1):
            guard let id = UUID(uuidString: path[0]) else { return nil }
            self = .task(id)
        default:
            return nil
        }
    }

    public var url: URL {
        switch self {
        case .today: URL(string: "\(Self.scheme)://today")!
        case .timeline: URL(string: "\(Self.scheme)://timeline")!
        case .list(let id): URL(string: "\(Self.scheme)://list/\(id.uuidString)")!
        case .task(let id): URL(string: "\(Self.scheme)://task/\(id.uuidString)")!
        case .newTask: URL(string: "\(Self.scheme)://new")!
        }
    }
}
