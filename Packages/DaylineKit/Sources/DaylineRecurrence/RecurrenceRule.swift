/// How a task repeats (PROJECT.md §5.5, D9). Stored as JSON in `TodoTask.recurrence`.
///
/// Only the parts relevant to `frequency` are read: `weekdays` for weekly, `monthly` for monthly, `yearly` for
/// yearly. A part left nil falls back to the task's due day (weekly on its weekday, monthly on its day of month,
/// yearly on its date), but presets and the parser always set it explicitly so the series can't drift.
public struct RecurrenceRule: Hashable, Sendable {
    public enum Frequency: String, Codable, Sendable, CaseIterable {
        case daily, weekly, monthly, yearly
    }

    public enum MonthlyPattern: Hashable, Sendable {
        /// 1…31; clamps to the last day in shorter months.
        case dayOfMonth(Int)
        /// `ordinal` is 1…4, or -1 for the last such weekday in the month.
        case ordinalWeekday(ordinal: Int, weekday: Weekday)
    }

    public struct YearlyDate: Hashable, Sendable, Codable {
        public let month: Int
        public let day: Int

        /// Clamps into a valid month and a day that exists in that month in a leap year (so Feb 29 is allowed).
        public init(month: Int, day: Int) {
            self.month = min(max(month, 1), 12)
            self.day = min(max(day, 1), LocalDay.daysInMonth(year: 2000, month: self.month))
        }
    }

    /// Which date the next occurrence counts from: the calendar (`every`) or the completion day (`every!`, D35).
    public enum Mode: String, Hashable, Sendable {
        case fromSchedule, fromCompletion
    }

    /// When the series stops (D35). `.count(n)` is occurrences left, this one included; it counts down on completion.
    public enum End: Hashable, Sendable {
        case never
        case until(LocalDay)
        case count(Int)
    }

    public static let currentVersion = 1

    public var version: Int
    public var frequency: Frequency
    /// 1...`maxInterval`. Bounded wherever a rule is built or decoded (typed, picked, imported), so an absurd value like
    /// "every 9999 years" can't push dates past the calendar.
    public var interval: Int {
        didSet { interval = Self.bounded(interval) }
    }

    public static let maxInterval = 999

    static func bounded(_ interval: Int) -> Int { min(max(interval, 1), maxInterval) }
    public var weekdays: Set<Weekday>?
    public var monthly: MonthlyPattern?
    public var yearly: YearlyDate?
    public var mode: Mode
    public var end: End

    public init(
        frequency: Frequency,
        interval: Int = 1,
        weekdays: Set<Weekday>? = nil,
        monthly: MonthlyPattern? = nil,
        yearly: YearlyDate? = nil,
        mode: Mode = .fromSchedule,
        end: End = .never
    ) {
        self.version = Self.currentVersion
        self.frequency = frequency
        self.interval = Self.bounded(interval)
        self.weekdays = weekdays
        self.monthly = monthly.map(Self.clamped)
        self.yearly = yearly
        self.mode = mode
        self.end = end
    }

    // MARK: - Conveniences

    public static let daily = RecurrenceRule(frequency: .daily)
    public static let everyWeekday = RecurrenceRule(frequency: .weekly, weekdays: Weekday.workdays)
    public static let everyWeekend = RecurrenceRule(frequency: .weekly, weekdays: Weekday.weekend)

    public static func weekly(on weekdays: Set<Weekday>, every interval: Int = 1) -> RecurrenceRule {
        RecurrenceRule(frequency: .weekly, interval: interval, weekdays: weekdays)
    }

    public static func monthly(_ pattern: MonthlyPattern, every interval: Int = 1) -> RecurrenceRule {
        RecurrenceRule(frequency: .monthly, interval: interval, monthly: pattern)
    }

    public static func yearly(month: Int, day: Int, every interval: Int = 1) -> RecurrenceRule {
        RecurrenceRule(frequency: .yearly, interval: interval, yearly: YearlyDate(month: month, day: day))
    }

    /// The rule with every frequency-relevant part filled in from `anchor`.
    public func resolved(anchor: LocalDay) -> RecurrenceRule {
        var rule = self
        switch frequency {
        case .daily:
            break
        case .weekly:
            if rule.weekdays?.isEmpty ?? true { rule.weekdays = [Weekday(anchor)] }
        case .monthly:
            if rule.monthly == nil { rule.monthly = .dayOfMonth(anchor.day) }
        case .yearly:
            if rule.yearly == nil { rule.yearly = YearlyDate(month: anchor.month, day: anchor.day) }
        }
        return rule
    }

    private static func clamped(_ pattern: MonthlyPattern) -> MonthlyPattern {
        switch pattern {
        case .dayOfMonth(let day):
            return .dayOfMonth(min(max(day, 1), 31))
        case .ordinalWeekday(let ordinal, let weekday):
            return .ordinalWeekday(ordinal: ordinal < 0 ? -1 : min(max(ordinal, 1), 4), weekday: weekday)
        }
    }
}

// MARK: - Codable (forward compatible)

extension RecurrenceRule: Codable {
    private enum CodingKeys: String, CodingKey {
        case version, frequency, interval, weekdays, monthly, yearly, mode, end
    }

    /// Unknown keys are ignored (Decodable default). Unknown `mode`/`end` values decode as the defaults, so a
    /// rule written by a newer version still schedules sensibly. An unknown `frequency` is an error.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            frequency: try container.decode(Frequency.self, forKey: .frequency),
            interval: try container.decodeIfPresent(Int.self, forKey: .interval) ?? 1,
            weekdays: try container.decodeIfPresent(Set<Weekday>.self, forKey: .weekdays),
            monthly: try container.decodeIfPresent(MonthlyPattern.self, forKey: .monthly),
            yearly: try container.decodeIfPresent(YearlyDate.self, forKey: .yearly),
            mode: (try? container.decodeIfPresent(String.self, forKey: .mode)).flatMap { $0.flatMap(Mode.init) }
                ?? .fromSchedule,
            end: (try? container.decodeIfPresent(End.self, forKey: .end)).flatMap { $0 } ?? .never)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? Self.currentVersion
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(version, forKey: .version)
        try container.encode(frequency, forKey: .frequency)
        try container.encode(interval, forKey: .interval)
        // Sorted so the same rule always encodes to the same bytes.
        try container.encodeIfPresent(weekdays.map { $0.sorted() }, forKey: .weekdays)
        try container.encodeIfPresent(monthly, forKey: .monthly)
        try container.encodeIfPresent(yearly, forKey: .yearly)
        try container.encode(mode.rawValue, forKey: .mode)
        try container.encode(end, forKey: .end)
    }
}

extension RecurrenceRule.MonthlyPattern: Codable {
    private enum CodingKeys: String, CodingKey { case kind, day, ordinal, weekday }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(String.self, forKey: .kind) {
        case "dayOfMonth":
            self = .dayOfMonth(try container.decode(Int.self, forKey: .day))
        case "ordinalWeekday":
            self = .ordinalWeekday(
                ordinal: try container.decode(Int.self, forKey: .ordinal),
                weekday: try container.decode(Weekday.self, forKey: .weekday))
        case let kind:
            throw DecodingError.dataCorruptedError(
                forKey: .kind, in: container, debugDescription: "Unknown monthly pattern \(kind)")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .dayOfMonth(let day):
            try container.encode("dayOfMonth", forKey: .kind)
            try container.encode(day, forKey: .day)
        case .ordinalWeekday(let ordinal, let weekday):
            try container.encode("ordinalWeekday", forKey: .kind)
            try container.encode(ordinal, forKey: .ordinal)
            try container.encode(weekday, forKey: .weekday)
        }
    }
}

extension RecurrenceRule.End: Codable {
    private enum CodingKeys: String, CodingKey { case kind, until, count }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(String.self, forKey: .kind) {
        case "until": self = .until(try container.decode(LocalDay.self, forKey: .until))
        case "count": self = .count(try container.decode(Int.self, forKey: .count))
        default: self = .never
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .never:
            try container.encode("never", forKey: .kind)
        case .until(let day):
            try container.encode("until", forKey: .kind)
            try container.encode(day, forKey: .until)
        case .count(let count):
            try container.encode("count", forKey: .kind)
            try container.encode(count, forKey: .count)
        }
    }
}
