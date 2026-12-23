import Foundation

/// A search saved by na: a file holding one command, such as `na next report --depth 3`.
/// na hands the command to the shell. Here it is only read, and turned into a query that finds the same items.
public struct NaSearch: Equatable, Sendable {
    /// The file's name, which `na saved run` takes.
    public let name: String
    public let command: String
    /// Nil when the search uses something that can't be translated.
    public let query: String?
    public let problem: String?

    public init(name: String, command: String) {
        self.name = name
        self.command = command.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let query = try Self.query(self.command)
            _ = try Query(query)
            (self.query, problem) = (query, nil)
        } catch {
            (query, problem) = (nil, error.localizedDescription)
        }
    }

    /// `one_two` as “One two”.
    public var title: String {
        let words = name.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    // MARK: Translation

    /// Options that only change where na looks or how it prints.
    private static let ignored: Set<String> = [
        "--all", "--hidden", "--no-color", "--color", "--include_ext", "--pager", "--no-pager", "--recurse", "-r", "--debug",
        "--notes", "--no-notes", "--no-file", "--nest", "--omnifocus", "--times", "--human", "--search-notes",
    ]
    private static let ignoredWithValue: Set<String> = ["-d", "--depth", "--output", "--input", "--divider", "--plugin", "--save"]
    private static let short = ["-t": "--tag", "--proj": "--project", "-p": "--priority", "--prio": "--priority", "--find": "--search", "--grep": "--search"]

    private static func query(_ command: String) throws -> String {
        var words = try shellWords(command)[...]
        guard words.popFirst().map({ ($0 as NSString).lastPathComponent }) == "na", words.popFirst() == "next" else {
            throw QueryError(message: "Only searches that run “na next” can be shown.")
        }
        var filter: String?
        var tag = "na", project: String?
        var tagged: [String] = [], priorities: [String] = [], terms: [String] = []
        var done = false, notes = true, regex = false, exact = false

        while let word = words.popFirst() {
            var option = word, inline: String?
            if word.hasPrefix("--"), let equals = word.firstIndex(of: "=") { (option, inline) = (String(word[..<equals]), String(word[word.index(after: equals)...])) }
            option = short[option] ?? option
            func value() throws -> String {
                if let inline { return inline }
                guard let next = words.popFirst() else { throw QueryError(message: "\(option) has no value.") }
                return next
            }
            /// These take every word up to the next option.
            func values() -> [String] {
                if let inline { return [inline] }
                var result: [String] = []
                while let next = words.first, !next.hasPrefix("-") { result.append(next); words.removeFirst() }
                return result
            }
            switch option {
            case "--tag": tag = try value()
            case "--project": project = try value()
            case "--tagged": tagged += values()
            case "--priority": priorities += values()
            case "--search": terms += values()
            case "--done": done = true
            case "--regex": regex = true
            case "--exact": exact = true
            case "--no-search-notes": notes = false
            case _ where ignored.contains(option): break
            case _ where ignoredWithValue.contains(option): _ = try value()
            case _ where option.hasPrefix("-") && option.count > 1: throw QueryError(message: "\(option) can’t be shown here.")
            default:
                guard filter == nil else { throw QueryError(message: "na accepts only one filter, so “\(word)” would need to be inside quotes with it.") }
                filter = word
            }
        }

        var parts = ["@type = task"]
        // A filter replaces @na and these options; na ignores them when there is one.
        if let filter, !filter.trimmingCharacters(in: .whitespaces).isEmpty {
            parts += try conditions(filter)
        } else {
            parts.append(try exists(tag))
            if let project { parts.append("project contains \(quoted(project))") }
            parts += try tagged.map { try condition($0) }
            parts += try priorities.map { p in try condition("priority" + (p.first.map { "<>=!".contains($0) } == true ? p : "=" + p)) }
            if done || project != nil || !tagged.isEmpty || !priorities.isEmpty { parts.append("not project = \"Archive\"") }
        }
        if !done {
            parts.append("not @done")
            // Unlike na, which lists cancelled items as open.
            if !command.lowercased().contains("cancel") { parts.append("not @cancelled and not @canceled") }
        }
        var query = parts.joined(separator: " and ")
        for term in regex || exact ? terms : terms.flatMap({ $0.split(whereSeparator: \.isWhitespace).map(String.init) }) {
            let test = "\(regex ? "matches" : "contains") \(quoted(term))"
            query += notes ? " intersect (@text \(test) union note @text \(test)/..)" : " intersect @text \(test)"
        }
        return query
    }

    /// Every word has to be somewhere in the line. Words starting with @ have to be its tags.
    private static func conditions(_ filter: String) throws -> [String] {
        let filter = filter.trimmingCharacters(in: .whitespaces)
        if filter.hasPrefix("@search("), filter.hasSuffix(")") {
            let inner = String(filter.dropFirst(8).dropLast())
            _ = try Query(inner)
            guard !inner.contains("union"), !inner.contains("intersect"), !inner.contains("except"), !inner.contains("/") else {
                throw QueryError(message: "Paths and set operations inside @search( ) can’t be shown here.")
            }
            return ["(\(inner))"]
        }
        return try filter.split(whereSeparator: \.isWhitespace).map(String.init).map { word in
            guard word.hasPrefix("@"), word.count > 1 else { return "@text contains \(quoted(word))" }
            guard isTagName(word.dropFirst()) else {
                throw QueryError(message: "na finds nothing for “\(word)” as a filter. Use --tagged \"\(word.dropFirst())\" instead.")
            }
            // na ignores capitals in tag names here.
            return word == word.lowercased() ? word : "(\(word) or \(word.lowercased()))"
        }
    }

    private static let expression = try! NSRegularExpression(pattern: #"^@?([\w.-]+?)\s*(?:(<=|>=|!=|=|<|>)\s*(.+)|\((.*)\))?$"#)

    /// `priority>2`, `due<=2027-01-01`, `waiting(Ann)` or only a name.
    private static func condition(_ text: String) throws -> String {
        let ns = text as NSString
        guard let m = expression.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else {
            throw QueryError(message: "“\(text)” can’t be read as a tag.")
        }
        func group(_ i: Int) -> String? { m.range(at: i).location == NSNotFound ? nil : ns.substring(with: m.range(at: i)) }
        let name = try exists(group(1)!)
        if let value = group(4) { return "\(name) = \(quoted(value))" }
        guard let relation = group(2), let value = group(3) else { return name }
        // Items without the tag count as different.
        return relation == "!=" ? "not \(name) = \(quoted(value))" : "\(name) \(relation) \(quoted(value))"
    }

    private static func exists(_ tag: String) throws -> String {
        let name = tag.hasPrefix("@") ? String(tag.dropFirst()) : tag
        guard isTagName(name[...]) else { throw QueryError(message: "“\(tag)” isn’t a tag name.") }
        return "@" + name
    }

    private static func isTagName(_ s: Substring) -> Bool { !s.isEmpty && s.allSatisfy { $0.isLetter || $0.isNumber || "_-.".contains($0) } }

    private static func quoted(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// The rest of `$(date -v+1d +%F)`. na compares dates as text, so a search for what is due has to work out the day this way.
    /// It is read as `today +1 days`, which stays right when the day changes.
    private static let dayFromToday = #/\(date(?:\s+-v([+-]\d{1,4})d)?\s+\+(?:%F|%Y-%m-%d)\)/#

    /// Splits a command the way the shell does, refusing anything that would do more than pass words to na.
    static func shellWords(_ command: String) throws -> [String] {
        var words: [String] = [], word: String?
        var quote: Character?
        var rest = command[...]
        while let c = rest.popFirst() {
            if quote == "'" {
                if c == "'" { quote = nil } else { word?.append(c) }
            } else if c == "\\" {
                guard let next = rest.popFirst() else { throw QueryError(message: "The command ends with a backslash.") }
                if quote == "\"", !"\"\\$`".contains(next) { word = (word ?? "") + "\\" }
                word = (word ?? "") + String(next)
            } else if c == "$", let day = rest.prefixMatch(of: dayFromToday) {
                rest = rest[day.range.upperBound...]
                word = (word ?? "") + (day.1.map { "today \($0.first!)\($0.dropFirst()) days" } ?? "today")
            } else if c == "$" || c == "`" {
                throw QueryError(message: "Shell variables and commands can’t be shown here.")
            } else if quote == "\"" {
                if c == "\"" { quote = nil } else { word?.append(c) }
            } else if c == "'" || c == "\"" {
                quote = c
                word = word ?? ""
            } else if ";|&<>()\n".contains(c) {
                throw QueryError(message: "Only a single na command can be shown.")
            } else if c.isWhitespace {
                if let done = word { words.append(done); word = nil }
            } else {
                word = (word ?? "") + String(c)
            }
        }
        guard quote == nil else { throw QueryError(message: "A quotation mark is never closed.") }
        if let word { words.append(word) }
        return words
    }
}
