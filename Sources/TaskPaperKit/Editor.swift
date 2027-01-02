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
    /// Beside another item, or first in the project or task it is dropped on.
    public enum Place { case before, after, inside }

    /// Adds `@started`, and `@doing(id)` when the item is being linked to a `doing` entry.
    case start(Item, doingID: String? = nil)
    /// Adds `@done`. A repeating item leaves its next occurrence below it.
    case finish(Item)
    /// Adds the next occurrence of a repeating item that was finished without one.
    case makeNext(Item)
    /// Removes `@started` and `@doing`.
    case pause(Item)
    /// Removes `@done`, `@started` and `@doing`, so the item is open and not started.
    case reopen(Item)
    /// Adds a next action to a project, or to the Inbox (created if missing) when `project` is nil.
    case add(String, project: Item?, at: Position, note: String = "")
    /// Moves a task to any state, dropping the tags of the state it leaves. `Item.edit(to:)` picks na's own edits where they fit.
    case status(Item, TaskState, doingID: String? = nil)
    /// Replaces the words of a task or project. Its tags are kept, after the words.
    case rename(Item, String)
    /// Adds a tag, or changes its value in place.
    case tag(Item, String, value: String?)
    case untag(Item, String)
    /// Replaces the note directly below an item; see `Outline.noteLines(of:)`.
    case note(Item, String)
    /// Moves an item, with everything below it, to the end of a project's own items.
    case move(Item, to: Item)
    case moveAll([Item], to: Item)
    /// Removes an item, with everything below it.
    case delete(Item)
    /// Adds a project to another, or at the top level when `parent` is nil.
    case addProject(String, in: Item?)
    case addSubtask(String, to: Item)
    /// Adds a task after another and everything below it, at the same level, or after a project's own tasks.
    case addBelow(String, Item)
    /// The same kind of change to several items of a file: a status, tags or a deletion.
    indirect case several([Edit])
    /// Moves a task, with its notes and subtasks, to a place relative to another task or a project.
    case place(Item, Place, Item)
    /// Records that a project was reviewed, or how often to review it. Nil leaves either as it is; an empty rule goes back to the usual.
    case review(Item, every: String? = nil, reviewed: Date? = nil)
    /// Puts a project on hold, defers it, or makes it active again.
    case setStatus(Item, ProjectStatus)

    public func apply(to source: String, now: Date = Date()) throws -> String {
        // Swift treats CRLF as one character, so edit with plain newlines and put CRLF back.
        let crlf = source.contains("\r\n")
        var lines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")

        let before = lines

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
            try Self.addNext(of: item, before: before, completed: now, to: &lines)
        case .makeNext(let item):
            try Self.check(item, lines)
            guard item.isMissingNext else { throw EditError("That item isn’t a finished, repeating one.") }
            let finished = item.tag("done")?.value.flatMap { DateParser(now: now).parse($0) }
            try Self.addNext(of: item, before: before, completed: finished ?? now, to: &lines)
        case .pause(let item):
            try Self.check(item, lines)
            guard item.isInProgress else { throw EditError("That item isn’t in progress.") }
            lines[item.id] = Self.removing(["started", "doing"], from: item, line: lines[item.id])
        case .reopen(let item):
            try Self.check(item, lines)
            guard item.type == .task, item.isDone else { throw EditError("That item isn’t done.") }
            lines[item.id] = Self.removing(["done", "started", "doing"], from: item, line: lines[item.id])
        case .add(let text, let project, let position, let note):
            try Self.add(text, note: note, to: project, at: position, in: &lines)
        case .status(let item, let state, let doingID):
            try Self.check(item, lines)
            guard item.type == .task else { throw EditError("Only tasks have a status.") }
            guard item.state != state else { return source }
            var drop: Set = ["done", "cancelled", "canceled", "waiting", "hold", "blocked", "maybe", "someday"]
            // Closing a started item keeps the record of when it began.
            if !(item.state == .inProgress && (state == .done || state == .cancelled)) { drop.formUnion(["started", "doing"]) }
            var line = Self.removing(drop, from: item, line: lines[item.id])
            switch state {
            case .open: break
            case .inProgress: line = Self.appending("@started(\(Self.stamp(now)))" + (doingID.map { " @doing(\($0))" } ?? ""), to: line)
            case .waiting: line = Self.appending("@waiting", to: line)
            case .maybe: line = Self.appending("@maybe", to: line)
            case .cancelled: line = Self.appending("@cancelled(\(Self.stamp(now)))", to: line)
            case .done: line = Self.appending("@done(\(Self.stamp(now)))", to: line)
            }
            lines[item.id] = line
            if state == .done { try Self.addNext(of: item, before: before, completed: now, to: &lines) }
        case .rename(let item, let words):
            try Self.check(item, lines)
            let words = words.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard item.type != .note, !words.isEmpty else { throw EditError("The title can’t be empty.") }
            let typed = Set(TagParser.parse(words).map(\.name))
            let tags = item.tags.filter { !typed.contains($0.name) }.map { String(item.text[$0.range]) }
            let head = item.type == .task ? "- " + words : words + ":"
            lines[item.id] = Self.indentation(lines[item.id]) + ([head] + tags).joined(separator: " ")
            if item.type == .project {
                let old = Outline(source).naPath(of: item.id), new = Outline(lines.joined(separator: "\n")).naPath(of: item.id)
                if old != new { Self.renameReviews(from: old, to: new, in: &lines) }
            }
        case .tag(let item, let name, let value):
            try Self.check(item, lines)
            guard TagInput.isName(name) else { throw EditError("Tag names can use letters, numbers, “-”, “_” and “.”.") }
            let tag = TagInput.text(name, value)
            if let old = item.tag(name) {
                lines[item.id] = Self.indentation(lines[item.id]) + item.text.replacingCharacters(in: old.range, with: tag)
            } else {
                lines[item.id] = Self.appending(tag, to: lines[item.id])
            }
        case .untag(let item, let name):
            try Self.check(item, lines)
            lines[item.id] = Self.removing([name], from: item, line: lines[item.id])
        case .note(let item, let text):
            try Self.check(item, lines)
            let old = Outline(lines.joined(separator: "\n")).noteLines(of: item.id)
            var new = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
            while new.last?.allSatisfy(\.isWhitespace) == true { new.removeLast() }
            while new.first?.allSatisfy(\.isWhitespace) == true { new.removeFirst() }
            for line in new where !line.allSatisfy(\.isWhitespace) && Outline(line).items.first?.type != .note {
                throw EditError("The note wasn’t saved. TaskPaper reads a line that starts with “- ” as a task and one that ends with “:” as a project: “\(line.trimmingCharacters(in: .whitespaces))”")
            }
            let indent = Self.indentation(lines[item.id]) + "\t"
            lines.replaceSubrange(old, with: new.map { $0.allSatisfy(\.isWhitespace) ? "" : indent + $0 })
        case .move(let item, let project):
            try Self.check(item, lines)
            try Self.check(project, lines)
            try Self.move([item], to: project, in: &lines)
        case .moveAll(let items, let project):
            for item in items + [project] { try Self.check(item, lines) }
            try Self.move(items, to: project, in: &lines)
        case .delete(let item):
            try Self.check(item, lines)
            try Self.delete(item, from: &lines)
        case .addProject(let name, let parent):
            if let parent { try Self.check(parent, lines) }
            try Self.addProject(name, in: parent, to: &lines)
        case .addSubtask(let text, let task):
            try Self.check(task, lines)
            try Self.addSubtask(text, to: task, in: &lines)
        case .addBelow(let text, let task):
            try Self.check(task, lines)
            try Self.addBelow(text, task, in: &lines)
        case .several(let edits):
            // From the bottom up, so that adding or removing lines leaves the items still to come where they were.
            return try edits.sorted { ($0.item?.id ?? 0) > ($1.item?.id ?? 0) }.reduce(source) { try $1.apply(to: $0, now: now) }
        case .setStatus(let project, let status):
            try Self.check(project, lines)
            try Self.setStatus(project, status, in: &lines)
        case .review(let project, let every, let reviewed):
            try Self.check(project, lines)
            try Self.review(project, every: every, reviewed: reviewed, in: &lines)
        case .place(let item, let place, let target):
            try Self.check(item, lines)
            try Self.check(target, lines)
            let outline = Outline(source)
            let block = item.id...(outline.descendants(of: item.id).max() ?? item.id)
            guard item.type == .task, target.type == .task || (target.type == .project && place == .inside) else { throw EditError("Only tasks can be reordered.") }
            guard !block.contains(target.id) else { throw EditError("An item can’t be moved into itself.") }
            var at: Int
            var indent = Self.indentation(lines[target.id])
            switch place {
            case .before: at = target.id
            case .after: at = (outline.descendants(of: target.id).max() ?? target.id) + 1
            case .inside:
                at = outline.items[target.id].children.first { outline.items[$0].type != .note } ?? outline.noteLines(of: target.id).upperBound
                // na leaves some items unindented below their project; match those already there.
                let child = outline.items[target.id].children.first { outline.items[$0].type == .task && $0 != item.id }
                indent = child.map { Self.indentation(lines[$0]) } ?? indent + "\t"
            }
            let old = Self.indentation(lines[item.id])
            let moved = lines[block].map { $0.hasPrefix(old) && !$0.allSatisfy(\.isWhitespace) ? indent + $0.dropFirst(old.count) : $0 }
            if block.contains(at) || at == block.upperBound + 1 { at = block.lowerBound } else if at > block.upperBound { at -= moved.count }
            lines.removeSubrange(block)
            lines.insert(contentsOf: moved, at: at)
        }
        return lines.joined(separator: crlf ? "\r\n" : "\n")
    }

    /// The item that is changed, when it is only one.
    public var item: Item? {
        switch self {
        case .start(let i, _), .finish(let i), .makeNext(let i), .pause(let i), .reopen(let i), .status(let i, _, _), .rename(let i, _), .tag(let i, _, _),
             .untag(let i, _), .note(let i, _), .move(let i, _), .delete(let i), .place(let i, _, _), .review(let i, _, _), .setStatus(let i, _), .addSubtask(_, let i), .addBelow(_, let i): i
        case .add, .addProject, .moveAll, .several: nil
        }
    }

    /// Refuses to touch a line that is no longer the one the user saw.
    private static func check(_ item: Item, _ lines: [String]) throws {
        guard lines.indices.contains(item.id), lines[item.id].trimmingCharacters(in: .whitespaces) == item.text else {
            throw EditError("The file changed on disk. Nothing was written; try again.")
        }
    }

    private static func add(_ text: String, note: String, to project: Item?, at position: Position, in lines: inout [String]) throws {
        var task = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if task.hasPrefix("- ") { task.removeFirst(2) }
        guard !task.isEmpty else { throw EditError("Type something to add.") }
        if !TagParser.parse(task).contains(where: { $0.name == "na" }) { task += " @na" }

        func block(indent: Int) -> [String] {
            let tabs = String(repeating: "\t", count: indent)
            return [tabs + "- " + task] + noteLines(from: note).map { $0.isEmpty ? "" : tabs + "\t" + $0 }
        }

        if let project { try check(project, lines) }
        let outline = Outline(lines.joined(separator: "\n"))
        guard let target = project ?? outline.inbox else {
            lines.insert(contentsOf: ["Inbox:"] + block(indent: 1), at: 0)
            return
        }
        let (at, indent) = slot(position, in: target, outline)
        lines.insert(contentsOf: block(indent: indent), at: at)
    }

    /// The lines of a note written elsewhere, changed where TaskPaper would read a line as a task or a project.
    static func noteLines(from text: String) -> [String] {
        var lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: .newlines).map { line in
            var line = line.trimmingCharacters(in: .whitespaces)
            while let type = Outline(line).items.first?.type, type != .note {
                if type == .task { line = "•" + line.dropFirst() } else if let colon = line.lastIndex(of: ":") { line.remove(at: colon) } else { break }
            }
            return line
        }
        while lines.last?.isEmpty == true { lines.removeLast() }
        while lines.first?.isEmpty == true { lines.removeFirst() }
        return lines
    }

    /// Where a new item goes in a project, and how far to indent it.
    static func slot(_ position: Position, in target: Item, _ outline: Outline) -> (at: Int, indent: Int) {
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
        return (at, indent)
    }

    static func indentation(_ line: String) -> String { String(line.prefix { $0 == "\t" || $0 == " " }) }

    static func removing(_ names: Set<String>, from item: Item, line: String) -> String {
        var text = item.text
        for tag in item.tags.reversed() where names.contains(tag.name) {
            let before = text[..<tag.range.lowerBound].trimmingCharacters(in: .whitespaces)
            let after = text[tag.range.upperBound...].trimmingCharacters(in: .whitespaces)
            text = [before, after].filter { !$0.isEmpty }.joined(separator: " ")
        }
        return indentation(line) + text
    }

    static func appending(_ tag: String, to line: String) -> String {
        var line = line
        while line.last == " " || line.last == "\t" { line.removeLast() }
        return line + " " + tag
    }

    public static func stamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.string(from: date)
    }
}

extension Outline {
    /// The lines of the note directly below an item, before any subtask. Blank lines count when more of the note follows.
    public func noteLines(of id: Int) -> Range<Int> {
        let below = Set(descendants(of: id))
        var end = id + 1
        var n = end
        while n < items.count, items[n].isBlank || (items[n].type == .note && below.contains(n)) {
            n += 1
            if !items[n - 1].isBlank { end = n }
        }
        return id + 1..<end
    }

    /// The note directly below an item, with any deeper indentation kept as tabs.
    public func note(of id: Int) -> String {
        let lines = noteLines(of: id)
        let base = lines.filter { !items[$0].isBlank }.map { items[$0].indent }.min() ?? 0
        return lines.map { items[$0].isBlank ? "" : String(repeating: "\t", count: items[$0].indent - base) + items[$0].text }
            .joined(separator: "\n")
    }

    /// The project an item is in, however deeply nested.
    public func project(containing id: Int) -> Item? { ancestors(of: id).map { items[$0] }.first { $0.type == .project } }

    public var inbox: Item? { projects.first { $0.title.caseInsensitiveCompare("Inbox") == .orderedSame } }
}

/// A task's status, read from `@done` and the tags TaskPaper users conventionally add.
public enum TaskState: CaseIterable { case open, inProgress, waiting, maybe, done, cancelled }

extension Item {
    /// The edit that brings a task to a state: the one na would make, or a general change of status. Nil when already there.
    public func edit(to new: TaskState) -> Edit? {
        switch (state, new) {
        case let (old, new) where old == new: nil
        case (.open, .inProgress): .start(self)
        case (.open, .done), (.inProgress, .done): .finish(self)
        case (.inProgress, .open): .pause(self)
        case (.done, .open): .reopen(self)
        default: .status(self, new)
        }
    }

    /// The text without its marker or any tags.
    public var words: String {
        var s = text
        for tag in tags.reversed() { s.removeSubrange(tag.range) }
        s = s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if type == .task { s = s.hasPrefix("- ") ? String(s.dropFirst(2)) : s == "-" ? "" : s }
        if type == .project, s.hasSuffix(":") { s.removeLast() }
        return s
    }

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
