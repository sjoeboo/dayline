import Foundation

/// A hybrid logical clock timestamp (D47): wall-clock milliseconds, a counter for events in the same millisecond (or
/// after the clock went backwards), and the device that made it. Totally ordered, so "last writer wins" picks the same
/// winner on every device and on the server.
///
/// Written as one string, `<millis>-<counter>-<node>` with fixed-width numbers, which sorts the same way as the stamps.
public struct HLC: Hashable, Comparable, Sendable, CustomStringConvertible {
    public var millis: Int64
    public var counter: Int
    public var node: String

    public init(millis: Int64, counter: Int, node: String) {
        self.millis = millis
        self.counter = counter
        self.node = node
    }

    public static func < (lhs: HLC, rhs: HLC) -> Bool {
        (lhs.millis, lhs.counter, lhs.node) < (rhs.millis, rhs.counter, rhs.node)
    }

    public var description: String {
        String(format: "%015lld-%06ld-", millis, counter) + node
    }

    public init?(_ string: String) {
        let parts = string.split(separator: "-", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count == 3, let millis = Int64(parts[0]), let counter = Int(parts[1]), !parts[2].isEmpty
        else { return nil }
        self.init(millis: millis, counter: counter, node: String(parts[2]))
    }
}

extension HLC: Codable {
    public init(from decoder: any Decoder) throws {
        let c = try decoder.singleValueContainer()
        let string = try c.decode(String.self)
        guard let stamp = HLC(string) else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Not a clock stamp: \"\(string)\".")
        }
        self = stamp
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(description)
    }
}

/// One device's clock. Stamps it hands out are strictly increasing, and later than every stamp it has seen, so an
/// edit made after receiving another device's change always wins over that change, whatever the two wall clocks say.
public struct HybridClock: Codable, Hashable, Sendable {
    public let node: String
    /// The latest stamp handed out or seen.
    public private(set) var latest: HLC?

    public init(node: String, latest: HLC? = nil) {
        self.node = node
        self.latest = latest
    }

    /// A new stamp for an edit made at `physical` (normally the entity's `updatedAt`, so offline edits keep their
    /// edit time rather than taking the time they sync).
    public mutating func next(physical: Date) -> HLC {
        let wall = ExportDate.milliseconds(physical)
        let stamp: HLC
        if let latest, latest.millis >= wall {
            stamp = HLC(millis: latest.millis, counter: latest.counter + 1, node: node)
        } else {
            stamp = HLC(millis: wall, counter: 0, node: node)
        }
        latest = stamp
        return stamp
    }

    /// Records a stamp received from elsewhere, so the next local stamp comes after it.
    public mutating func observe(_ remote: HLC) {
        if latest.map({ remote > $0 }) ?? true { latest = remote }
    }
}
