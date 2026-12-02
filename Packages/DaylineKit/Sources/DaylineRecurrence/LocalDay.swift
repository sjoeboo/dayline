import Foundation

/// A floating calendar day (no time zone), stored as `yyyy-MM-dd`.
///
/// Days are always proleptic Gregorian, whatever calendar the user has selected, so the stored string means the same
/// thing on every device. Conversion to and from `Date` happens only at the edges and takes an injected `Calendar`;
/// only that calendar's `timeZone` is used.
public struct LocalDay: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    /// Creates a day if the components form a valid Gregorian date in years 1...9999.
    public init?(year: Int, month: Int, day: Int) {
        guard (1...9999).contains(year), (1...12).contains(month),
            (1...Self.daysInMonth(year: year, month: month)).contains(day)
        else { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    /// Parses exactly `yyyy-MM-dd`.
    public init?(_ string: String) {
        let parts = string.split(separator: "-", omittingEmptySubsequences: false)
        guard string.utf8.count == 10, parts.count == 3,
            parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
            parts.allSatisfy({ $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }),
            let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2])
        else { return nil }
        self.init(year: year, month: month, day: day)
    }

    /// The day containing `date` in `calendar.timeZone`.
    public init(_ date: Date, calendar: Calendar) {
        let components = Self.gregorian(calendar.timeZone).dateComponents([.year, .month, .day], from: date)
        self.init(year: components.year!, month: components.month!, day: components.day!)!
    }

    /// Days since 1970-01-01 (negative before). Saturates at 0001-01-01 and 9999-12-31 rather than trapping, so
    /// date maths on extreme repeat intervals can't crash.
    public init(ordinal: Int) {
        let bounded = min(max(ordinal, Self.minOrdinal), Self.maxOrdinal)
        let (year, month, day) = Self.civil(fromOrdinal: bounded)
        self.init(clampedYear: year, month: month, day: day)
    }

    /// A valid day from possibly out-of-range parts: the year into 1...9999, the month into 1...12 and the day into
    /// the month's length.
    public init(clampedYear year: Int, month: Int, day: Int) {
        let year = min(max(year, 1), 9999)
        let month = min(max(month, 1), 12)
        self.year = year
        self.month = month
        self.day = min(max(day, 1), Self.daysInMonth(year: year, month: month))
    }

    static let minOrdinal = ordinal(year: 1, month: 1, day: 1)
    static let maxOrdinal = ordinal(year: 9999, month: 12, day: 31)

    /// The `yyyy-MM-dd` storage form.
    public var string: String {
        func pad(_ value: Int, _ width: Int) -> String {
            let digits = String(value)
            return String(repeating: "0", count: max(0, width - digits.count)) + digits
        }
        return "\(pad(year, 4))-\(pad(month, 2))-\(pad(day, 2))"
    }

    public var description: String { string }

    /// Days since 1970-01-01.
    public var ordinal: Int { Self.ordinal(year: year, month: month, day: day) }

    /// Weekday using `Calendar`'s numbering: 1 = Sunday … 7 = Saturday.
    public var weekday: Int {
        // 1970-01-01 was a Thursday (5).
        let zeroBased = ((ordinal + 4) % 7 + 7) % 7
        return zeroBased + 1
    }

    public func adding(days: Int) -> LocalDay { LocalDay(ordinal: ordinal + days) }

    /// The same day of the month `months` later (or earlier), clamped to the last day of shorter months.
    public func adding(months: Int) -> LocalDay {
        let zeroBased = year * 12 + (month - 1) + months
        guard zeroBased >= 12, zeroBased < 10000 * 12 else {
            return zeroBased < 12
                ? LocalDay(clampedYear: 1, month: 1, day: 1) : LocalDay(clampedYear: 9999, month: 12, day: 31)
        }
        return LocalDay(clampedYear: zeroBased / 12, month: zeroBased % 12 + 1, day: day)
    }

    /// Whole days from `self` to `other` (positive if `other` is later).
    public func days(until other: LocalDay) -> Int { other.ordinal - ordinal }

    /// The first instant of this day in `calendar.timeZone`.
    ///
    /// Safe on days whose midnight doesn't exist (DST transitions at 00:00): it returns the first valid instant.
    public func startDate(in calendar: Calendar) -> Date {
        let gregorian = Self.gregorian(calendar.timeZone)
        let noon = gregorian.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
        return gregorian.startOfDay(for: noon)
    }

    /// The instant at `time` on this day in `calendar.timeZone`.
    ///
    /// A wall-clock time skipped by a DST jump resolves to the next valid instant, as `Calendar` does.
    public func date(at time: TimeOfDay, in calendar: Calendar) -> Date {
        let gregorian = Self.gregorian(calendar.timeZone)
        let components = DateComponents(year: year, month: month, day: day, hour: time.hour, minute: time.minute)
        return gregorian.date(from: components) ?? startDate(in: calendar).addingTimeInterval(Double(time.minutes) * 60)
    }

    public static func < (lhs: LocalDay, rhs: LocalDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    // MARK: - Gregorian arithmetic (Howard Hinnant's days-from-civil algorithms)

    public static func isLeapYear(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
    }

    public static func daysInMonth(year: Int, month: Int) -> Int {
        switch month {
        case 2: isLeapYear(year) ? 29 : 28
        case 4, 6, 9, 11: 30
        default: 31
        }
    }

    static func gregorian(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    private static func ordinal(year: Int, month: Int, day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yearOfEra = y - era * 400
        let shiftedMonth = (month + 9) % 12
        let dayOfYear = (153 * shiftedMonth + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    private static func civil(fromOrdinal ordinal: Int) -> (Int, Int, Int) {
        let z = ordinal + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let dayOfEra = z - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let shiftedMonth = (5 * dayOfYear + 2) / 153
        let day = dayOfYear - (153 * shiftedMonth + 2) / 5 + 1
        let month = shiftedMonth < 10 ? shiftedMonth + 3 : shiftedMonth - 9
        let year = yearOfEra + era * 400 + (month <= 2 ? 1 : 0)
        return (year, month, day)
    }
}

extension LocalDay: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let day = LocalDay(raw) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid yyyy-MM-dd: \(raw)")
        }
        self = day
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(string)
    }
}
