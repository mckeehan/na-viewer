import EventKit
import SwiftUI

struct CalendarEvent: Identifiable, Equatable {
    /// Its occurrence, since a repeating event has the same identifier each time.
    let id: String
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let color: Color
    let calendar: String
    /// The calendar, and the place if it has one.
    let details: String

    func falls(on day: Date) -> Bool {
        let next = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day
        return start < next && (end > day || start >= day)
    }
}

/// Reads events from the Mac's calendars, once the user turns that on. Never changes them.
@MainActor @Observable
final class Calendars {
    static let setting = "calendarEvents"
    private static let hiddenKey = "hiddenCalendars"

    private(set) var events: [CalendarEvent] = []
    private(set) var isDenied = false
    /// The calendars there are, by account.
    private(set) var all: [Source] = []
    private(set) var hidden = Set(UserDefaults.standard.stringArray(forKey: Calendars.hiddenKey) ?? [])

    @ObservationIgnored private var store: EKEventStore?
    @ObservationIgnored private var span: DateInterval?
    @ObservationIgnored private var observer: NSObjectProtocol?

    /// Reads the events of a span of days, and keeps them current. Nil stops. Asks for permission the first time.
    func show(_ span: DateInterval?) async {
        self.span = span
        guard span != nil else { return clear() }
        let store = self.store ?? EKEventStore()
        self.store = store
        let allowed = (try? await store.requestFullAccessToEvents()) ?? false
        // It may have been turned off while macOS was asking.
        guard self.span != nil else { return }
        isDenied = !allowed
        guard allowed else { return events = [] }
        if observer == nil {
            observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.load() }
            }
        }
        load()
    }

    private func clear() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        (observer, store, events, all, isDenied) = (nil, nil, [], [], false)
    }

    func setHidden(_ ids: [String], _ isHidden: Bool) {
        if isHidden { hidden.formUnion(ids) } else { hidden.subtract(ids) }
        UserDefaults.standard.set(hidden.sorted(), forKey: Self.hiddenKey)
        load()
    }

    private func load() {
        guard let store, let span else { return }
        (events, all) = read(store, span)
    }

    /// The events of a span of days, for a device that asks. Nil when they are turned off or can't be read. Never asks for permission.
    func events(in span: DateInterval) -> [CalendarEvent]? {
        guard UserDefaults.standard.bool(forKey: Self.setting), EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return nil }
        return read(store ?? EKEventStore(), span).events
    }

    private func read(_ store: EKEventStore, _ span: DateInterval) -> (events: [CalendarEvent], all: [Source]) {
        let calendars = store.calendars(for: .event)
        let all: [Source] = calendars.map { Source(id: $0.calendarIdentifier, title: $0.title, account: $0.source?.title ?? "", color: Color(nsColor: $0.color)) }
            .sorted { ($0.account, $0.title) < ($1.account, $1.title) }
        let shown = calendars.filter { !hidden.contains($0.calendarIdentifier) }
        // An empty list would mean every calendar.
        guard !shown.isEmpty else { return ([], all) }
        let events = store.events(matching: store.predicateForEvents(withStart: span.start, end: span.end, calendars: shown))
            .filter { event in event.status != .canceled && event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } != true }
            .map { event in
                CalendarEvent(id: "\(event.eventIdentifier ?? event.calendarItemIdentifier) \(event.startDate.timeIntervalSince1970)", title: event.title ?? "Untitled",
                              start: event.startDate, end: event.endDate, isAllDay: event.isAllDay, color: Color(nsColor: event.calendar.color), calendar: event.calendar.title,
                              details: [event.calendar.title, event.location].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
            }
            .sorted { ($0.isAllDay ? 0 : 1, $0.start, $0.title) < ($1.isAllDay ? 0 : 1, $1.start, $1.title) }
        return (events, all)
    }

    static func openSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Calendars") { NSWorkspace.shared.open(url) }
    }
}

/// Turns calendar events on and chooses which calendars they come from.
struct CalendarSettings: View {
    let calendars: Calendars
    @AppStorage(Calendars.setting) private var isOn = false

    var body: some View {
        SourceSettings(title: "Show calendar events in Agenda", detail: "Events are only read, never changed, and stay on this Mac.",
                       off: "Calendar Events Are Off", icon: "calendar", offDetail: "Turn them on to choose which calendars the agenda shows. macOS asks for permission first.",
                       denied: "No Access to Your Calendars", deniedDetail: "macOS isn’t letting NA Viewer read your calendars.", noun: "calendars",
                       isOn: $isOn, isDenied: calendars.isDenied, all: calendars.all, hidden: calendars.hidden, setHidden: calendars.setHidden, openSystemSettings: Calendars.openSystemSettings)
    }
}
