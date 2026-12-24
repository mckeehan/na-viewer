import Foundation
import TaskPaperKit

/// Brings a todo file in line with what Jira lists.
///
/// An imported item is a task with a `@jira(status)` tag whose text starts with its key. Nothing else in the file is touched,
/// nor is anything in Archive.
public struct Importer {
    public enum Change: Equatable {
        case added(String), reopened(String), updated(String), finished(String)
        /// Finished here while `doing` may still be timing it.
        case stillTimed(String)
    }

    let config: Config
    public init(_ config: Config) { self.config = config }

    public func apply(_ issues: [Issue], to source: String, now: Date = Date()) throws -> (text: String, changes: [Change]) {
        var text = source
        var changes: [Change] = []
        func edit(_ edit: Edit) throws { text = try edit.apply(to: text, now: now) }

        var listed = Set<String>()
        for issue in issues where listed.insert(issue.key).inserted {
            let title = Self.title(issue)
            guard let found = Self.find(issue.key, in: text) else {
                try add(issue, title, to: &text, now: now)
                changes.append(.added(title))
                continue
            }
            // Cancelling an item here is how to keep it off the list while Jira still has it.
            guard found.state != .cancelled else { continue }
            let before = text
            if found.isDone { try edit(.reopen(found)) }
            if let item = Self.find(issue.key, in: text), item.words != title { try edit(.rename(item, title)) }
            // Only a new status changes tags, so those added or removed by hand stay that way.
            if let item = Self.find(issue.key, in: text), let old = item.tag("jira")?.value, old != issue.status {
                try edit(.tag(item, "jira", value: issue.status))
                let new = statusTags(issue.status)
                for (name, _) in statusTags(old) where !new.contains(where: { $0.name == name }) {
                    if let item = Self.find(issue.key, in: text), item.tag(name) != nil { try edit(.untag(item, name)) }
                }
                for (name, value) in new { if let item = Self.find(issue.key, in: text) { try edit(.tag(item, name, value: value)) } }
            }
            if text != before { changes.append(found.isDone ? .reopened(title) : .updated(title)) }
        }

        // One at a time, because finishing a repeating item adds a line.
        while let gone = Self.imported(text).first(where: { !$0.item.isDone && $0.item.state != .cancelled && !listed.contains($0.key) }) {
            try edit(.finish(gone.item))
            changes.append(.finished(gone.item.words))
            if gone.item.tag("doing") != nil { changes.append(.stillTimed(gone.item.words)) }
        }
        return (text, changes)
    }

    private func add(_ issue: Issue, _ title: String, to text: inout String, now: Date) throws {
        func project() -> Item? {
            let outline = Outline(text)
            return outline.projects.first { $0.title.caseInsensitiveCompare(config.project) == .orderedSame && !Self.isArchived($0.id, outline) }
        }
        if project() == nil { text = try Edit.addProject(config.project, in: nil).apply(to: text, now: now) }
        guard let project = project() else { throw ImportError("The project “\(config.project)” couldn’t be added") }

        var tags = config.tags.compactMap(TagInput.parse)
        for tag in statusTags(issue.status) where !tags.contains(where: { $0.name == tag.name }) { tags.append(tag) }
        tags.append(("jira", issue.status))
        let line = ([title] + tags.map { TagInput.text($0.name, $0.value) }).joined(separator: " ")
        text = try Edit.add(line, project: project, at: .end).apply(to: text, now: now)
        // Adding makes every item a next action.
        if !tags.contains(where: { $0.name == "na" }), let item = Self.find(issue.key, in: text) { text = try Edit.untag(item, "na").apply(to: text, now: now) }
        if let item = Self.find(issue.key, in: text) { text = try Edit.note(item, "\(config.site)/browse/\(issue.key)").apply(to: text, now: now) }
    }

    private func statusTags(_ status: String) -> [(name: String, value: String?)] {
        config.statusTags.first { $0.key.caseInsensitiveCompare(status) == .orderedSame }?.value.compactMap(TagInput.parse) ?? []
    }

    static func title(_ issue: Issue) -> String {
        // An “@word” in the summary would be read as a tag.
        let summary = issue.summary.replacingOccurrences(of: #"(^|[\s(])@+"#, with: "$1", options: .regularExpression)
        return "\(issue.key) \(summary)".split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func isArchived(_ id: Int, _ outline: Outline) -> Bool {
        ([id] + outline.ancestors(of: id)).contains { outline.items[$0].type == .project && outline.items[$0].title == "Archive" }
    }

    private static func imported(_ text: String) -> [(key: String, item: Item)] {
        let outline = Outline(text)
        return outline.items.compactMap { item in
            guard item.type == .task, item.tag("jira") != nil, !isArchived(item.id, outline),
                  let key = item.words.prefixMatch(of: #/[A-Z][A-Z0-9_]*-[0-9]+/#) else { return nil }
            return (String(key.output), item)
        }
    }

    private static func find(_ key: String, in text: String) -> Item? { imported(text).first { $0.key == key }?.item }
}
