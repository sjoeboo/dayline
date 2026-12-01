import Foundation

/// The curated colors for folders, lists and tags (PROJECT.md §5.8, D27).
///
/// Every entry has a light and a dark variant that reach WCAG AA (4.5:1) as text tint on row backgrounds in that
/// appearance (checked by `PaletteTests`). The stored value (`colorHex`) is the palette key, e.g. `"green"`, so palette
/// tweaks reach existing items; a custom color is stored as `#RRGGBB`. Use `DaylineColor` to read either form.
public enum DaylinePalette: String, CaseIterable, Sendable, Identifiable {
    case red, orange, yellow, green, mint, teal, cyan, blue, indigo, purple, pink, brown, gray

    public var id: String { rawValue }
    public var key: String { rawValue }

    public var name: String {
        switch self {
        case .red: "Red"
        case .orange: "Orange"
        case .yellow: "Yellow"
        case .green: "Green"
        case .mint: "Mint"
        case .teal: "Teal"
        case .cyan: "Cyan"
        case .blue: "Blue"
        case .indigo: "Indigo"
        case .purple: "Purple"
        case .pink: "Pink"
        case .brown: "Brown"
        case .gray: "Gray"
        }
    }

    /// For light appearance (on white / #F2F2F7 rows).
    public var lightHex: String {
        switch self {
        case .red: "#D70015"
        case .orange: "#C93400"
        case .yellow: "#A05A00"
        case .green: "#1D7A33"
        case .mint: "#08736E"
        case .teal: "#00738A"
        case .cyan: "#0071A4"
        case .blue: "#0040DD"
        case .indigo: "#3634A3"
        case .purple: "#8944AB"
        case .pink: "#D30F45"
        case .brown: "#7F6545"
        case .gray: "#6C6C70"
        }
    }

    /// For dark appearance (on #1C1C1E / #2C2C2E rows).
    public var darkHex: String {
        switch self {
        case .red: "#FF6961"
        case .orange: "#FFB340"
        case .yellow: "#FFD426"
        case .green: "#30DB5B"
        case .mint: "#66D4CF"
        case .teal: "#5DE6FF"
        case .cyan: "#70D7FF"
        case .blue: "#409CFF"
        case .indigo: "#9592FF"
        case .purple: "#DA8FFF"
        case .pink: "#FF6482"
        case .brown: "#B59469"
        case .gray: "#AEAEB2"
        }
    }

    /// Hex values earlier builds stored for the old palette, mapped to today's keys.
    static let legacyHex: [String: DaylinePalette] = [
        "#FF3B30": .red, "#FF9500": .orange, "#FFCC00": .yellow, "#34C759": .green, "#00C7BE": .mint,
        "#30B0C7": .teal, "#32ADE6": .cyan, "#007AFF": .blue, "#5856D6": .indigo, "#AF52DE": .purple,
        "#FF2D55": .pink, "#A2845E": .brown,
    ]
}

/// A stored color: a palette entry or a custom `#RRGGBB`. Parses whatever is in a `colorHex` field.
public enum DaylineColor: Hashable, Sendable {
    case palette(DaylinePalette)
    case custom(hex: String)

    /// nil for nil, empty or unreadable values (callers use their default tint).
    public init?(stored: String?) {
        guard let raw = stored?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return nil }
        if let entry = DaylinePalette(rawValue: raw.lowercased()) {
            self = .palette(entry)
            return
        }
        var hex = raw.uppercased()
        if !hex.hasPrefix("#") { hex = "#" + hex }
        guard hex.count == 7, hex.dropFirst().allSatisfy(\.isHexDigit) else { return nil }
        self = DaylinePalette.legacyHex[hex].map(DaylineColor.palette) ?? .custom(hex: hex)
    }

    /// What to store in `colorHex`.
    public var stored: String {
        switch self {
        case .palette(let entry): entry.key
        case .custom(let hex): hex
        }
    }

    public var lightHex: String {
        switch self {
        case .palette(let entry): entry.lightHex
        case .custom(let hex): hex
        }
    }

    /// Custom colors use the same value in both appearances.
    public var darkHex: String {
        switch self {
        case .palette(let entry): entry.darkHex
        case .custom(let hex): hex
        }
    }

    // MARK: - Contrast (WCAG 2.x)

    /// Relative luminance of `#RRGGBB`, or nil if unreadable.
    public static func luminance(_ hex: String) -> Double? {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        func channel(_ shift: UInt32) -> Double {
            let c = Double((value >> shift) & 0xFF) / 255
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
    }

    /// Increase Contrast variant: `hex` mixed toward black (light appearance) or white (dark) in small steps until it
    /// reaches `ratio` (WCAG AAA, 7:1) against the darkest/lightest row background of that appearance. Unchanged if it
    /// already does; nil if `hex` is unreadable.
    public static func highContrast(_ hex: String, dark: Bool, ratio: Double = 7) -> String? {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        let backgrounds = dark ? ["#1C1C1E", "#2C2C2E"] : ["#FFFFFF", "#F2F2F7"]
        let target: Double = dark ? 255 : 0
        let channels = [16, 8, 0].map { Double((value >> UInt32($0)) & 0xFF) }
        for step in 0...20 {
            let mix = Double(step) / 20
            let mixed = channels.map { Int(($0 + (target - $0) * mix).rounded()) }
            let candidate = String(format: "#%02X%02X%02X", mixed[0], mixed[1], mixed[2])
            if backgrounds.allSatisfy({ (contrast(candidate, $0) ?? 0) >= ratio }) { return candidate }
        }
        return dark ? "#FFFFFF" : "#000000"
    }

    /// Contrast ratio between two `#RRGGBB` colors (1…21).
    public static func contrast(_ a: String, _ b: String) -> Double? {
        guard let la = luminance(a), let lb = luminance(b) else { return nil }
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }
}
