import Foundation

/// A named color theme (D50). `system` is the native look: system backgrounds, the system accent and the curated
/// `DaylinePalette`. The others restyle backgrounds, cards, accent, the palette and status colors after a popular
/// editor theme, each with a light and a dark variant; the Theme setting (System / Light / Dark) still chooses which.
///
/// Stored by raw value under `SettingsKey.theme`. Palette keys stay the stored form of list and tag colors, so a
/// theme recolors every existing list without touching data.
public enum DaylineTheme: String, CaseIterable, Sendable, Identifiable {
    case system, catppuccin, dracula, everforest, tokyoNight, ayu

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .system: "System"
        case .catppuccin: "Catppuccin"
        case .dracula: "Dracula"
        case .everforest: "Everforest"
        case .tokyoNight: "Tokyo Night"
        case .ayu: "Ayu"
        }
    }

    /// nil for `system`, which uses platform colors.
    public func variant(dark: Bool) -> ThemeVariant? {
        switch self {
        case .system: nil
        case .catppuccin: dark ? .catppuccinMocha : .catppuccinLatte
        case .dracula: dark ? .dracula : .alucard
        case .everforest: dark ? .everforestDark : .everforestLight
        case .tokyoNight: dark ? .tokyoNight : .tokyoNightDay
        case .ayu: dark ? .ayuDark : .ayuLight
        }
    }
}

/// The themes in use: one for light appearances and one for dark (D50). Usually the same theme, whose light and dark
/// variants then pair up; a different dark theme mixes them (Catppuccin Latte by day, Tokyo Night by night). Either
/// side can be `system`, so the native look can pair with a named theme.
public struct ThemeChoice: Hashable, Sendable {
    public var light: DaylineTheme
    public var dark: DaylineTheme

    public init(light: DaylineTheme, dark: DaylineTheme) {
        self.light = light
        self.dark = dark
    }

    /// One theme for both appearances.
    public init(_ theme: DaylineTheme) { self.init(light: theme, dark: theme) }

    public static let system = ThemeChoice(.system)

    public func theme(dark: Bool) -> DaylineTheme { dark ? self.dark : light }

    /// The variant drawn in this appearance: the light theme's light variant, or the dark theme's dark one.
    public func variant(dark: Bool) -> ThemeVariant? { theme(dark: dark).variant(dark: dark) }

    /// True when this appearance uses platform colors.
    public func isSystem(dark: Bool) -> Bool { theme(dark: dark) == .system }

    /// True when both appearances use platform colors: nothing is themed at all.
    public var isSystem: Bool { light == .system && dark == .system }
}

/// Semantic colors every view can ask for, so status colors follow the theme.
public enum ThemeRole: Sendable, CaseIterable {
    /// Overdue, high priority, errors.
    case danger
    /// Medium priority, warnings.
    case warning
    /// Done, success.
    case success
    /// Low priority, information.
    case info
}

/// One appearance of a theme. Raw swatches come from the theme's published palette; everything a view reads is
/// derived from them and adjusted to WCAG AA (4.5:1) against this variant's canvas and card, the same rule the system
/// palette meets (PROJECT.md §5.8). Increase Contrast variants reach AAA (7:1).
public struct ThemeVariant: Sendable, Equatable {
    public let name: String
    public let isDark: Bool
    /// Behind lists of cards and other grouped content.
    public let canvas: String
    /// Cards, rows and form sections.
    public let card: String
    /// The theme's signature color, used when the accent is "System Accent". AA-adjusted.
    public let accent: String
    /// The selected-card fill: the accent, darkened until white text on it reaches AA.
    public let selection: String
    /// Palette entry → AA-adjusted hex.
    public let palette: [DaylinePalette: String]
    public let roles: [ThemeRole: String]

    /// The raw swatches (`#RRGGBB`). Optional ones are mixed from their neighbors when a theme lacks them.
    struct Swatches {
        var red, orange, yellow, green, cyan, blue, purple: String
        var pink: String?
        var teal: String?
        var mint: String?
        var indigo: String?
        var brown: String?
        var gray: String
    }

    init(name: String, isDark: Bool, canvas: String, card: String, accent: String, swatches s: Swatches) {
        self.name = name
        self.isDark = isDark
        self.canvas = canvas
        self.card = card
        let rows = [canvas, card]
        func fit(_ hex: String) -> String { DaylineColor.adjusted(hex, toward: isDark, against: rows) }
        let raw: [DaylinePalette: String] = [
            .red: s.red, .orange: s.orange, .yellow: s.yellow, .green: s.green,
            .mint: s.mint ?? DaylineColor.mix(s.green, s.cyan),
            .teal: s.teal ?? DaylineColor.mix(s.cyan, s.green, 0.3),
            .cyan: s.cyan, .blue: s.blue,
            .indigo: s.indigo ?? DaylineColor.mix(s.blue, s.purple),
            .purple: s.purple,
            .pink: s.pink ?? DaylineColor.mix(s.red, s.purple),
            .brown: s.brown ?? DaylineColor.mix(s.orange, s.gray, 0.55),
            .gray: s.gray,
        ]
        let palette = raw.mapValues(fit)
        self.palette = palette
        self.accent = fit(accent)
        self.selection = DaylineColor.adjusted(accent, toward: false, against: ["#FFFFFF"])
        roles = [
            .danger: palette[.red]!, .warning: palette[.orange]!, .success: palette[.green]!, .info: palette[.blue]!,
        ]
    }

    /// `hex` (an AA-adjusted color from this variant) pushed to AAA for Increase Contrast.
    public func highContrast(_ hex: String) -> String {
        DaylineColor.adjusted(hex, toward: isDark, against: [canvas, card], ratio: 7)
    }
}

// MARK: - Theme definitions

extension ThemeVariant {
    // Catppuccin (catppuccin.com/palette): Latte and Mocha. Accent: mauve.
    static let catppuccinLatte = ThemeVariant(
        name: "Catppuccin Latte", isDark: false, canvas: "#E6E9EF", card: "#EFF1F5", accent: "#8839EF",
        swatches: .init(
            red: "#D20F39", orange: "#FE640B", yellow: "#DF8E1D", green: "#40A02B", cyan: "#04A5E5", blue: "#1E66F5",
            purple: "#8839EF", pink: "#EA76CB", teal: "#179299", indigo: "#7287FD", brown: "#DD7878",
            gray: "#7C7F93"))
    static let catppuccinMocha = ThemeVariant(
        name: "Catppuccin Mocha", isDark: true, canvas: "#181825", card: "#1E1E2E", accent: "#CBA6F7",
        swatches: .init(
            red: "#F38BA8", orange: "#FAB387", yellow: "#F9E2AF", green: "#A6E3A1", cyan: "#89DCEB", blue: "#89B4FA",
            purple: "#CBA6F7", pink: "#F5C2E7", teal: "#94E2D5", indigo: "#B4BEFE", brown: "#F2CDCD",
            gray: "#9399B2"))

    // Dracula (draculatheme.com/spec): Dracula and its light variant, Alucard. Accent: purple.
    static let dracula = ThemeVariant(
        name: "Dracula", isDark: true, canvas: "#21222C", card: "#282A36", accent: "#BD93F9",
        swatches: .init(
            red: "#FF5555", orange: "#FFB86C", yellow: "#F1FA8C", green: "#50FA7B", cyan: "#8BE9FD", blue: "#8B9CF9",
            purple: "#BD93F9", pink: "#FF79C6", gray: "#6272A4"))
    static let alucard = ThemeVariant(
        name: "Alucard", isDark: false, canvas: "#F5F1DC", card: "#FFFBEB", accent: "#644AC9",
        swatches: .init(
            red: "#CB3A2A", orange: "#A34D14", yellow: "#846E15", green: "#14710A", cyan: "#036A96", blue: "#3A5CC0",
            purple: "#644AC9", pink: "#A3144D", gray: "#635D97"))

    // Everforest (github.com/sainnhe/everforest), medium contrast. Accent: green.
    static let everforestDark = ThemeVariant(
        name: "Everforest Dark", isDark: true, canvas: "#2D353B", card: "#343F44", accent: "#A7C080",
        swatches: .init(
            red: "#E67E80", orange: "#E69875", yellow: "#DBBC7F", green: "#A7C080", cyan: "#83C092", blue: "#7FBBB3",
            purple: "#D699B6", gray: "#9DA9A0"))
    static let everforestLight = ThemeVariant(
        name: "Everforest Light", isDark: false, canvas: "#F4F0D9", card: "#FDF6E3", accent: "#8DA101",
        swatches: .init(
            red: "#F85552", orange: "#F57D26", yellow: "#DFA000", green: "#8DA101", cyan: "#35A77C", blue: "#3A94C5",
            purple: "#DF69BA", gray: "#829181"))

    // Tokyo Night (github.com/folke/tokyonight.nvim): Night and Day. Accent: blue.
    static let tokyoNight = ThemeVariant(
        name: "Tokyo Night", isDark: true, canvas: "#16161E", card: "#1F2335", accent: "#7AA2F7",
        swatches: .init(
            red: "#F7768E", orange: "#FF9E64", yellow: "#E0AF68", green: "#9ECE6A", cyan: "#7DCFFF", blue: "#7AA2F7",
            purple: "#9D7CD8", pink: "#BB9AF7", teal: "#73DACA", gray: "#737AA2"))
    static let tokyoNightDay = ThemeVariant(
        name: "Tokyo Night Day", isDark: false, canvas: "#D0D5E3", card: "#E1E2E7", accent: "#2E7DE9",
        swatches: .init(
            red: "#F52A65", orange: "#B15C00", yellow: "#8C6C3E", green: "#587539", cyan: "#007197", blue: "#2E7DE9",
            purple: "#7847BD", pink: "#9854F1", teal: "#118C74", gray: "#6172B0"))

    // Ayu (github.com/ayu-theme/ayu-colors): Light and Dark. Accent: the theme's amber.
    static let ayuDark = ThemeVariant(
        name: "Ayu Dark", isDark: true, canvas: "#0B0E14", card: "#131721", accent: "#E6B450",
        swatches: .init(
            red: "#F07178", orange: "#FF8F40", yellow: "#FFB454", green: "#AAD94C", cyan: "#95E6CB", blue: "#59C2FF",
            purple: "#D2A6FF", pink: "#F29668", gray: "#6C7380"))
    static let ayuLight = ThemeVariant(
        name: "Ayu Light", isDark: false, canvas: "#F3F4F5", card: "#FCFCFC", accent: "#FFAA33",
        swatches: .init(
            red: "#F07171", orange: "#FA8D3E", yellow: "#F2AE49", green: "#86B300", cyan: "#4CBF99", blue: "#399EE6",
            purple: "#A37ACC", pink: "#ED9366", gray: "#8A9199"))
}

// MARK: - Color math

extension DaylineColor {
    /// `hex` mixed toward white (`lighter`) or black in small steps until it reaches `ratio` against every background.
    /// Unchanged if it already does; the input if unreadable.
    public static func adjusted(_ hex: String, toward lighter: Bool, against backgrounds: [String], ratio: Double = 4.5)
        -> String
    {
        guard let channels = channels(hex) else { return hex }
        let target: Double = lighter ? 255 : 0
        for step in 0...40 {
            let mix = Double(step) / 40
            let candidate = format(channels.map { $0 + (target - $0) * mix })
            if backgrounds.allSatisfy({ (contrast(candidate, $0) ?? 0) >= ratio }) { return candidate }
        }
        return lighter ? "#FFFFFF" : "#000000"
    }

    /// `a` blended with `b` (`amount` of `b`), for swatches a theme doesn't define.
    public static func mix(_ a: String, _ b: String, _ amount: Double = 0.5) -> String {
        guard let ca = channels(a), let cb = channels(b) else { return a }
        return format(zip(ca, cb).map { $0 + ($1 - $0) * amount })
    }

    static func channels(_ hex: String) -> [Double]? {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        return [16, 8, 0].map { Double((value >> UInt32($0)) & 0xFF) }
    }

    static func format(_ channels: [Double]) -> String {
        let bytes = channels.map { Int(min(max($0, 0), 255).rounded()) }
        return String(format: "#%02X%02X%02X", bytes[0], bytes[1], bytes[2])
    }
}
