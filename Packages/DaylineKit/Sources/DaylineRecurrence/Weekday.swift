/// Day of the week, numbered like `Calendar` (1 = Sunday … 7 = Saturday). Encoded as `"sun"`…`"sat"`.
public enum Weekday: Int, CaseIterable, Comparable, Sendable {
    case sunday = 1, monday, tuesday, wednesday, thursday, friday, saturday

    /// Monday to Friday.
    public static let workdays: Set<Weekday> = [.monday, .tuesday, .wednesday, .thursday, .friday]
    /// Saturday and Sunday.
    public static let weekend: Set<Weekday> = [.saturday, .sunday]

    public init(_ day: LocalDay) {
        self = Weekday(rawValue: day.weekday)!
    }

    /// Stable wire code used in JSON.
    public var code: String {
        switch self {
        case .sunday: "sun"
        case .monday: "mon"
        case .tuesday: "tue"
        case .wednesday: "wed"
        case .thursday: "thu"
        case .friday: "fri"
        case .saturday: "sat"
        }
    }

    /// Days after `firstWeekday` (0…6) — this weekday's position in a week starting on `firstWeekday`.
    public func position(inWeekStartingOn firstWeekday: Int) -> Int {
        ((rawValue - firstWeekday) % 7 + 7) % 7
    }

    public static func < (lhs: Weekday, rhs: Weekday) -> Bool { lhs.rawValue < rhs.rawValue }
}

extension Weekday: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let code = try container.decode(String.self)
        guard let weekday = Weekday.allCases.first(where: { $0.code == code }) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown weekday \(code)")
        }
        self = weekday
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(code)
    }
}
