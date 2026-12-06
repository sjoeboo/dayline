import DaylineModels
import DaylineParsing
import DaylineRecurrence
import Foundation
import SwiftData

// Quick add (PROJECT.md §5.4, D26): the pure parts behind the one-line capture field.

/// Lists and tags by name, for resolving `#list` / `@tag` and for autocomplete. Built from the store once per change
/// of lists or tags (never per keystroke), so lookups stay cheap however many tasks there are.
public struct QuickAddCatalog: Equatable, Sendable {
    public enum Kind: Sendable { case list, tag }

    public struct Entry: Hashable, Sendable, Identifiable {
        public let id: UUID
        public let name: String
        public let colorHex: String?

        public init(id: UUID, name: String, colorHex: String? = nil) {
            self.id = id
            self.name = name
            self.colorHex = colorHex
        }

        /// The match keys: the whole name and, for "🧹 Chores", the name without its leading emoji.
        var keys: [String] {
            let whole = OrganizationRepository.matchKey(name)
            let title = OrganizationRepository.matchKey(NameIcon.split(name).title)
            return whole == title ? [whole] : [whole, title]
        }
    }

    public static let empty = QuickAddCatalog(lists: [], tags: [])

    /// In display order (sort order).
    public let lists: [Entry]
    public let tags: [Entry]
    private let listsByKey: [String: Entry]
    private let tagsByKey: [String: Entry]

    public init(lists: [Entry], tags: [Entry]) {
        self.lists = lists
        self.tags = tags
        listsByKey = Self.index(lists)
        tagsByKey = Self.index(tags)
    }

    /// Unarchived lists and all tags, in sort order.
    @MainActor
    public static func from(lists: [TaskList], tags: [Tag]) -> QuickAddCatalog {
        QuickAddCatalog(
            lists: lists.filter { !$0.isArchived }.sorted { $0.sortOrder < $1.sortOrder }
                .map { Entry(id: $0.id, name: $0.name, colorHex: $0.colorHex) },
            tags: tags.sorted { $0.sortOrder < $1.sortOrder }
                .map { Entry(id: $0.id, name: $0.name, colorHex: $0.colorHex) })
    }

    /// Case-, diacritic- and width-insensitive; "#chores" finds "🧹 Chores".
    public func list(named name: String) -> Entry? { listsByKey[OrganizationRepository.matchKey(name)] }

    public func tag(named name: String) -> Entry? {
        tagsByKey[OrganizationRepository.matchKey(OrganizationRepository.normalizedTagName(name))]
    }

    public func list(withID id: UUID) -> Entry? { lists.first { $0.id == id } }
    public func tag(withID id: UUID) -> Entry? { tags.first { $0.id == id } }

    /// Fuzzy matches for autocomplete, best first: exact, prefix, word prefix, then in-order letters (fewest gaps).
    /// An empty query returns the first `limit` entries in display order.
    public func suggestions(_ kind: Kind, matching query: String, limit: Int = 6) -> [Entry] {
        let entries = kind == .list ? lists : tags
        let needle = OrganizationRepository.matchKey(query)
        guard !needle.isEmpty else { return Array(entries.prefix(limit)) }
        let scored = entries.enumerated().compactMap { offset, entry -> (Int, Int, Entry)? in
            guard let score = entry.keys.compactMap({ Self.fuzzyScore($0, query: needle) }).min() else { return nil }
            return (score, offset, entry)
        }
        return scored.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.prefix(limit).map(\.2)
    }

    /// Lower is better; nil = no match. Both arguments are match keys.
    static func fuzzyScore(_ candidate: String, query: String) -> Int? {
        if candidate == query { return 0 }
        if candidate.hasPrefix(query) { return 1 }
        if candidate.split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "_" }).dropFirst()
            .contains(where: { $0.hasPrefix(query) })
        {
            return 2
        }
        // In-order subsequence; each skipped character costs a point.
        var gaps = 0
        var remaining = Substring(query)
        for character in candidate {
            guard let next = remaining.first else { break }
            if character == next { remaining.removeFirst() } else if remaining.count < query.count { gaps += 1 }
        }
        return remaining.isEmpty ? 10 + gaps : nil
    }

    private static func index(_ entries: [Entry]) -> [String: Entry] {
        var result: [String: Entry] = [:]
        for entry in entries {
            for key in entry.keys where result[key] == nil { result[key] = entry }
        }
        return result
    }
}

/// Autocomplete for the `#list` or `@tag` being typed at the end of the text.
public enum QuickAddCompletion {
    public struct Active: Equatable, Sendable {
        public let kind: QuickAddCatalog.Kind
        /// What's typed after `#`, `#"` or `@`.
        public let query: String
        /// The token being typed, including its sigil, in UTF-16 offsets.
        public let utf16Range: Range<Int>
    }

    /// The token being typed: the last word if it starts with `#` or `@`, or an unclosed `#"…` (list names with
    /// spaces). Nil once the user types a space after a plain token.
    public static func active(in text: String) -> Active? {
        if let quoted = text.range(of: "#\"", options: .backwards), !text[quoted.upperBound...].contains("\"") {
            let start = quoted.lowerBound
            let atWordStart = start == text.startIndex || text[text.index(before: start)].isWhitespace
            if atWordStart {
                return Active(
                    kind: .list, query: String(text[quoted.upperBound...]),
                    utf16Range: start.utf16Offset(in: text)..<text.utf16.count)
            }
        }
        guard let last = text.last, !last.isWhitespace else { return nil }
        let start = text.lastIndex(where: \.isWhitespace).map { text.index(after: $0) } ?? text.startIndex
        let word = text[start...]
        guard let sigil = word.first, sigil == "#" || sigil == "@" else { return nil }
        return Active(
            kind: sigil == "#" ? .list : .tag, query: String(word.dropFirst()),
            utf16Range: start.utf16Offset(in: text)..<text.utf16.count)
    }

    /// `text` with the active token replaced by the completed one and a trailing space. List names with spaces are
    /// quoted (`#"Side Projects"`).
    public static func complete(_ text: String, _ active: Active, with name: String) -> String {
        let utf16 = Array(text.utf16)
        let before = String(decoding: utf16[..<active.utf16Range.lowerBound], as: UTF16.self)
        let after = String(decoding: utf16[active.utf16Range.upperBound...], as: UTF16.self)
        let token: String
        switch active.kind {
        case .list: token = name.contains(where: \.isWhitespace) ? "#\"\(name)\"" : "#\(name)"
        case .tag: token = "@\(name.filter { !$0.isWhitespace })"
        }
        return before + token + " " + after
    }
}

/// The quick-add text and the tokens the user un-applied. Un-applied ranges follow edits elsewhere in the text and
/// are forgotten once their own text changes.
public struct QuickAddDraft: Equatable, Sendable {
    public private(set) var text: String
    private var disabled: [Disabled] = []

    private struct Disabled: Equatable, Sendable {
        var id: TokenID
        var text: String
    }

    public init(text: String = "") { self.text = text }

    public var disabledIDs: Set<TokenID> { Set(disabled.map(\.id)) }

    public func parse(context: ParserContext) -> ParsedTask {
        QuickAddParser.parse(text, context: context, disabled: disabledIDs)
    }

    /// Keeps the token's text in the title on later parses.
    public mutating func disable(_ token: ParsedToken) {
        disabled.append(Disabled(id: token.id, text: String(text[token.range])))
    }

    public mutating func setText(_ newText: String) {
        guard newText != text else { return }
        let old = Array(text.utf16)
        let new = Array(newText.utf16)
        // The edit is what's between the common prefix and the common suffix.
        var prefix = 0
        while prefix < min(old.count, new.count), old[prefix] == new[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < min(old.count, new.count) - prefix, old[old.count - 1 - suffix] == new[new.count - 1 - suffix] {
            suffix += 1
        }
        let editEnd = old.count - suffix
        let delta = new.count - old.count
        text = newText
        disabled = disabled.compactMap { entry in
            let range = entry.id.utf16Range
            var moved = entry
            if range.upperBound <= prefix {
                // Before the edit: unchanged.
            } else if range.lowerBound >= editEnd {
                moved.id = TokenID(
                    kind: entry.id.kind, utf16Range: (range.lowerBound + delta)..<(range.upperBound + delta))
            } else {
                return nil  // the edit touched it
            }
            let bounds = moved.id.utf16Range
            guard bounds.upperBound <= new.count,
                String(decoding: new[bounds], as: UTF16.self) == entry.text
            else { return nil }
            return moved
        }
    }

    public mutating func clear() {
        text = ""
        disabled = []
    }

    /// Takes the given tokens' text out (a selector replaced what they said), with one neighbouring space so no
    /// double space is left behind.
    public mutating func remove(_ tokens: [ParsedToken]) {
        var utf16 = Array(text.utf16)
        let space = UInt16(UInt8(ascii: " "))
        for range in tokens.map(\.id.utf16Range).sorted(by: { $0.lowerBound > $1.lowerBound }) {
            guard range.upperBound <= utf16.count else { continue }
            var lower = range.lowerBound
            var upper = range.upperBound
            if lower > 0, utf16[lower - 1] == space {
                lower -= 1
            } else if upper < utf16.count, utf16[upper] == space {
                upper += 1
            }
            utf16.removeSubrange(lower..<upper)
        }
        setText(String(decoding: utf16, as: UTF16.self))
    }
}

/// What the Quick Add sheet's selectors set. Typed tokens still win, so picking a list or priority should also take
/// out the token it replaces (`QuickAddDraft.remove`); picks win over the context defaults.
public struct QuickAddPicks: Equatable, Sendable {
    public enum ListPick: Hashable, Sendable {
        case inbox
        case list(UUID)
    }

    public enum DayPick: Equatable, Sendable {
        case noDate
        case day(LocalDay)
    }

    public var list: ListPick?
    /// Added to the typed tags.
    public var tagIDs: [UUID]
    /// Gives way only to a typed date: a typed time or repeat alone keeps the picked day.
    public var day: DayPick?
    public var priority: Priority?

    public init(list: ListPick? = nil, tagIDs: [UUID] = [], day: DayPick? = nil, priority: Priority? = nil) {
        self.list = list
        self.tagIDs = tagIDs
        self.day = day
        self.priority = priority
    }
}

/// Context defaults the user removed from a quick add ("not in this list").
public enum QuickAddContextDefault: Hashable, Sendable { case list, tag, day }

/// What a quick add will create: the parse resolved against the catalog, on top of the sheet's picks and the context
/// defaults (adding in a list puts the task there, in Today makes it due today, in a tag view tags it). Parsed values
/// win, then picks, then context.
public struct QuickAddPlan: Equatable, Sendable {
    public enum ListTarget: Equatable, Sendable {
        case inbox
        case existing(QuickAddCatalog.Entry)
        /// An unknown `#list`; created on add.
        case create(String)
    }

    public var title: String
    public var list: ListTarget
    /// Whether `list` came from the context rather than the text.
    public var listFromContext: Bool
    /// Existing tags resolve to their stored name; unknown ones are created on add.
    public var tagNames: [String]
    public var contextTagName: String?
    public var dueDay: LocalDay?
    public var dayFromContext: Bool
    public var dueTime: TimeOfDay?
    public var durationMinutes: Int?
    public var recurrence: RecurrenceRule?
    public var priority: Priority

    public var canAdd: Bool { !title.isEmpty }

    public init(
        parsed: ParsedTask, placement: NewTaskPlacement, catalog: QuickAddCatalog,
        ignoring ignored: Set<QuickAddContextDefault> = [], picks: QuickAddPicks = QuickAddPicks()
    ) {
        title = parsed.title

        if let name = parsed.listName {
            list = catalog.list(named: name).map(ListTarget.existing) ?? .create(name)
            listFromContext = false
        } else if let pick = picks.list,
            let target: ListTarget = {
                switch pick {
                case .inbox: .inbox
                case .list(let id): catalog.list(withID: id).map(ListTarget.existing)
                }
            }()
        {
            list = target
            listFromContext = false
        } else if !ignored.contains(.list), let id = placement.listID, let entry = catalog.list(withID: id) {
            list = .existing(entry)
            listFromContext = true
        } else {
            list = .inbox
            listFromContext = false
        }

        var tags = parsed.tagNames.map { catalog.tag(named: $0)?.name ?? OrganizationRepository.normalizedTagName($0) }
        for entry in picks.tagIDs.compactMap(catalog.tag(withID:)) {
            let key = OrganizationRepository.matchKey(entry.name)
            if !tags.contains(where: { OrganizationRepository.matchKey($0) == key }) { tags.append(entry.name) }
        }
        contextTagName = nil
        if !ignored.contains(.tag), let id = placement.tagID, let entry = catalog.tag(withID: id) {
            let key = OrganizationRepository.matchKey(entry.name)
            if !tags.contains(where: { OrganizationRepository.matchKey($0) == key }) {
                tags.insert(entry.name, at: 0)
                contextTagName = entry.name
            }
        }
        tagNames = tags

        dueTime = parsed.dueTime
        durationMinutes = parsed.dueTime == nil ? nil : parsed.durationMinutes
        recurrence = parsed.recurrence
        let typedDate = parsed.tokens.contains { $0.kind == .date }
        if let pick = picks.day, !typedDate {
            switch pick {
            case .noDate:
                // A time or repeat needs a day; the sheet takes their tokens out along with the date's.
                dueDay = nil
                dueTime = nil
                durationMinutes = nil
                recurrence = nil
            case .day(let day):
                dueDay = day
            }
            dayFromContext = false
        } else if let day = parsed.dueDay {
            dueDay = day
            dayFromContext = false
        } else if !ignored.contains(.day), let day = placement.dueDay {
            dueDay = day
            dayFromContext = true
            // A clicked agenda slot brings its time, unless the text names one.
            if dueTime == nil, let minute = placement.dueMinute { dueTime = TimeOfDay(minutes: minute) }
        } else {
            dueDay = nil
            dayFromContext = false
        }
        priority = parsed.priority.flatMap { Priority(rawValue: $0.rawValue) } ?? picks.priority ?? placement.priority
    }

    /// Creates the task (and an unknown list or tags). Returns the task and the list created for it, if any.
    @MainActor
    @discardableResult
    public func add(
        tasks: TaskRepository, organization: OrganizationRepository
    ) throws -> (task: TodoTask, createdList: TaskList?) {
        var createdList: TaskList?
        let target: TaskList?
        switch list {
        case .inbox:
            target = nil
        case .existing(let entry):
            let id = entry.id
            target = try tasks.context.fetch(FetchDescriptor<TaskList>(predicate: #Predicate { $0.id == id })).first
        case .create(let name):
            let list = try organization.createList(name: name)
            createdList = list
            target = list
        }
        let tags = try tagNames.map { try organization.tag(named: $0) }
        let task = try tasks.create(
            title: title, list: target, dueDay: dueDay, dueTime: dueTime, durationMinutes: durationMinutes,
            priority: priority, tags: tags, recurrence: recurrence)
        return (task, createdList)
    }
}
