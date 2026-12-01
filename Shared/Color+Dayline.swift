import DaylineModels
import SwiftUI

#if canImport(UIKit)
    import UIKit
#else
    import AppKit
#endif

extension Color {
    /// A folder, list or tag color as stored (palette key or `#RRGGBB`), adapting to light and dark (D27). nil for
    /// no color, so callers choose their default tint.
    init?(dayline stored: String?) {
        guard let color = DaylineColor(stored: stored) else { return nil }
        self.init(lightHex: color.lightHex, darkHex: color.darkHex)
    }

    init(_ palette: DaylinePalette) {
        self.init(lightHex: palette.lightHex, darkHex: palette.darkHex)
    }

    /// Light and dark variants, plus Increase Contrast versions of each (AAA against row backgrounds).
    private init(lightHex: String, darkHex: String) {
        let light = Color(hex: lightHex) ?? .accentColor
        let dark = Color(hex: darkHex) ?? .accentColor
        let lightHigh = DaylineColor.highContrast(lightHex, dark: false).flatMap { Color(hex: $0) } ?? light
        let darkHigh = DaylineColor.highContrast(darkHex, dark: true).flatMap { Color(hex: $0) } ?? dark
        #if canImport(UIKit)
            self.init(
                uiColor: UIColor { traits in
                    let high = traits.accessibilityContrast == .high
                    return traits.userInterfaceStyle == .dark
                        ? UIColor(high ? darkHigh : dark) : UIColor(high ? lightHigh : light)
                })
        #else
            self.init(
                nsColor: NSColor(name: nil) { appearance in
                    switch appearance.bestMatch(from: [
                        .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
                    ]) {
                    case .darkAqua: NSColor(dark)
                    case .accessibilityHighContrastDarkAqua: NSColor(darkHigh)
                    case .accessibilityHighContrastAqua: NSColor(lightHigh)
                    default: NSColor(light)
                    }
                })
        #endif
    }

    /// `#RRGGBB` for a custom color picked in a `ColorPicker`.
    func hexString(in environment: EnvironmentValues) -> String {
        let resolved = resolve(in: environment)
        func byte(_ value: Float) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(resolved.red), byte(resolved.green), byte(resolved.blue))
    }
}
