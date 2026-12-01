import Foundation

/// A small RFC 4180 reader: quoted fields, doubled quotes, line breaks inside quotes, CRLF or LF, and a leading BOM.
enum CSV {
    struct Row: Equatable {
        /// 1-based line on which the row starts, for error messages.
        let line: Int
        let fields: [String]

        var isBlank: Bool { fields.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty } }
    }

    static func rows(_ text: String) -> [Row] {
        var rows: [Row] = []
        var fields: [String] = []
        var field = ""
        var inQuotes = false
        var line = 1
        var rowStart = 1
        var iterator = text.unicodeScalars.drop(while: { $0 == "\u{FEFF}" }).makeIterator()
        var pending: Unicode.Scalar?

        func endRow() {
            fields.append(field)
            rows.append(Row(line: rowStart, fields: fields))
            fields = []
            field = ""
        }

        while let scalar = pending ?? iterator.next() {
            pending = nil
            if inQuotes {
                if scalar == "\"" {
                    let next = iterator.next()
                    if next == "\"" {
                        field.unicodeScalars.append("\"")
                    } else {
                        inQuotes = false
                        pending = next
                    }
                } else {
                    if scalar == "\n" { line += 1 }
                    field.unicodeScalars.append(scalar)
                }
                continue
            }
            switch scalar {
            case "\"" where field.isEmpty:
                inQuotes = true
            case ",":
                fields.append(field)
                field = ""
            case "\r":
                let next = iterator.next()
                if next != "\n" { pending = next }
                endRow()
                line += 1
                rowStart = line
            case "\n":
                endRow()
                line += 1
                rowStart = line
            default:
                field.unicodeScalars.append(scalar)
            }
        }
        if !field.isEmpty || !fields.isEmpty { endRow() }
        return rows
    }

    /// Column lookup by header name, case- and space-insensitive.
    struct Header {
        private let indexes: [String: Int]

        init(_ fields: [String]) {
            var indexes: [String: Int] = [:]
            for (index, name) in fields.enumerated() where indexes[Self.key(name)] == nil {
                indexes[Self.key(name)] = index
            }
            self.indexes = indexes
        }

        func has(_ name: String) -> Bool { indexes[Self.key(name)] != nil }

        /// The trimmed value of `name` in `row`, or "" when the column or cell is missing.
        func value(_ name: String, in row: Row) -> String {
            guard let index = indexes[Self.key(name)], index < row.fields.count else { return "" }
            return row.fields[index].trimmingCharacters(in: .whitespacesAndNewlines)
        }

        private static func key(_ name: String) -> String {
            name.lowercased().filter { !$0.isWhitespace && $0 != "_" }
        }
    }
}
