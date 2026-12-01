import Testing

@testable import DaylineModels

private final class Item: FractionallyOrdered, CustomStringConvertible {
    let name: String
    var sortOrder: Double
    init(_ name: String, _ sortOrder: Double) {
        self.name = name
        self.sortOrder = sortOrder
    }
    var description: String { name }
}

private func ordered(_ items: [Item]) -> [String] {
    items.sorted { $0.sortOrder < $1.sortOrder }.map(\.name)
}

struct SortOrderTests {
    @Test func betweenNeighbours() {
        #expect(SortOrder.between(nil, nil) == 0)
        #expect(SortOrder.between(3, nil) == 4)
        #expect(SortOrder.between(nil, 3) == 2)
        #expect(SortOrder.between(1, 2) == 1.5)
        #expect(SortOrder.between(1, 1) == nil)
        #expect(SortOrder.between(1, 1 + 1e-12) == nil)
    }

    @Test func afterAppends() {
        #expect(SortOrder.after([]) == 0)
        #expect(SortOrder.after([0, 5, 2]) == 6)
    }

    @Test func moveToFrontMiddleAndEndTouchesOneItem() {
        let a = Item("a", 0)
        let b = Item("b", 1)
        let c = Item("c", 2)
        let d = Item("d", 3)
        var items = [a, b, c, d]

        #expect(SortOrder.move(d, to: 0, in: items).map(\.name) == ["d"])
        #expect(ordered(items) == ["d", "a", "b", "c"])

        items = items.sorted { $0.sortOrder < $1.sortOrder }
        #expect(SortOrder.move(d, to: 2, in: items).map(\.name) == ["d"])
        #expect(ordered(items) == ["a", "b", "d", "c"])

        items = items.sorted { $0.sortOrder < $1.sortOrder }
        SortOrder.move(a, to: 99, in: items)
        #expect(ordered(items) == ["b", "d", "c", "a"])
    }

    @Test func renormalizesWhenTheGapIsExhausted() {
        let a = Item("a", 0)
        let b = Item("b", 1)
        var items = [a, b]
        // Keep inserting directly after `a`; halving the gap eventually hits the minimum and forces a renumber.
        var renumbered = false
        for index in 0..<80 {
            let item = Item("n\(index)", 0)
            items = items.sorted { $0.sortOrder < $1.sortOrder }
            let changed = SortOrder.move(item, to: 1, in: items)
            items.append(item)
            renumbered = renumbered || changed.count > 1
        }
        #expect(renumbered)
        let names = ordered(items)
        #expect(names.first == "a")
        #expect(names.last == "b")
        #expect(names[1] == "n79")
        #expect(Set(items.map(\.sortOrder)).count == items.count, "sort orders must stay distinct")
    }
}
