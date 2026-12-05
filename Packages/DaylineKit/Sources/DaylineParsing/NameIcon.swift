import Foundation

/// Splits a leading emoji off a list or folder name so it can be shown as the icon ("🧹 Chores" → 🧹 + "Chores").
public enum NameIcon {
    public static func split(_ name: String) -> (emoji: String?, title: String) {
        guard let first = name.first, isEmoji(first) else { return (nil, name) }
        let rest = name.dropFirst().trimmingCharacters(in: .whitespaces)
        return (String(first), rest.isEmpty ? name : rest)
    }

    /// `name` with its leading emoji replaced by `emoji`, added if there was none, or removed when `emoji` is nil.
    /// "🧹 Chores" + "🧺" → "🧺 Chores"; "Chores" + "🧺" → "🧺 Chores"; "🧹 Chores" + nil → "Chores".
    public static func replacingEmoji(in name: String, with emoji: String?) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let current = split(trimmed)
        // A name that's only an emoji has no title of its own.
        let title = current.emoji != nil && current.title == trimmed ? "" : current.title
        guard let emoji, !emoji.isEmpty else { return title }
        return title.isEmpty ? emoji : "\(emoji) \(title)"
    }

    /// The last emoji typed into `text` (an emoji field may receive several), or nil if there's none.
    public static func lastEmoji(in text: String) -> String? {
        text.last(where: isEmoji).map(String.init)
    }

    static func isEmoji(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first else { return false }
        // Digits, # and * are "emoji" only as keycaps; require presentation or a multi-scalar sequence.
        return scalar.properties.isEmojiPresentation
            || (scalar.properties.isEmoji && character.unicodeScalars.count > 1 && !scalar.properties.isASCIIHexDigit)
    }
}
