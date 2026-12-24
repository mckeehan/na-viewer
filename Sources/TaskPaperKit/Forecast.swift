import Foundation

extension Outline {
    /// Whether an item is still to be dealt with: neither it nor anything around it is closed or archived.
    public func isLive(_ id: Int) -> Bool {
        ([id] + ancestors(of: id)).allSatisfy {
            let item = items[$0]
            return item.state != .done && item.state != .cancelled && !(item.type == .project && item.title == "Archive")
        }
    }

    /// What can have a day of its own: live items with a date or `@today`, unless a project on hold keeps them waiting.
    var dated: [Item] {
        items.filter { $0.type != .note && ($0.due != nil || deferral(of: $0.id) != nil || $0.isToday) && isLive($0.id) && holder(of: $0.id) == nil }
    }
}

/// What the todo files hold for one day.
public struct ForecastDay: Equatable {
    public enum Reason: Int { case due, today, available }

    public struct Entry: Equatable {
        /// Which of the files it is in.
        public let file: Int
        public let item: Int
        public let reason: Reason
        /// When it is due or available, if it says a time of day.
        public let time: Date?
    }

    /// Midnight at its start. Nil for everything past due.
    public let date: Date?
    public private(set) var entries: [Entry] = []

    /// Everything past due, then each day from today on.
    /// - Returns: The days, and how many items are due after the last of them.
    public static func days(_ outlines: [Outline], count: Int, now: Date = Date()) -> (days: [ForecastDay], later: Int) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        var days = [ForecastDay(date: nil)] + (0..<count).map { ForecastDay(date: calendar.date(byAdding: .day, value: $0, to: today)) }
        var later = 0
        /// Its place in `days`, or nil when it is not one of them.
        func index(_ date: Date) -> Int? {
            guard let ahead = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: date)).day, (0..<count).contains(ahead) else { return nil }
            return ahead + 1
        }
        for (file, outline) in outlines.enumerated() {
            for item in outline.dated {
                var listed = Set<Int>()
                func add(_ day: Int, _ reason: Reason, _ date: TagDate?) {
                    guard listed.insert(day).inserted else { return }
                    days[day].entries.append(Entry(file: file, item: item.id, reason: reason, time: date.flatMap { $0.hasTime ? $0.date : nil }))
                }
                if let due = item.due {
                    if due.date < today { add(0, .due, due) } else if let day = index(due.date) { add(day, .due, due) } else { later += 1 }
                }
                // Past due says more than today does.
                if item.isToday, !listed.contains(0) { add(1, .today, nil) }
                if let deferred = outline.deferral(of: item.id), let day = index(deferred.date) { add(day, .available, deferred) }
            }
        }
        for i in days.indices {
            // By reason, then those with a time in order, after those for the whole day.
            days[i].entries = days[i].entries.enumerated().sorted {
                ($0.element.reason.rawValue, $0.element.time ?? .distantPast, $0.offset) < ($1.element.reason.rawValue, $1.element.time ?? .distantPast, $1.offset)
            }.map(\.element)
        }
        return (days, later)
    }
}
