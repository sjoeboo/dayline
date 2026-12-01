import DaylineRecurrence
import Foundation

/// Parses quick-add text into a `ParsedTask` (PROJECT.md §5.4).
///
/// Pipeline: lexer (escapes, quoted lists, words) → grammar matchers propose candidates → resolver keeps the
/// longest non-overlapping set (recurrence beats a plain date of the same length) → the last date, time, duration,
/// recurrence, list and priority win (earlier duplicates stay in the title, with a warning) → title is what's left.
///
/// Deterministic: everything external comes from `ParserContext`. English only in v1.
public enum QuickAddParser {
    /// - Parameter disabled: Tokens the user un-applied in the UI. Any interpretation overlapping one of these ranges
    ///   is skipped, so that text stays in the title.
    public static func parse(_ text: String, context: ParserContext, disabled: Set<TokenID> = []) -> ParsedTask {
        let lexed = Lexer.lex(text)
        let grammar = Grammar(words: lexed.words, context: context)
        let disabledRanges = disabled.map(\.utf16Range)

        var candidates = lexed.quotedLists.map { Candidate(range: $0.range, kind: .list, value: .list($0.name)) }
        for index in lexed.words.indices { candidates += grammar.candidates(at: index) }
        candidates.removeAll { candidate in
            let range = utf16Range(candidate.range, in: text)
            return disabledRanges.contains { $0.overlaps(range) }
        }

        var warnings: [ParseWarning] = []
        let chosen = keepLastOfEachKind(resolve(candidates, in: text), in: text, warnings: &warnings)

        for word in lexed.words where word.lower == "yesterday" {
            if !chosen.contains(where: { $0.range.overlaps(word.range) }) {
                warnings.append(.pastDate(text: String(word.original)))
            }
        }

        return assemble(
            text: text, chosen: chosen, backticks: lexed.backticks, grammar: grammar, warnings: warnings)
    }

    // MARK: - Resolution

    private static func rank(_ kind: ParsedToken.Kind) -> Int {
        switch kind {
        case .recurrence: 5
        case .date: 4
        case .time: 3
        case .duration: 2
        case .list, .tag, .priority: 1
        }
    }

    /// Greedy: longest span first, then by kind rank, then earliest. Keeps candidates that don't overlap.
    private static func resolve(_ candidates: [Candidate], in text: String) -> [Candidate] {
        let measured = candidates.map { ($0, text.utf16.distance(from: $0.range.lowerBound, to: $0.range.upperBound)) }
        let ordered = measured.sorted { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
            if rank(lhs.0.kind) != rank(rhs.0.kind) { return rank(lhs.0.kind) > rank(rhs.0.kind) }
            return lhs.0.range.lowerBound < rhs.0.range.lowerBound
        }
        var chosen: [Candidate] = []
        for (candidate, _) in ordered where !chosen.contains(where: { $0.range.overlaps(candidate.range) }) {
            chosen.append(candidate)
        }
        return chosen.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    /// One of each kind except tags; the last occurrence wins.
    private static func keepLastOfEachKind(
        _ chosen: [Candidate], in text: String, warnings: inout [ParseWarning]
    ) -> [Candidate] {
        var lastIndex: [ParsedToken.Kind: Int] = [:]
        for (index, candidate) in chosen.enumerated() where candidate.kind != .tag {
            lastIndex[candidate.kind] = index
        }
        return chosen.enumerated().compactMap { index, candidate in
            if candidate.kind == .tag || lastIndex[candidate.kind] == index { return candidate }
            warnings.append(.ignoredDuplicate(candidate.kind, text: String(text[candidate.range])))
            return nil
        }
    }

    // MARK: - Assembly

    private static func assemble(
        text: String, chosen: [Candidate], backticks: [Range<String.Index>], grammar: Grammar,
        warnings: [ParseWarning]
    ) -> ParsedTask {
        var result = ParsedTask(
            title: "", dueDay: nil, dueMinute: nil, durationMinutes: nil, recurrence: nil, listName: nil,
            tagNames: [], priority: nil, tokens: [], warnings: warnings)
        var date: (day: LocalDay, minute: Int?)?
        var time: (minute: Int, duration: Int?)?
        var duration: Int?
        var rule: RecurrenceRule?

        for candidate in chosen {
            switch candidate.value {
            case .date(let day, let minute): date = (day, minute)
            case .time(let minute, let rangeDuration): time = (minute, rangeDuration)
            case .duration(let minutes): duration = minutes
            case .recurrence(let value): rule = value
            case .list(let name): result.listName = name
            case .tag(let name):
                if !result.tagNames.contains(name) { result.tagNames.append(name) }
            case .priority(let value): result.priority = value
            }
        }

        let today = grammar.today
        let calendar = grammar.calendar
        result.dueMinute = time?.minute ?? date?.minute
        result.durationMinutes = duration ?? time?.duration

        if let rule {
            // The series starts on the first day matching the pattern on or after the explicit date (or today);
            // that day anchors the interval, so "every other monday" typed on a Tuesday starts this coming Monday.
            let from = date?.day ?? today
            let resolved = rule.resolved(anchor: from)
            var everyPeriod = resolved
            everyPeriod.interval = 1
            let start = RecurrenceEngine.firstMatchingOccurrence(
                onOrAfter: from, anchor: from, rule: everyPeriod, calendar: calendar)
            result.recurrence = resolved
            // An explicit date in the past walks forward on the real schedule to the first occurrence ≥ today.
            result.dueDay = RecurrenceEngine.firstOccurrence(
                onOrAfter: today, startingFrom: start, rule: resolved, calendar: calendar)
        } else if let date {
            result.dueDay = date.day
        } else if let minute = result.dueMinute {
            // A time on its own means its next occurrence on the clock.
            let now = calendar.dateComponents([.hour, .minute], from: grammar.context.now)
            let nowMinute = (now.hour ?? 0) * 60 + (now.minute ?? 0)
            let calendarToday = LocalDay(grammar.context.now, calendar: calendar)
            result.dueDay = minute > nowMinute ? calendarToday : calendarToday.adding(days: 1)
        }

        result.tokens = chosen.map { candidate in
            ParsedToken(
                id: TokenID(kind: candidate.kind, utf16Range: utf16Range(candidate.range, in: text)),
                range: candidate.range,
                kind: candidate.kind,
                displayText: DisplayText.describe(
                    candidate, resolvedRule: result.recurrence, today: today, calendar: calendar))
        }
        result.title = title(from: text, removing: chosen.map(\.range) + backticks)
        return result
    }

    /// The input minus `removed`, with whitespace collapsed and stray separators trimmed.
    static func title(from text: String, removing removed: [Range<String.Index>]) -> String {
        let sorted = removed.sorted { $0.lowerBound < $1.lowerBound }
        var kept = ""
        var cursor = text.startIndex
        for range in sorted where range.lowerBound >= cursor {
            kept += text[cursor..<range.lowerBound]
            kept += " "
            cursor = range.upperBound
        }
        kept += text[cursor...]

        var collapsed = attachLonePunctuation(kept.split(whereSeparator: \.isWhitespace).joined(separator: " "))
        while collapsed.contains(",,") { collapsed = collapsed.replacingOccurrences(of: ",,", with: ",") }
        collapsed = collapsed.replacingOccurrences(of: "( ", with: "(").replacingOccurrences(of: "()", with: "")

        let edges: Set<Character> = [" ", ",", ";", ":", "-", "\u{2013}"]
        var title = Substring(collapsed)
        while let first = title.first, edges.contains(first) { title = title.dropFirst() }
        while let last = title.last, edges.contains(last) { title = title.dropLast() }
        return title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Removes the space before a punctuation mark that stands alone ("eggs ." → "eggs."), leaving words that merely
    /// start with punctuation ("bug !3") alone.
    static func attachLonePunctuation(_ text: String) -> String {
        let marks: Set<Character> = [",", ".", ";", ":", "!", "?", ")"]
        let characters = Array(text)
        var result = ""
        for (index, character) in characters.enumerated() {
            if character == " ", index + 1 < characters.count, marks.contains(characters[index + 1]),
                index + 2 == characters.count || characters[index + 2] == " "
            {
                continue
            }
            result.append(character)
        }
        return result
    }

    static func utf16Range(_ range: Range<String.Index>, in text: String) -> Range<Int> {
        range.lowerBound.utf16Offset(in: text)..<range.upperBound.utf16Offset(in: text)
    }
}
