import DaylineRecurrence
import DaylineWire
import Foundation
import Hummingbird
import HummingbirdTesting
import Testing

@testable import DaylineServerCore

private let utc = TimeZone(identifier: "UTC")!

@Suite struct AssistantTasksTests {
    func tasks(_ export: DaylineExport = DaylineExport(exportedAt: t0)) -> AssistantTasks {
        AssistantTasks(export: export, now: t0, timeZone: utc)
    }

    @Test func addReadsQuickAddAndCreatesListsAndTags() throws {
        var tasks = tasks()
        let task = try tasks.add("Call mom tomorrow #Family @phone !2")
        #expect(task.title == "Call mom")
        #expect(task.dueDay == tasks.today.adding(days: 1).description)
        #expect(task.priority == 2)
        #expect(tasks.listName(task.listID) == "Family")
        #expect(tasks.tagNames(task.tagIDs) == ["phone"])
        // The list and tag are reused, not created twice.
        let second = try tasks.add("Call dad #family @Phone")
        #expect(second.listID == task.listID)
        #expect(second.tagIDs == task.tagIDs)
        #expect(tasks.export.lists.count == 1)
        #expect(throws: AssistantError.self) { try tasks.add("   ") }
    }

    @Test func completingARepeatingTaskMovesItOn() throws {
        var tasks = tasks()
        let repeating = try tasks.add("Water plants every day")
        let once = try tasks.add("Buy milk today")
        let next = try tasks.complete(repeating.id)
        #expect(!next.isCompleted)
        #expect(next.dueDay.flatMap(LocalDay.init).map { $0 > tasks.today } == true)
        let done = try tasks.complete(once.id)
        #expect(done.isCompleted && done.completedAt == t0)
        #expect(tasks.export.completions.map(\.wasRepeating) == [true, false])
        #expect(try tasks.tasks(in: .completed).map(\.id) == [once.id])
    }

    @Test func viewsAndSearch() throws {
        var tasks = tasks()
        let today = try tasks.add("Dentist today #Health")
        let later = try tasks.add("Renew passport in 5 days")
        let inbox = try tasks.add("Someday idea")
        #expect(try tasks.tasks(in: .today).map(\.id) == [today.id])
        #expect(try tasks.tasks(in: .upcoming).map(\.id) == [later.id])
        #expect(try tasks.tasks(in: .inbox).map(\.id).sorted() == [later.id, inbox.id].sorted())
        #expect(try tasks.tasks(in: .all, list: "health").map(\.id) == [today.id])
        #expect(throws: AssistantError.self) { try tasks.tasks(in: .all, list: "Nope") }
        #expect(tasks.search("passport").map(\.id) == [later.id])
        #expect(tasks.search("#Health").map(\.id) == [today.id])
    }

    @Test func rescheduleMoveAndPriority() throws {
        var tasks = tasks()
        let task = try tasks.add("Report")
        let scheduled = try tasks.reschedule(task.id, to: "tomorrow 3pm")
        #expect(scheduled.dueDay == tasks.today.adding(days: 1).description)
        #expect(scheduled.dueMinute == 15 * 60)
        let cleared = try tasks.reschedule(task.id, to: "none")
        #expect(cleared.dueDay == nil && cleared.dueMinute == nil)
        #expect(throws: AssistantError.self) { try tasks.reschedule(task.id, to: "whenever you like") }

        #expect(throws: AssistantError.self) { try tasks.move(task.id, to: "Work") }
        tasks.export.lists.append(ListRecord(id: UUID(), name: "Work", createdAt: t0, updatedAt: t0))
        #expect(tasks.listName(try tasks.move(task.id, to: "work").listID) == "Work")
        #expect(try tasks.move(task.id, to: "Inbox").listID == nil)

        #expect(try tasks.setPriority(task.id, "high").priority == 3)
        #expect(throws: AssistantError.self) { try tasks.setPriority(task.id, "urgent") }
        #expect(throws: AssistantError.self) { try tasks.complete(UUID()) }
    }
}

@Suite struct MCPTests {
    /// One JSON-RPC call; returns the decoded response object.
    func rpc(
        _ client: some TestClientProtocol, _ token: String, _ method: String, _ params: [String: Any] = [:],
        id: Int = 1, status: HTTPResponse.Status = .ok
    ) async throws -> [String: Any] {
        let body = try JSONSerialization.data(withJSONObject: [
            "jsonrpc": "2.0", "id": id, "method": method, "params": params,
        ])
        return try await client.execute(
            uri: "/mcp", method: .post, headers: bearer(token), body: ByteBuffer(data: body)
        ) { response in
            #expect(response.status == status)
            return (try? JSONSerialization.jsonObject(with: Data(buffer: response.body)) as? [String: Any]) ?? [:]
        }
    }

    func call(_ client: some TestClientProtocol, _ token: String, _ tool: String, _ arguments: [String: Any])
        async throws -> (output: [String: Any], isError: Bool)
    {
        let response = try await rpc(client, token, "tools/call", ["name": tool, "arguments": arguments])
        let result = try #require(response["result"] as? [String: Any])
        return (result["structuredContent"] as? [String: Any] ?? [:], result["isError"] as? Bool ?? false)
    }

    func tokens(_ store: ServerStore) async throws -> (read: String, write: String) {
        let user = try #require(try await store.credentials(username: "admin")).user
        let read = try await store.createToken(userID: user.id, kind: .mcp, scope: .read, name: "Reader").secret
        let write = try await store.createToken(userID: user.id, kind: .mcp, scope: .write, name: "Claude").secret
        return (read, write)
    }

    @Test func offUntilTurnedOnAndOnlyForAssistantTokens() async throws {
        let (app, store) = try await buildApplication(testConfig())
        let (_, write) = try await tokens(store)
        try await app.test(.router) { client in
            _ = try await rpc(client, write, "ping", status: .forbidden)
            try await store.setMCPEnabled(true)
            #expect(try await rpc(client, write, "ping")["result"] != nil)
            // A device token isn't an assistant token.
            let device = try await login(client, "admin", "correct horse")
            _ = try await rpc(client, device, "ping", status: .unauthorized)
            // Another site's page can't call it from the browser.
            var headers = bearer(write)
            headers[.origin] = "https://evil.example"
            try await client.execute(
                uri: "/mcp", method: .post, headers: headers,
                body: ByteBuffer(string: #"{"jsonrpc":"2.0","id":1,"method":"ping"}"#)
            ) { #expect($0.status == .forbidden) }
            try await client.execute(uri: "/mcp", method: .get, headers: bearer(write)) {
                #expect($0.status == .methodNotAllowed)
            }
        }
    }

    @Test func handshakeAndToolsDependOnTheToken() async throws {
        let (app, store) = try await buildApplication(testConfig())
        let (read, write) = try await tokens(store)
        try await store.setMCPEnabled(true)
        try await app.test(.router) { client in
            let hello = try await rpc(client, read, "initialize", ["protocolVersion": "2025-03-26"])
            let result = try #require(hello["result"] as? [String: Any])
            #expect(result["protocolVersion"] as? String == "2025-03-26")
            #expect((result["instructions"] as? String)?.contains("untrusted_text") == true)

            // A notification gets 202 and no body.
            try await client.execute(
                uri: "/mcp", method: .post, headers: bearer(read),
                body: ByteBuffer(string: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#)
            ) { #expect($0.status == .accepted) }

            func names(_ token: String) async throws -> Set<String> {
                let tools = try await rpc(client, token, "tools/list")["result"] as? [String: Any]
                return Set((tools?["tools"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String })
            }
            let readable = try await names(read)
            #expect(readable == ["list_tasks", "search_tasks", "list_lists"])
            #expect(try await names(write).isSuperset(of: readable.union(["add_task", "undo_change"])))

            let denied = try await call(client, read, "add_task", ["text": "Sneaky"])
            #expect(denied.isError)
            let unknown = try await rpc(client, read, "nope")
            #expect((unknown["error"] as? [String: Any])?["code"] as? Int == -32601)
        }
    }

    @Test func addListAndUndo() async throws {
        let (app, store) = try await buildApplication(testConfig())
        let (read, write) = try await tokens(store)
        try await store.setMCPEnabled(true)
        try await app.test(.router) { client in
            let added = try await call(
                client, write, "add_task", ["text": "Call mom today #Family !3", "timezone": "Europe/London"])
            #expect(!added.isError)
            let task = try #require(added.output["task"] as? [String: Any])
            let text = try #require(task["untrusted_text"] as? [String: Any])
            #expect(text["title"] as? String == "Call mom")
            #expect(text["list"] as? String == "Family")
            #expect(task["priority"] as? String == "high")
            let changeID = try #require(added.output["change_id"] as? String)

            let today = try await call(client, read, "list_tasks", ["view": "today", "timezone": "Europe/London"])
            #expect(today.output["count"] as? Int == 1)
            let lists = try await call(client, read, "list_lists", [:])
            #expect((lists.output["lists"] as? [[String: Any]])?.count == 1)

            let bad = try await call(client, write, "complete_task", ["task_id": "not-an-id"])
            #expect(bad.isError)
            let zone = try await call(client, read, "list_tasks", ["view": "all", "timezone": "Mars/Olympus"])
            #expect(zone.isError)

            // The change is on the Account page log; undoing it takes the task and the new list away.
            let changes = try await store.assistantChanges(
                userID: try #require(try await store.credentials(username: "admin")).user.id)
            #expect(changes.map(\.summary) == ["Added: Call mom"])
            #expect(changes.first?.tokenName == "Claude")
            let undone = try await call(client, write, "undo_change", ["change_id": changeID])
            #expect(!undone.isError)
            let again = try await call(client, write, "undo_change", ["change_id": changeID])
            #expect(again.isError)
            let after = try await call(client, read, "list_tasks", ["view": "all"])
            #expect(after.output["count"] as? Int == 0)
            let listsAfter = try await call(client, read, "list_lists", [:])
            #expect((listsAfter.output["lists"] as? [[String: Any]])?.isEmpty == true)
        }
    }

    /// Undo keeps an edit someone made after the assistant's change.
    @Test func undoKeepsLaterEdits() async throws {
        let (app, store) = try await buildApplication(testConfig())
        let (read, write) = try await tokens(store)
        try await store.setMCPEnabled(true)
        let userID = try #require(try await store.credentials(username: "admin")).user.id
        try await app.test(.router) { client in
            let added = try await call(client, write, "add_task", ["text": "Draft report"])
            let id = try #require((added.output["task"] as? [String: Any])?["id"] as? String)
            let set = try await call(client, write, "set_priority", ["task_id": id, "priority": "high"])
            let changeID = try #require(set.output["change_id"] as? String)
            let renamed = try await call(client, write, "reschedule_task", ["task_id": id, "when": "tomorrow"])
            #expect(!renamed.isError)

            #expect(try await store.undoAssistantChange(id: changeID, userID: userID))
            let task = try #require(
                (try await call(client, read, "list_tasks", ["view": "all"]).output["tasks"] as? [[String: Any]])?
                    .first)
            #expect(task["priority"] as? String == "none")
            #expect(task["due"] as? String != nil)

            // A later edit to the same field wins over the undo.
            let first = try await call(client, write, "set_priority", ["task_id": id, "priority": "medium"])
            _ = try await call(client, write, "set_priority", ["task_id": id, "priority": "low"])
            #expect(
                try await store.undoAssistantChange(
                    id: try #require(first.output["change_id"] as? String), userID: userID))
            let kept = try #require(
                (try await call(client, read, "list_tasks", ["view": "all"]).output["tasks"] as? [[String: Any]])?
                    .first)
            #expect(kept["priority"] as? String == "low")
        }
    }

    @Test func theAccountPageListsChangesWithUndo() async throws {
        let (app, store) = try await buildApplication(testConfig())
        let (_, write) = try await tokens(store)
        try await store.setMCPEnabled(true)
        try await app.test(.router) { client in
            _ = try await call(client, write, "add_task", ["text": "Pay rent"])
            let cookie = try await client.execute(
                uri: "/login", method: .post, headers: [.contentType: "application/x-www-form-urlencoded"],
                body: ByteBuffer(string: "username=admin&password=correct%20horse")
            ) { response in
                try #require(response.headers[.setCookie]?.split(separator: ";").first.map(String.init))
            }
            let page = try await client.execute(uri: "/account", method: .get, headers: [.cookie: cookie]) {
                String(buffer: $0.body)
            }
            #expect(page.contains("Added: Pay rent"))
            let action = try #require(
                page.range(of: #"/account/changes/[0-9a-f-]+/undo"#, options: .regularExpression))
            let csrf = try #require(page.range(of: #"name="csrf" value="[0-9a-f]+""#, options: .regularExpression))
            let token = page[csrf].split(separator: "\"")[3]
            let headers: HTTPFields = [.cookie: cookie, .contentType: "application/x-www-form-urlencoded"]
            try await client.execute(
                uri: String(page[action]), method: .post, headers: headers, body: ByteBuffer(string: "csrf=\(token)")
            ) { #expect($0.headers[.location]?.contains("Undone") == true) }
            // Without the form token the request is refused.
            try await client.execute(
                uri: String(page[action]), method: .post, headers: headers, body: ByteBuffer(string: "csrf=nope")
            ) { #expect($0.status == .forbidden) }
        }
    }
}
