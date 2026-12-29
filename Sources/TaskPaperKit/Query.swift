import Foundation

public struct QueryError: Error, Equatable, LocalizedError {
    public let message: String
    public var errorDescription: String? { message }
}

/// A TaskPaper 3 search: predicates, `/` paths, axes, slices and set operations.
///
/// `@deferred` finds items put off until later, see `Outline.isDeferred`, and `@onhold` those in a project on hold.
///
/// Three intentional differences from TaskPaper, so filters written for na give useful results:
/// - `project = "X"` (`project` followed by a relation) matches everything inside project X.
/// - `<`, `>`, `=` compare as numbers when both sides are numbers, so `@priority > 3` finds 10.
/// - They compare as dates when both sides are dates, so `@due < today` works without `[d]`.
public struct Query {
    private let root: SetNode

    public init(_ source: String) throws {
        var parser = QueryParser(source)
        root = try parser.parse()
    }

    /// Matching item ids in document order. Blank lines never match.
    public func evaluate(_ outline: Outline, now: Date = Date()) -> [Int] {
        Evaluator(outline: outline, dates: DateParser(now: now)).run(root).filter { !outline.items[$0].isBlank }
    }
}

// MARK: - Syntax tree

indirect enum SetNode {
    enum Operation { case union, intersect, except }
    case path([Step])
    case combine(Operation, SetNode, SetNode)
    case slice(SetNode, Slice)
}

struct Step { var axis: Axis; var predicate: Predicate; var slice: Slice? }

enum Slice { case index(Int), range(Int?, Int?) }

enum Axis: String {
    case child, descendant, parent, ancestor
    case selfAxis = "self"
    case descendantOrSelf = "descendant-or-self"
    case ancestorOrSelf = "ancestor-or-self"
    case following, preceding
    case followingSibling = "following-sibling"
    case precedingSibling = "preceding-sibling"
}

indirect enum Predicate {
    case any
    case type(ItemType)
    case and(Predicate, Predicate), or(Predicate, Predicate), not(Predicate)
    case exists(String)
    case compare(Comparison)
    case inProject(Comparison)
}

struct Comparison {
    enum Relation: String { case eq = "=", ne = "!=", lt = "<", le = "<=", gt = ">", ge = ">=", contains, beginswith, endswith, matches }
    var attribute = "text"
    var relation = Relation.contains
    var caseSensitive = false, numeric = false, date = false, list = false
    var value: String
}

// MARK: - Lexer and parser

enum Token: Equatable {
    case word(String), quoted(String), attribute(String), relation(String), axis(String), slashes(Int)
    case modifiers(String), open, close, slice(String), star, parentStep
}

struct QueryParser {
    private var tokens: [Token] = []
    private var position = 0
    private var lexError: QueryError?

    init(_ source: String) {
        do { tokens = try Self.lex(source) } catch { lexError = error as? QueryError }
    }

    mutating func parse() throws -> SetNode {
        if let lexError { throw lexError }
        guard !tokens.isEmpty else { throw QueryError(message: "Empty search") }
        let node = try setExpression()
        if let extra = peek { throw QueryError(message: "Unexpected \(Self.describe(extra))") }
        return node
    }

    static func lex(_ source: String) throws -> [Token] {
        var tokens: [Token] = []
        let c = Array(source)
        var i = 0
        func isWord(_ ch: Character) -> Bool { !ch.isWhitespace && !"()[]/\"=<>".contains(ch) }
        while i < c.count {
            let ch = c[i]
            if ch.isWhitespace { i += 1; continue }
            switch ch {
            case "(": tokens.append(.open); i += 1
            case ")": tokens.append(.close); i += 1
            case "/":
                var n = 0
                while i < c.count, c[i] == "/" { n += 1; i += 1 }
                guard n <= 3 else { throw QueryError(message: "Too many slashes") }
                tokens.append(.slashes(n))
            case "\"":
                var s = ""
                i += 1
                while i < c.count, c[i] != "\"" {
                    if c[i] == "\\", i + 1 < c.count, c[i + 1] == "\"" || c[i + 1] == "\\" { i += 1 }
                    s.append(c[i]); i += 1
                }
                guard i < c.count else { throw QueryError(message: "Missing closing quote") }
                i += 1
                tokens.append(.quoted(s))
            case "[":
                guard let end = c[i...].firstIndex(of: "]") else { throw QueryError(message: "Missing ]") }
                let body = String(c[(i + 1)..<end])
                if case .relation = tokens.last { tokens.append(.modifiers(body)) } else { tokens.append(.slice(body)) }
                i = end + 1
            case "]": throw QueryError(message: "Unexpected ]")
            case "=": tokens.append(.relation("=")); i += 1
            case "<", ">":
                let two = i + 1 < c.count && c[i + 1] == "="
                tokens.append(.relation(two ? "\(ch)=" : String(ch))); i += two ? 2 : 1
            case "!" where i + 1 < c.count && c[i + 1] == "=": tokens.append(.relation("!=")); i += 2
            default:
                var j = i
                while j < c.count, isWord(c[j]), !(c[j] == "!" && j + 1 < c.count && c[j + 1] == "=") { j += 1 }
                let word = String(c[i..<j])
                i = j
                if let r = word.range(of: "::") {
                    let name = String(word[..<r.lowerBound])
                    guard Axis(rawValue: name) != nil else { throw QueryError(message: "Unknown axis “\(name)”") }
                    tokens.append(.axis(name))
                    i -= word.distance(from: r.upperBound, to: word.endIndex)
                } else if word == "*" { tokens.append(.star) }
                else if word == ".." { tokens.append(.parentStep) }
                else if word.hasPrefix("@") {
                    guard word.count > 1 else { throw QueryError(message: "Expected a tag name after @") }
                    tokens.append(.attribute(String(word.dropFirst())))
                } else if ["contains", "beginswith", "endswith", "matches"].contains(word) { tokens.append(.relation(word)) }
                else { tokens.append(.word(word)) }
            }
        }
        return tokens
    }

    private var peek: Token? { position < tokens.count ? tokens[position] : nil }
    private mutating func accept(_ t: Token) -> Bool {
        if peek == t { position += 1; return true }
        return false
    }

    private static func describe(_ t: Token) -> String {
        switch t {
        case .word(let s), .quoted(let s), .relation(let s): return "“\(s)”"
        case .attribute(let s): return "“@\(s)”"
        case .axis(let s): return "“\(s)::”"
        case .slashes(let n): return "“\(String(repeating: "/", count: n))”"
        case .modifiers(let s), .slice(let s): return "“[\(s)]”"
        case .open: return "“(”"
        case .close: return "“)”"
        case .star: return "“*”"
        case .parentStep: return "“..”"
        }
    }

    private mutating func setExpression() throws -> SetNode {
        var left = try setOperand()
        while case .word(let w)? = peek, let op = ["union": SetNode.Operation.union, "intersect": .intersect, "except": .except][w] {
            position += 1
            left = .combine(op, left, try setOperand())
        }
        return left
    }

    private mutating func setOperand() throws -> SetNode {
        // “(” may open a predicate, `(@a or @b) and @c`, or a whole set, `(@a union @b)[0]`.
        let start = position
        do { return try path() } catch {
            let furthest = position
            position = start
            guard accept(.open), let inner = try? setExpression(), accept(.close) else { position = furthest; throw error }
            if case .slice(let s)? = peek { position += 1; return .slice(inner, try Self.slice(s)) }
            return inner
        }
    }

    private mutating func path() throws -> SetNode {
        var axis = Axis.descendant
        if case .slashes(let n)? = peek { position += 1; axis = Self.axis(n) }
        var steps = [try step(axis)]
        while case .slashes(let n)? = peek {
            position += 1
            steps.append(try step(Self.axis(n)))
        }
        switch peek {
        case nil, .close: break
        case .word(let w)? where ["union", "intersect", "except"].contains(w): break
        case let t?: throw QueryError(message: "Unexpected \(Self.describe(t))")
        }
        return .path(steps)
    }

    private static func axis(_ slashes: Int) -> Axis { slashes == 1 ? .child : slashes == 2 ? .descendant : .descendantOrSelf }

    private mutating func step(_ defaultAxis: Axis) throws -> Step {
        var axis = defaultAxis
        var predicate = Predicate.any
        if accept(.parentStep) { axis = .parent } else {
            if case .axis(let name)? = peek { position += 1; axis = Axis(rawValue: name)! }
            predicate = try or()
        }
        var result = Step(axis: axis, predicate: predicate)
        if case .slice(let s)? = peek { position += 1; result.slice = try Self.slice(s) }
        return result
    }

    private static func slice(_ s: String) throws -> Slice {
        let parts = s.split(separator: ":", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        let bad = QueryError(message: "Bad range “[\(s)]”")
        if parts.count == 1, let n = Int(parts[0]) { return .index(n) }
        guard parts.count == 2, parts.allSatisfy({ $0.isEmpty || Int($0) != nil }) else { throw bad }
        return .range(Int(parts[0]), Int(parts[1]))
    }

    private mutating func or() throws -> Predicate {
        var left = try and()
        while accept(.word("or")) { left = .or(left, try and()) }
        return left
    }

    private mutating func and() throws -> Predicate {
        var left = try not()
        while accept(.word("and")) { left = .and(left, try not()) }
        return left
    }

    private mutating func not() throws -> Predicate {
        if accept(.word("not")) { return .not(try not()) }
        if accept(.open) {
            let inner = try or()
            guard accept(.close) else { throw QueryError(message: "Missing )") }
            return inner
        }
        return try comparison()
    }

    private mutating func comparison() throws -> Predicate {
        var type: ItemType?
        if case .word(let w)? = peek, let t = ItemType(rawValue: w) { type = t; position += 1 }
        if accept(.star) { return type.map(Predicate.type) ?? .any }
        if let type, peek == .word("not") || peek == .open { return .and(.type(type), try not()) }

        var attribute: String?
        if case .attribute(let a)? = peek { attribute = a; position += 1 }
        var relation: Comparison.Relation?
        var mods = ""
        if case .relation(let r)? = peek {
            relation = Comparison.Relation(rawValue: r)
            position += 1
            if case .modifiers(let m)? = peek { mods = m; position += 1 }
        }
        let value = value()

        let condition: Predicate
        if let value {
            if attribute != nil && relation == nil { throw QueryError(message: "Expected “and”, “or” or a comparison after @\(attribute!)") }
            var c = Comparison(value: value)
            c.attribute = attribute ?? "text"
            c.relation = relation ?? .contains
            for m in mods where !m.isWhitespace && m != "," {
                switch m {
                case "i": c.caseSensitive = false
                case "s": c.caseSensitive = true
                case "n": c.numeric = true
                case "d": c.date = true
                case "l": c.list = true
                default: throw QueryError(message: "Unknown modifier “[\(m)]”")
                }
            }
            if c.relation == .matches, (try? NSRegularExpression(pattern: value)) == nil {
                throw QueryError(message: "Bad regular expression “\(value)”")
            }
            if c.date, DateParser().parse(value) == nil { throw QueryError(message: "Can’t read “\(value)” as a date") }
            if type == .project, attribute == nil, relation != nil { return .inProject(c) }
            condition = .compare(c)
        } else if relation != nil {
            throw QueryError(message: "Expected a value to compare with")
        } else if let attribute {
            condition = .exists(attribute)
        } else if let type {
            return .type(type)
        } else if let t = peek {
            throw QueryError(message: "Unexpected \(Self.describe(t))")
        } else {
            throw QueryError(message: "Search is incomplete")
        }
        return type.map { .and(.type($0), condition) } ?? condition
    }

    private mutating func value() -> String? {
        if case .quoted(let s)? = peek { position += 1; return s }
        var words: [String] = []
        while case .word(let w)? = peek, !["and", "or", "not", "union", "intersect", "except"].contains(w) {
            words.append(w)
            position += 1
        }
        return words.isEmpty ? nil : words.joined(separator: " ")
    }
}

// MARK: - Evaluation

private struct Evaluator {
    let outline: Outline
    let dates: DateParser
    private let read = Read()

    init(outline: Outline, dates: DateParser) { (self.outline, self.dates) = (outline, dates) }

    /// Dates already read. The same few are compared with every item.
    private final class Read { var dates: [String: Date?] = [:] }

    private func date(_ text: String) -> Date? {
        if let known = read.dates[text] { return known }
        let date = dates.parse(text)
        read.dates[text] = .some(date)
        return date
    }

    func run(_ node: SetNode) -> [Int] {
        switch node {
        case .slice(let inner, let s): return cut(run(inner), s)
        case .combine(let op, let l, let r):
            let a = Set(run(l)), b = Set(run(r))
            switch op {
            case .union: return a.union(b).sorted()
            case .intersect: return a.intersection(b).sorted()
            case .except: return a.subtracting(b).sorted()
            }
        case .path(let steps):
            var current: [Int] = []
            for (n, step) in steps.enumerated() {
                var found = Set<Int>()
                if n == 0 {
                    // The first step starts at the invisible document root.
                    switch step.axis {
                    case .child: found = Set(outline.roots)
                    case .descendant, .descendantOrSelf: found = Set(outline.items.indices)
                    default: break
                    }
                    found = found.filter { matches(step.predicate, $0) }
                } else {
                    for id in current { found.formUnion(along(step.axis, id).filter { matches(step.predicate, $0) }) }
                }
                current = found.sorted()
                if let s = step.slice { current = cut(current, s) }
            }
            return current
        }
    }

    private func cut(_ ids: [Int], _ slice: Slice) -> [Int] {
        func at(_ n: Int) -> Int { min(max(n < 0 ? ids.count + n : n, 0), ids.count) }
        switch slice {
        case .index(let n):
            let i = n < 0 ? ids.count + n : n
            return ids.indices.contains(i) ? [ids[i]] : []
        case .range(let a, let b):
            let lo = at(a ?? 0), hi = at(b ?? ids.count)
            return lo < hi ? Array(ids[lo..<hi]) : []
        }
    }

    private func along(_ axis: Axis, _ id: Int) -> [Int] {
        let item = outline.items[id]
        var siblings: [Int] { item.parent.map { outline.items[$0].children } ?? outline.roots }
        switch axis {
        case .selfAxis: return [id]
        case .child: return item.children
        case .descendant: return outline.descendants(of: id)
        case .descendantOrSelf: return [id] + outline.descendants(of: id)
        case .parent: return item.parent.map { [$0] } ?? []
        case .ancestor: return outline.ancestors(of: id)
        case .ancestorOrSelf: return [id] + outline.ancestors(of: id)
        case .followingSibling: return siblings.filter { $0 > id }
        case .precedingSibling: return siblings.filter { $0 < id }
        case .following: return Array(outline.items.indices.suffix(from: id + 1))
        case .preceding: return Array(0..<id)
        }
    }

    private func matches(_ p: Predicate, _ id: Int) -> Bool {
        let item = outline.items[id]
        switch p {
        case .any: return true
        case .type(let t): return item.type == t
        case .and(let a, let b): return matches(a, id) && matches(b, id)
        case .or(let a, let b): return matches(a, id) || matches(b, id)
        case .not(let a): return !matches(a, id)
        case .exists(let name): return value(name, item) != nil
        case .compare(let c): return compare(value(c.attribute, item), c)
        case .inProject(let c):
            var positive = c
            if c.relation == .ne { positive.relation = .eq }
            let inside = ([id] + outline.ancestors(of: id)).contains {
                outline.items[$0].type == .project && compare(outline.items[$0].title, positive)
            }
            return c.relation == .ne ? !inside : inside
        }
    }

    private func value(_ name: String, _ item: Item) -> String? {
        switch name {
        case "text": return item.text
        case "type": return item.type.rawValue
        case "id": return String(item.id)
        case "onhold" where outline.isRecord(item.id): return nil
        case "onhold" where item.type != .note && outline.holder(of: item.id) != nil: return ""
        case "deferred" where item.tag(name) == nil: return outline.isDeferred(item.id, now: dates.now) ? "" : nil
        default: return item.tag(name).map { $0.value ?? "" }
        }
    }

    private func compare(_ attribute: String?, _ c: Comparison) -> Bool {
        guard let attribute else { return c.relation == .ne }
        if c.list {
            func split(_ s: String) -> [String] {
                s.split(separator: ",").map {
                    let t = $0.trimmingCharacters(in: .whitespaces)
                    return c.caseSensitive ? t : t.lowercased()
                }
            }
            let a = split(attribute), b = split(c.value)
            switch c.relation {
            case .eq: return a == b
            case .ne: return a != b
            case .contains: return b.allSatisfy(a.contains)
            case .beginswith: return a.starts(with: b)
            case .endswith: return a.reversed().starts(with: b.reversed())
            default: return false
            }
        }
        switch c.relation {
        case .contains: return attribute.range(of: c.value, options: c.caseSensitive ? [] : .caseInsensitive) != nil
        case .beginswith: return attribute.range(of: c.value, options: c.caseSensitive ? .anchored : [.anchored, .caseInsensitive]) != nil
        case .endswith:
            return attribute.range(of: c.value, options: c.caseSensitive ? [.anchored, .backwards] : [.anchored, .backwards, .caseInsensitive]) != nil
        case .matches: return attribute.range(of: c.value, options: c.caseSensitive ? .regularExpression : [.regularExpression, .caseInsensitive]) != nil
        case .eq, .ne, .lt, .le, .gt, .ge: break
        }

        let order: ComparisonResult
        if !c.date, let a = Double(attribute.trimmingCharacters(in: .whitespaces)), let b = Double(c.value) {
            order = a < b ? .orderedAscending : a > b ? .orderedDescending : .orderedSame
        } else if !c.numeric, let b = date(c.value), let a = date(attribute) {
            // “= today” means any time that day; the other relations compare exact moments.
            let wholeDay = (c.relation == .eq || c.relation == .ne) && dates.calendar.startOfDay(for: b) == b
            order = wholeDay && dates.calendar.isDate(a, inSameDayAs: b) ? .orderedSame : a.compare(b)
        } else if c.numeric || c.date {
            return c.relation == .ne
        } else {
            order = c.caseSensitive ? attribute.compare(c.value) : attribute.caseInsensitiveCompare(c.value)
        }
        switch c.relation {
        case .eq: return order == .orderedSame
        case .ne: return order != .orderedSame
        case .lt: return order == .orderedAscending
        case .le: return order != .orderedDescending
        case .gt: return order == .orderedDescending
        default: return order != .orderedAscending
        }
    }
}
