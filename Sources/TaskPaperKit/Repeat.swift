import Foundation

/// The rule in `@repeat(…)`, written the way OmniFocus describes it: `every month`, `every 8 weeks after completion`,
/// `every month on day 16`, `every week on monday and thursday`, `every weekday`. `weekly` and `2w` work too.
public struct RepeatRule: Equatable {
    public enum Unit: String { case day, week, month, year }

    public private(set) var every = 1
    public private(set) var unit = Unit.day
    /// Calendar weekday numbers, 1 for Sunday.
    public private(set) var weekdays: Set<Int> = []
    /// 1 to 31, where a shorter month uses its last day. 31 also stands for “last day”.
    public private(set) var monthDay: Int?
    /// Counts from the day the item is finished instead of from its own date.
    public private(set) var afterCompletion = false

    public init?(_ text: String) {
        var words = text.lowercased().replacingOccurrences(of: ",", with: " and ").split(whereSeparator: \.isWhitespace).map(String.init)
        for ending in [["after", "completion"], ["from", "completion"]] where words.suffix(2) == ending[...] {
            words.removeLast(2)
            afterCompletion = true
        }
        if words.first == "every" { words.removeFirst() }
        guard var word = words.first else { return nil }
        words.removeFirst()

        let names: [String: Unit] = ["daily": .day, "weekly": .week, "monthly": .month, "yearly": .year, "annually": .year]
        if let named = names[word] {
            unit = named
        } else if word == "weekday" || word == "weekdays" {
            unit = .week
            weekdays = [2, 3, 4, 5, 6]
        } else if let days = Self.days([word] + words) {
            unit = .week
            weekdays = days
            words = []
        } else {
            if word == "other" {
                every = 2
                word = ""
            } else {
                let digits = word.prefix { $0.isASCII && $0.isNumber }
                if !digits.isEmpty {
                    guard let n = Int(digits), (1...999).contains(n) else { return nil }
                    every = n
                    word.removeFirst(digits.count)
                }
            }
            if word.isEmpty {
                guard let next = words.first else { return nil }
                words.removeFirst()
                word = next
            }
            let units: [String: Unit] = ["d": .day, "day": .day, "days": .day, "w": .week, "week": .week, "weeks": .week,
                                         "m": .month, "month": .month, "months": .month, "y": .year, "year": .year, "years": .year]
            guard let named = units[word] else { return nil }
            unit = named
        }

        guard !words.isEmpty else { return }
        guard words.removeFirst() == "on", weekdays.isEmpty else { return nil }
        switch unit {
        case .week:
            guard let days = Self.days(words) else { return nil }
            weekdays = days
        case .month:
            if words.first == "the" { words.removeFirst() }
            if words == ["last", "day"] { monthDay = 31; return }
            if words.first == "day" { words.removeFirst() }
            guard words.count == 1, let n = Int(words[0].prefix { $0.isASCII && $0.isNumber }), (1...31).contains(n),
                  ["", "st", "nd", "rd", "th"].contains(words[0].drop { $0.isNumber }) else { return nil }
            monthDay = n
        case .day, .year: return nil
        }
    }

    private static func days(_ words: [String]) -> Set<Int>? {
        let names = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
        var days = Set<Int>()
        for word in words where word != "and" {
            let name = word.count > 3 && word.hasSuffix("s") ? String(word.dropLast()) : word
            guard name.count >= 3, let n = names.firstIndex(where: { $0.hasPrefix(name) }) else { return nil }
            days.insert(n + 1)
        }
        return days.isEmpty ? nil : days
    }

    /// Dates of the next occurrence. Other dates that belong to the item move along with `shift`.
    public struct Occurrence {
        public let due: TagDate?
        public let deferred: TagDate?
        let shift: (TagDate) -> TagDate
    }

    /// Counts from the due date, or from the defer date when there is none, and passes over occurrences that have already gone by.
    /// An item with neither date is deferred, or it would be back as soon as it is finished.
    public func next(due: TagDate?, deferred: TagDate?, completed: Date) -> Occurrence {
        let calendar = Calendar.current
        let anchor = due ?? deferred
        let finishedDay = calendar.startOfDay(for: completed)
        var start = anchor ?? TagDate(finishedDay, hasTime: false)
        if afterCompletion, let anchor, anchor.hasTime {
            let t = calendar.dateComponents([.hour, .minute], from: anchor.date)
            start = TagDate(calendar.date(bySettingHour: t.hour!, minute: t.minute!, second: 0, of: finishedDay) ?? finishedDay, hasTime: true)
        } else if afterCompletion {
            start = TagDate(finishedDay, hasTime: false)
        }

        let isPlain = weekdays.isEmpty && monthDay == nil
        var steps = isPlain ? 1 : 0
        var found = start
        search: while steps < 100_000 {
            for candidate in candidates(start, steps) where candidate.date > start.date && (afterCompletion || !candidate.isPast(completed)) {
                found = candidate
                break search
            }
            steps += 1
        }

        let isStepped = isPlain && !afterCompletion
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: (anchor ?? start).date), to: calendar.startOfDay(for: found.date)).day ?? 0
        let shift: (TagDate) -> TagDate = { isStepped ? add($0, steps) : $0.adding(.day, days) }
        if due != nil { return Occurrence(due: found, deferred: deferred.map(shift), shift: shift) }
        return Occurrence(due: nil, deferred: found, shift: shift)
    }

    private func add(_ date: TagDate, _ steps: Int) -> TagDate {
        switch unit {
        case .day: date.adding(.day, every * steps)
        case .week: date.adding(.day, 7 * every * steps)
        case .month: date.adding(.month, every * steps)
        case .year: date.adding(.year, every * steps)
        }
    }

    /// The dates in the period that is `steps` periods after the one holding `start`, in order.
    private func candidates(_ start: TagDate, _ steps: Int) -> [TagDate] {
        let calendar = Calendar.current
        if !weekdays.isEmpty {
            // Weeks start on Monday, as they do in searches.
            let sinceMonday = (calendar.component(.weekday, from: start.date) + 5) % 7
            let monday = start.adding(.day, 7 * every * steps - sinceMonday)
            return weekdays.map { ($0 + 5) % 7 }.sorted().map { monday.adding(.day, $0) }
        }
        if let monthDay {
            // From the first of the month, so that no month is too short to count from.
            let first = start.adding(.day, 1 - calendar.component(.day, from: start.date)).adding(.month, every * steps)
            let length = calendar.range(of: .day, in: .month, for: first.date)?.count ?? 28
            return [first.adding(.day, min(monthDay, length) - 1)]
        }
        return [add(start, steps)]
    }
}

extension Item {
    /// The text of `@repeat(…)`.
    public var repeats: String? { tag("repeat").map { $0.value ?? "" } }

    /// Finished, but the next occurrence was never made: `na complete` and text editors know nothing of `@repeat`.
    public var isMissingNext: Bool { type == .task && isDone && repeats != nil }

    /// When it comes back if finished at `completed`. Nil when it doesn't repeat or the rule can't be read.
    public func next(completed: Date) -> RepeatRule.Occurrence? {
        repeats.flatMap(RepeatRule.init)?.next(due: due, deferred: deferred, completed: completed)
    }
}

extension Edit {
    /// Adds the next occurrence of a finished item, with its notes and subtasks, and ends the repeating of the finished one.
    /// `lines` holds the item as finished, `before` as it was.
    static func addNext(of item: Item, before: [String], completed: Date, to lines: inout [String]) throws {
        guard let text = item.repeats else { return }
        guard let next = item.next(completed: completed) else {
            throw EditError("“@repeat(\(text))” isn’t a rule NA Viewer can read, so the item wasn’t finished. Try every month, every 2 weeks after completion, or every week on monday.")
        }
        let outline = Outline(before.joined(separator: "\n"))
        let end = outline.descendants(of: item.id).max() ?? item.id

        // A subtask that repeats by itself has already left its next occurrence beside the finished one.
        var skipped = Set<Int>()
        for id in outline.descendants(of: item.id) where outline.items[id].isDone {
            let siblings = outline.items[id].parent.map { outline.items[$0].children } ?? []
            if siblings.contains(where: { outline.items[$0].repeats != nil && !outline.items[$0].isDone && outline.items[$0].words == outline.items[id].words }) {
                skipped.formUnion([id] + outline.descendants(of: id))
            }
        }

        // The steps of something sequential begin again at the first.
        var waits = Set<Int>(), starts = Set<Int>()
        for id in [item.id] + outline.descendants(of: item.id) where outline.items[id].projectType == .sequential && !waits.contains(id) {
            let steps = outline.items[id].children.filter { outline.items[$0].type == .task && !skipped.contains($0) }
            let tagged = Set(outline.descendants(of: id).filter { outline.items[$0].tag("na") != nil })
            guard var first = steps.first, !tagged.isEmpty else { continue }
            for step in steps.dropFirst() { waits.formUnion([step] + outline.descendants(of: step)) }
            guard tagged.isDisjoint(with: [first] + outline.descendants(of: first)) else { continue }
            // Subtasks come before the task they belong to.
            while let child = outline.items[first].children.first(where: { outline.items[$0].type == .task && !skipped.contains($0) }) { first = child }
            starts.insert(first)
        }

        let status: Set = ["done", "cancelled", "canceled", "started", "doing", "waiting", "hold", "blocked", "maybe", "someday", "today"]
        var copy = (item.id...end).filter { !skipped.contains($0) }.map { id -> String in
            let old = outline.items[id]
            guard old.type == .task else { return before[id] }
            var line = removing(waits.contains(id) ? status.union(["na"]) : status, from: old, line: before[id])
            if starts.contains(id) { line = appending("@na", to: line) }
            let due = id == item.id ? next.due : old.due.map(next.shift)
            let deferred = id == item.id ? next.deferred : old.deferred.map(next.shift)
            if let deferred { line = setting("defer", deferred, like: old, in: line) }
            if let due { line = setting("due", due, like: old, in: line) }
            return line
        }

        lines[item.id] = removing(["repeat"], from: Outline(lines[item.id]).items[0], line: lines[item.id])
        let isArchived = outline.ancestors(of: item.id).contains { outline.items[$0].type == .project && outline.items[$0].title == Outline.archive }
        guard isArchived else { return lines.insert(contentsOf: copy, at: end + 1) }
        // na archived the finished item, so the next one goes to the Inbox.
        let old = indentation(before[item.id])
        copy = copy.map { $0.hasPrefix(old) ? "\t" + $0.dropFirst(old.count) : $0 }
        if let inbox = outline.inbox { lines.insert(contentsOf: copy, at: inbox.id + 1) } else { lines.insert(contentsOf: ["Inbox:"] + copy, at: 0) }
    }

    /// Writes a date in the form the tag already had, so `00:00` stays.
    private static func setting(_ name: String, _ date: TagDate, like old: Item, in line: String) -> String {
        let value = old.tag(name)?.value?.contains(":") == true ? stamp(date.date) : date.text
        let item = Outline(line).items[0]
        guard let tag = item.tag(name) else { return appending("@\(name)(\(value))", to: line) }
        return indentation(line) + item.text.replacingCharacters(in: tag.range, with: "@\(name)(\(value))")
    }
}
