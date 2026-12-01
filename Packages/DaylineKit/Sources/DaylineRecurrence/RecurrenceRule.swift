/// Placeholder for the recurrence rule. Prompt 03 replaces it with the real engine type (PROJECT.md §5.5).
///
/// It is already `Codable` so `TodoTask.recurrence` can round-trip through `Data` today.
public struct RecurrenceRule: Hashable, Sendable, Codable {
    public init() {}
}
