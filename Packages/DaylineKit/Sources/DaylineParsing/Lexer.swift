/// A word of input: a whitespace-delimited run, with commas and surrounding punctuation split off.
struct Word {
    let range: Range<String.Index>
    let original: Substring
    /// Lowercased text, used for matching.
    let lower: String

    init(_ range: Range<String.Index>, in text: String) {
        self.range = range
        self.original = text[range]
        self.lower = original.lowercased()
    }
}

/// Output of the lexer.
struct Lexed {
    var words: [Word] = []
    /// `#"multi word"` lists: the whole range and the name inside the quotes.
    var quotedLists: [(range: Range<String.Index>, name: String)] = []
    /// Backtick characters to drop from the title (their content is kept verbatim).
    var backticks: [Range<String.Index>] = []
}

/// Splits input into words, skipping escaped regions.
///
/// - `` `like this` ``: never parsed; the backticks are removed from the title.
/// - `"like this"` (straight or curly quotes): never parsed; the quotes stay in the title.
/// - `#"Side Projects"`: a list name with spaces.
enum Lexer {
    static let openQuotes: Set<Character> = ["\"", "\u{201C}"]
    static let closeQuotes: Set<Character> = ["\"", "\u{201D}"]
    static let leadingPunctuation: Set<Character> = ["(", "["]
    static let trailingPunctuation: Set<Character> = [",", ";", ":", ".", "!", "?", ")", "]"]

    static func lex(_ text: String) -> Lexed {
        var result = Lexed()
        var runStart: String.Index?
        var index = text.startIndex

        func closeRun(at end: String.Index) {
            if let start = runStart, start < end { appendRun(start..<end, in: text, to: &result.words) }
            runStart = nil
        }

        while index < text.endIndex {
            let character = text[index]
            let atWordStart = runStart == nil

            if character == "`", let close = text[text.index(after: index)...].firstIndex(of: "`") {
                closeRun(at: index)
                result.backticks.append(index..<text.index(after: index))
                result.backticks.append(close..<text.index(after: close))
                index = text.index(after: close)
                continue
            }
            if character == "#", atWordStart {
                let afterHash = text.index(after: index)
                if afterHash < text.endIndex, openQuotes.contains(text[afterHash]),
                    let close = text[text.index(after: afterHash)...].firstIndex(where: closeQuotes.contains)
                {
                    let name = text[text.index(after: afterHash)..<close].trimmingWhitespace()
                    if !name.isEmpty {
                        result.quotedLists.append((index..<text.index(after: close), name))
                    }
                    index = text.index(after: close)
                    continue
                }
            }
            if openQuotes.contains(character),
                let close = text[text.index(after: index)...].firstIndex(where: closeQuotes.contains)
            {
                closeRun(at: index)
                index = text.index(after: close)
                continue
            }
            if character.isWhitespace {
                closeRun(at: index)
            } else if runStart == nil {
                runStart = index
            }
            index = text.index(after: index)
        }
        closeRun(at: text.endIndex)
        return result
    }

    /// Splits one whitespace run into words: commas anywhere, `(` at the start, `,;:.!?)` at the end.
    private static func appendRun(_ range: Range<String.Index>, in text: String, to words: inout [Word]) {
        var start = range.lowerBound
        var end = range.upperBound

        while start < end, leadingPunctuation.contains(text[start]) {
            let next = text.index(after: start)
            words.append(Word(start..<next, in: text))
            start = next
        }
        var trailing: [Word] = []
        while start < end {
            let last = text.index(before: end)
            guard trailingPunctuation.contains(text[last]), text.index(after: start) < end else { break }
            let lower = text[start..<end].lowercased()
            // Keep "a.m." / "p.m." whole, and "!3"-style priorities.
            if lower.hasSuffix("a.m.") || lower.hasSuffix("p.m.") { break }
            trailing.insert(Word(last..<end, in: text), at: 0)
            end = last
        }

        var pieceStart = start
        var cursor = start
        while cursor < end {
            if text[cursor] == "," {
                if pieceStart < cursor {
                    words.append(Word(pieceStart..<cursor, in: text))
                }
                let next = text.index(after: cursor)
                words.append(Word(cursor..<next, in: text))
                pieceStart = next
            }
            cursor = text.index(after: cursor)
        }
        if pieceStart < end {
            words.append(Word(pieceStart..<end, in: text))
        }
        words.append(contentsOf: trailing)
    }
}

extension StringProtocol {
    func trimmingWhitespace() -> String {
        var slice = self[...]
        while let first = slice.first, first.isWhitespace { slice = slice.dropFirst() }
        while let last = slice.last, last.isWhitespace { slice = slice.dropLast() }
        return String(slice)
    }
}
