import EventKit
import SwiftUI
import TaskPaperKit

/// An open reminder from Apple's Reminders app.
struct AppleReminder: Identifiable, Equatable {
    let id: String
    let title: String
    let note: String
    let due: TagDate?
    /// 1 is the highest and 9 the lowest. 0 is none.
    let priority: Int
    let repeats: Bool
    let created: Date
    let list: String
    let listID: String
    let color: Color
}

/// Shows what is in the Reminders app and ticks it off there, once the user turns that on. Nothing is copied to the todo files.
/// Not to be confused with `Reminders`, the notifications about what is due in those.
@MainActor @Observable
final class AppleReminders {
    static let setting = "appleReminders"
    private static let hiddenKey = "hiddenReminderLists"

    /// What is still to be done in the lists shown.
    private(set) var open: [AppleReminder] = []
    private(set) var isDenied = false
    private(set) var isLoaded = false
    /// The lists there are, by account.
    private(set) var all: [Source] = []
    private(set) var hidden = Set(UserDefaults.standard.stringArray(forKey: AppleReminders.hiddenKey) ?? [])

    @ObservationIgnored private var store: EKEventStore?
    @ObservationIgnored private var isOn = false
    @ObservationIgnored private var observer: NSObjectProtocol?
    /// Counts the readings, since an earlier one can finish after a later one.
    @ObservationIgnored private var reading = 0

    /// Reads the reminders and keeps them current, or stops. Asks for permission the first time.
    func show(_ isOn: Bool) async {
        self.isOn = isOn
        guard isOn else { return clear() }
        let store = self.store ?? EKEventStore()
        self.store = store
        let allowed = (try? await store.requestFullAccessToReminders()) ?? false
        // It may have been turned off while macOS was asking.
        guard self.isOn else { return }
        isDenied = !allowed
        guard allowed else { return open = [] }
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.load() }
            }
        }
        load()
    }

    private func clear() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        reading += 1
        (observer, store, open, all, isDenied, isLoaded) = (nil, nil, [], [], false, false)
    }

    func setHidden(_ ids: [String], _ isHidden: Bool) {
        if isHidden { hidden.formUnion(ids) } else { hidden.subtract(ids) }
        UserDefaults.standard.set(hidden.sorted(), forKey: Self.hiddenKey)
        load()
    }

    private func load() {
        guard let store else { return }
        reading += 1
        let this = reading, lists = store.calendars(for: .reminder)
        let sources = lists.map { Source(id: $0.calendarIdentifier, title: $0.title, account: $0.source?.title ?? "", color: Color(nsColor: $0.color)) }
            .sorted { ($0.account, $0.title) < ($1.account, $1.title) }
        if all != sources { all = sources }
        let shown = lists.filter { !hidden.contains($0.calendarIdentifier) }
        // An empty list would mean every one.
        guard !shown.isEmpty else { (open, isLoaded) = ([], true); return }
        store.fetchReminders(matching: store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: shown)) { [weak self] found in
            let found = (found ?? []).map(Self.read)
            DispatchQueue.main.async { MainActor.assumeIsolated {
                guard let self, self.reading == this else { return }
                if self.open != found { self.open = found }
                self.isLoaded = true
            } }
        }
    }

    private nonisolated static func read(_ reminder: EKReminder) -> AppleReminder {
        AppleReminder(id: reminder.calendarItemIdentifier, title: reminder.title ?? "Untitled", note: reminder.notes ?? "", due: due(reminder),
                      priority: reminder.priority, repeats: reminder.hasRecurrenceRules, created: reminder.creationDate ?? .distantPast,
                      list: reminder.calendar?.title ?? "", listID: reminder.calendar?.calendarIdentifier ?? "",
                      color: reminder.calendar.map { Color(nsColor: $0.color) } ?? .gray)
    }

    private nonisolated static func due(_ reminder: EKReminder) -> TagDate? {
        guard let parts = reminder.dueDateComponents, let date = Calendar.current.date(from: parts) else { return nil }
        return TagDate(parts.hour == nil ? Calendar.current.startOfDay(for: date) : date, hasTime: parts.hour != nil)
    }

    // MARK: Ticking off

    /// A reminder that was ticked off here, with what it takes to undo that.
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
        let shown: TagDate?, due: DateComponents?, start: DateComponents?, alarms: [Date?]

        init(_ reminder: EKReminder) {
            (shown, due, start) = (AppleReminders.due(reminder), reminder.dueDateComponents, reminder.startDateComponents)
            alarms = (reminder.alarms ?? []).map(\.absoluteDate)
        }

        func put(back reminder: EKReminder) {
            reminder.startDateComponents = start
            reminder.dueDateComponents = due
            guard let now = reminder.alarms, now.count == alarms.count else { return }
            // The date of an alarm moves with the reminder. One for a place, or some time before, needs nothing.
            for (alarm, date) in zip(now, alarms) where alarm.absoluteDate != nil && date != nil { alarm.absoluteDate = date }
        }
    }

    func tick(_ id: String) throws -> Ticked {
        let (store, reminder) = try find(id)
        guard !reminder.isCompleted else { throw EditError("That reminder is finished already.") }
        let before = Dates(reminder)
        reminder.isCompleted = true
        try save(reminder, store)
        return Ticked(id: id, title: reminder.title ?? "Untitled", list: reminder.calendar.calendarIdentifier, before: before, after: Dates(reminder), movedOn: !reminder.isCompleted)
    }

    /// Makes a reminder as it was before it was ticked off, unless it has been changed since.
    func untick(_ ticked: Ticked) async throws {
        let (store, reminder) = try find(ticked.id)
        guard reminder.isCompleted != ticked.movedOn, Dates(reminder).shown == ticked.after.shown else {
            throw EditError("“\(ticked.title)” has changed in Reminders since, so it was left as it is.")
        }
        if ticked.movedOn { ticked.before.put(back: reminder) } else { reminder.isCompleted = false }
        try save(reminder, store)
        guard ticked.movedOn, let list = store.calendar(withIdentifier: ticked.list) else { return }
        // The finished copy would otherwise say it was done. Only the newest that matches in everything can be it.
        let since = store.predicateForCompletedReminders(withCompletionDateStarting: Date(timeIntervalSinceNow: -86400), ending: nil, calendars: [list])
        let copy: String? = await withCheckedContinuation { done in
            store.fetchReminders(matching: since) { found in
                done.resume(returning: (found ?? []).filter {
                    $0.calendarItemIdentifier != ticked.id && $0.isCompleted && ($0.title ?? "Untitled") == ticked.title && Self.due($0) == ticked.before.shown
                }.max { ($0.completionDate ?? .distantPast) < ($1.completionDate ?? .distantPast) }?.calendarItemIdentifier)
            }
        }
        if let copy, let old = store.calendarItem(withIdentifier: copy) as? EKReminder { try? store.remove(old, commit: true) }
        load()
    }

    private func find(_ id: String) throws -> (EKEventStore, EKReminder) {
        guard let store, !isDenied else { throw EditError("NA Viewer can’t reach your reminders. Check that they are turned on in Settings.") }
        guard let reminder = store.calendarItem(withIdentifier: id) as? EKReminder, reminder.refresh() else { throw EditError("That reminder is no longer there.") }
        return (store, reminder)
    }

    private func save(_ reminder: EKReminder, _ store: EKEventStore) throws {
        do { try store.save(reminder, commit: true) } catch {
            reminder.reset()
            throw error
        }
        load()
    }

    static func openSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Reminders") { NSWorkspace.shared.open(url) }
    }

    static func openApp() {
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.reminders") { NSWorkspace.shared.openApplication(at: app, configuration: .init()) }
    }
}

/// Turns reminders on and chooses which lists they come from.
struct AppleReminderSettings: View {
    let reminders: AppleReminders
    @AppStorage(AppleReminders.setting) private var isOn = false

    var body: some View {
        SourceSettings(title: "Show Apple Reminders", detail: "In Agenda and a list of their own. They stay in Reminders and aren’t copied to your todo files.",
                       off: "Apple Reminders Are Off", icon: "list.bullet.circle", offDetail: "Turn them on to choose which lists to show. macOS asks for permission first.",
                       denied: "No Access to Your Reminders", deniedDetail: "macOS isn’t letting NA Viewer use your reminders.", noun: "lists",
                       isOn: $isOn, isDenied: reminders.isDenied, all: reminders.all, hidden: reminders.hidden, setHidden: reminders.setHidden, openSystemSettings: AppleReminders.openSystemSettings)
    }
}
