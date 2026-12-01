/// Task priority (PROJECT.md D8). Raw values are what `TodoTask.priority` stores.
public enum Priority: Int, CaseIterable, Comparable, Sendable, Codable {
    case none = 0
    case low = 1
    case medium = 2
    case high = 3

    public static func < (lhs: Priority, rhs: Priority) -> Bool { lhs.rawValue < rhs.rawValue }
}
