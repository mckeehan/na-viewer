import Foundation

/// The tags TaskPaper and na users share by convention: `@priority(p)`, `@due(date)`, `@defer(date)`, `@repeat(rule)`, `@flagged` and `@today`.
extension Item {
    public static let conventions: Set = ["priority", "due", "defer", "repeat", "flagged", "today"]

    public var isFlagged: Bool { tag("flagged") != nil }
    public var isToday: Bool { tag("today") != nil }
    /// na's scale runs from 1 to 5, with 5 the most important. Other values are kept as written.
    public var priority: String? { value("priority") }
    public var due: TagDate? { value("due").flatMap { TagDate($0) } }
    public var deferred: TagDate? { value("defer").flatMap { TagDate($0) } }

    private func value(_ name: String) -> String? { tag(name)?.value.flatMap { $0.isEmpty ? nil : $0 } }
}

/// A date in a tag: a whole day, or a moment when it gives a time.
public struct TagDate: Equatable {
    public let date: Date
    public let hasTime: Bool

    public init(_ date: Date, hasTime: Bool) { (self.date, self.hasTime) = (date, hasTime) }

    public init?(_ text: String, now: Date = Date()) {
        guard let date = DateParser(now: now).parse(text) else { return nil }
        self.init(date, hasTime: Calendar.current.startOfDay(for: date) != date)
    }

    /// Reads a date typed for something to come. A weekday means the next one; in searches it can be one already past this week.
    public static func upcoming(_ typed: String, now: Date = Date()) -> TagDate? {
        guard let date = TagDate(typed, now: now) else { return dayAndTime(typed, now: now) }
        let isOneWord = typed.trimmingCharacters(in: .whitespaces).allSatisfy(\.isLetter)
        let isWeekday = Calendar(identifier: .gregorian).dateComponents([.day], from: date.date, to: now).day.map { (1...6).contains($0) } ?? false
        guard isOneWord, isWeekday, typed.trimmingCharacters(in: .whitespaces).lowercased() != "yesterday", date.isPast(now) else { return date }
        return date.adding(.day, 7)
    }

    /// A day in words followed by a time, such as `friday 17:00` or `tomorrow at 5pm`.
    private static func dayAndTime(_ typed: String, now: Date) -> TagDate? {
        guard let match = typed.lowercased().trimmingCharacters(in: .whitespaces).wholeMatch(of: #/(.+?)\s+(?:at\s+)?(\d{1,2})(?::(\d{2}))?\s*(am|pm)?/#),
              match.output.3 != nil || match.output.4 != nil, var hour = Int(match.output.2),
              let day = TagDate(String(match.output.1), now: now).flatMap({ _ in upcoming(String(match.output.1), now: now) }), !day.hasTime else { return nil }
        if let half = match.output.4 {
            guard (1...12).contains(hour) else { return nil }
            hour = hour % 12 + (half == "pm" ? 12 : 0)
        }
        let minute = match.output.3.flatMap { Int($0) } ?? 0
        guard hour < 24, minute < 60 else { return nil }
        return Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: day.date).map { TagDate($0, hasTime: true) }
    }

    /// How the date is written in the file.
    public var text: String { hasTime ? Edit.stamp(date) : String(Edit.stamp(date).prefix(10)) }

    /// Whether a deadline has gone by. A whole day lasts until midnight.
    public func isPast(_ now: Date = Date()) -> Bool {
        hasTime ? date < now : date < Calendar.current.startOfDay(for: now)
    }

    /// Whether something put off until this date is still waiting for it.
    public func isAhead(_ now: Date = Date()) -> Bool { date > now }

    public func adding(_ component: Calendar.Component, _ value: Int) -> TagDate {
        TagDate(Calendar.current.date(byAdding: component, value: value, to: date) ?? date, hasTime: hasTime)
    }

    /// “Today”, “Tomorrow”, a weekday within the coming week, or the date.
    public func relative(to now: Date = Date()) -> String {
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        let day = switch days {
        case -1: "Yesterday"
        case 0: "Today"
        case 1: "Tomorrow"
        case 2...6: date.formatted(.dateTime.weekday(.wide))
        default: calendar.isDate(date, equalTo: now, toGranularity: .year)
            ? date.formatted(.dateTime.month().day()) : date.formatted(.dateTime.month().day().year())
        }
        return hasTime ? day + " " + date.formatted(date: .omitted, time: .shortened) : day
    }
}
