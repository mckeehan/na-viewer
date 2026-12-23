import Foundation

extension Outline {
    /// Whether an item is put off until later, by its own `@defer(date)` or that of a project or task it is in, or because its project is on hold.
    /// A deadline wins: an overdue item isn't deferred, nor is one due today that would only become available after today.
    /// Nothing in a project on hold is excepted.
    /// Searches find these items with `@deferred`.
    public func isDeferred(_ id: Int, now: Date = Date()) -> Bool {
        if holder(of: id) != nil { return true }
        guard let until = ([id] + ancestors(of: id)).compactMap({ deferral(of: $0)?.date }).max(), until > now else { return false }
        guard let due = items[id].due else { return true }
        if due.isPast(now) { return false }
        let calendar = Calendar.current
        return !(calendar.isDate(due.date, inSameDayAs: now) && !calendar.isDate(until, inSameDayAs: now))
    }
}
