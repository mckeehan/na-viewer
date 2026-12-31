import EventKit
import SwiftUI
import TaskPaperKit

extension AppleReminders {
    /// What can be changed about a reminder here.
    struct Fields: Equatable {
        var title: String
        var note = ""
        var due: TagDate?
        /// 1 is high, 5 medium, 9 low and 0 none.
        var priority = 0
        var list: String
    }

    /// A change made here, with what it takes to undo and redo it.
    enum Step {
        case ticked(Ticked)
        case edited(id: String, before: State, after: State)
        case added(id: String, Copy)
        case deleted(id: String, Copy)
    }

    /// A reminder's fields along with its exact dates and alarms.
    struct State {
        let fields: Fields
        fileprivate let dates: Dates

        fileprivate init(_ reminder: EKReminder) { (fields, dates) = (Fields(reminder), Dates(reminder)) }

        @MainActor fileprivate func put(back reminder: EKReminder, _ store: EKEventStore) throws {
            try fields.put(on: reminder, store)
            dates.put(back: reminder)
        }
    }

    /// Everything about a reminder that can be made again. A new one can't be given tags, subtasks or images.
    struct Copy {
        fileprivate let state: State, rules: [EKRecurrenceRule], alarms: [EKAlarm], url: URL?, location: String?

        fileprivate init(_ reminder: EKReminder) {
            state = State(reminder)
            rules = (reminder.recurrenceRules ?? []).compactMap { $0.copy() as? EKRecurrenceRule }
            // Those for a date are among the state's dates.
            alarms = (reminder.alarms ?? []).filter { $0.absoluteDate == nil }.compactMap { $0.copy() as? EKAlarm }
            (url, location) = (reminder.url, reminder.location)
        }
    }

    struct Ticked {
        let id: String
        let title: String
        fileprivate let list: String
        fileprivate let before: Dates
        fileprivate let after: Dates
        /// Reminders moves a repeating one to its next date instead, and leaves a finished copy behind.
        fileprivate let movedOn: Bool
        /// When it is due next, if it repeats.
        var next: TagDate? { movedOn ? after.shown : nil }
    }

    fileprivate struct Dates {
        let shown: TagDate?, due: DateComponents?, start: DateComponents?, alarms: [Date]

        init(_ reminder: EKReminder) {
            (shown, due, start) = (AppleReminders.due(reminder), reminder.dueDateComponents, reminder.startDateComponents)
            alarms = (reminder.alarms ?? []).compactMap(\.absoluteDate)
        }

        /// Alarms for a place, or some time before, don't depend on the dates and are left alone.
        func put(back reminder: EKReminder) {
            reminder.startDateComponents = start
            reminder.dueDateComponents = due
            for alarm in reminder.alarms ?? [] where alarm.absoluteDate != nil { reminder.removeAlarm(alarm) }
            for date in alarms { reminder.addAlarm(EKAlarm(absoluteDate: date)) }
        }
    }

    // MARK: Making changes

    func tick(_ id: String) throws -> Ticked {
        let (store, reminder) = try find(id)
        guard !reminder.isCompleted else { throw EditError("That reminder is finished already.") }
        let before = Dates(reminder)
        reminder.isCompleted = true
        try save(reminder, store)
        return Ticked(id: id, title: reminder.title ?? "Untitled", list: reminder.calendar.calendarIdentifier, before: before, after: Dates(reminder), movedOn: !reminder.isCompleted)
    }

    /// - Returns: The step, or nil if it was that way already.
    func edit(_ id: String, _ change: (inout Fields) -> Void) throws -> Step? {
        let (store, reminder) = try find(id)
        let before = State(reminder)
        var fields = before.fields
        change(&fields)
        fields.title = fields.title.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        guard fields != before.fields else { return nil }
        guard !fields.title.isEmpty else { throw EditError("A reminder needs a title.") }
        guard fields.due != nil || !reminder.hasRecurrenceRules else { throw EditError("This reminder repeats, so it needs a date. Turn the repeat off in Reminders first.") }
        do { try fields.put(on: reminder, store) } catch {
            reminder.reset()
            throw error
        }
        try save(reminder, store)
        return .edited(id: id, before: before, after: State(reminder))
    }

    func add(_ fields: Fields) throws -> Step {
        guard let store, !isDenied else { throw Self.unreachable }
        let reminder = EKReminder(eventStore: store)
        var fields = fields
        fields.title = fields.title.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        guard !fields.title.isEmpty else { throw EditError("A reminder needs a title.") }
        try fields.put(on: reminder, store)
        try save(reminder, store)
        return .added(id: reminder.calendarItemIdentifier, Copy(reminder))
    }

    func delete(_ id: String) throws -> Step {
        let (store, reminder) = try find(id)
        let copy = Copy(reminder)
        try store.remove(reminder, commit: true)
        load()
        return .deleted(id: id, copy)
    }

    // MARK: Undo and redo

    func undo(_ step: Step) async throws {
        switch step {
        case .ticked(let ticked): try await untick(ticked)
        case .edited(let id, let before, let after): try put(before, on: id, ifStill: after)
        case .added(let id, let copy): try remove(id, ifStill: copy)
        case .deleted(let id, let copy): try make(copy, insteadOf: id)
        }
    }

    func redo(_ step: Step) throws {
        switch step {
        case .ticked(let ticked): _ = try tick(ticked.id)
        case .edited(let id, let before, let after): try put(after, on: id, ifStill: before)
        case .added(let id, let copy): try make(copy, insteadOf: id)
        case .deleted(let id, let copy): try remove(id, ifStill: copy)
        }
    }

    private func put(_ state: State, on id: String, ifStill expected: State) throws {
        let (store, reminder) = try find(id)
        try check(reminder, expected)
        do { try state.put(back: reminder, store) } catch {
            reminder.reset()
            throw error
        }
        try save(reminder, store)
    }

    private func remove(_ id: String, ifStill copy: Copy) throws {
        let (store, reminder) = try find(id)
        try check(reminder, copy.state)
        try store.remove(reminder, commit: true)
        load()
    }

    /// Makes a reminder again. It gets a new identifier, so earlier changes are pointed to that.
    private func make(_ copy: Copy, insteadOf id: String) throws {
        guard let store, !isDenied else { throw Self.unreachable }
        let reminder = EKReminder(eventStore: store)
        try copy.state.put(back: reminder, store)
        (reminder.url, reminder.location) = (copy.url, copy.location)
        for alarm in copy.alarms { if let alarm = alarm.copy() as? EKAlarm { reminder.addAlarm(alarm) } }
        for rule in copy.rules { if let rule = rule.copy() as? EKRecurrenceRule { reminder.addRecurrenceRule(rule) } }
        try save(reminder, store)
        renamed[current(id)] = reminder.calendarItemIdentifier
    }

    private func check(_ reminder: EKReminder, _ expected: State) throws {
        guard !reminder.isCompleted, Fields(reminder) == expected.fields else { throw Self.changed(expected.fields.title) }
    }

    /// Makes a reminder as it was before it was ticked off, unless it has been changed since.
    private func untick(_ ticked: Ticked) async throws {
        let (store, reminder) = try find(ticked.id)
        guard reminder.isCompleted != ticked.movedOn, Dates(reminder).shown == ticked.after.shown else { throw Self.changed(ticked.title) }
        if ticked.movedOn { ticked.before.put(back: reminder) } else { reminder.isCompleted = false }
        try save(reminder, store)
        guard ticked.movedOn, let list = store.calendar(withIdentifier: ticked.list) else { return }
        // The finished copy would otherwise say it was done. Only the newest that matches in everything can be it.
        let since = store.predicateForCompletedReminders(withCompletionDateStarting: Date(timeIntervalSinceNow: -86400), ending: nil, calendars: [list])
        let this = reminder.calendarItemIdentifier
        let copy: String? = await withCheckedContinuation { done in
            store.fetchReminders(matching: since) { found in
                done.resume(returning: (found ?? []).filter {
                    $0.calendarItemIdentifier != this && $0.isCompleted && ($0.title ?? "Untitled") == ticked.title && Self.due($0) == ticked.before.shown
                }.max { ($0.completionDate ?? .distantPast) < ($1.completionDate ?? .distantPast) }?.calendarItemIdentifier)
            }
        }
        if let copy, let old = store.calendarItem(withIdentifier: copy) as? EKReminder { try? store.remove(old, commit: true) }
        load()
    }

    // MARK: Helpers

    private static let unreachable = EditError("NA Viewer can’t reach your reminders. Check that they are turned on in Settings.")
    private static func changed(_ title: String) -> EditError { EditError("“\(title)” has changed in Reminders since, so it was left as it is.") }

    /// The identifier a reminder has now, after being deleted and made again.
    private func current(_ id: String) -> String {
        var id = id
        while let next = renamed[id] { id = next }
        return id
    }

    private func find(_ id: String) throws -> (EKEventStore, EKReminder) {
        guard let store, !isDenied else { throw Self.unreachable }
        guard let reminder = store.calendarItem(withIdentifier: current(id)) as? EKReminder, reminder.refresh() else { throw EditError("That reminder is no longer there.") }
        return (store, reminder)
    }

    private func save(_ reminder: EKReminder, _ store: EKEventStore) throws {
        do { try store.save(reminder, commit: true) } catch {
            reminder.reset()
            throw error
        }
        load()
    }
}

extension AppleReminders.Fields {
    fileprivate init(_ reminder: EKReminder) {
        self.init(title: reminder.title ?? "Untitled", note: reminder.notes ?? "", due: AppleReminders.due(reminder), priority: reminder.priority,
                  list: reminder.calendar?.calendarIdentifier ?? "")
    }

    /// Sets only what differs, so that nothing else is touched.
    @MainActor fileprivate func put(on reminder: EKReminder, _ store: EKEventStore) throws {
        let old = Self(reminder)
        if reminder.title != title { reminder.title = title }
        if old.note != note { reminder.notes = note.isEmpty ? nil : note }
        if old.priority != priority { reminder.priority = priority }
        if old.list != list {
            guard let to = store.calendar(withIdentifier: list) else { throw EditError("That list is no longer there.") }
            reminder.calendar = to
        }
        guard old.due != due else { return }
        var parts = due.map { Calendar.current.dateComponents($0.hasTime ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day], from: $0.date) }
        if due?.hasTime == true, reminder.dueDateComponents?.timeZone != nil { parts?.timeZone = .current }
        // Reminders gives those with a time an alarm, which has to move along. Others that were set are left alone.
        for alarm in reminder.alarms ?? [] where alarm.absoluteDate != nil && alarm.absoluteDate == old.due?.date { reminder.removeAlarm(alarm) }
        if reminder.startDateComponents != nil { reminder.startDateComponents = parts }
        reminder.dueDateComponents = parts
        if let due, due.hasTime { reminder.addAlarm(EKAlarm(absoluteDate: due.date)) }
    }
}

extension Library {
    /// Finishes a reminder in Apple's Reminders app.
    func tick(_ reminder: AppleReminder) {
        change { try self.ticked(reminder) }
    }

    /// The same for a device, which is told itself when it doesn't work.
    func tickNow(_ reminder: AppleReminder) throws -> Change {
        let (step, summary) = try ticked(reminder)
        let change = Change(files: [], summary: summary, doing: [], reminder: step)
        note(change)
        return change
    }

    private func ticked(_ reminder: AppleReminder) throws -> (AppleReminders.Step, String) {
        let ticked = try reminders.tick(reminder.id)
        return (.ticked(ticked), "Finished “\(ticked.title)” in Reminders" + (ticked.next.map { " · next is \($0.relative(to: now))" } ?? ""))
    }

    func edit(_ reminder: AppleReminder, _ summary: String, _ edit: @escaping (inout AppleReminders.Fields) -> Void) {
        change { try self.reminders.edit(reminder.id, edit).map { ($0, "\(summary) “\(reminder.title)” in Reminders") } }
    }

    func delete(_ reminder: AppleReminder) { change { (try self.reminders.delete(reminder.id), "Deleted “\(reminder.title)” from Reminders") } }

    func add(_ fields: AppleReminders.Fields) throws {
        let step = try reminders.add(fields), list = reminders.all.first { $0.id == fields.list }?.title ?? "Reminders"
        note(Change(files: [], summary: "Added “\(fields.title)” to \(list) in Reminders", doing: [], reminder: step))
    }

    private func change(_ make: @escaping () throws -> (AppleReminders.Step, String)?) {
        guard !isBusy else {
            // What was typed shouldn't be lost because something else is being saved.
            Task { do { try await whenFree(); change(make) } catch { self.error = error.localizedDescription } }
            return
        }
        do {
            if let (step, summary) = try make() { note(Change(files: [], summary: summary, doing: [], reminder: step)) }
        } catch { self.error = error.localizedDescription }
    }
}
