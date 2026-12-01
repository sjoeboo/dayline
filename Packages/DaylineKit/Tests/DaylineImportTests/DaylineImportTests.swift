import Testing

@testable import DaylineImport

@Test func moduleIsLinked() {
    #expect(DaylineImport.moduleName == "DaylineImport")
}
