import Testing

@testable import DaylineModels

/// Every theme variant holds the palette rule (PROJECT.md §5.8, D50): AA as text tint on its own rows, AAA with
/// Increase Contrast, and white text readable on the selected-card fill.
struct ThemeTests {
    static let variants: [ThemeVariant] = DaylineTheme.allCases.flatMap { theme in
        [false, true].compactMap { theme.variant(dark: $0) }
    }

    @Test func everyNamedThemeHasLightAndDark() {
        for theme in DaylineTheme.allCases where theme != .system {
            #expect(theme.variant(dark: false)?.isDark == false, "\(theme) light")
            #expect(theme.variant(dark: true)?.isDark == true, "\(theme) dark")
        }
        #expect(DaylineTheme.system.variant(dark: true) == nil)
    }

    @Test func mixedChoiceDrawsEachSideFromItsOwnTheme() {
        let choice = ThemeChoice(light: .catppuccin, dark: .tokyoNight)
        #expect(choice.variant(dark: false) == DaylineTheme.catppuccin.variant(dark: false))
        #expect(choice.variant(dark: true) == DaylineTheme.tokyoNight.variant(dark: true))
        #expect(!choice.isSystem)

        let half = ThemeChoice(light: .system, dark: .dracula)
        #expect(half.isSystem(dark: false))
        #expect(!half.isSystem(dark: true))
        #expect(half.variant(dark: false) == nil)
        #expect(!half.isSystem)
        #expect(ThemeChoice.system.isSystem)
    }

    @Test(arguments: variants.map(\.name))
    func colorsMeetAAOnRows(_ name: String) throws {
        let variant = try #require(Self.variants.first { $0.name == name })
        #expect(variant.palette.count == DaylinePalette.allCases.count)
        let colors = Array(variant.palette.values) + Array(variant.roles.values) + [variant.accent]
        for hex in colors {
            for row in [variant.canvas, variant.card] {
                let ratio = try #require(DaylineColor.contrast(hex, row))
                #expect(ratio >= 4.5, "\(name): \(hex) on \(row) is \(ratio)")
                let high = try #require(DaylineColor.contrast(variant.highContrast(hex), row))
                #expect(high >= 7, "\(name): high contrast \(hex) on \(row) is \(high)")
            }
        }
        #expect(try #require(DaylineColor.contrast(variant.selection, "#FFFFFF")) >= 4.5, "\(name) selection")
    }

    @Test func adjustLeavesPassingColorsAlone() {
        #expect(DaylineColor.adjusted("#000000", toward: false, against: ["#FFFFFF"]) == "#000000")
        #expect(DaylineColor.adjusted("#FFFFFF", toward: true, against: ["#000000"]) == "#FFFFFF")
        #expect(DaylineColor.mix("#000000", "#FFFFFF") == "#808080")
    }
}
