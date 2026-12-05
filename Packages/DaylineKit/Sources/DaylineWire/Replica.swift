import Foundation

/// A field's value and the stamp of the operation that set it.
public struct StampedValue: Hashable, Codable, Sendable {
    public var value: JSONValue
    public var stamp: HLC
}

/// What the replica knows about one entity.
public struct EntityState: Hashable, Codable, Sendable {
    public var fields: [String: StampedValue] = [:]
    /// Set once the entity is deleted (the latest delete's stamp). A deleted entity keeps no fields and ignores later
    /// sets, so an edit that crosses a delete can't bring the entity back.
    public var deleted: HLC?
}

/// The merged state of a set of operations (D46). `apply` is commutative, associative and idempotent: any devices
/// that have applied the same operations, in any order and any number of times, hold equal replicas. The server keeps
/// one per account; a device keeps one for what it last synced.
public struct Replica: Hashable, Codable, Sendable {
    public private(set) var entities: [EntityKey: EntityState] = [:]

    public init() {}

    /// Merges one operation. Returns whether the merged state changed.
    @discardableResult
    public mutating func apply(_ operation: SyncOperation) -> Bool {
        var state = entities[operation.entity] ?? EntityState()
        let before = state
        if let field = operation.field {
            guard state.deleted == nil else { return false }
            let incoming = StampedValue(value: operation.value ?? .null, stamp: operation.stamp)
            if state.fields[field].map({ incoming.stamp > $0.stamp }) ?? true { state.fields[field] = incoming }
        } else {
            state.fields = [:]
            state.deleted = max(state.deleted ?? operation.stamp, operation.stamp)
        }
        guard state != before else { return false }
        entities[operation.entity] = state
        return true
    }

    /// Merges `operations`; returns the entities whose state changed.
    @discardableResult
    public mutating func apply(contentsOf operations: some Sequence<SyncOperation>) -> Set<EntityKey> {
        var changed: Set<EntityKey> = []
        for operation in operations where apply(operation) { changed.insert(operation.entity) }
        return changed
    }

    /// The live entities and their current values (deleted ones and null fields left out).
    public var snapshot: WireSnapshot {
        var result: [EntityKey: [String: JSONValue]] = [:]
        for (key, state) in entities where state.deleted == nil {
            let fields = state.fields.compactMapValues { $0.value == .null ? nil : $0.value }
            if !fields.isEmpty { result[key] = fields }
        }
        return WireSnapshot(entities: result)
    }
}
