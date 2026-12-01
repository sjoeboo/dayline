import DaylineRecurrence

/// English word tables for the grammar.
enum Vocabulary {
    static let weekdayFullNames: [String: Weekday] = [
        "sunday": .sunday, "monday": .monday, "tuesday": .tuesday, "wednesday": .wednesday,
        "thursday": .thursday, "friday": .friday, "saturday": .saturday,
        "sundays": .sunday, "mondays": .monday, "tuesdays": .tuesday, "wednesdays": .wednesday,
        "thursdays": .thursday, "fridays": .friday, "saturdays": .saturday,
    ]

    /// Abbreviations only count after a cue word ("on", "next", "every"…) so "sun cream" stays a title.
    static let weekdayAbbreviations: [String: Weekday] = [
        "sun": .sunday, "mon": .monday, "tue": .tuesday, "tues": .tuesday, "wed": .wednesday, "weds": .wednesday,
        "thu": .thursday, "thur": .thursday, "thurs": .thursday, "fri": .friday, "sat": .saturday,
    ]

    static let months: [String: Int] = [
        "jan": 1, "january": 1, "feb": 2, "february": 2, "mar": 3, "march": 3, "apr": 4, "april": 4, "may": 5,
        "jun": 6, "june": 6, "jul": 7, "july": 7, "aug": 8, "august": 8, "sep": 9, "sept": 9, "september": 9,
        "oct": 10, "october": 10, "nov": 11, "november": 11, "dec": 12, "december": 12,
    ]

    static let numberWords: [String: Int] = [
        "a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8,
        "nine": 9, "ten": 10, "eleven": 11, "twelve": 12,
    ]

    /// Weekday ordinals in a month ("first Monday", "2nd Tuesday", "last Friday").
    static let ordinalWords: [String: Int] = [
        "first": 1, "1st": 1, "second": 2, "2nd": 2, "third": 3, "3rd": 3, "fourth": 4, "4th": 4, "last": -1,
    ]

    /// Parts of the day and the context property that holds their default time.
    enum PartOfDay { case morning, afternoon, evening, night }
    static let partsOfDay: [String: PartOfDay] = [
        "morning": .morning, "afternoon": .afternoon, "evening": .evening, "night": .night, "tonight": .night,
    ]

    static func weekday(_ word: String?, allowAbbreviation: Bool) -> Weekday? {
        guard let word else { return nil }
        if let day = weekdayFullNames[word] { return day }
        return allowAbbreviation ? weekdayAbbreviations[word] : nil
    }

    /// "3", "three", "a".
    static func cardinal(_ word: String?) -> Int? {
        guard let word else { return nil }
        if let number = numberWords[word] { return number }
        guard !word.isEmpty, word.count <= 4, word.allSatisfy(\.isASCIIDigit) else { return nil }
        return Int(word)
    }

    /// A day of month: "1st", "22nd", "31st", or (when `allowPlain`) "1"…"31".
    static func dayOfMonth(_ word: String?, allowPlain: Bool) -> Int? {
        guard var word else { return nil }
        var hadSuffix = false
        for suffix in ["st", "nd", "rd", "th"] where word.hasSuffix(suffix) {
            word.removeLast(2)
            hadSuffix = true
            break
        }
        guard hadSuffix || allowPlain, !word.isEmpty, word.count <= 2, word.allSatisfy(\.isASCIIDigit),
            let day = Int(word), (1...31).contains(day)
        else { return nil }
        return day
    }

    /// A four-digit year 1900…2999.
    static func year(_ word: String?) -> Int? {
        guard let word, word.count == 4, word.allSatisfy(\.isASCIIDigit), let year = Int(word),
            (1900...2999).contains(year)
        else { return nil }
        return year
    }
}

extension Character {
    var isASCIIDigit: Bool { ("0"..."9").contains(self) }
}
