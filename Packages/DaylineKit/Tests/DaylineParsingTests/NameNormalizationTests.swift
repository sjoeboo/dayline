import Testing

@testable import DaylineParsing

struct NameNormalizationTests {
    @Test(arguments: [
        ("  Side   Projects ", "Side Projects"), ("Cafe\u{301}", "Café"), ("🏠 Home", "🏠 Home"), ("", ""),
    ])
    func clean(_ raw: String, _ expected: String) {
        #expect(NameNormalization.clean(raw) == expected)
        #expect(NameNormalization.clean(raw).unicodeScalars.elementsEqual(expected.unicodeScalars), "NFC")
    }

    @Test func keysFoldCaseAccentsWidthAndVariationSelectors() {
        #expect(NameNormalization.key("CAFÉ") == NameNormalization.key("cafe"))
        #expect(NameNormalization.key("Cafe\u{301}") == NameNormalization.key("café"))
        #expect(NameNormalization.key("ｗｏｒｋ") == "work")
        #expect(NameNormalization.key("☕️") == NameNormalization.key("☕"))
    }

    @Test func emojiSurvive() {
        for emoji in ["🏠", "🎉", "👨‍👩‍👧", "🇸🇪", "☕️"] {
            let key = NameNormalization.key(emoji)
            #expect(!key.isEmpty)
            #expect(key.unicodeScalars.first == emoji.unicodeScalars.first)
        }
        #expect(NameNormalization.key("🏠") != NameNormalization.key("🏡"))
        #expect(NameNormalization.key("🏠 Home") == "🏠 home")
    }

    @Test func knownMultiWordListNames() {
        var context = context()
        context.knownListNames = ["🏠 Home", "Side Projects", "Home"]
        let emoji = QuickAddParser.parse("fix door #🏠 Home tomorrow", context: context)
        #expect(emoji.listName == "🏠 Home")
        #expect(emoji.title == "fix door")
        #expect(emoji.dueDay?.string == "2026-12-02")
        let spaced = QuickAddParser.parse("plan #side projects", context: context)
        #expect(spaced.listName == "Side Projects")
        #expect(spaced.title == "plan")
        let plain = QuickAddParser.parse("vacuum #Home", context: context)
        #expect(plain.listName == "Home")
        let unknown = QuickAddParser.parse("x #Side Hustle", context: context)
        #expect(unknown.listName == "Side")
        #expect(unknown.title == "x Hustle")
    }
}
