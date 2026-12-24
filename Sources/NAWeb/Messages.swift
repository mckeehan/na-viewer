import Foundation
import TaskPaperKit

/// An item as the web API gives it. `file`, `line` and `text` together name it when changing it.
public struct WebItem: Encodable, Equatable {
    public struct Tag: Encodable, Equatable { let name: String, value: String? }
    public struct When: Encodable, Equatable {
        let text: String, label: String, isPast: Bool

        init(_ date: TagDate, _ now: Date) { (text, label, isPast) = (date.text, date.relative(to: now), date.isPast(now)) }
    }

    let file: String, line: Int, text: String, type: String
    let title: String, state: String, note: String
    /// The projects it is in, from the root down, as na writes them: `Home:Garden`.
    let project: String
    /// How many tasks it is below.
    let depth: Int
    let due: When?, deferred: When?
    let priority: String?
    let isFlagged: Bool, isToday: Bool, isNext: Bool
    /// Put off until later, by its own date or by its project.
    let isWaiting: Bool
    /// The tags not told in another field.
    let tags: [Tag]

    public init(_ item: Item, in outline: Outline, file: String, now: Date = Date()) {
        let around = outline.ancestors(of: item.id)
        (self.file, line, text, type) = (file, item.id, item.text, item.type.rawValue)
        (title, state, note) = (item.words, item.state.webName, outline.note(of: item.id))
        project = around.first { outline.items[$0].type == .project }.map(outline.naPath) ?? ""
        depth = around.prefix { outline.items[$0].type != .project }.count { outline.items[$0].type == .task }
        (due, deferred) = (item.due.map { When($0, now) }, item.deferred.map { When($0, now) })
        priority = item.priority
        (isFlagged, isToday, isNext) = (item.isFlagged, item.isToday, item.tag("na") != nil)
        isWaiting = outline.isDeferred(item.id, now: now)
        let told: Set = ["due", "defer", "priority", "flagged", "today", "na", "done", "started", "doing", "cancelled", "canceled"]
        tags = item.tags.filter { !told.contains($0.name) }.map { Tag(name: $0.name, value: $0.value) }
    }
}

extension TaskState {
    public var webName: String {
        switch self {
        case .open: "open"
        case .inProgress: "started"
        case .waiting: "waiting"
        case .maybe: "maybe"
        case .done: "done"
        case .cancelled: "cancelled"
        }
    }

    public init?(webName: String) {
        guard let state = Self.allCases.first(where: { $0.webName == webName }) else { return nil }
        self = state
    }
}

/// A new item: its words, and optionally the project it goes in, a date and marks.
public struct WebAddition: Decodable {
    /// Where captured actions go when missing.
    public let file: String?
    let text: String
    /// As in `Home:Garden`. The Inbox when missing.
    let project: String?
    let due: String?
    let isToday: Bool?, isFlagged: Bool?
    /// Made up by the device, the same each time it sends this addition, so that it is only made once.
    public let id: String?

    public init(file: String, text: String, project: String?, due: String?, isToday: Bool, isFlagged: Bool) {
        (self.file, self.text, self.project, self.due, self.isToday, self.isFlagged, id) = (file, text, project, due, isToday, isFlagged, nil)
    }

    public func edit(in outline: Outline, at position: Edit.Position = .end, now: Date = Date()) throws -> Edit {
        guard !text.allSatisfy(\.isWhitespace) else { throw EditError("Type something to add.") }
        var text = text
        if let due, !due.isEmpty { text += " " + TagInput.text("due", try WebChange.date(due, now)) }
        if isToday == true { text += " @today" }
        if isFlagged == true { text += " @flagged" }
        return .add(text, project: try project.flatMap { $0.isEmpty ? nil : try WebChange.project($0, in: outline) }, at: position)
    }
}

/// One change to an item. Exactly one of the fields after `text` says what to change.
public struct WebChange: Decodable {
    public let file: String
    let line: Int, text: String

    let title: String?, note: String?, state: String?
    /// Dates in any form the searches accept. Empty removes them.
    let due: String?, `defer`: String?
    let priority: String?
    let isFlagged: Bool?, isToday: Bool?, isNext: Bool?
    /// The project to move it to.
    let project: String?
    let subtask: String?

    /// The item as it was seen. When it has moved it is still found, but not once its text is different, or is there twice.
    public func item(in outline: Outline) throws -> Item {
        let items = outline.items
        if items.indices.contains(line), items[line].text == text, items[line].type != .note { return items[line] }
        let same = items.filter { $0.text == text && $0.type != .note }
        guard same.count == 1 else { throw HTTPResponse.problem(409, "That item has changed on the Mac, so nothing was saved. Here is how it is now.") }
        return same[0]
    }

    /// Nil when it is that way already.
    public func edit(in outline: Outline, now: Date = Date()) throws -> Edit? {
        let item = try item(in: outline)
        func set(_ name: String, _ value: String?) -> Edit? {
            if let value { return item.tag(name).map { $0.value ?? "" } == value ? nil : .tag(item, name, value: value) }
            return item.tag(name) == nil ? nil : .untag(item, name)
        }
        var edits: [Edit?] = []
        if let title { edits.append(title == item.words ? nil : .rename(item, title)) }
        if let note { edits.append(note == outline.note(of: item.id) ? nil : .note(item, note)) }
        if let state {
            guard let state = TaskState(webName: state), item.type == .task else { throw EditError("That isn’t a status a task can have.") }
            edits.append(item.edit(to: state))
        }
        if let due { edits.append(set("due", due.isEmpty ? nil : try Self.date(due, now))) }
        if let until = self.defer { edits.append(set("defer", until.isEmpty ? nil : try Self.date(until, now))) }
        if let priority {
            guard ["", "1", "2", "3", "4", "5"].contains(priority) else { throw EditError("A priority is a number from 1 to 5.") }
            edits.append(set("priority", priority.isEmpty ? nil : priority))
        }
        for (name, isOn) in [("flagged", isFlagged), ("today", isToday), ("na", isNext)] {
            if let isOn { edits.append(set(name, isOn ? item.tag(name)?.value ?? "" : nil)) }
        }
        if let project { edits.append(.move(item, to: try Self.project(project, in: outline))) }
        if let subtask { edits.append(.addSubtask(subtask, to: item)) }
        guard edits.count == 1 else { throw HTTPResponse.problem(400, "Make one change at a time.") }
        return edits[0]
    }

    static func date(_ typed: String, _ now: Date) throws -> String {
        guard let date = TagDate.upcoming(typed, now: now) else { throw EditError("“\(typed)” isn’t a date. Try 2026-12-30, tomorrow, or today +3 days.") }
        return date.text
    }

    static func project(_ path: String, in outline: Outline) throws -> Item {
        guard let project = outline.projects.first(where: { outline.naPath(of: $0.id) == path && !outline.isRecord($0.id) }) else { throw EditError("The project \(path) is no longer there.") }
        return project
    }
}

/// The additions made lately, by id. A device that never got the answer sends them again.
public struct Additions: Codable, Equatable {
    private var ids: [String] = []
    static let limit = 500

    public init() {}

    public func has(_ id: String) -> Bool { ids.contains(id) }

    public mutating func add(_ id: String) { ids = (ids + [id]).suffix(Self.limit) }
}
