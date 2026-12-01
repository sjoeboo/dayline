/// Anything ordered by a fractional `sortOrder` (PROJECT.md §4.1).
public protocol FractionallyOrdered: AnyObject {
    var sortOrder: Double { get set }
}

extension Folder: FractionallyOrdered {}
extension TaskList: FractionallyOrdered {}
extension Tag: FractionallyOrdered {}
extension TodoTask: FractionallyOrdered {}
extension Subtask: FractionallyOrdered {}

/// Fractional indexing: insert between neighbours `a` and `b` as `(a + b) / 2`, and renumber only when the gap
/// becomes too small to split. A move touches one row in the common case, which keeps CloudKit sync cheap and
/// avoids conflicts between devices reordering different items.
public enum SortOrder {
    /// Spacing used for appended items and after renormalizing.
    public static let step: Double = 1
    /// Below this gap we renormalize instead of splitting.
    public static let minimumGap: Double = 1e-9

    /// A value strictly between the neighbours (either may be nil at the ends), or nil if the gap is too small.
    public static func between(_ previous: Double?, _ next: Double?) -> Double? {
        switch (previous, next) {
        case (nil, nil): return 0
        case (let previous?, nil): return previous + step
        case (nil, let next?): return next - step
        case (let previous?, let next?):
            guard next - previous > minimumGap else { return nil }
            return (previous + next) / 2
        }
    }

    /// The value that appends after every item in `values`.
    public static func after<S: Sequence<Double>>(_ values: S) -> Double {
        values.max().map { $0 + step } ?? 0
    }

    /// Moves `item` to `index` within `siblings` (current display order, with or without `item`).
    ///
    /// Usually changes only `item.sortOrder`. If the neighbours are too close, renumbers all siblings `0, 1, 2, …`
    /// first. Returns every object whose `sortOrder` changed.
    @discardableResult
    public static func move<T: FractionallyOrdered>(_ item: T, to index: Int, in siblings: [T]) -> [T] {
        var others = siblings.filter { $0 !== item }
        let index = min(max(index, 0), others.count)
        let previous = index > 0 ? others[index - 1].sortOrder : nil
        let next = index < others.count ? others[index].sortOrder : nil

        if let value = between(previous, next) {
            item.sortOrder = value
            return [item]
        }
        others.insert(item, at: index)
        for (position, element) in others.enumerated() {
            element.sortOrder = Double(position) * step
        }
        return others
    }
}
