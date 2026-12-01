import Foundation

/// How folder, list and tag names are cleaned and compared (PROJECT.md D27). Used by the parser for known list names,
/// by quick-add resolution, by the repositories when matching tags, and by de-duplication.
///
/// - `clean`: trims, collapses inner whitespace runs to one space and applies Unicode NFC. What gets stored.
/// - `key`: `clean`, then case-, diacritic- and width-folded, with emoji variation selectors (U+FE0E/U+FE0F) removed,
///   so "Café", "cafe" and "CAFE" match, and so do "☕️" and "☕". Emoji themselves survive, including ZWJ sequences.
public enum NameNormalization {
    public static func clean(_ name: String) -> String {
        name.precomposedStringWithCanonicalMapping
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    public static func key(_ name: String) -> String {
        let folded = clean(name).folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        var scalars = String.UnicodeScalarView()
        scalars.append(contentsOf: folded.unicodeScalars.filter { $0.value != 0xFE0E && $0.value != 0xFE0F })
        return String(scalars)
    }
}
