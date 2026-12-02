import DaylineModels
import DaylineRecurrence
import Foundation
import SwiftData
import Testing

@testable import DaylineCore

@MainActor
struct SearchQueryTests {
    let today = LocalDay("2026-12-01")!

    @Test func parsesTokens() {
        let query = SearchQuery("milk #Gro @Errand !3 due:today is:open re:meeting")
        #expect(query.words == ["milk", "re:meeting"])
        #expect(query.lists == ["gro"])
        #expect(query.tags == ["errand"])
        #expect(query.priority == .high)
        #expect(query.due == .today)
        #expect(query.isDone == false)
        #expect(SearchQuery("p1").priority == .high)
        #expect(SearchQuery("due:nodate").due == SearchQuery.Due.none)
        #expect(SearchQuery("is:done").wantsCompleted)
        #expect(SearchQuery("  ").isEmpty)
    }

    @Test func matchesTasks() throws {
        let f = try Fixture()
        let groceries = TaskList(name: "🛒 Groceries", now: .now)
        f.context.insert(groceries)
        let errands = DaylineModels.Tag(name: "errands")
        f.context.insert(errands)
        let milk = try f.tasks.create(title: "Buy milk", dueDay: today)
        milk.list = groceries
        milk.tags = [errands]
        milk.priorityLevel = .high
        let late = try f.tasks.create(title: "File taxes", dueDay: today.adding(days: -3))
        late.notesMarkdown = "Ask about the receipts"
        let someday = try f.tasks.create(title: "Learn piano")
        let done = try f.tasks.create(title: "Buy bread", dueDay: today)
        done.isCompleted = true
        let all = [milk, late, someday, done]

        func titles(_ text: String) -> [String] {
            TaskSearch.filter(all, query: text, today: today).map(\.title)
        }
        #expect(titles("buy") == ["Buy milk", "Buy bread"])
        #expect(titles("buy milk") == ["Buy milk"])
        #expect(titles("receipts") == ["File taxes"])  // notes
        #expect(titles("#groc") == ["Buy milk"])  // emoji ignored, prefix
        #expect(titles("@err !3") == ["Buy milk"])
        #expect(titles("due:overdue") == ["File taxes"])
        #expect(titles("due:none") == ["Learn piano"])
        #expect(titles("due:week is:open") == ["Buy milk"])
        #expect(titles("is:done") == ["Buy bread"])
        #expect(titles("") == all.map(\.title))
    }
}
