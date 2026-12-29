import Foundation

/// The date phrases TaskPaper accepts: ISO dates, `today`, `next week`, `friday`, `today +3 days`, `-2h`…
public struct DateParser {
    var now: Date
    var calendar: Calendar

    private static let months = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]
    private static let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]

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

    /// `2027`, `2027-03`, `2027-03-01`, and with `14`, `14:00`, `14:00:30` or `2pm` after a space or a `t`.
    /// Read by hand: this runs for every date in every search, and a regular expression took most of the time.
    private func iso(_ s: String) -> Date? {
        let c = Array(s.utf8)
        var i = 0
        func digits(_ least: Int, _ most: Int) -> Int? {
            var n = 0, taken = 0
            while taken < most, i < c.count, (48...57).contains(c[i]) { n = n * 10 + Int(c[i] - 48); i += 1; taken += 1 }
            return taken < least ? nil : n
        }
        func take(_ character: Character) -> Bool {
            guard i < c.count, c[i] == character.asciiValue else { return false }
            i += 1
            return true
        }
        guard let year = digits(4, 4) else { return nil }
        var month = 1, day = 1, hour = 0, minute = 0, second = 0
        if take("-") {
            guard let m = digits(1, 2) else { return nil }
            month = m
            if take("-") {
                guard let d = digits(1, 2) else { return nil }
                day = d
                let end = i
                while take(" ") || take("t") {}
                if i > end {
                    guard let h = digits(1, 2) else { return nil }
                    hour = h
                    if take(":") {
                        guard let m = digits(2, 2) else { return nil }
                        minute = m
                        if take(":") {
                            guard let s = digits(2, 2) else { return nil }
                            second = s
                        }
                    }
                    _ = take(" ")
                    if i < c.count {
                        let isAfternoon = take("p")
                        guard isAfternoon || take("a"), take("m") else { return nil }
                        hour = hour % 12 + (isAfternoon ? 12 : 0)
                    }
                }
            }
        }
        guard i == c.count else { return nil }
        let parts = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        guard parts.isValidDate(in: calendar) else { return nil }
        return calendar.date(from: parts)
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
            guard first.count >= 3, let m = Self.months.firstIndex(where: { $0.hasPrefix(first) })
            else { return nil }
            return start(.year, 0).flatMap { calendar.date(byAdding: .month, value: m, to: $0) }
        }
    }

    /// The named day within the current Monday-based week.
    private func weekday(_ name: String) -> Date? {
        guard name.count >= 3,
              let index = Self.weekdays.firstIndex(where: { $0.hasPrefix(name) }),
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
