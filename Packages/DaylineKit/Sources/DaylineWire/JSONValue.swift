import Foundation

/// Any JSON value: a field's value in a sync operation (D46).
///
/// Values are always made by encoding a record and decoding the JSON (`init(encoding:)`), so a value has one
/// spelling everywhere: a `Double` that holds a whole number arrives as `.int`, on every device and on the server.
public enum JSONValue: Hashable, Sendable {
    case null
    case bool(Bool)
    case int(Int64)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    /// `value` as JSON, through the wire coders (dates as ISO 8601 strings).
    public init(encoding value: some Encodable) throws {
        let data = try WireCoding.encoder().encode(value)
        self = try WireCoding.decoder().decode(JSONValue.self, from: data)
    }

    /// Decodes a `T` from this value, through the wire coders.
    public func decode<T: Decodable>(as type: T.Type = T.self) throws -> T {
        let data = try WireCoding.encoder().encode(self)
        return try WireCoding.decoder().decode(T.self, from: data)
    }

    public var objectValue: [String: JSONValue]? {
        if case .object(let object) = self { object } else { nil }
    }

    public var stringValue: String? {
        if case .string(let string) = self { string } else { nil }
    }
}

extension JSONValue: Codable {
    public init(from decoder: any Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self = .null
        } else if let bool = try? c.decode(Bool.self) {
            self = .bool(bool)
        } else if let int = try? c.decode(Int64.self) {
            self = .int(int)
        } else if let double = try? c.decode(Double.self) {
            self = .double(double)
        } else if let string = try? c.decode(String.self) {
            self = .string(string)
        } else if let array = try? c.decode([JSONValue].self) {
            self = .array(array)
        } else {
            self = .object(try c.decode([String: JSONValue].self))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let bool): try c.encode(bool)
        case .int(let int): try c.encode(int)
        case .double(let double): try c.encode(double)
        case .string(let string): try c.encode(string)
        case .array(let array): try c.encode(array)
        case .object(let object): try c.encode(object)
        }
    }
}
