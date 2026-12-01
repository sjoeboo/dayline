import DaylineRecurrence
import Foundation
import Testing

@testable import DaylineParsing

struct ParserBehaviorTests {
    private func parse(_ text: String, disabled: Set<TokenID> = []) -> ParsedTask {
        QuickAddParser.parse(text, context: context(), disabled: disabled)
    }

    private func token(_ parsed: ParsedTask, _ kind: ParsedToken.Kind) throws -> ParsedToken {
        try #require(parsed.tokens.first { $0.kind == kind })
    }

    // MARK: - Un-apply

    @Test func disablingADateKeepsItsTextInTheTitle() throws {
        let text = "make coffee 6am tomorrow"
        let first = parse(text)
        let date = try token(first, .date)

        let second = parse(text, disabled: [date.id])
        #expect(second.title == "make coffee tomorrow")
        #expect(!second.tokens.contains { $0.kind == .date })
        #expect(second.dueMinute == 360)
        #expect(second.dueDay?.string == "2026-12-02", "6am already passed today, so the time alone means tomorrow")
    }

    @Test func disablingADateDoesNotLetAShorterReadingTakeOver() throws {
        let text = "call mom next sunday"
        let date = try token(parse(text), .date)
        let reparsed = parse(text, disabled: [date.id])
        #expect(reparsed.title == text)
        #expect(reparsed.dueDay == nil)
        #expect(reparsed.tokens.isEmpty)
    }

    @Test func disablingARecurrenceKeepsTheTime() throws {
        let text = "gym every mon 7pm"
        let recurrence = try token(parse(text), .recurrence)
        let reparsed = parse(text, disabled: [recurrence.id])
        #expect(reparsed.title == "gym every mon")
        #expect(reparsed.recurrence == nil)
        #expect(reparsed.dueMinute == 19 * 60)
        #expect(reparsed.dueDay?.string == "2026-12-01")
    }

    @Test func disablingAWeekdayWithoutOtherCues() throws {
        let text = "Monday meeting notes"
        let date = try token(parse(text), .date)
        let reparsed = parse(text, disabled: [date.id])
        #expect(reparsed.title == text)
        #expect(reparsed.dueDay == nil)
    }

    @Test func disablingTagsAndListsIndividually() throws {
        let text = "ship @work @urgent #Projects"
        let parsed = parse(text)
        let work = try #require(parsed.tokens.first { $0.displayText == "@work" })
        let list = try token(parsed, .list)
        let reparsed = parse(text, disabled: [work.id, list.id])
        #expect(reparsed.tagNames == ["urgent"])
        #expect(reparsed.listName == nil)
        #expect(reparsed.title == "ship @work #Projects")
    }

    @Test func tokenIDsUseUTF16OffsetsAfterEmoji() throws {
        let text = "🎉🎉 party tomorrow"
        let date = try token(parse(text), .date)
        #expect(date.id.utf16Range == 11..<19, "each 🎉 is two UTF-16 units")
        #expect((text as NSString).substring(with: NSRange(location: 11, length: 8)) == "tomorrow")
    }

    // MARK: - Conflicts and warnings

    @Test func lastDateWinsWithAWarning() {
        let parsed = parse("move meeting from monday to friday")
        #expect(parsed.dueDay?.string == "2026-12-04")
        #expect(parsed.title == "move meeting from monday to")
        #expect(parsed.warnings == [.ignoredDuplicate(.date, text: "monday")])
    }

    @Test func lastTimeAndListWin() {
        let parsed = parse("call 9am #a 5pm #b")
        #expect(parsed.dueMinute == 17 * 60)
        #expect(parsed.listName == "b")
        #expect(parsed.title == "call 9am #a")
        #expect(parsed.warnings.count == 2)
    }

    @Test func yesterdayIsRejectedWithAWarning() {
        let parsed = parse("log run yesterday")
        #expect(parsed.dueDay == nil)
        #expect(parsed.title == "log run yesterday")
        #expect(parsed.warnings == [.pastDate(text: "yesterday")])
    }

    @Test func recurrenceBeatsThePlainDateItContains() throws {
        let parsed = parse("bins every monday")
        #expect(parsed.tokens.map(\.kind) == [.recurrence])
        #expect(try token(parsed, .recurrence).displayText == "Weekly on Mon")
    }

    @Test func explicitDateAnchorsTheSeries() {
        // Starts on 14 Dec (a Monday), then every 2 weeks from there.
        let parsed = parse("payroll dec 14 every 2 weeks")
        #expect(parsed.dueDay?.string == "2026-12-14")
        #expect(parsed.recurrence == .weekly(on: [.monday], every: 2))
    }

    // MARK: - Display text

    @Test func displayTexts() throws {
        let parsed = parse("Dentist tomorrow 3pm for 45m #Health @kids !2 every weekday")
        let texts = Dictionary(uniqueKeysWithValues: parsed.tokens.map { ($0.kind, $0.displayText) })
        #expect(texts[.date] == "Tomorrow")
        #expect(texts[.time] == "3:00 PM")
        #expect(texts[.duration] == "45 min")
        #expect(texts[.list] == "#Health")
        #expect(texts[.tag] == "@kids")
        #expect(texts[.priority] == "Medium priority")
        #expect(texts[.recurrence] == "Every weekday")
        #expect(try token(parse("x dec 12 2027"), .date).displayText == "Sun, Dec 12, 2027")
        #expect(try token(parse("x 9-10:30am"), .time).displayText == "9:00 AM, 1 hr 30 min")
    }

    @Test func configurableDefaultTimes() {
        var custom = context()
        custom.tonightMinute = 20 * 60
        custom.morningMinute = 7 * 60 + 30
        #expect(QuickAddParser.parse("x tonight", context: custom).dueMinute == 20 * 60)
        #expect(QuickAddParser.parse("x tomorrow morning", context: custom).dueMinute == 7 * 60 + 30)
    }

    @Test func deterministic() {
        let text = "pay rent every month on the 1st #Home !3 @money 9am for 15m"
        let results = (0..<20).map { _ in parse(text) }
        #expect(Set(results.map(\.title)).count == 1)
        #expect(results.allSatisfy { $0 == results[0] })
    }

    // MARK: - Performance

    static let longInput =
        "Plan the quarterly offsite with the whole team, book venue and catering, send invites "
        + "every 2 weeks on tue, wed 9:30-11am for 90 minutes #\"Side Projects\" @work @planning !3 next friday ok, and remember the projector"

    @Test func parsesA200CharacterInputQuickly() {
        #expect(Self.longInput.count >= 200)
        let ctx = context()
        _ = QuickAddParser.parse(Self.longInput, context: ctx)
        let clock = ContinuousClock()
        var samples: [Duration] = []
        for _ in 0..<50 {
            samples.append(clock.measure { _ = QuickAddParser.parse(Self.longInput, context: ctx) })
        }
        let median = samples.sorted()[samples.count / 2]
        #if DEBUG
            let budget = Duration.milliseconds(50)
        #else
            let budget = Duration.milliseconds(5)
        #endif
        print("QuickAddParser median for \(Self.longInput.count) chars: \(median)")
        #expect(median < budget)
    }

    /// Records NSDataDetector's cost on the same input for the D22 decision. Not wired into the parser.
    @Test func nsDataDetectorBaseline() throws {
        let detector = try NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue)
        let range = NSRange(Self.longInput.startIndex..., in: Self.longInput)
        _ = detector.matches(in: Self.longInput, range: range)
        let clock = ContinuousClock()
        var samples: [Duration] = []
        for _ in 0..<50 {
            samples.append(clock.measure { _ = detector.matches(in: Self.longInput, range: range) })
        }
        print("NSDataDetector median for \(Self.longInput.count) chars: \(samples.sorted()[samples.count / 2])")
    }
}
