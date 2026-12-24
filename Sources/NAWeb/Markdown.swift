import Foundation
import TaskPaperKit

/// A list of actions as Markdown: a checklist, under headings or as a list of contexts.
///
/// The marks are `[ ]`, `[/]` for flagged or started, `[?]` for waiting, `[x]` for done and `[-]` for cancelled.
public struct MarkdownList {
    public enum Grouping: String {
        /// Under headings by file, then project.
        case project
        /// In a nested list by context: the first tag that says where or how, such as `@office`. The rest go under Other.
        /// Each has what is due first at the top, then the others by name.
        case tag
    }

    public struct File {
        let name: String, outline: Outline, found: [Int]
        public init(name: String, outline: Outline, found: [Int]) { (self.name, self.outline, self.found) = (name, outline, found) }
    }

    private let files: [File], now: Date
    /// Where Jira items of a project are, such as `GD` at `https://example.atlassian.net/browse/`, learned from the links in the files.
    private var jira: [String: String] = [:]

    public init(_ files: [File], now: Date = Date()) {
        (self.files, self.now) = (files, now)
        for file in files {
            for item in file.outline.items where item.text.contains("/browse/") {
                for match in item.text.matches(of: #/(https?://[^\s<>()]+/browse/)([A-Z][A-Z0-9_]*)-[0-9]+/#) { jira[String(match.2)] = String(match.1) }
            }
        }
    }

    public func text(title: String, empty: String, by grouping: Grouping) -> String {
        var parts = ["# " + title]
        switch grouping {
        case .project:
            for file in files where !file.found.isEmpty {
                parts.append("## " + escape(file.name))
                var order: [String] = [], groups: [String: [Int]] = [:]
                for id in file.found {
                    let project = heading(of: id, in: file)
                    if groups[project] == nil { order.append(project) }
                    groups[project, default: []].append(id)
                }
                // What is in the Inbox, or in no project, goes right below the file's name.
                for project in order.filter(\.isEmpty) + order.filter({ !$0.isEmpty }) {
                    if !project.isEmpty { parts.append("### " + escape(project)) }
                    parts.append(lines(groups[project]!, in: file))
                }
            }
        case .tag:
            return byTag(empty: empty)
        }
        if parts.count == 1 { parts.append(empty) }
        return parts.joined(separator: "\n\n") + "\n"
    }

    private func byTag(empty: String) -> String {
        var order: [String] = [], groups: [String: [Item]] = [:]
        for file in files {
            for item in file.found.map({ file.outline.items[$0] }) {
                let tag = Self.context(item)
                if groups[tag] == nil { order.append(tag) }
                groups[tag, default: []].append(item)
            }
        }
        let parts = (order.filter { !$0.isEmpty } + order.filter(\.isEmpty)).map { tag -> String in
            let items = groups[tag]!.sorted { a, b in
                let (x, y) = (a.due?.date ?? .distantFuture, b.due?.date ?? .distantFuture)
                return x == y ? a.words.localizedStandardCompare(b.words) == .orderedAscending : x < y
            }
            let name = tag.isEmpty ? "Other" : tag.prefix(1).uppercased() + tag.dropFirst()
            let lines = items.map { item -> String in
                let due = item.due.map { " due:" + TagDate($0.date, hasTime: false).text } ?? ""
                return "    - [\(Self.mark(item))] \(words(item.words))\(due)"
            }
            return "- \(name)\n" + lines.joined(separator: "\n")
        }
        return (parts.isEmpty ? empty : parts.joined(separator: "\n\n")) + "\n"
    }

    private func heading(of id: Int, in file: File) -> String {
        var names = Array(file.outline.ancestors(of: id).map { file.outline.items[$0] }.filter { $0.type == .project }.map(\.words).reversed())
        // na starts a file with a project named after it.
        if names.first == file.name { names.removeFirst() }
        return names == ["Inbox"] ? "" : names.joined(separator: " › ")
    }

    private static func context(_ item: Item) -> String {
        let marks: Set = ["na", "flagged", "today", "started", "doing", "done", "waiting", "hold", "blocked", "maybe", "someday", "cancelled", "canceled"]
        return item.tags.first { $0.value == nil && !marks.contains($0.name) }?.name ?? ""
    }

    private func lines(_ ids: [Int], in file: File) -> String {
        let group = Set(ids)
        return ids.map { id in
            let item = file.outline.items[id]
            let depth = file.outline.ancestors(of: id).count(where: group.contains)
            var line = String(repeating: "    ", count: depth) + "- [\(Self.mark(item))] " + words(item.words)
            if let due = item.due, item.state != .done, item.state != .cancelled { line += due.isPast(now) ? " **(due \(due.text))**" : " (due \(due.text))" }
            return line
        }.joined(separator: "\n")
    }

    private static func mark(_ item: Item) -> String {
        switch item.state {
        case .done: "x"
        case .cancelled: "-"
        case .waiting: "?"
        case .inProgress: "/"
        case .open, .maybe: item.isFlagged ? "/" : " "
        }
    }

    /// The text with its addresses and Jira keys as links.
    private func words(_ text: String) -> String {
        var result = "", rest = text[...]
        while let match = rest.firstMatch(of: #/https?://[^\s<>]+|\b([A-Z][A-Z0-9_]*)-[0-9]+\b/#) {
            result += escape(String(rest[..<match.range.lowerBound]))
            if let project = match.1 {
                result += jira[String(project)].map { "[\(match.0)](\($0)\(match.0))" } ?? String(match.0)
            } else {
                result += "<\(match.0)>"
            }
            rest = rest[match.range.upperBound...]
        }
        return result + escape(String(rest))
    }

    /// Escapes only what would be read as formatting, so that the text stays easy to read as it is.
    private func escape(_ text: String) -> String {
        text.replacing(#/[*`]|<(?=[A-Za-z\/!?])|\](?=[(\[])/#) { "\\" + $0.0 }
            .replacing(#/(^|[^A-Za-z0-9])_|_(?=$|[^A-Za-z0-9])/#) { ($0.1 ?? "") + "\\_" }
    }
}
