import DaylineRecurrence

/// The result of parsing a quick-add string (PROJECT.md §5.4).
public struct ParsedTask: Equatable, Sendable {
    /// The input with recognized tokens removed and whitespace collapsed.
    public var title: String
    public var dueDay: LocalDay?
    /// Minutes after midnight; nil = all-day.
    public var dueMinute: Int?
    public var durationMinutes: Int?
    public var recurrence: RecurrenceRule?
    /// Without the `#`.
    public var listName: String?
    /// Without the `@`, in input order, de-duplicated.
    public var tagNames: [String]
    public var priority: ParsedPriority?
    /// Recognized ranges, in input order, for highlighting.
    public var tokens: [ParsedToken]
    public var warnings: [ParseWarning]

    public var dueTime: TimeOfDay? { dueMinute.flatMap { TimeOfDay(minutes: $0) } }
}

/// Mirrors `TodoTask.priority` raw values (1 low … 3 high).
public enum ParsedPriority: Int, Sendable, CaseIterable {
    case low = 1, medium = 2, high = 3
}

public struct ParsedToken: Equatable, Sendable {
    public enum Kind: String, Sendable, CaseIterable {
        case date, time, duration, recurrence, list, tag, priority
    }

    /// Identifies this interpretation for `QuickAddParser.parse(_:disabled:)`.
    public let id: TokenID
    /// The exact source range in the parsed string.
    public let range: Range<String.Index>
    public let kind: Kind
    /// Short English description for the UI, e.g. "Tomorrow", "6:00 AM", "Every weekday".
    public let displayText: String
}

/// A stable identity for a recognized token: its kind and its UTF-16 offsets in the input (the unit `NSRange`
/// uses). Passing it back in `disabled` keeps that text in the title on the next parse.
public struct TokenID: Hashable, Sendable {
    public let kind: ParsedToken.Kind
    public let utf16Range: Range<Int>

    public init(kind: ParsedToken.Kind, utf16Range: Range<Int>) {
        self.kind = kind
        self.utf16Range = utf16Range
    }
}

public enum ParseWarning: Equatable, Sendable {
    /// More than one token of this kind; the last one wins and earlier ones stay in the title.
    case ignoredDuplicate(ParsedToken.Kind, text: String)
    /// A date in the past ("yesterday") was left in the title.
    case pastDate(text: String)
}
