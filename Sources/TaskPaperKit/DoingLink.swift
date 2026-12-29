import Foundation

/// The link na's StartDoing and FinishDoing plugins use: `@doing(id)` on the action, `na:id` in the `doing` entry's note.
public enum DoingLink {
    public static func newID() -> String { String(format: "%08x", UInt32.random(in: .min ... .max)) }

    public static func note(_ id: String) -> String { "na:\(id)" }

    /// The `doing` entry's title: the action without its bookkeeping tags, plus a tag naming the todo file.
    public static func title(_ item: Item, file: URL) -> String {
        let skip: Set = ["na", "doing", "priority", "start", "started", "done"]
        var text = item.text
        for tag in item.tags.reversed() where skip.contains(tag.name) { text.removeSubrange(tag.range) }
        if text.hasPrefix("- ") { text.removeFirst(2) }
        var name = file.deletingPathExtension().lastPathComponent
        if name.lowercased() == "todo" { name = file.deletingLastPathComponent().lastPathComponent }
        let tag = name.lowercased().replacingOccurrences(of: "[^a-z0-9_]+", with: "_", options: .regularExpression)
        return (text.replacingOccurrences(of: "|", with: "/") + " @\(tag)").split(separator: " ").joined(separator: " ")
    }
}

extension Item {
    public var doingID: String? { tag("doing")?.value.flatMap { $0.isEmpty ? nil : $0 } }
}

/// An entry in the `doing` log, as the log file or `doing … --output json` has it.
public struct DoingEntry: Equatable {
    public let title: String
    public let start: Date
    /// Nil while the entry is running.
    public let end: Date?
    public let section: String
    /// The entry's note without the line that links it to a todo.
    public let note: String

    /// What kind of entry it is, or how it stands, for an icon.
    public enum Mark: String, CaseIterable {
        case place, later, meeting, done, flagged, running
    }

    /// The first that applies. Places and things for later are lists more than work with an end, so there it says nothing that they have none.
    public var mark: Mark {
        let words = Set(section.lowercased().split { !$0.isLetter }.map(String.init))
        if !words.isDisjoint(with: ["travel", "trip", "trips", "visit", "visits", "place", "places", "location", "locations"]) { return .place }
        if words == ["later"] { return .later }
        let tags = TagParser.parse(title).map(\.name)
        if tags.contains("meeting") { return .meeting }
        if end != nil { return .done }
        return tags.contains("flagged") ? .flagged : .running
    }

    /// Whether it is still going on.
    public var isRunning: Bool { end == nil && mark != .place && mark != .later }

    /// The note's lines. Links lose the `<>` that some writers put around an address.
    public var noteLines: [String] {
        note.components(separatedBy: "\n").filter { !$0.isEmpty }.map { $0.replacing(#/\]\(<([^<>\s]+)>\)/#) { "](\($0.output.1))" } }
    }

    /// From what the log says, leaving out the tag and the note line that are only bookkeeping.
    init(loggedAs text: String, start: Date, end: Date?, section: String, note: [String], id: String? = nil) {
        var title = text
        for tag in TagParser.parse(title).reversed() where tag.name == "done" { title.removeSubrange(tag.range) }
        self.title = title.split(separator: " ").joined(separator: " ")
        self.start = start
        self.end = end
        self.section = section
        self.note = note.filter { $0.wholeMatch(of: #/na:[0-9a-f]{8}/#) == nil && $0 != id.map(DoingLink.note) }.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The entries `doing` reported, oldest first. With an id, only those linked to it: `doing` matches loosely, so the link is checked here.
    public static func parse(_ json: Data, linkedTo id: String? = nil) throws -> [DoingEntry] {
        struct Output: Decodable {
            struct Item: Decodable { let date: String, end_date: String?, title: String, section: String?, note: String? }
            let items: [Item]
        }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        return try JSONDecoder().decode(Output.self, from: json).items.compactMap { item in
            let note = (item.note ?? "").components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            guard id.map({ note.contains(DoingLink.note($0)) }) ?? true, let start = f.date(from: item.date) else { return nil }
            return DoingEntry(loggedAs: item.title, start: start, end: item.end_date.flatMap { f.date(from: $0) }, section: item.section ?? "", note: note, id: id)
        }
        .sorted { $0.start < $1.start }
    }
}
