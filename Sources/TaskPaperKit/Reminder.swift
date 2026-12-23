import Foundation

/// A moment to say that something is due. Items due at the same moment share one reminder.
public struct Reminder: Equatable, Identifiable {
    public struct Entry: Equatable {
        public let file: URL
        /// The item's line, to find it again.
        public let text: String
        public let words: String
    }

    public let date: Date
    public let entries: [Entry]
    /// Whether the items are due at this moment, or some time that day.
    public let hasTime: Bool

    /// Changes whenever the reminder has to.
    public var id: String {
        ([String(Int(date.timeIntervalSince1970)), String(hasTime)] + entries.map { $0.file.path + "\t" + $0.text }).joined(separator: "\n")
    }

    /// Every unfinished item with a due date, earliest first, including those already due.
    /// - Parameter dayTime: When to mention items due on a day rather than at a time, in minutes after midnight.
    public static func all(_ files: [(url: URL, outline: Outline)], dayTime: Int) -> [Reminder] {
        struct Moment: Hashable { let date: Date, hasTime: Bool }
        var moments: [Moment: [Entry]] = [:]
        for (url, outline) in files {
            for item in outline.items where item.type != .note && item.state != .done && item.state != .cancelled {
                guard let due = item.due, !outline.ancestors(of: item.id).contains(where: {
                    let above = outline.items[$0]
                    return above.state == .done || above.state == .cancelled || (above.type == .project && above.title == "Archive")
                }) else { continue }
                let date = due.hasTime ? due.date : Calendar.current.date(bySettingHour: dayTime / 60, minute: dayTime % 60, second: 0, of: due.date) ?? due.date
                moments[Moment(date: date, hasTime: due.hasTime), default: []].append(Entry(file: url, text: item.text, words: item.words))
            }
        }
        return moments.map { Reminder(date: $0.key.date, entries: $0.value, hasTime: $0.key.hasTime) }
            .sorted { ($0.date, $0.hasTime ? 1 : 0) < ($1.date, $1.hasTime ? 1 : 0) }
    }
}
