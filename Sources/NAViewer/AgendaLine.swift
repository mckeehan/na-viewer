import SwiftUI
import TaskPaperKit

/// One line of a day's agenda, in the window and on phones.
enum AgendaLine: Identifiable {
    case event(CalendarEvent, time: Date?)
    case entry(AgendaEntry)
    case reminder(AppleReminder, time: Date?)

    var id: String {
        switch self {
        case .event(let event, _): "event \(event.id)"
        case .entry(let entry): "item \(entry.file) \(entry.item)"
        case .reminder(let reminder, _): "reminder \(reminder.id)"
        }
    }
    /// Nil for the whole day.
    var time: Date? {
        switch self {
        case .event(_, let time): time
        case .entry(let entry): entry.time
        case .reminder(_, let time): time
        }
    }

    /// Whether it is something to be ready for: it starts or falls due on the day, at a time.
    func isAhead(on day: Date) -> Bool {
        switch self {
        case .event(let event, let time): time != nil && event.start >= day
        // Coming off deferral isn't something to be ready for.
        case .entry(let entry): entry.time != nil && entry.reason != .available
        case .reminder(_, let time): time != nil
        }
    }

    /// Past due first, then the day's events, then its items, then what has a time. Reminders come after items.
    static func lines(_ outlines: [Outline], _ events: [CalendarEvent], _ reminders: [AppleReminder] = [], on day: Date, now: Date) -> [AgendaLine] {
        let entries = AgendaEntry.entries(outlines, on: day, now: now)
        let events = events.filter { $0.falls(on: day) }.map { event -> AgendaLine in
            // One that began on an earlier day has no time of its own on this one, unless it ends on it.
            let next = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day
            return .event(event, time: event.isAllDay || (event.start < day && event.end >= next) ? nil : max(event.start, day))
        }
        var late: [AgendaLine] = [], due: [AgendaLine] = []
        for reminder in AppleReminder.sorted(reminders) {
            guard let place = reminder.due.flatMap({ AgendaEntry.place(due: $0, on: day, now: now) }) else { continue }
            if place.reason == .overdue { late.append(.reminder(reminder, time: nil)) } else { due.append(.reminder(reminder, time: place.time)) }
        }
        let whole = entries.filter { $0.time == nil }
        let timed = (events.filter { $0.time != nil } + entries.filter { $0.time != nil }.map(AgendaLine.entry) + due.filter { $0.time != nil }).enumerated()
            .sorted { ($0.element.time ?? day, $0.offset) < ($1.element.time ?? day, $1.offset) }.map(\.element)
        return whole.filter { $0.reason == .overdue }.map(AgendaLine.entry) + late + events.filter { $0.time == nil } + whole.filter { $0.reason != .overdue }.map(AgendaLine.entry) + due.filter { $0.time == nil } + timed
    }

    /// The search listed under the agenda: the one chosen, or na's `available`, or Next Actions.
    static func search(_ rows: [SidebarStore.Row], _ chosen: String) -> SidebarStore.Row? {
        rows.first { $0.id == chosen } ?? rows.first { $0.id == "na:available" } ?? rows.first { $0.defaultTitle == "Next Actions" } ?? rows.first
    }
    static let searchSetting = "agendaSearch"
}

extension AppleReminder {
    /// By due date, then those without one, oldest first.
    static func sorted(_ reminders: [AppleReminder]) -> [AppleReminder] {
        reminders.sorted { ($0.due?.date ?? .distantFuture, $0.created, $0.id) < ($1.due?.date ?? .distantFuture, $1.created, $1.id) }
    }
}

extension CalendarEvent {
    /// When it is, as seen from one day.
    func times(on day: Date) -> String {
        func text(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
        let next = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day
        if start < day { return "Until \(text(end))" }
        if end > next { return "From \(text(start))" }
        return start == end ? text(start) : "\(text(start)) – \(text(end))"
    }
}
