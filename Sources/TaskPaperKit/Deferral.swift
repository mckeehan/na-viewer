import Foundation

extension Outline {
    /// Whether an item is put off until later, by its own `@defer(date)` or that of a project or task it is in.
    /// A deadline wins: an overdue item isn't deferred, nor is one due today that would only become available after today.
    /// Searches find these items with `@deferred`.
    public func isDeferred(_ id: Int, now: Date = Date()) -> Bool {
        guard let until = ([id] + ancestors(of: id)).compactMap({ items[$0].deferred?.date }).max(), until > now else { return false }
        guard let due = items[id].due else { return true }
        if due.isPast(now) { return false }
        let calendar = Calendar.current
        return !(calendar.isDate(due.date, inSameDayAs: now) && !calendar.isDate(until, inSameDayAs: now))
    }
}
