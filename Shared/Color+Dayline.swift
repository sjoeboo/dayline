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

    private init(lightHex: String, darkHex: String) {
        let light = Color(hex: lightHex) ?? .accentColor
        let dark = Color(hex: darkHex) ?? .accentColor
        #if canImport(UIKit)
            self.init(
                uiColor: UIColor { traits in
                    traits.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light)
                })
        #else
            self.init(
                nsColor: NSColor(name: nil) { appearance in
                    appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(dark) : NSColor(light)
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
