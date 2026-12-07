import DaylineModels
import SwiftUI
import Synchronization

#if canImport(UIKit)
    import UIKit
    typealias PlatformColor = UIColor
#else
    import AppKit
    typealias PlatformColor = NSColor
#endif

/// The themes colors resolve against, one per appearance (D50). Set from settings by the app (and by widgets from the
/// app-group copy); read inside dynamic platform colors at draw time, so it has to be readable from any thread.
enum ThemeState {
    private static let storage = Mutex(ThemeChoice.system)

    static var current: ThemeChoice {
        get { storage.withLock { $0 } }
        set { storage.withLock { $0 = newValue } }
    }
}

extension Color {
    /// A folder, list or tag color as stored (palette key or `#RRGGBB`), adapting to light and dark (D27) and to the
    /// theme (D50). nil for no color, so callers choose their default tint.
    init?(dayline stored: String?) {
        guard let color = DaylineColor(stored: stored) else { return nil }
        switch color {
        case .palette(let entry): self.init(entry)
        case .custom(let hex): self = .themed { _, dark, high in Self.systemHex(hex, hex, dark: dark, high: high) }
        }
    }

    /// A palette entry: the theme's version of it, or the curated system one.
    init(_ palette: DaylinePalette) {
        self = .themed { variant, dark, high in
            guard let variant, let hex = variant.palette[palette] else {
                return Self.systemHex(palette.lightHex, palette.darkHex, dark: dark, high: high)
            }
            return high ? variant.highContrast(hex) : hex
        }
    }

    /// The app tint: the stored accent, or the theme's accent when it is "System Accent". nil = the system accent.
    /// When only one appearance has a named theme, the other falls back to the system accent.
    static func daylineAccent(_ stored: String) -> Color? {
        if let color = Color(dayline: stored) { return color }
        guard !ThemeState.current.isSystem else { return nil }
        #if canImport(UIKit)
            let systemAccent = PlatformColor.systemBlue
        #else
            let systemAccent = PlatformColor.controlAccentColor
        #endif
        return .themed(fallback: systemAccent) { variant, _, high in
            variant.map { high ? $0.highContrast($0.accent) : $0.accent }
        }
    }

    /// A status color (overdue, priority, success) that follows the theme; `fallback` is the system color.
    static func dayline(_ role: ThemeRole, fallback: PlatformColor) -> Color {
        .themed(fallback: fallback) { variant, _, high in
            variant?.roles[role].map { high ? variant!.highContrast($0) : $0 }
        }
    }

    /// A theme's palette entry, or `fallback` (a system color) under the system theme. For UI chrome that used a system
    /// color before themes, so the system look stays exactly as it was.
    static func dayline(_ entry: DaylinePalette, fallback: PlatformColor) -> Color {
        .themed(fallback: fallback) { variant, _, high in
            variant?.palette[entry].map { high ? variant!.highContrast($0) : $0 }
        }
    }

    static var danger: Color { dayline(.danger, fallback: .systemRed) }
    static var warning: Color { dayline(.warning, fallback: .systemOrange) }
    static var success: Color { dayline(.success, fallback: .systemGreen) }
    static var info: Color { dayline(.info, fallback: .systemBlue) }

    /// The selected-card fill under a named theme (white text stays readable); nil when this appearance uses the
    /// system theme, where the tint fills selected cards.
    static func themedSelection(in scheme: ColorScheme) -> Color? {
        guard !ThemeState.current.isSystem(dark: scheme == .dark) else { return nil }
        return .themed { variant, _, _ in variant?.selection }
    }

    /// A color whose hex `pick` chooses at draw time from the theme variant, appearance and Increase Contrast; when it
    /// returns nil, `fallback` (a system color) is used.
    static func themed(
        fallback: PlatformColor = .gray,
        _ pick: @escaping @Sendable (_ variant: ThemeVariant?, _ dark: Bool, _ high: Bool) -> String?
    ) -> Color {
        #if canImport(UIKit)
            Color(
                uiColor: UIColor { traits in
                    let dark = traits.userInterfaceStyle == .dark
                    let variant = ThemeState.current.variant(dark: dark)
                    guard let hex = pick(variant, dark, traits.accessibilityContrast == .high),
                        let color = PlatformColor(daylineHex: hex)
                    else { return fallback.resolvedColor(with: traits) }
                    return color
                })
        #else
            Color(
                nsColor: NSColor(name: nil) { appearance in
                    let match = appearance.bestMatch(from: [
                        .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
                    ])
                    let dark = match == .darkAqua || match == .accessibilityHighContrastDarkAqua
                    let high = match == .accessibilityHighContrastAqua || match == .accessibilityHighContrastDarkAqua
                    let variant = ThemeState.current.variant(dark: dark)
                    guard let hex = pick(variant, dark, high), let color = PlatformColor(daylineHex: hex) else {
                        return fallback
                    }
                    return color
                })
        #endif
    }

    /// Light and dark hexes, with Increase Contrast versions of each (AAA against system row backgrounds).
    private static func systemHex(_ light: String, _ dark: String, dark isDark: Bool, high: Bool) -> String {
        let hex = isDark ? dark : light
        return high ? DaylineColor.highContrast(hex, dark: isDark) ?? hex : hex
    }

    /// `#RRGGBB` for a custom color picked in a `ColorPicker`.
    func hexString(in environment: EnvironmentValues) -> String {
        let resolved = resolve(in: environment)
        func byte(_ value: Float) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(resolved.red), byte(resolved.green), byte(resolved.blue))
    }
}

extension PlatformColor {
    convenience init?(daylineHex hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        self.init(
            red: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }
}

extension Color {
    /// Behind lists of cards and grouped content.
    static let daylineCanvas: Color = {
        #if canImport(UIKit)
            .themed(fallback: .systemGroupedBackground) { variant, _, _ in variant?.canvas }
        #else
            .themed(fallback: .windowBackgroundColor) { variant, _, _ in variant?.canvas }
        #endif
    }()

    /// Cards and rows.
    static let daylineCard: Color = {
        #if canImport(UIKit)
            .themed(fallback: .secondarySystemGroupedBackground) { variant, _, _ in variant?.card }
        #else
            .themed(fallback: .controlBackgroundColor) { variant, _, _ in variant?.card }
        #endif
    }()
}

/// How strongly a tint fills a chip, track or badge (issue #16). The same opacity reads rich over a dark background
/// and pastel over a light one, so light appearances fill half again as strongly.
enum TintFill {
    static func opacity(_ dark: Double, in scheme: ColorScheme) -> Double {
        scheme == .dark ? dark : min(dark * 1.5, 1)
    }
}
