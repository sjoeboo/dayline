/// Curated colors for folders, lists and tags (PROJECT.md §5.8), as hex strings stored in `colorHex`.
/// The app maps them to adaptive system colors; the hex is the portable value used in export.
public enum PaletteColor: String, CaseIterable, Sendable {
    case red = "#FF3B30"
    case orange = "#FF9500"
    case yellow = "#FFCC00"
    case green = "#34C759"
    case mint = "#00C7BE"
    case teal = "#30B0C7"
    case cyan = "#32ADE6"
    case blue = "#007AFF"
    case indigo = "#5856D6"
    case purple = "#AF52DE"
    case pink = "#FF2D55"
    case brown = "#A2845E"

    public var hex: String { rawValue }
}
