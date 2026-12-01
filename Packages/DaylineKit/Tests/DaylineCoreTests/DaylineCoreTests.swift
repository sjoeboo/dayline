import Testing

@testable import DaylineCore

@Test func moduleIsLinked() {
    #expect(DaylineCore.moduleName == "DaylineCore")
}
