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

    private func read(_ store: EKEventStore, _ span: DateInterval) -> (events: [CalendarEvent], all: [(id: String, title: String, account: String, color: Color)]) {
        let calendars = store.calendars(for: .event)
        let all: [(id: String, title: String, account: String, color: Color)] = calendars.map { ($0.calendarIdentifier, $0.title, $0.source?.title ?? "", Color(nsColor: $0.color)) }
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

    private struct Account: Identifiable {
        let id: String
        let calendars: [(id: String, title: String, account: String, color: Color)]
    }

    private var accounts: [Account] {
        Dictionary(grouping: calendars.all, by: \.account).map { Account(id: $0.key, calendars: $0.value) }.sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Show calendar events in Agenda")
                    Text("Events are only read, never changed, and stay on this Mac.").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("Show calendar events in Agenda", isOn: $isOn).toggleStyle(.switch).labelsHidden()
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            Divider()
            if !isOn {
                ContentUnavailableView("Calendar Events Are Off", systemImage: "calendar", description: Text("Turn them on to choose which calendars the agenda shows. macOS asks for permission first."))
            } else if calendars.isDenied {
                ContentUnavailableView {
                    Label("No Access to Your Calendars", systemImage: "exclamationmark.triangle")
                } description: {
                    Text("macOS isn’t letting NA Viewer read your calendars.")
                } actions: {
                    Button("Open System Settings", action: Calendars.openSystemSettings)
                }
            } else {
                List {
                    ForEach(accounts) { account in
                        Section { ForEach(account.calendars, id: \.id) { row($0.id, $0.title, $0.color) } } header: { header(account) }
                    }
                }
                Divider()
                HStack {
                    let shown = calendars.all.count { !calendars.hidden.contains($0.id) }
                    Text("\(shown) of \(calendars.all.count) calendars shown").font(.callout).foregroundStyle(.secondary).monospacedDigit()
                    Spacer()
                }
                .padding(12)
            }
        }
        .frame(height: 470)
    }

    private func row(_ id: String, _ title: String, _ color: Color) -> some View {
        Toggle(isOn: Binding(get: { !calendars.hidden.contains(id) }, set: { calendars.setHidden([id], !$0) })) {
            HStack(spacing: 8) {
                Circle().fill(color).frame(width: 11, height: 11).accessibilityHidden(true)
                Text(title).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .padding(.leading, 4)
            .contentShape(Rectangle())
        }
        .toggleStyle(.checkbox)
        .padding(.vertical, 2)
    }

    private func header(_ account: Account) -> some View {
        let ids = account.calendars.map(\.id), allShown = calendars.hidden.isDisjoint(with: ids)
        return HStack {
            Text(account.id.isEmpty ? "Other" : account.id)
            Spacer()
            Button(allShown ? "Hide All" : "Show All") { calendars.setHidden(ids, allShown) }.buttonStyle(.link).font(.callout)
                .accessibilityLabel("\(allShown ? "Hide" : "Show") every calendar in \(account.id)")
        }
    }
}
