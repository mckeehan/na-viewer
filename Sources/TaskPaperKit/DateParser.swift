import Foundation

/// The date phrases TaskPaper accepts: ISO dates, `today`, `next week`, `friday`, `today +3 days`, `-2h`…
public struct DateParser {
    var now: Date
    var calendar: Calendar

    public init(now: Date = Date()) {
        self.now = now
        calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX") // date phrases are English
        calendar.firstWeekday = 2 // TaskPaper weeks start on Monday
    }

    public func parse(_ string: String) -> Date? {
        let s = string.trimmingCharacters(in: .whitespaces).lowercased()
        if let d = iso(s) { return d }
        var words = s.replacingOccurrences(of: "+", with: " + ")
            .replacingOccurrences(of: "-", with: " - ")
            .split(separator: " ").map(String.init)[...]
        guard !words.isEmpty, var date = base(&words) else { return nil }
        while let sign = words.popFirst() {
            guard sign == "+" || sign == "-", var amount = words.popFirst() else { return nil }
            var unit = String(amount.drop { $0.isNumber })
            amount = String(amount.prefix { $0.isNumber })
            if unit.isEmpty { unit = words.popFirst() ?? "" }
            guard let n = Int(amount), let c = Self.component(unit),
                  let d = calendar.date(byAdding: c.0, value: (sign == "-" ? -n : n) * c.1, to: date)
            else { return nil }
            date = d
        }
        return date
    }

    private func iso(_ s: String) -> Date? {
        let pattern = #/(\d{4})(?:-(\d{1,2})(?:-(\d{1,2})(?:[t ]+(\d{1,2})(?::(\d{2}))?(?::(\d{2}))? ?(am|pm)?)?)?)?/#
        guard let m = s.wholeMatch(of: pattern) else { return nil }
        func n(_ v: Substring?) -> Int? { v.flatMap { Int($0) } }
        var hour = n(m.4) ?? 0
        if let half = m.7 { hour = hour % 12 + (half == "pm" ? 12 : 0) }
        let c = DateComponents(year: n(m.1), month: n(m.2) ?? 1, day: n(m.3) ?? 1,
                               hour: hour, minute: n(m.5) ?? 0, second: n(m.6) ?? 0)
        guard c.isValidDate(in: calendar) else { return nil }
        return calendar.date(from: c)
    }

    private func base(_ words: inout ArraySlice<String>) -> Date? {
        guard let first = words.first else { return nil }
        if first == "+" || first == "-" { return now }
        words.removeFirst()
        let today = calendar.startOfDay(for: now)
        func start(_ c: Calendar.Component, _ offset: Int) -> Date? {
            calendar.dateInterval(of: c, for: now).flatMap { calendar.date(byAdding: c, value: offset, to: $0.start) }
        }
        switch first {
        case "now": return now
        case "today": return today
        case "tomorrow": return calendar.date(byAdding: .day, value: 1, to: today)
        case "yesterday": return calendar.date(byAdding: .day, value: -1, to: today)
        case "this", "next", "last":
            guard let unit = words.popFirst() else { return nil }
            let offset = first == "this" ? 0 : first == "next" ? 1 : -1
            switch unit {
            case "day": return start(.day, offset)
            case "week": return start(.weekOfYear, offset)
            case "month": return start(.month, offset)
            case "year": return start(.year, offset)
            default: return weekday(unit).flatMap { calendar.date(byAdding: .day, value: 7 * offset, to: $0) }
            }
        default:
            if let d = weekday(first) { return d }
            guard first.count >= 3, let m = calendar.standaloneMonthSymbols.firstIndex(where: { $0.lowercased().hasPrefix(first) })
            else { return nil }
            return start(.year, 0).flatMap { calendar.date(byAdding: .month, value: m, to: $0) }
        }
    }

    /// The named day within the current Monday-based week.
    private func weekday(_ name: String) -> Date? {
        guard name.count >= 3,
              let index = calendar.standaloneWeekdaySymbols.firstIndex(where: { $0.lowercased().hasPrefix(name) }),
              let week = calendar.dateInterval(of: .weekOfYear, for: now) else { return nil }
        return calendar.date(byAdding: .day, value: (index + 6) % 7, to: week.start)
    }

    private static func component(_ unit: String) -> (Calendar.Component, Int)? {
        switch unit {
        case "min", "mins", "minute", "minutes": return (.minute, 1)
        case "h", "hour", "hours": return (.hour, 1)
        case "d", "day", "days": return (.day, 1)
        case "w", "week", "weeks": return (.day, 7)
        case "m", "month", "months": return (.month, 1)
        case "y", "year", "years": return (.year, 1)
        default: return nil
        }
    }
}
