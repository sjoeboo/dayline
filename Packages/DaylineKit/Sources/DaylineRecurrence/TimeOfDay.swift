/// A floating wall-clock time, stored as minutes after midnight (`TodoTask.dueMinute`).
public struct TimeOfDay: Hashable, Comparable, Sendable, Codable, CustomStringConvertible {
    public static let minutesPerDay = 24 * 60

    public let minutes: Int

    public init?(minutes: Int) {
        guard (0..<Self.minutesPerDay).contains(minutes) else { return nil }
        self.minutes = minutes
    }

    public init?(hour: Int, minute: Int = 0) {
        guard (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
        self.minutes = hour * 60 + minute
    }

    public var hour: Int { minutes / 60 }
    public var minute: Int { minutes % 60 }

    /// 24-hour `HH:mm`, for debugging and tests. UI formatting is locale-aware and lives in the app.
    public var description: String {
        let paddedMinute = minute < 10 ? "0\(minute)" : "\(minute)"
        let paddedHour = hour < 10 ? "0\(hour)" : "\(hour)"
        return "\(paddedHour):\(paddedMinute)"
    }

    public static func < (lhs: TimeOfDay, rhs: TimeOfDay) -> Bool { lhs.minutes < rhs.minutes }
}
