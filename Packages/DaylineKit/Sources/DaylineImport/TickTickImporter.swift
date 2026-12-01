import DaylineRecurrence
import Foundation

/// TickTick's CSV backup (Settings → Backup & Import → Generate backup).
///
/// A few preamble lines ("Date: …", "Version: …", status legend) come before the header row, which has
/// "Folder Name", "List Name", "Title", "Kind", "Tags", "Content", "Is Check list", "Start Date", "Due Date",
/// "Reminder", "Repeat", "Priority", "Status", "Created Time", "Completed Time", "Order", "Timezone", "Is All Day",
/// "taskId", "parentId", … Only "Title" and "List Name" are required.
/// - "Folder / List" becomes a list in the import folder; TickTick's Inbox goes to Dayline's Inbox.
/// - Priority 0/1/3/5 (sometimes "p"-prefixed) → none/low/medium/high. Status 1 or 2 = completed.
/// - Checklist content ("▫ item" / "▪ done") becomes subtasks; tasks with a parentId become subtasks of their parent.
/// - Repeat (RRULE) maps where Dayline can represent it; otherwise it's kept as a line in the notes.
/// - Reminders before the due time become reminder offsets; others are dropped with a warning.
/// - Dropped: Column Name/Order, View Mode, Is Floating, start-date-only ranges beyond a duration.
public struct TickTickImporter: Importer {
    public init() {}
    public var source: ImportSource { .ticktick }

    public func plan(_ data: Data, context: ImportContext) throws -> ImportPlan {
        let rows = CSV.rows(try data.utf8Text()).filter { !$0.isBlank }
        guard !rows.isEmpty else { throw ImportError.empty }
        guard
            let headerIndex = rows.firstIndex(where: { row in
                let header = CSV.Header(row.fields)
                return header.has("Title") && header.has("List Name")
            })
        else {
            let missing = ["Title", "List Name"]
            throw ImportError.missingColumns(missing)
        }
        let header = CSV.Header(rows[headerIndex].fields)
        var builder = PlanBuilder(source: .ticktick, context: context)
        var indexByTickTickID: [String: Int] = [:]
        var children: [(row: CSV.Row, parentID: String)] = []
        var unmappedRepeats = 0
        var droppedReminders = 0
        var endsIgnored = 0
        var unreadDates = 0
        var notes = 0

        for row in rows[(headerIndex + 1)...] {
            let title = header.value("Title", in: row)
            guard !title.isEmpty else { continue }
            let parentID = header.value("parentId", in: row)
            if !parentID.isEmpty, parentID != "0" {
                children.append((row, parentID))
                continue
            }
            let folderName = header.value("Folder Name", in: row)
            let listName = header.value("List Name", in: row)
            let listID: UUID? =
                listName.isEmpty || listName.lowercased() == "inbox"
                ? nil : builder.list(named: folderName.isEmpty ? listName : "\(folderName) / \(listName)")
            var task = builder.newTask(title: title, listID: listID)
            if let order = Double(header.value("Order", in: row)) { task.sortOrder = order }
            task.priority = Self.priority(header.value("Priority", in: row))
            task.tagIDs = Self.tags(header.value("Tags", in: row)).map { builder.tag(named: $0) }
            let status = header.value("Status", in: row)
            task.isCompleted = status == "1" || status == "2"
            if task.isCompleted {
                task.completedAt = Self.date(header.value("Completed Time", in: row)) ?? context.now
            }
            if let created = Self.date(header.value("Created Time", in: row)) {
                task.createdAt = ExportDate.rounded(created)
                task.updatedAt = task.createdAt
            }
            if header.value("Kind", in: row).uppercased() == "NOTE" { notes += 1 }

            // Content: checklist items become subtasks.
            let content = header.value("Content", in: row)
            var subtasks: [(String, Bool)] = []
            let isChecklist =
                header.value("Is Check list", in: row).uppercased() == "Y"
                || header.value("Kind", in: row).uppercased() == "CHECKLIST"
            if isChecklist {
                var lines: [String] = []
                for line in content.split(separator: "\n", omittingEmptySubsequences: false) {
                    let trimmed = line.trimmingCharacters(in: .whitespaces)
                    if trimmed.hasPrefix("▫") {
                        subtasks.append((trimmed.dropFirst().trimmingCharacters(in: .whitespaces), false))
                    } else if trimmed.hasPrefix("▪") {
                        subtasks.append((trimmed.dropFirst().trimmingCharacters(in: .whitespaces), true))
                    } else {
                        lines.append(String(line))
                    }
                }
                task.notes = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                task.notes = content
            }

            // Dates.
            let zone = TimeZone(identifier: header.value("Timezone", in: row)) ?? context.timeZone
            let allDayValue = header.value("Is All Day", in: row).lowercased()
            let dueText = header.value("Due Date", in: row)
            let startText = header.value("Start Date", in: row)
            let due = Self.date(dueText) ?? Self.date(startText)
            if due == nil, !(dueText.isEmpty && startText.isEmpty) { unreadDates += 1 }
            if let due {
                var calendar = context.calendar
                calendar.timeZone = zone
                let day = LocalDay(due, calendar: calendar)
                let parts = calendar.dateComponents([.hour, .minute], from: due)
                let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
                let allDay = allDayValue.isEmpty ? minute == 0 : allDayValue == "true"
                task.dueDay = day.string
                task.dueMinute = allDay ? nil : minute
                // A start–end block: the start is the due time, the span its duration.
                if !allDay, let start = Self.date(startText), Self.date(dueText) != nil, start < due {
                    let span = Int(due.timeIntervalSince(start) / 60)
                    let startParts = calendar.dateComponents([.hour, .minute], from: start)
                    if span < 24 * 60, LocalDay(start, calendar: calendar) == day {
                        task.dueMinute = (startParts.hour ?? 0) * 60 + (startParts.minute ?? 0)
                        task.durationMinutes = span
                    }
                }
                // Reminders.
                let reminder = header.value("Reminder", in: row)
                if !reminder.isEmpty {
                    let offsets = Self.reminderOffsets(reminder)
                    if task.dueMinute != nil, !offsets.offsets.isEmpty { task.reminderOffsets = offsets.offsets }
                    if offsets.dropped > 0 || (task.dueMinute == nil && !offsets.offsets.isEmpty) {
                        droppedReminders += 1
                    }
                }
                // Repeat.
                let repeatText = header.value("Repeat", in: row)
                if !repeatText.isEmpty {
                    if let mapping = RRuleMapper.map(repeatText) {
                        task.recurrence = mapping.rule.resolved(anchor: day)
                        if !mapping.notes.isEmpty {
                            endsIgnored += 1
                            task.notes = TodoistImporter.join(
                                task.notes, "Repeat \(mapping.notes.joined(separator: ", ")) in TickTick.")
                        }
                    } else {
                        unmappedRepeats += 1
                        task.notes = TodoistImporter.join(task.notes, "TickTick repeat: \(repeatText)")
                    }
                }
            } else if !header.value("Repeat", in: row).isEmpty {
                unmappedRepeats += 1
                task.notes = TodoistImporter.join(task.notes, "TickTick repeat: \(header.value("Repeat", in: row))")
            }

            let index = builder.add(task)
            for (subtitle, done) in subtasks where !subtitle.isEmpty {
                builder.addSubtask(subtitle, toTask: index, isCompleted: done)
            }
            let tickTickID = header.value("taskId", in: row)
            if !tickTickID.isEmpty { indexByTickTickID[tickTickID] = index }
        }

        // Child tasks → subtasks of their parent (one level; details are dropped).
        var orphans = 0
        var droppedChildDetails = 0
        for child in children {
            let title = header.value("Title", in: child.row)
            let status = header.value("Status", in: child.row)
            guard let parent = indexByTickTickID[child.parentID] else {
                orphans += 1
                let listName = header.value("List Name", in: child.row)
                let folderName = header.value("Folder Name", in: child.row)
                let listID: UUID? =
                    listName.isEmpty || listName.lowercased() == "inbox"
                    ? nil : builder.list(named: folderName.isEmpty ? listName : "\(folderName) / \(listName)")
                var task = builder.newTask(title: title, listID: listID)
                task.isCompleted = status == "1" || status == "2"
                task.completedAt = task.isCompleted ? context.now : nil
                task.notes = header.value("Content", in: child.row)
                builder.add(task)
                continue
            }
            if !header.value("Content", in: child.row).isEmpty || !header.value("Due Date", in: child.row).isEmpty {
                droppedChildDetails += 1
            }
            builder.addSubtask(title, toTask: parent, isCompleted: status == "1" || status == "2")
        }

        if unmappedRepeats > 0 {
            builder.warn(
                "\(unmappedRepeats) repeat rule(s) can't be represented in Dayline; they're kept in the task's notes.")
        }
        if endsIgnored > 0 {
            builder.warn("\(endsIgnored) repeat(s) had an end date or count; Dayline repeats them until you stop.")
        }
        if droppedReminders > 0 {
            builder.warn("\(droppedReminders) task(s) had reminders Dayline can't express (e.g. on all-day tasks).")
        }
        if unreadDates > 0 { builder.warn("\(unreadDates) date(s) couldn't be read and were left off.") }
        if notes > 0 { builder.warn("\(notes) TickTick note(s) were imported as tasks.") }
        if droppedChildDetails > 0 {
            builder.warn("\(droppedChildDetails) sub-task(s) had notes or dates; Dayline sub-tasks keep only the name.")
        }
        if orphans > 0 { builder.warn("\(orphans) sub-task(s) had no parent in the file and were imported as tasks.") }
        return builder.plan()
    }

    /// 0 none, 1 low, 3 medium, 5 high; "p"-prefixed and unknown values tolerated.
    static func priority(_ value: String) -> Int {
        var value = value.lowercased()
        if value.hasPrefix("p") { value.removeFirst() }
        return switch Int(value) {
        case 1: 1
        case 3: 2
        case 5: 3
        default: 0
        }
    }

    static func tags(_ value: String) -> [String] {
        value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// "2024-01-15T09:00:00+0000", "2024-01-15 09:00:00" (UTC) or "2024-01-15T09:00:00Z".
    static func date(_ text: String) -> Date? {
        guard !text.isEmpty else { return nil }
        var normalized = text.replacingOccurrences(of: " ", with: "T")
        if normalized.count == 19 { normalized += "Z" }
        // "+0000" → "+00:00" for the ISO 8601 parser.
        if let sign = normalized.lastIndex(where: { $0 == "+" || $0 == "-" }),
            normalized.distance(from: sign, to: normalized.endIndex) == 5,
            normalized[normalized.index(after: sign)...].allSatisfy(\.isNumber)
        {
            normalized.insert(":", at: normalized.index(sign, offsetBy: 3))
        }
        return try? Date(normalized, strategy: .iso8601)
    }

    /// "TRIGGER:-PT15M,TRIGGER:PT0S" → [15, 0]. Positive triggers (after the start) are dropped.
    static func reminderOffsets(_ text: String) -> (offsets: [Int], dropped: Int) {
        var offsets: [Int] = []
        var dropped = 0
        for part in text.split(separator: ",") {
            var value = part.trimmingCharacters(in: .whitespaces).uppercased()
            if value.hasPrefix("TRIGGER:") { value.removeFirst(8) }
            let negative = value.hasPrefix("-")
            if negative || value.hasPrefix("+") { value.removeFirst() }
            guard let minutes = isoDurationMinutes(value) else {
                dropped += 1
                continue
            }
            if negative || minutes == 0 {
                offsets.append(minutes)
            } else {
                dropped += 1
            }
        }
        return (Array(Set(offsets)).sorted(), dropped)
    }

    /// "PT15M", "P1D", "P0DT9H0M0S" → minutes.
    static func isoDurationMinutes(_ text: String) -> Int? {
        guard text.hasPrefix("P") else { return nil }
        var total = 0
        var number = ""
        var inTime = false
        for character in text.dropFirst() {
            if character.isNumber {
                number.append(character)
                continue
            }
            if character == "T" {
                inTime = true
                continue
            }
            guard let value = Int(number) else { return nil }
            number = ""
            switch (character, inTime) {
            case ("W", false): total += value * 7 * 24 * 60
            case ("D", false): total += value * 24 * 60
            case ("H", true): total += value * 60
            case ("M", true): total += value
            case ("S", true): total += value / 60
            default: return nil
            }
        }
        return number.isEmpty ? total : nil
    }
}
