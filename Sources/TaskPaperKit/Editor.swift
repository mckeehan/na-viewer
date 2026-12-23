import Foundation

public struct EditError: Error, Equatable, LocalizedError {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

/// The edits na's `update --started`, `complete`, `update --untag started` and `add` make, as text changes.
/// Every other line of the file is left exactly as it was.
public enum Edit {
    public enum Position { case start, end }

    /// Adds `@started`, and `@doing(id)` when the item is being linked to a `doing` entry.
    case start(Item, doingID: String? = nil)
    case finish(Item)
    /// Removes `@started` and `@doing`.
    case pause(Item)
    /// Removes `@done`, `@started` and `@doing`, so the item is open and not started.
    case reopen(Item)
    /// Adds a next action to a project, or to the Inbox (created if missing) when `project` is nil.
    case add(String, project: Item?, at: Position)

    public func apply(to source: String, now: Date = Date()) throws -> String {
        // Swift treats CRLF as one character, so edit with plain newlines and put CRLF back.
        let crlf = source.contains("\r\n")
        var lines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")

        switch self {
        case .start(let item, let doingID):
            try Self.check(item, lines)
            guard item.type == .task, !item.isDone else { throw EditError("That item is already done.") }
            guard item.tag("started") == nil else { throw EditError("That item is already started.") }
            lines[item.id] = Self.appending("@started(\(Self.stamp(now)))" + (doingID.map { " @doing(\($0))" } ?? ""), to: lines[item.id])
        case .finish(let item):
            try Self.check(item, lines)
            guard item.type == .task, !item.isDone else { throw EditError("That item is already done.") }
            lines[item.id] = Self.appending("@done(\(Self.stamp(now)))", to: lines[item.id])
        case .pause(let item):
            try Self.check(item, lines)
            guard item.isInProgress else { throw EditError("That item isn’t in progress.") }
            lines[item.id] = Self.removing(["started", "doing"], from: item, line: lines[item.id])
        case .reopen(let item):
            try Self.check(item, lines)
            guard item.type == .task, item.isDone else { throw EditError("That item isn’t done.") }
            lines[item.id] = Self.removing(["done", "started", "doing"], from: item, line: lines[item.id])
        case .add(let text, let project, let position):
            try Self.add(text, to: project, at: position, in: &lines)
        }
        return lines.joined(separator: crlf ? "\r\n" : "\n")
    }

    /// Refuses to touch a line that is no longer the one the user saw.
    private static func check(_ item: Item, _ lines: [String]) throws {
        guard lines.indices.contains(item.id), lines[item.id].trimmingCharacters(in: .whitespaces) == item.text else {
            throw EditError("The file changed on disk. Nothing was written; try again.")
        }
    }

    private static func add(_ text: String, to project: Item?, at position: Position, in lines: inout [String]) throws {
        var task = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if task.hasPrefix("- ") { task.removeFirst(2) }
        guard !task.isEmpty else { throw EditError("Type something to add.") }
        if !TagParser.parse(task).contains(where: { $0.name == "na" }) { task += " @na" }

        if let project { try check(project, lines) }
        let outline = Outline(lines.joined(separator: "\n"))
        guard let target = project ?? outline.inbox else {
            lines.insert(contentsOf: ["Inbox:", "\t- \(task)"], at: 0)
            return
        }
        var at = target.id + 1
        var indent = target.indent + 1
        if position == .end {
            // After the project's own tasks and their notes, before its first subproject.
            let own = outline.items[target.id].children.prefix { outline.items[$0].type != .project }
            if let last = own.last {
                at = (outline.descendants(of: last).max() ?? last) + 1
                // Below items na left unindented, an indented line would become a child of the last one.
                indent = min(indent, outline.items[last].indent)
            }
        }
        lines.insert(String(repeating: "\t", count: indent) + "- " + task, at: at)
    }

    private static func removing(_ names: Set<String>, from item: Item, line: String) -> String {
        var text = item.text
        for tag in item.tags.reversed() where names.contains(tag.name) {
            let before = text[..<tag.range.lowerBound].trimmingCharacters(in: .whitespaces)
            let after = text[tag.range.upperBound...].trimmingCharacters(in: .whitespaces)
            text = [before, after].filter { !$0.isEmpty }.joined(separator: " ")
        }
        return line.prefix { $0 == "\t" || $0 == " " } + text
    }

    private static func appending(_ tag: String, to line: String) -> String {
        var line = line
        while line.last == " " || line.last == "\t" { line.removeLast() }
        return line + " " + tag
    }

    private static func stamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.string(from: date)
    }
}

extension Outline {
    public var inbox: Item? { projects.first { $0.title.caseInsensitiveCompare("Inbox") == .orderedSame } }
}

/// A task's status, read from `@done` and the tags TaskPaper users conventionally add.
public enum TaskState { case open, inProgress, waiting, maybe, cancelled, done }

extension Item {
    /// The first match wins, so a finished item stays done whatever other tags it carries.
    public var state: TaskState {
        func has(_ names: String...) -> Bool { names.contains { tag($0) != nil } }
        if has("done") { return .done }
        if has("cancelled", "canceled") { return .cancelled }
        if has("started", "doing") { return .inProgress }
        if has("waiting", "hold", "blocked") { return .waiting }
        if has("maybe", "someday") { return .maybe }
        return .open
    }

    public var isDone: Bool { tag("done") != nil }
    /// Started with `@started`, or linked to a `doing` entry with `@doing(id)`, and not finished.
public var isInProgress: Bool { type == .task && state == .inProgress }

    public var started: Date? { time("started") }

    /// Seconds from `@started` to `@done`, when both record a time of day.
    public var timeSpent: TimeInterval? {
        guard let a = time("started"), let b = time("done"), b >= a else { return nil }
        return b.timeIntervalSince(a)
    }

    private func time(_ name: String) -> Date? {
        guard let value = tag(name)?.value, value.contains(":") else { return nil }
        return DateParser().parse(value)
    }
}
