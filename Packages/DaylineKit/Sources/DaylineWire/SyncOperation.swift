import Foundation

/// The kinds of synced entity. Subtasks are their own entity (with a `taskID` field) so two devices editing
/// different subtasks of one task don't overwrite each other. A setting is an entity keyed by its stored key, with
/// one field, `value`.
public enum EntityKind: String, Codable, CaseIterable, Comparable, Sendable {
    case folder, list, tag, task, subtask, dismissedEvent, completion, setting

    public static func < (lhs: EntityKind, rhs: EntityKind) -> Bool {
        allCases.firstIndex(of: lhs)! < allCases.firstIndex(of: rhs)!
    }
}

/// One synced entity: its kind and id (a lowercase-insensitive UUID string, or a setting's key).
public struct EntityKey: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    public var kind: EntityKind
    public var id: String

    public init(_ kind: EntityKind, _ id: String) {
        self.kind = kind
        self.id = id
    }

    public init(_ kind: EntityKind, _ id: UUID) {
        self.init(kind, id.uuidString)
    }

    public static func < (lhs: EntityKey, rhs: EntityKey) -> Bool {
        (lhs.kind, lhs.id) < (rhs.kind, rhs.id)
    }

    public var description: String { "\(kind.rawValue)/\(id)" }
}

/// One change (D46): set one field of one entity, or delete the entity. Merged per field, last writer (by `stamp`)
/// wins; a delete is final.
public struct SyncOperation: Hashable, Codable, Sendable {
    public var entity: EntityKey
    /// The field set; nil for a delete.
    public var field: String?
    /// The new value (`.null` clears it); nil for a delete.
    public var value: JSONValue?
    public var stamp: HLC

    public static func set(_ entity: EntityKey, _ field: String, _ value: JSONValue, at stamp: HLC) -> SyncOperation {
        SyncOperation(entity: entity, field: field, value: value, stamp: stamp)
    }

    public static func delete(_ entity: EntityKey, at stamp: HLC) -> SyncOperation {
        SyncOperation(entity: entity, field: nil, value: nil, stamp: stamp)
    }

    public var isDelete: Bool { field == nil }
}
