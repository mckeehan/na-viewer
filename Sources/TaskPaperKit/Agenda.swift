import Foundation

/// Something in the todo files that belongs to one day.
public struct AgendaEntry: Equatable {
    public enum Reason: Int { case overdue, due, today, available }

    /// Which of the files it is in.
    public let file: Int
    public let item: Int
    public let reason: Reason
    /// When it is due or available. Nil for the whole day, which midnight stands for too.
    public let time: Date?

    /// What is due on a day and what comes off deferral then, each item once. Today also has what is past due and what is tagged `@today`.
    /// - Returns: Those for the whole day by reason, past due ones longest first, then those with a time in order.
    public static func entries(_ outlines: [Outline], on day: Date, now: Date = Date()) -> [AgendaEntry] {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: day), today = calendar.startOfDay(for: now)
        var found: [(entry: AgendaEntry, order: Date)] = []
        for (file, outline) in outlines.enumerated() {
            for item in outline.dated {
                func add(_ reason: Reason, _ date: TagDate? = nil) {
                    let time = date.flatMap { $0.hasTime && $0.date != start ? $0.date : nil }
                    found.append((AgendaEntry(file: file, item: item.id, reason: reason, time: time), time ?? .distantPast))
                }
                if let due = item.due, start == today, due.date < today {
                    found.append((AgendaEntry(file: file, item: item.id, reason: .overdue, time: nil), due.date))
                } else if let due = item.due, calendar.isDate(due.date, inSameDayAs: start) {
                    add(.due, due)
                } else if item.isToday, start == today {
                    add(.today)
                } else if let deferred = outline.deferral(of: item.id), calendar.isDate(deferred.date, inSameDayAs: start) {
                    add(.available, deferred)
                }
            }
        }
        return found.enumerated().sorted { a, b in
            let (x, y) = (a.element, b.element)
            if (x.entry.time == nil) != (y.entry.time == nil) { return x.entry.time == nil }
            if x.entry.time == nil, x.entry.reason != y.entry.reason { return x.entry.reason.rawValue < y.entry.reason.rawValue }
            return (x.order, a.offset) < (y.order, b.offset)
        }.map(\.element.entry)
    }
}
