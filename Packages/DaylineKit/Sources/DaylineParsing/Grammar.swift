import DaylineRecurrence
import Foundation

/// A possible interpretation of a span of input. The resolver picks a non-overlapping set.
struct Candidate {
    enum Value {
        case date(LocalDay, minute: Int?)
        case time(minute: Int, duration: Int?)
        case duration(Int)
        case recurrence(RecurrenceRule)
        case list(String)
        case tag(String)
        case priority(ParsedPriority)
    }

    let range: Range<String.Index>
    let kind: ParsedToken.Kind
    let value: Value
}

/// The matchers. Each `match…(at:)` looks at words starting at an index and returns a value plus the index just
/// past what it consumed.
struct Grammar {
    let words: [Word]
    let context: ParserContext
    let calendar: Calendar
    /// Logical today (rollover hour applied).
    let today: LocalDay
    let monthFirst: Bool
    /// Known list names that span several words, longest first, as (key, word count, name).
    let multiWordLists: [(key: String, words: Int, name: String)]

    init(words: [Word], context: ParserContext) {
        self.words = words
        self.context = context
        self.calendar = context.effectiveCalendar
        self.today = LogicalDay.today(now: context.now, calendar: calendar, dayEndsAtHour: context.dayEndsAtHour)
        self.monthFirst = context.monthFirst
        self.multiWordLists = context.knownListNames.compactMap { name in
            let clean = NameNormalization.clean(name)
            let count = clean.split(separator: " ").count
            return count > 1 ? (NameNormalization.key(clean), count, clean) : nil
        }.sorted { $0.words > $1.words }
    }

    func word(_ index: Int) -> String? { index >= 0 && index < words.count ? words[index].lower : nil }

    /// All candidates starting at word `index`.
    func candidates(at index: Int) -> [Candidate] {
        var found: [Candidate] = []
        func add(_ kind: ParsedToken.Kind, _ value: Candidate.Value, end: Int) {
            found.append(
                Candidate(
                    range: words[index].range.lowerBound..<words[end - 1].range.upperBound, kind: kind, value: value))
        }
        if let (rule, end) = matchRecurrence(at: index) { add(.recurrence, .recurrence(rule), end: end) }
        if let (day, minute, end) = matchDate(at: index) { add(.date, .date(day, minute: minute), end: end) }
        if let (minute, duration, end) = matchTime(at: index) {
            add(.time, .time(minute: minute, duration: duration), end: end)
        }
        if let (minutes, end) = matchDuration(at: index) { add(.duration, .duration(minutes), end: end) }
        if let (kind, value) = matchSymbolToken(at: index) { add(kind, value, end: index + 1) }
        if let (name, end) = matchKnownList(at: index) { add(.list, .list(name), end: end) }
        return found
    }

    // MARK: - Lists, tags, priority

    func matchSymbolToken(at index: Int) -> (ParsedToken.Kind, Candidate.Value)? {
        guard let lower = word(index) else { return nil }
        let original = String(wordText(index))
        switch lower {
        case "!1", "p3": return (.priority, .priority(.low))
        case "!2", "p2": return (.priority, .priority(.medium))
        case "!3", "p1": return (.priority, .priority(.high))
        default: break
        }
        if original.hasPrefix("#"), original.count > 1 {
            let name = String(original.dropFirst())
            // "#2 pencils": an all-digit name is a number, not a list.
            guard !name.allSatisfy(\.isASCIIDigit), !name.hasPrefix("#") else { return nil }
            return (.list, .list(name))
        }
        if original.hasPrefix("@"), original.count > 1 {
            let name = String(original.dropFirst())
            guard !name.hasPrefix("@") else { return nil }
            return (.tag, .tag(name))
        }
        return nil
    }

    /// `#` plus the words of a known multi-word list name ("#🏠 Home"). Longer than a plain `#word`, so it wins.
    func matchKnownList(at index: Int) -> (String, Int)? {
        guard !multiWordLists.isEmpty, wordText(index).hasPrefix("#"), wordText(index).count > 1 else { return nil }
        for list in multiWordLists where index + list.words <= words.count {
            let typed = (index..<index + list.words).map { String(wordText($0)) }.joined(separator: " ").dropFirst()
            if NameNormalization.key(String(typed)) == list.key { return (list.name, index + list.words) }
        }
        return nil
    }

    func wordText(_ index: Int) -> Substring {
        // Words keep their range into the original string; the parser owns that string.
        words[index].original
    }

    // MARK: - Dates

    /// An optional cue ("on", "by", "due", "due on") followed by a date, optionally followed by a part of day
    /// ("tomorrow morning").
    func matchDate(at index: Int) -> (LocalDay, Int?, Int)? {
        var start = index
        var cued = false
        if let cue = word(start), ["on", "by", "due"].contains(cue) {
            start += 1
            cued = true
            if cue == "due", let next = word(start), next == "on" || next == "by" { start += 1 }
        }
        guard let (day, minute, end) = matchDateCore(at: start, cued: cued) else { return nil }
        if minute == nil, let (partMinute, partEnd) = matchPartOfDaySuffix(at: end) {
            return (day, partMinute, partEnd)
        }
        return (day, minute, end)
    }

    private func matchDateCore(at index: Int, cued: Bool) -> (LocalDay, Int?, Int)? {
        guard let first = word(index) else { return nil }
        switch first {
        case "today", "tod": return (today, nil, index + 1)
        case "tonight": return (today, context.tonightMinute, index + 1)
        case "tomorrow", "tmr", "tmrw", "tomorow", "tommorow": return (today.adding(days: 1), nil, index + 1)
        case "this":
            if let part = Vocabulary.partsOfDay[word(index + 1) ?? ""] {
                return (today, minute(for: part), index + 2)
            }
            if word(index + 1) == "weekend" { return (thisWeekend(), nil, index + 2) }
            if let weekday = Vocabulary.weekday(word(index + 1), allowAbbreviation: true) {
                return (onOrAfter(today, weekday), nil, index + 2)
            }
            return nil
        case "next":
            switch word(index + 1) {
            case "week": return (startOfWeek(today).adding(days: 7), nil, index + 2)
            case "month": return addingMonths(firstOfMonth(today), 1).map { ($0, nil, index + 2) }
            case "year": return (LocalDay(year: today.year + 1, month: 1, day: 1)!, nil, index + 2)
            case "weekend": return (nextWeekend(), nil, index + 2)
            default:
                guard let weekday = Vocabulary.weekday(word(index + 1), allowAbbreviation: true) else { return nil }
                return (onOrAfter(today.adding(days: 1), weekday), nil, index + 2)
            }
        case "in":
            guard let amount = Vocabulary.cardinal(word(index + 1)), amount > 0, let unit = word(index + 2)
            else { return nil }
            switch unit {
            case "day", "days": return (today.adding(days: amount), nil, index + 3)
            case "week", "weeks": return (today.adding(days: 7 * amount), nil, index + 3)
            case "fortnight", "fortnights": return (today.adding(days: 14 * amount), nil, index + 3)
            case "month", "months": return addingMonths(today, amount).map { ($0, nil, index + 3) }
            case "year", "years": return addingMonths(today, 12 * amount).map { ($0, nil, index + 3) }
            default: return nil
            }
        // "on the weekend", "by the weekend", "on weekend": with a cue only, as "plan weekend trip" is a title.
        case "weekend" where cued: return (thisWeekend(), nil, index + 1)
        case "the" where cued && word(index + 1) == "weekend": return (thisWeekend(), nil, index + 2)
        case "the":
            guard let day = Vocabulary.dayOfMonth(word(index + 1), allowPlain: false) else { return nil }
            var end = index + 2
            if word(end) == "of" { end += 1 }
            if let month = Vocabulary.months[word(end) ?? ""] {
                return absolute(month: month, day: day, end: end + 1)
            }
            return nextDayOfMonth(day).map { ($0, nil, index + 2) }
        default:
            break
        }
        if let weekday = Vocabulary.weekday(first, allowAbbreviation: cued) {
            return (onOrAfter(today, weekday), nil, index + 1)
        }
        if let month = Vocabulary.months[first],
            let day = Vocabulary.dayOfMonth(word(index + 1), allowPlain: true)
        {
            return absolute(month: month, day: day, end: index + 2)
        }
        if let day = Vocabulary.dayOfMonth(first, allowPlain: true) {
            var end = index + 1
            if word(end) == "of" { end += 1 }
            if let month = Vocabulary.months[word(end) ?? ""] {
                return absolute(month: month, day: day, end: end + 1)
            }
        }
        if let day = numericDate(first) { return (day, nil, index + 1) }
        return nil
    }

    /// "dec 12" / "12 dec", with an optional year: "dec 12 2027", "dec 12, 2027".
    private func absolute(month: Int, day: Int, end: Int) -> (LocalDay, Int?, Int)? {
        var yearEnd = end
        if word(yearEnd) == "," { yearEnd += 1 }
        if let year = Vocabulary.year(word(yearEnd)) {
            guard let date = LocalDay(year: year, month: month, day: day) else { return nil }
            return (date, nil, yearEnd + 1)
        }
        return inferYear(month: month, day: day).map { ($0, nil, end) }
    }

    /// `2026-12-12`, `12/12`, `12/12/27`, `12/12/2027` (month/day order from the locale).
    private func numericDate(_ word: String) -> LocalDay? {
        if word.count == 10, word.split(separator: "-").count == 3 { return LocalDay(word) }
        let parts = word.split(separator: "/", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count), parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isASCIIDigit) }),
            parts[0].count <= 2, parts[1].count <= 2,
            let first = Int(parts[0]), let second = Int(parts[1])
        else { return nil }
        let (month, day) = monthFirst ? (first, second) : (second, first)
        if parts.count == 3 {
            guard parts[2].count == 2 || parts[2].count == 4, var year = Int(parts[2]) else { return nil }
            if parts[2].count == 2 { year += 2000 }
            return LocalDay(year: year, month: month, day: day)
        }
        return inferYear(month: month, day: day)
    }

    /// "morning", "in the evening", "night" after a date.
    private func matchPartOfDaySuffix(at index: Int) -> (Int, Int)? {
        if let part = Vocabulary.partsOfDay[word(index) ?? ""], word(index) != "tonight" {
            return (minute(for: part), index + 1)
        }
        if word(index) == "in", word(index + 1) == "the", let part = Vocabulary.partsOfDay[word(index + 2) ?? ""] {
            return (minute(for: part), index + 3)
        }
        return nil
    }

    func minute(for part: Vocabulary.PartOfDay) -> Int {
        switch part {
        case .morning: context.morningMinute
        case .afternoon: context.afternoonMinute
        case .evening: context.eveningMinute
        case .night: context.tonightMinute
        }
    }

    // MARK: - Times

    /// "6am", "6:30 pm", "18:00", "noon", "at 7pm", "in the morning", and ranges "9-10am", "9am to 10:30am".
    func matchTime(at index: Int) -> (Int, Int?, Int)? {
        var start = index
        if word(start) == "at" || word(start) == "from" { start += 1 }
        if let (minute, duration, end) = matchTimeRange(at: start) { return (minute, duration, end) }
        // "every weekday morning": a bare part of day reads as a time right after a repeat, as it does after a date
        // ("tomorrow morning"). Elsewhere it stays in the title ("morning pages").
        if start == index, word(index) != "tonight", let part = Vocabulary.partsOfDay[word(index) ?? ""],
            endsRecurrence(at: index)
        {
            return (minute(for: part), nil, index + 1)
        }
        switch word(start) {
        case "noon", "midday": return (12 * 60, nil, start + 1)
        case "midnight": return (0, nil, start + 1)
        case "in" where start == index:
            if word(start + 1) == "the", let part = Vocabulary.partsOfDay[word(start + 2) ?? ""] {
                return (minute(for: part), nil, start + 3)
            }
            return nil
        default:
            break
        }
        guard word(index) != "from", let (clock, end) = clock(at: start),
            let minute = clock.minute(defaultMeridiem: nil)
        else { return nil }
        return (minute, nil, end)
    }

    private func matchTimeRange(at index: Int) -> (Int, Int?, Int)? {
        guard let first = word(index) else { return nil }
        // Single word: "9-10am", "9:30–10:15".
        for dash in ["-", "\u{2013}"] where first.contains(dash) {
            let halves = first.components(separatedBy: dash)
            guard halves.count == 2, let startClock = Clock(halves[0]) else { continue }
            var endText = halves[1]
            var end = index + 1
            if Clock(endText)?.meridiem == nil, let meridiem = Clock.meridiem(word(end)) {
                endText += meridiem
                end += 1
            }
            guard let endClock = Clock(endText), let range = Clock.range(startClock, endClock) else { continue }
            return (range.start, range.duration, end)
        }
        // Several words: "9 - 10am", "9am to 10am".
        guard let (startClock, afterStart) = clock(at: index, allowBare: true),
            let separator = word(afterStart), ["-", "\u{2013}", "to", "until", "till"].contains(separator),
            let (endClock, end) = clock(at: afterStart + 1),
            let range = Clock.range(startClock, endClock)
        else { return nil }
        return (range.start, range.duration, end)
    }

    /// A clock time in one word ("6am", "18:00") or two ("6 am"). Bare hours ("6") only when `allowBare`.
    private func clock(at index: Int, allowBare: Bool = false) -> (Clock, Int)? {
        guard let text = word(index), var clock = Clock(text) else { return nil }
        var end = index + 1
        if clock.meridiem == nil, let meridiem = Clock.meridiem(word(end)) {
            clock.meridiem = meridiem == "am" ? .am : .pm
            end += 1
        }
        guard clock.meridiem != nil || clock.hasColon || allowBare else { return nil }
        return (clock, end)
    }

    // MARK: - Durations

    /// "for 15m", "for 1.5 hours", "for an hour", "for 1h30m", "for 1 hour 30 minutes".
    func matchDuration(at index: Int) -> (Int, Int)? {
        guard word(index) == "for" else { return nil }
        var total = 0.0
        var cursor = index + 1
        while let text = word(cursor) {
            if let compact = Self.compactDuration(text) {
                total += compact
                cursor += 1
            } else if text == "half", word(cursor + 1) == "an", word(cursor + 2) == "hour" {
                total += 30
                cursor += 3
            } else if let amount = Double(text) ?? Vocabulary.cardinal(text).map(Double.init),
                let unit = Self.durationUnit(word(cursor + 1))
            {
                total += amount * unit
                cursor += 2
            } else {
                break
            }
            if word(cursor) == "and", Self.startsDuration(word(cursor + 1)) { cursor += 1 }
        }
        // `Double` reads "nan", "inf" and "1e400"; check before converting, which traps on those.
        guard cursor > index + 1, total.isFinite, total > 0, total.rounded() <= 24 * 60 else { return nil }
        let minutes = Int(total.rounded())
        guard minutes > 0 else { return nil }
        return (minutes, cursor)
    }

    private static func startsDuration(_ word: String?) -> Bool {
        guard let word, let first = word.first else { return false }
        return first.isASCIIDigit || Vocabulary.numberWords[word] != nil
    }

    static func durationUnit(_ word: String?) -> Double? {
        switch word {
        case "m", "min", "mins", "minute", "minutes": 1
        case "h", "hr", "hrs", "hour", "hours": 60
        default: nil
        }
    }

    /// "15m", "1.5h", "1h30m", "1h30", "90min".
    static func compactDuration(_ text: String) -> Double? {
        var total = 0.0
        var number = ""
        var unit = ""
        var sawUnit = false
        func flush() -> Bool {
            guard !number.isEmpty, let value = Double(number) else { return number.isEmpty && unit.isEmpty }
            if unit.isEmpty {
                // A trailing number after hours means minutes: "1h30".
                guard sawUnit else { return false }
                total += value
            } else {
                guard let multiplier = durationUnit(unit) else { return false }
                total += value * multiplier
                sawUnit = true
            }
            number = ""
            unit = ""
            return true
        }
        for character in text {
            if character.isASCIIDigit || character == "." {
                if !unit.isEmpty { guard flush() else { return nil } }
                number.append(character)
            } else if character.isLetter {
                guard !number.isEmpty || !unit.isEmpty else { return nil }
                unit.append(character)
            } else {
                return nil
            }
        }
        guard flush(), sawUnit else { return nil }
        return total
    }

    // MARK: - Recurrence

    /// Whether a repeat phrase ends right before word `index`.
    private func endsRecurrence(at index: Int) -> Bool {
        (max(0, index - 6)..<index).contains { matchRecurrence(at: $0)?.1 == index }
    }

    /// A repeat phrase, then optionally "until <date>" or "(for) N times". `every!` (no space) repeats after
    /// completion instead of by schedule.
    func matchRecurrence(at index: Int) -> (RecurrenceRule, Int)? {
        guard var (rule, end) = matchBaseRecurrence(at: index) else { return nil }
        if word(end) == "until", let (day, _, after) = matchDate(at: end + 1), day > today {
            rule.end = .until(day)
            end = after
        } else {
            var cursor = end
            if word(cursor) == "for" { cursor += 1 }
            if let count = Vocabulary.cardinal(word(cursor)), count >= 1, ["times", "time"].contains(word(cursor + 1)) {
                rule.end = .count(count)
                end = cursor + 2
            }
        }
        return (rule, end)
    }

    private func matchBaseRecurrence(at index: Int) -> (RecurrenceRule, Int)? {
        guard let first = word(index) else { return nil }
        // "every!": the "!" is lexed as its own word, touching "every".
        if ["every", "each"].contains(first), word(index + 1) == "!",
            words[index].range.upperBound == words[index + 1].range.lowerBound,
            let (matched, end) = matchEvery(at: index + 2)
        {
            var rule = matched
            rule.mode = .fromCompletion
            return (rule, end)
        }
        switch first {
        case "daily": return (.daily, index + 1)
        case "weekly": return weeklySuffix(RecurrenceRule(frequency: .weekly), at: index + 1)
        case "biweekly", "fortnightly":
            return weeklySuffix(RecurrenceRule(frequency: .weekly, interval: 2), at: index + 1)
        case "monthly": return monthlySuffix(interval: 1, at: index + 1)
        case "yearly", "annually": return yearlySuffix(interval: 1, at: index + 1)
        case "every", "each": return matchEvery(at: index + 1)
        // Plural only, like "daily": a bare "weekend" is too often part of a title ("plan weekend trip").
        case "weekdays": return (.everyWeekday, index + 1)
        case "weekends": return (.everyWeekend, index + 1)
        case "on" where word(index + 1) == "weekdays": return (.everyWeekday, index + 2)
        case "on" where word(index + 1) == "weekends": return (.everyWeekend, index + 2)
        case "m-f": return (.everyWeekday, index + 1)
        case "on" where word(index + 1) == "m-f": return (.everyWeekday, index + 2)
        default: break
        }
        // A range of days repeats on each of them: "mon-fri", "monday through friday", "on tue to thu".
        let rangeStart = first == "on" ? index + 1 : index
        if let (weekdays, end) = weekdayRange(at: rangeStart) { return (.weekly(on: weekdays), end) }
        return nil
    }

    private func matchEvery(at start: Int) -> (RecurrenceRule, Int)? {
        var index = start
        var interval = 1
        if word(index) == "other" {
            interval = 2
            index += 1
        } else if let amount = Vocabulary.cardinal(word(index)), amount >= 2, Self.isUnit(word(index + 1)) {
            interval = amount
            index += 1
        }
        guard let head = word(index) else { return nil }

        switch head {
        case "day", "days": return (RecurrenceRule(frequency: .daily, interval: interval), index + 1)
        case "weekday", "weekdays":
            guard interval == 1 else { return nil }
            return (.everyWeekday, index + 1)
        case "weekend", "weekends": return (.weekly(on: Weekday.weekend, every: interval), index + 1)
        case "week", "weeks": return weeklySuffix(RecurrenceRule(frequency: .weekly, interval: interval), at: index + 1)
        case "fortnight": return weeklySuffix(RecurrenceRule(frequency: .weekly, interval: 2 * interval), at: index + 1)
        case "month", "months": return monthlySuffix(interval: interval, at: index + 1)
        case "year", "years": return yearlySuffix(interval: interval, at: index + 1)
        default: break
        }
        if let (weekdays, end) = weekdayRange(at: index) ?? weekdayList(at: index) {
            return (.weekly(on: weekdays, every: interval), end)
        }
        guard interval == 1 else { return nil }
        if let (pattern, end) = monthlyPattern(at: index) {
            return (.monthly(pattern), ofTheMonth(at: end))
        }
        if let (month, day, end) = monthAndDay(at: index) {
            return (.yearly(month: month, day: day), end)
        }
        return nil
    }

    private static func isUnit(_ word: String?) -> Bool {
        guard let word else { return false }
        return ["days", "weeks", "months", "years", "day", "week", "month", "year", "fortnights"].contains(word)
            || Vocabulary.weekday(word, allowAbbreviation: true) != nil
    }

    /// Optional "on mon, thu".
    private func weeklySuffix(_ rule: RecurrenceRule, at index: Int) -> (RecurrenceRule, Int)? {
        if word(index) == "on", let (weekdays, end) = weekdayList(at: index + 1) {
            var rule = rule
            rule.weekdays = weekdays
            return (rule, end)
        }
        return (rule, index)
    }

    /// Optional "on the 1st", "on the last day", "on the 2nd tuesday".
    private func monthlySuffix(interval: Int, at index: Int) -> (RecurrenceRule, Int)? {
        var cursor = index
        if word(cursor) == "on" {
            cursor += 1
            if word(cursor) == "the" { cursor += 1 }
            if let (pattern, end) = monthlyPattern(at: cursor) {
                return (.monthly(pattern, every: interval), end)
            }
        }
        return (RecurrenceRule(frequency: .monthly, interval: interval), index)
    }

    /// Optional "on dec 12".
    private func yearlySuffix(interval: Int, at index: Int) -> (RecurrenceRule, Int)? {
        if word(index) == "on", let (month, day, end) = monthAndDay(at: index + 1) {
            return (.yearly(month: month, day: day, every: interval), end)
        }
        return (RecurrenceRule(frequency: .yearly, interval: interval), index)
    }

    /// "15th", "last day", "2nd tuesday", "last friday".
    private func monthlyPattern(at index: Int) -> (RecurrenceRule.MonthlyPattern, Int)? {
        if let ordinal = Vocabulary.ordinalWords[word(index) ?? ""],
            let weekday = Vocabulary.weekday(word(index + 1), allowAbbreviation: true)
        {
            return (.ordinalWeekday(ordinal: ordinal, weekday: weekday), index + 2)
        }
        if word(index) == "last", word(index + 1) == "day" { return (.dayOfMonth(31), index + 2) }
        if let day = Vocabulary.dayOfMonth(word(index), allowPlain: false) { return (.dayOfMonth(day), index + 1) }
        return nil
    }

    /// Skips an optional "of the month" / "of every month" / "of each month".
    private func ofTheMonth(at index: Int) -> Int {
        guard word(index) == "of", ["the", "every", "each"].contains(word(index + 1) ?? ""),
            word(index + 2) == "month"
        else { return index }
        return index + 3
    }

    /// "dec 12" or "12 dec" / "12th of december".
    private func monthAndDay(at index: Int) -> (Int, Int, Int)? {
        if let month = Vocabulary.months[word(index) ?? ""],
            let day = Vocabulary.dayOfMonth(word(index + 1), allowPlain: true),
            LocalDay(year: 2000, month: month, day: day) != nil
        {
            return (month, day, index + 2)
        }
        if let day = Vocabulary.dayOfMonth(word(index), allowPlain: true) {
            let monthIndex = word(index + 1) == "of" ? index + 2 : index + 1
            if let month = Vocabulary.months[word(monthIndex) ?? ""],
                LocalDay(year: 2000, month: month, day: day) != nil
            {
                return (month, day, monthIndex + 1)
            }
        }
        return nil
    }

    /// "mon-fri", "monday–friday", "mon - fri", "monday through friday", "tue to thu", "fri thru mon" (wrapping past
    /// the weekend): every day from the first to the last. Not "from mon to fri", which reads as a move.
    func weekdayRange(at index: Int) -> (Set<Weekday>, Int)? {
        guard let text = word(index) else { return nil }
        var bounds: (Weekday, Weekday, end: Int)?
        if let dash = ["-", "\u{2013}"].first(where: text.contains) {
            let halves = text.components(separatedBy: dash)
            if halves.count == 2, let first = Vocabulary.weekday(halves[0], allowAbbreviation: true),
                let last = Vocabulary.weekday(halves[1], allowAbbreviation: true)
            {
                bounds = (first, last, index + 1)
            }
        } else if let first = Vocabulary.weekday(text, allowAbbreviation: true),
            let separator = word(index + 1), ["-", "\u{2013}", "to", "through", "thru"].contains(separator),
            // "from monday to friday" moves something; "until" ends a repeat ("every monday until friday").
            separator != "to" || word(index - 1) != "from",
            let last = Vocabulary.weekday(word(index + 2), allowAbbreviation: true)
        {
            bounds = (first, last, index + 3)
        }
        guard let (first, last, end) = bounds, first != last else { return nil }
        var weekdays: Set<Weekday> = []
        var day = first.rawValue
        while true {
            weekdays.insert(Weekday(rawValue: day)!)
            if day == last.rawValue { break }
            day = day % 7 + 1
        }
        return (weekdays, end)
    }

    /// "mon, wed, fri", "monday and thursday", "tue & thu", "mon wed fri".
    func weekdayList(at index: Int) -> (Set<Weekday>, Int)? {
        guard let first = Vocabulary.weekday(word(index), allowAbbreviation: true) else { return nil }
        var weekdays: Set<Weekday> = [first]
        var end = index + 1
        var cursor = end
        while true {
            while let separator = word(cursor), [",", "and", "&"].contains(separator) { cursor += 1 }
            guard let next = Vocabulary.weekday(word(cursor), allowAbbreviation: true) else { break }
            weekdays.insert(next)
            cursor += 1
            end = cursor
        }
        return (weekdays, end)
    }

    // MARK: - Day arithmetic

    func onOrAfter(_ day: LocalDay, _ weekday: Weekday) -> LocalDay {
        day.adding(days: (weekday.rawValue - day.weekday + 7) % 7)
    }

    func startOfWeek(_ day: LocalDay) -> LocalDay {
        day.adding(days: -Weekday(day).position(inWeekStartingOn: context.weekStart.rawValue))
    }

    /// The coming Saturday, or today if it's already the weekend.
    func thisWeekend() -> LocalDay {
        Weekday(today) == .sunday ? today : onOrAfter(today, .saturday)
    }

    /// The Saturday after this weekend's: "next weekend" on a Tuesday skips the coming one, as "next week" does.
    func nextWeekend() -> LocalDay {
        let thisSaturday = Weekday(today) == .sunday ? today.adding(days: -1) : onOrAfter(today, .saturday)
        return thisSaturday.adding(days: 7)
    }

    func firstOfMonth(_ day: LocalDay) -> LocalDay { LocalDay(year: day.year, month: day.month, day: 1)! }

    /// Adds months, clamping the day to the target month's length. Nil past the last representable year ("in 9999
    /// years"), so the words stay in the title instead of trapping.
    func addingMonths(_ day: LocalDay, _ months: Int) -> LocalDay? {
        let zeroBased = day.year * 12 + (day.month - 1) + months
        let year = zeroBased / 12
        let month = zeroBased % 12 + 1
        return LocalDay(year: year, month: month, day: min(day.day, LocalDay.daysInMonth(year: year, month: month)))
    }

    /// The next day numbered `day` on or after today, skipping months that are too short.
    func nextDayOfMonth(_ day: Int) -> LocalDay? {
        for offset in 0..<13 {
            guard let month = addingMonths(firstOfMonth(today), offset) else { return nil }
            if let candidate = LocalDay(year: month.year, month: month.month, day: day), candidate >= today {
                return candidate
            }
        }
        return nil
    }

    /// This year's `month`/`day` if it hasn't passed, else the next year it exists (Feb 29).
    func inferYear(month: Int, day: Int) -> LocalDay? {
        for year in today.year...(today.year + 8) {
            if let candidate = LocalDay(year: year, month: month, day: day), candidate >= today { return candidate }
        }
        return nil
    }
}

/// A parsed clock reading before AM/PM is applied.
struct Clock {
    enum Meridiem { case am, pm }

    var hour: Int
    var minute: Int
    var meridiem: Meridiem?
    var hasColon: Bool

    /// "6", "6am", "6:30pm", "18:00", "6 a.m." pieces.
    init?(_ text: String) {
        var core = Substring(text)
        var meridiem: Meridiem?
        for (suffix, value) in [("a.m.", Meridiem.am), ("p.m.", .pm), ("am", .am), ("pm", .pm)]
        where core.hasSuffix(suffix) {
            core = core.dropLast(suffix.count)
            meridiem = value
            break
        }
        let parts = core.split(separator: ":", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isASCIIDigit) }),
            parts[0].count <= 2, let hour = Int(parts[0])
        else { return nil }
        var minute = 0
        if parts.count == 2 {
            guard parts[1].count == 2, let value = Int(parts[1]) else { return nil }
            minute = value
        }
        guard (0...59).contains(minute) else { return nil }
        if meridiem != nil {
            guard (1...12).contains(hour) else { return nil }
        } else {
            guard (0...23).contains(hour) else { return nil }
        }
        self.hour = hour
        self.minute = minute
        self.meridiem = meridiem
        self.hasColon = parts.count == 2
    }

    static func meridiem(_ word: String?) -> String? {
        switch word {
        case "am", "a.m.": "am"
        case "pm", "p.m.": "pm"
        default: nil
        }
    }

    /// Minutes after midnight, applying `meridiem` (or `defaultMeridiem` if none). Nil if invalid.
    func minute(defaultMeridiem: Meridiem?) -> Int? {
        guard let meridiem = meridiem ?? defaultMeridiem else {
            return hour * 60 + minute
        }
        guard (1...12).contains(hour) else { return nil }
        let hour24 = (hour % 12) + (meridiem == .pm ? 12 : 0)
        return hour24 * 60 + minute
    }

    /// Start minute and duration for a range. A start without AM/PM borrows the end's ("9-10am"), flipping to the
    /// other half of the day if that would put it after the end ("11-1pm" = 11:00–13:00).
    static func range(_ start: Clock, _ end: Clock) -> (start: Int, duration: Int)? {
        guard let endMinute = end.minute(defaultMeridiem: nil) else { return nil }
        var startMinute: Int?
        if start.meridiem != nil || (start.hasColon && end.meridiem == nil) {
            startMinute = start.minute(defaultMeridiem: nil)
        } else if let endMeridiem = end.meridiem {
            startMinute = start.minute(defaultMeridiem: endMeridiem)
            if let value = startMinute, value >= endMinute {
                startMinute = start.minute(defaultMeridiem: endMeridiem == .am ? .pm : .am)
            }
        }
        guard let startMinute, endMinute > startMinute else { return nil }
        return (startMinute, endMinute - startMinute)
    }
}
