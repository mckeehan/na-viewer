import Foundation

public enum ItemType: String { case project, task, note }

public struct Tag: Equatable {
    public let name: String
    public let value: String?
    /// Range of the whole tag, including `@` and any `(value)`, within the item's `text`.
    public let range: Range<String.Index>
}

public struct Item: Identifiable {
    /// Zero-based line number, the same number `na next` prints.
    public let id: Int
    public let type: ItemType
    /// The line without its indentation.
    public let text: String
    public let indent: Int
    public let tags: [Tag]
    public internal(set) var parent: Int?
    public internal(set) var children: [Int] = []

    public var isBlank: Bool { text.isEmpty }

    public func tag(_ name: String) -> Tag? { tags.first { $0.name == name } }

    /// Project name, task text or note text without the `- ` / `:` markers and trailing tags.
    public let title: String

    init(id: Int, type: ItemType, text: String, indent: Int, tags: [Tag]) {
        (self.id, self.type, self.text, self.indent, self.tags) = (id, type, text, indent, tags)
        title = switch type {
        case .project: TagParser.withoutTrailingTags(text, tags).dropLast().trimmingCharacters(in: .whitespaces)
        case .task: text.dropFirst(2).trimmingCharacters(in: .whitespaces)
        case .note: text.trimmingCharacters(in: .whitespaces)
        }
    }
}

public struct SavedSearch: Identifiable, Equatable {
    public let id: Int
    public let title: String
    public let query: String
}

public struct Outline {
    public private(set) var items: [Item] = []
    public private(set) var roots: [Int] = []
    /// The line that keeps each project's reviews and status, for those that have one.
    private(set) var records: [Int: Int] = [:]

    public init(_ source: String) {
        var stack: [Int] = []
        var lastRootProject: Int?
        // na leaves items it adds or archives unindented below their project.
        var unindented = Set<Int>()

        let normalized = source.replacingOccurrences(of: "\r\n", with: "\n")
        var lines = normalized.split(separator: "\n", omittingEmptySubsequences: false)
        if lines.last?.isEmpty == true { lines.removeLast() }

        for (n, line) in lines.enumerated() {
            let (indent, body) = Self.splitIndent(line)
            let text = body.trimmingCharacters(in: .whitespaces)
            let tags = TagParser.parse(text)
            let type = Self.type(of: text, tags: tags)
            var item = Item(id: n, type: type, text: text, indent: indent, tags: tags)

            if text.isEmpty {
                items.append(item)
                roots.append(n)
                continue
            }
            while let top = stack.last,
                  items[top].indent >= indent || (type == .project && unindented.contains(top)) {
                stack.removeLast()
            }
            if let top = stack.last {
                item.parent = top
            } else if type == .project, indent > 0, let p = lastRootProject {
                item.parent = p
                stack.append(p)
            } else if type != .project, indent == 0, let p = lastRootProject {
                item.parent = p
                unindented.insert(n)
                stack.append(p)
            }
            if type == .project && item.parent == nil { lastRootProject = n }
            items.append(item)
            if let p = item.parent { items[p].children.append(n) } else { roots.append(n) }
            stack.append(n)
        }
        let kept = reviewLines
        if !kept.isEmpty { for project in projects { records[project.id] = kept[naPath(of: project.id)]?.id } }
    }

    public func ancestors(of id: Int) -> [Int] {
        var result: [Int] = []
        var p = items[id].parent
        while let q = p { result.append(q); p = items[q].parent }
        return result
    }

    /// Descendants in document order.
    public func descendants(of id: Int) -> [Int] {
        items[id].children.flatMap { [$0] + descendants(of: $0) }
    }

    public var projects: [Item] { items.filter { $0.type == .project } }

    /// Every `Title @search(query)` line, which is how both na and TaskPaper store searches.
    public var savedSearches: [SavedSearch] {
        items.compactMap { item in
            guard let tag = item.tag("search"), let query = tag.value else { return nil }
            var title = String(item.text[..<tag.range.lowerBound]).trimmingCharacters(in: .whitespaces)
            if title.hasPrefix("- ") { title.removeFirst(2) }
            return SavedSearch(id: item.id, title: title.isEmpty ? query : title, query: query)
        }
    }

    /// Tags that only keep records: searches and project reviews.
    public static let recordTags: Set = ["search", "review", "reviewed", "onhold", "deferuntil"]

    /// Tag names with the number of items using each, `recordTags` excluded.
    public var tagCounts: [(name: String, count: Int)] { tagCounts() }

    public func tagCounts(without hidden: Set<Int> = []) -> [(name: String, count: Int)] {
        var counts: [String: Int] = [:]
        for item in items where !hidden.contains(item.id) { for name in Set(item.tags.map(\.name)) where !Self.recordTags.contains(name) { counts[name, default: 0] += 1 } }
        return counts.map { ($0.key, $0.value) }.sorted { $0.0.localizedStandardCompare($1.0) == .orderedAscending }
    }

    private static func splitIndent(_ line: Substring) -> (Int, Substring) {
        var columns = 0
        var i = line.startIndex
        while i < line.endIndex {
            if line[i] == "\t" { columns = (columns / 4 + 1) * 4 }
            else if line[i] == " " { columns += 1 }
            else { break }
            i = line.index(after: i)
        }
        return (columns / 4, line[i...])
    }

    private static func type(of text: String, tags: [Tag]) -> ItemType {
        if text.hasPrefix("- ") || text == "-" { return .task }
        return TagParser.withoutTrailingTags(text, tags).hasSuffix(":") ? .project : .note
    }
}

enum TagParser {
    static func parse(_ text: String) -> [Tag] {
        var tags: [Tag] = []
        var i = text.startIndex
        var boundary = true
        while i < text.endIndex {
            guard text[i] == "@", boundary else {
                boundary = text[i].isWhitespace
                i = text.index(after: i)
                continue
            }
            let nameStart = text.index(after: i)
            var end = nameStart
            while end < text.endIndex, isNameCharacter(text[end]) { end = text.index(after: end) }
            guard end > nameStart else { boundary = false; i = nameStart; continue }
            let name = String(text[nameStart..<end])
            var value: String?
            if end < text.endIndex, text[end] == "(", let close = closingParen(text, from: end) {
                value = String(text[text.index(after: end)..<close])
                    .replacingOccurrences(of: "\\(", with: "(")
                    .replacingOccurrences(of: "\\)", with: ")")
                end = text.index(after: close)
            }
            // `@types/node` or `@name,` is prose, not a tag.
            if end == text.endIndex || text[end].isWhitespace {
                tags.append(Tag(name: name, value: value, range: i..<end))
            }
            i = end
            boundary = false
        }
        return tags
    }

    static func withoutTrailingTags(_ text: String, _ tags: [Tag]) -> String {
        var s = text[...]
        for tag in tags.reversed() {
            guard tag.range.upperBound == s.endIndex else { break }
            s = s[..<tag.range.lowerBound]
            while s.last?.isWhitespace == true { s.removeLast() }
        }
        return String(s)
    }

    private static func isNameCharacter(_ c: Character) -> Bool {
        c.isLetter || c.isNumber || c == "-" || c == "_" || c == "."
    }

    /// Finds the paren that balances the one at `open`, so `@search(a and (b or c))` stays whole.
    private static func closingParen(_ s: String, from open: String.Index) -> String.Index? {
        var depth = 0
        var i = open
        while i < s.endIndex {
            switch s[i] {
            case "\\":
                i = s.index(after: i)
                if i == s.endIndex { return nil }
            case "(": depth += 1
            case ")":
                depth -= 1
                if depth == 0 { return i }
            default: break
            }
            i = s.index(after: i)
        }
        return nil
    }
}
