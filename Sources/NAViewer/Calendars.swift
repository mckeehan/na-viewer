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
    private(set) var all: [(id: String, title: String, account: String, color: Color)] = []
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

    func setHidden(_ id: String, _ isHidden: Bool) {
        if isHidden { hidden.insert(id) } else { hidden.remove(id) }
        UserDefaults.standard.set(hidden.sorted(), forKey: Self.hiddenKey)
        load()
    }

    private func load() {
        guard let store, let span else { return }
        let calendars = store.calendars(for: .event)
        all = calendars.map { ($0.calendarIdentifier, $0.title, $0.source?.title ?? "", Color(nsColor: $0.color)) }
            .sorted { ($0.account, $0.title) < ($1.account, $1.title) }
        let shown = calendars.filter { !hidden.contains($0.calendarIdentifier) }
        // An empty list would mean every calendar.
        guard !shown.isEmpty else { return events = [] }
        events = store.events(matching: store.predicateForEvents(withStart: span.start, end: span.end, calendars: shown))
            .filter { event in event.status != .canceled && event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } != true }
            .map { event in
                CalendarEvent(id: "\(event.eventIdentifier ?? event.calendarItemIdentifier) \(event.startDate.timeIntervalSince1970)", title: event.title ?? "Untitled",
                              start: event.startDate, end: event.endDate, isAllDay: event.isAllDay, color: Color(nsColor: event.calendar.color),
                              details: [event.calendar.title, event.location].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
            }
            .sorted { ($0.isAllDay ? 0 : 1, $0.start, $0.title) < ($1.isAllDay ? 0 : 1, $1.start, $1.title) }
    }

    static func openSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Calendars") { NSWorkspace.shared.open(url) }
    }
}

struct CalendarSettings: View {
    let calendars: Calendars
    @AppStorage(Calendars.setting) private var isOn = false

    var body: some View {
        Section {
            Toggle("Show calendar events in Forecast", isOn: $isOn)
            if isOn {
                if calendars.isDenied {
                    HStack {
                        Label("macOS isn’t letting NA Viewer read your calendars.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Spacer()
                        Button("Open System Settings", action: Calendars.openSystemSettings)
                    }
                } else if !calendars.all.isEmpty {
                    DisclosureGroup("Calendars") {
                        ForEach(calendars.all, id: \.id) { calendar in
                            Toggle(isOn: Binding(get: { !calendars.hidden.contains(calendar.id) }, set: { calendars.setHidden(calendar.id, !$0) })) {
                                Label { Text(calendar.title) + Text("  " + calendar.account).foregroundStyle(.secondary) } icon: { Image(systemName: "circle.fill").foregroundStyle(calendar.color) }
                            }
                            .toggleStyle(.checkbox)
                        }
                    }
                }
            }
        } footer: {
            Text("Events are only read, never changed, and stay on this Mac.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
