import Foundation
import Testing

@testable import DaylineRecurrence

struct RecurrenceRuleCodingTests {
    private func roundTrip(_ rule: RecurrenceRule) throws -> RecurrenceRule {
        try JSONDecoder().decode(RecurrenceRule.self, from: JSONEncoder().encode(rule))
    }

    private func decode(_ json: String) throws -> RecurrenceRule {
        try JSONDecoder().decode(RecurrenceRule.self, from: Data(json.utf8))
    }

    @Test(
        arguments: RecurrenceEngineTests.sampleRules + [
            RecurrenceRule(
                frequency: .weekly, interval: 2, weekdays: [.tuesday], mode: .fromCompletion, end: .count(5)),
            RecurrenceRule(frequency: .monthly, monthly: .dayOfMonth(9), end: .until(LocalDay("2027-01-01")!)),
        ])
    func roundTrips(_ rule: RecurrenceRule) throws {
        #expect(try roundTrip(rule) == rule)
    }

    @Test func encodingIsReadableAndDeterministic() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let rule = RecurrenceRule.weekly(on: [.thursday, .monday], every: 2)
        let json = String(decoding: try encoder.encode(rule), as: UTF8.self)
        #expect(
            json
                == #"{"end":{"kind":"never"},"frequency":"weekly","interval":2,"mode":"fromSchedule","version":1,"weekdays":["mon","thu"]}"#
        )
        #expect(try encoder.encode(RecurrenceRule.weekly(on: [.monday, .thursday], every: 2)) == encoder.encode(rule))
    }

    @Test func monthlyPatternsEncodeWithAKind() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let pattern = RecurrenceRule.MonthlyPattern.ordinalWeekday(ordinal: -1, weekday: .friday)
        #expect(
            String(decoding: try encoder.encode(pattern), as: UTF8.self)
                == #"{"kind":"ordinalWeekday","ordinal":-1,"weekday":"fri"}"#)
    }

    @Test func toleratesUnknownFieldsAndFutureCases() throws {
        let rule = try decode(
            #"""
            {"version": 3, "frequency": "weekly", "interval": 2, "weekdays": ["mon"],
             "mode": "fromSomethingNew", "end": {"kind": "afterSunset"}, "timezoneHint": "Europe/Oslo"}
            """#)
        #expect(rule.version == 3)
        #expect(rule.frequency == .weekly)
        #expect(rule.weekdays == [.monday])
        #expect(rule.mode == .fromSchedule)
        #expect(rule.end == .never)
    }

    @Test func decodesReservedM2Cases() throws {
        let rule = try decode(
            #"{"frequency": "daily", "mode": "fromCompletion", "end": {"kind": "until", "until": "2027-05-01"}}"#)
        #expect(rule.mode == .fromCompletion)
        #expect(rule.end == .until(LocalDay("2027-05-01")!))
        #expect(rule.interval == 1, "missing interval defaults to 1")
        #expect(rule.version == RecurrenceRule.currentVersion)
    }

    @Test func unknownFrequencyIsAnError() {
        #expect(throws: DecodingError.self) { try decode(#"{"frequency": "hourly"}"#) }
    }

    @Test func invalidValuesAreClamped() throws {
        #expect(try decode(#"{"frequency": "daily", "interval": 0}"#).interval == 1)
        #expect(
            try decode(#"{"frequency": "monthly", "monthly": {"kind": "dayOfMonth", "day": 45}}"#).monthly
                == .dayOfMonth(31))
        #expect(
            try decode(
                #"{"frequency": "monthly", "monthly": {"kind": "ordinalWeekday", "ordinal": 9, "weekday": "mon"}}"#
            )
            .monthly == .ordinalWeekday(ordinal: 4, weekday: .monday))
        #expect(RecurrenceRule.YearlyDate(month: 2, day: 31) == RecurrenceRule.YearlyDate(month: 2, day: 29))
        var rule = RecurrenceRule.daily
        rule.interval = -3
        #expect(rule.interval == 1)
    }
}
