import Foundation

/// What someone types to add a tag: `name`, `@name` or `name(value)`.
public enum TagInput {
    public static func isName(_ s: String) -> Bool {
        !s.isEmpty && s.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" || $0 == "." }
    }

    public static func text(_ name: String, _ value: String?) -> String {
        let value = (value ?? "").split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        if value.isEmpty { return "@\(name)" }
        return "@\(name)(" + value.replacingOccurrences(of: "(", with: "\\(").replacingOccurrences(of: ")", with: "\\)") + ")"
    }

    /// Nil when the name isn't one TaskPaper would read. The closing parenthesis is optional.
    public static func parse(_ typed: String) -> (name: String, value: String?)? {
        let (name, value) = split(typed)
        guard isName(name) else { return nil }
        var v = value
        if v?.hasSuffix(")") == true { v?.removeLast() }
        return (name, v?.isEmpty == true ? nil : v)
    }

    /// Completions for a partly typed tag, best first. After `name(` they are values already used with that tag.
    /// `known` maps each existing tag to its values, with how often each is used.
    public static func suggestions(_ typed: String, known: [String: (count: Int, values: [String: Int])], excluding: Set<String>, limit: Int = 6) -> [String] {
        let (name, value) = split(typed)
        func rank(_ choices: [(String, Int)], _ part: String) -> [String] {
            let part = part.lowercased()
            return choices.compactMap { c -> (String, Int, Int)? in
                let s = c.0.lowercased()
                return s.hasPrefix(part) ? (c.0, 0, c.1) : s.contains(part) ? (c.0, 1, c.1) : nil
            }
            .sorted { ($0.1, -$0.2, $0.0) < ($1.1, -$1.2, $1.0) }.prefix(limit).map(\.0)
        }
        if let value {
            guard !value.hasSuffix(")"), let tag = known[name] else { return [] }
            return rank(tag.values.map { ($0.key, $0.value) }, value).map { "\(name)(\($0))" }
        }
        guard !name.isEmpty else { return [] }
        return rank(known.filter { !excluding.contains($0.key) }.map { ($0.key, $0.value.count) }, name)
    }

    private static func split(_ typed: String) -> (name: String, value: String?) {
        var s = typed.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("@") { s.removeFirst() }
        guard let open = s.firstIndex(of: "(") else { return (s, nil) }
        return (String(s[..<open]), String(s[s.index(after: open)...]))
    }
}

/// Remembers an item across edits, which shift lines and change text.
public struct ItemRef: Equatable {
    public private(set) var line: Int
    private var text: String
    private var words: String
    private var count: Int

    public init(_ item: Item, in outline: Outline) {
        (line, text, words, count) = (item.id, item.text, item.words, outline.items.count)
    }

    /// The same line, else the nearest one with the same text, else whatever that line was edited into.
    public func find(in outline: Outline) -> Item? {
        let items = outline.items
        if items.indices.contains(line), items[line].text == text { return items[line] }
        if let moved = items.filter({ $0.text == text }).min(by: { abs($0.id - line) < abs($1.id - line) }) { return moved }
        // Finishing a repeating item changes its tags and adds lines below it.
        if items.indices.contains(line), !words.isEmpty, items[line].words == words { return items[line] }
        guard items.count == count, items.indices.contains(line), !items[line].isBlank else { return nil }
        return items[line]
    }
}
