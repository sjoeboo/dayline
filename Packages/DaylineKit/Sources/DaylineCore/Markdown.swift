/// A small block-level Markdown reader for task notes (decision D24).
///
/// Handles what notes need: ATX headings, paragraphs (line breaks kept), bullet and numbered lists with nesting
/// and `[ ]`/`[x]` checkboxes, fenced code, block quotes and rules. Inline styles and links inside each block are
/// left as Markdown text for `AttributedString(markdown:)` to render.
public enum MarkdownBlock: Equatable, Sendable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case listItem(MarkdownListItem)
    case code(language: String?, text: String)
    case quote(String)
    case rule
}

public struct MarkdownListItem: Equatable, Sendable {
    public enum Marker: Equatable, Sendable {
        case bullet
        case number(Int)
    }

    /// Nesting depth: two spaces (or one tab) per level.
    public var depth: Int
    public var marker: Marker
    /// nil = not a checkbox item.
    public var isChecked: Bool?
    public var text: String

    public init(depth: Int, marker: Marker, isChecked: Bool?, text: String) {
        self.depth = depth
        self.marker = marker
        self.isChecked = isChecked
        self.text = text
    }
}

public enum MarkdownReader {
    public static func blocks(from source: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []
        var quote: [String] = []
        var code: (language: String?, lines: [String])?

        func flushParagraph() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: "\n"))) }
            paragraph = []
        }
        func flushQuote() {
            if !quote.isEmpty { blocks.append(.quote(quote.joined(separator: "\n"))) }
            quote = []
        }

        for rawLine in source.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine).replacingOccurrences(of: "\r", with: "")
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if var open = code {
                if trimmed.hasPrefix("```") {
                    blocks.append(.code(language: open.language, text: open.lines.joined(separator: "\n")))
                    code = nil
                } else {
                    open.lines.append(line)
                    code = open
                }
                continue
            }
            if trimmed.hasPrefix("```") {
                flushParagraph()
                flushQuote()
                let language = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                code = (language.isEmpty ? nil : language, [])
                continue
            }
            if trimmed.isEmpty {
                flushParagraph()
                flushQuote()
                continue
            }
            if trimmed.hasPrefix(">") {
                flushParagraph()
                quote.append(String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces))
                continue
            }
            flushQuote()
            if let heading = heading(trimmed) {
                flushParagraph()
                blocks.append(heading)
            } else if isRule(trimmed) {
                flushParagraph()
                blocks.append(.rule)
            } else if let item = listItem(line) {
                flushParagraph()
                blocks.append(.listItem(item))
            } else {
                paragraph.append(trimmed)
            }
        }
        if let open = code {
            // An unclosed fence still shows as code.
            blocks.append(.code(language: open.language, text: open.lines.joined(separator: "\n")))
        }
        flushParagraph()
        flushQuote()
        return blocks
    }

    private static func heading(_ line: String) -> MarkdownBlock? {
        let hashes = line.prefix { $0 == "#" }.count
        guard (1...6).contains(hashes) else { return nil }
        let rest = line.dropFirst(hashes)
        guard rest.isEmpty || rest.first == " " else { return nil }
        return .heading(level: hashes, text: rest.trimmingCharacters(in: .whitespaces))
    }

    private static func isRule(_ line: String) -> Bool {
        let compact = line.replacingOccurrences(of: " ", with: "")
        guard compact.count >= 3, let first = compact.first, "-*_".contains(first) else { return false }
        return compact.allSatisfy { $0 == first }
    }

    private static func listItem(_ line: String) -> MarkdownListItem? {
        var indent = 0
        var index = line.startIndex
        while index < line.endIndex, line[index] == " " || line[index] == "\t" {
            indent += line[index] == "\t" ? 2 : 1
            index = line.index(after: index)
        }
        let body = line[index...]
        var marker: MarkdownListItem.Marker
        var rest: Substring
        if let first = body.first, "-*+".contains(first), body.dropFirst().first == " " {
            marker = .bullet
            rest = body.dropFirst(2)
        } else {
            let digits = body.prefix { $0.isNumber && $0.isASCII }
            let afterDigits = body.dropFirst(digits.count)
            guard !digits.isEmpty, digits.count <= 9, let number = Int(digits),
                let punctuation = afterDigits.first, punctuation == "." || punctuation == ")",
                afterDigits.dropFirst().first == " "
            else { return nil }
            marker = .number(number)
            rest = afterDigits.dropFirst(2)
        }
        var isChecked: Bool?
        let lowered = rest.prefix(4).lowercased()
        if lowered == "[ ] " || rest == "[ ]" {
            isChecked = false
            rest = rest.dropFirst(min(4, rest.count))
        } else if lowered == "[x] " || rest.lowercased() == "[x]" {
            isChecked = true
            rest = rest.dropFirst(min(4, rest.count))
        }
        return MarkdownListItem(
            depth: indent / 2, marker: marker, isChecked: isChecked,
            text: rest.trimmingCharacters(in: .whitespaces))
    }
}
