import EventKit
import SwiftUI
import TaskPaperKit

/// An open reminder from Apple's Reminders app.
struct AppleReminder: Identifiable, Equatable {
    let id: String
    let title: String
    let note: String
    /// An address some apps give the reminders they make.
    let url: URL?
    let due: TagDate?
    /// 1 is the highest and 9 the lowest. 0 is none.
    let priority: Int
    /// How often it repeats, such as “Every 2 weeks”.
    let repeats: String?
    let created: Date
    let list: String
    let listID: String
    let color: Color
}

/// Shows and changes what is in the Reminders app, once the user turns that on. Nothing is copied to the todo files.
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

    /// The one whose details are shown.
    var selected: String?
    var chosen: AppleReminder? { selected.flatMap { id in open.first { $0.id == id } } }
    /// The one the user is asked about.
    var deleting: AppleReminder?
    /// The one being moved to a todo file.
    var moving: AppleReminder?
    /// The lists that new ones can go to.
    var writable: [Source] { all.filter { $0.isWritable && !hidden.contains($0.id) } }
    /// Where new ones go at first: the list Reminders uses, if it is shown.
    var usualList: String? {
        let usual = store?.defaultCalendarForNewReminders()?.calendarIdentifier
        return (writable.first { $0.id == usual } ?? writable.first)?.id
    }

    /// The new identifiers of those that were deleted and made again by undo or redo.
    @ObservationIgnored var renamed: [String: String] = [:]
    @ObservationIgnored private(set) var store: EKEventStore?
    @ObservationIgnored private var isOn = false
    @ObservationIgnored private var observer: NSObjectProtocol?
    /// Counts the readings, since an earlier one can finish after a later one.
    @ObservationIgnored private var reading = 0
    /// The latest reading that finished.
    @ObservationIgnored private var read = 0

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
        read = reading
        (observer, store, open, all, isDenied, isLoaded) = (nil, nil, [], [], false, false)
    }

    func setHidden(_ ids: [String], _ isHidden: Bool) {
        if isHidden { hidden.formUnion(ids) } else { hidden.subtract(ids) }
        UserDefaults.standard.set(hidden.sorted(), forKey: Self.hiddenKey)
        load()
    }

    func load() {
        guard let store else { return }
        reading += 1
        let this = reading, lists = store.calendars(for: .reminder)
        let sources = lists.map { Source(id: $0.calendarIdentifier, title: $0.title, account: $0.source?.title ?? "", color: Color(nsColor: $0.color), isWritable: $0.allowsContentModifications) }
            .sorted { ($0.account, $0.title) < ($1.account, $1.title) }
        if all != sources { all = sources }
        let shown = lists.filter { !hidden.contains($0.calendarIdentifier) }
        // An empty list would mean every one.
        guard !shown.isEmpty else { (open, isLoaded, read) = ([], true, this); return }
        store.fetchReminders(matching: store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: shown)) { [weak self] found in
            let found = (found ?? []).map(Self.read)
            DispatchQueue.main.async { MainActor.assumeIsolated {
                guard let self, self.reading == this else { return }
                if self.open != found { self.open = found }
                (self.isLoaded, self.read) = (true, this)
            } }
        }
    }

    /// Waits until what is shown includes the changes just made, for at most two seconds.
    func settle() async {
        for _ in 0..<100 where read != reading { try? await Task.sleep(for: .milliseconds(20)) }
    }

    private nonisolated static func read(_ reminder: EKReminder) -> AppleReminder {
        AppleReminder(id: reminder.calendarItemIdentifier, title: reminder.title ?? "Untitled", note: reminder.notes ?? "", url: reminder.url, due: due(reminder),
                      priority: reminder.priority, repeats: reminder.recurrenceRules?.first.map(words), created: reminder.creationDate ?? .distantPast,
                      list: reminder.calendar?.title ?? "", listID: reminder.calendar?.calendarIdentifier ?? "",
                      color: reminder.calendar.map { Color(nsColor: $0.color) } ?? .gray)
    }

    private nonisolated static func words(_ rule: EKRecurrenceRule) -> String {
        let unit = switch rule.frequency {
        case .daily: "day"
        case .weekly: "week"
        case .monthly: "month"
        case .yearly: "year"
        @unknown default: "time"
        }
        return rule.interval == 1 ? "Every \(unit)" : "Every \(rule.interval) \(unit)s"
    }

    nonisolated static func due(_ reminder: EKReminder) -> TagDate? {
        guard let parts = reminder.dueDateComponents, let date = Calendar.current.date(from: parts) else { return nil }
        return TagDate(parts.hour == nil ? Calendar.current.startOfDay(for: date) : date, hasTime: parts.hour != nil)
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
