import Foundation
import Testing

@testable import DaylineCore

/// Per-view sort (D43): defaults, remembering a choice, and the stored form.
struct ViewSortsTests {
    private let listID = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!

    @Test func defaultsAreByDateForDatedViewsAndManualElsewhere() {
        let sorts = ViewSorts()
        #expect(sorts.sort(for: .smart(.today)) == .dueDate)
        #expect(sorts.sort(for: .smart(.upcoming)) == .dueDate)
        #expect(sorts.sort(for: .smart(.all)) == .dueDate)
        #expect(sorts.sort(for: .smart(.inbox)) == .manual)
        #expect(sorts.sort(for: .list(listID)) == .manual)
    }

    @Test func aChoiceIsRememberedPerView() {
        var sorts = ViewSorts()
        sorts.set(.priority, for: .smart(.today))
        sorts.set(.dueDate, for: .list(listID))
        #expect(sorts.sort(for: .smart(.today)) == .priority)
        #expect(sorts.sort(for: .list(listID)) == .dueDate)
        #expect(sorts.sort(for: .smart(.upcoming)) == .dueDate)
        #expect(sorts.sort(for: .list(UUID())) == .manual)
    }

    @Test func pickingTheDefaultForgetsTheChoice() {
        var sorts = ViewSorts()
        sorts.set(.manual, for: .smart(.today))
        sorts.set(.dueDate, for: .smart(.today))
        #expect(sorts.chosen.isEmpty)
        #expect(sorts.encoded.isEmpty)
    }

    @Test func roundTripsThroughItsStoredForm() {
        var sorts = ViewSorts()
        sorts.set(.manual, for: .smart(.today))
        sorts.set(.priority, for: .list(listID))
        #expect(sorts.encoded == "list.11111111-1111-1111-1111-111111111111=priority;smart.today=manual")
        #expect(ViewSorts(encoded: sorts.encoded) == sorts)
        #expect(ViewSorts(encoded: "smart.today=sideways;junk;=;smart.all=priority").chosen == ["smart.all": .priority])
    }

    @Test func storedInSettings() {
        var settings = DaylineSettings()
        settings.viewSorts.set(.manual, for: .smart(.today))
        let restored = DaylineSettings(values: { settings.values()[$0] })
        #expect(restored.viewSorts.sort(for: .smart(.today)) == .manual)
    }
}
