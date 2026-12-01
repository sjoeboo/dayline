import Testing

@testable import DaylineModels

/// The palette must read as text tint on rows in both appearances (PROJECT.md §5.8, D27).
struct PaletteTests {
    static let lightRows = ["#FFFFFF", "#F2F2F7"]
    static let darkRows = ["#1C1C1E", "#2C2C2E"]

    @Test(arguments: DaylinePalette.allCases)
    func meetsWCAGAAInBothAppearances(_ color: DaylinePalette) throws {
        for row in Self.lightRows {
            let ratio = try #require(DaylineColor.contrast(color.lightHex, row))
            #expect(ratio >= 4.5, "\(color) light on \(row): \(ratio)")
        }
        for row in Self.darkRows {
            let ratio = try #require(DaylineColor.contrast(color.darkHex, row))
            #expect(ratio >= 4.5, "\(color) dark on \(row): \(ratio)")
        }
    }

    @Test func contrastMatchesKnownValues() throws {
        #expect(try #require(DaylineColor.contrast("#000000", "#FFFFFF")) == 21)
        #expect(try #require(DaylineColor.contrast("#777777", "#777777")) == 1)
        #expect(DaylineColor.contrast("nope", "#FFFFFF") == nil)
    }

    @Test(arguments: [
        ("green", DaylineColor.palette(.green)), ("GREEN", .palette(.green)), ("#34C759", .palette(.green)),
        ("#12ab34", .custom(hex: "#12AB34")), ("12AB34", .custom(hex: "#12AB34")),
    ])
    func parsesStoredValues(_ stored: String, _ expected: DaylineColor) {
        #expect(DaylineColor(stored: stored) == expected)
    }

    @Test func rejectsUnreadableValues() {
        for value in [nil, "", "  ", "#12", "#GGGGGG", "chartreuse"] as [String?] {
            #expect(DaylineColor(stored: value) == nil)
        }
    }

    @Test func storesPaletteKeysAndCustomHex() {
        #expect(DaylineColor.palette(.teal).stored == "teal")
        #expect(DaylineColor.custom(hex: "#123456").stored == "#123456")
        #expect(DaylineColor.custom(hex: "#123456").darkHex == "#123456")
    }
}

@Test func increaseContrastVariantsReachAAA() throws {
    for color in DaylinePalette.allCases {
        for (hex, dark, rows) in [
            (color.lightHex, false, ["#FFFFFF", "#F2F2F7"]), (color.darkHex, true, ["#1C1C1E", "#2C2C2E"]),
        ] {
            let high = try #require(DaylineColor.highContrast(hex, dark: dark))
            for row in rows {
                #expect(try #require(DaylineColor.contrast(high, row)) >= 7, "\(color) \(dark ? "dark" : "light")")
            }
        }
    }
    #expect(DaylineColor.highContrast("#000000", dark: false) == "#000000")
    #expect(DaylineColor.highContrast("nope", dark: true) == nil)
}
