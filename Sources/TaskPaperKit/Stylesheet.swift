import Foundation

public struct StyleColor: Hashable, Sendable {
    public var red, green, blue, alpha: Double

    public init(_ red: Double, _ green: Double, _ blue: Double, _ alpha: Double = 1) {
        func clamp(_ n: Double) -> Double { min(max(n, 0), 1) }
        (self.red, self.green, self.blue, self.alpha) = (clamp(red), clamp(green), clamp(blue), clamp(alpha))
    }

    /// `rgb`, `rgba`, `rrggbb` or `rrggbbaa`.
    public init?(hex: String) {
        let digits = hex.count <= 4 ? hex.map { "\($0)\($0)" }.joined() : hex
        guard digits.count == 6 || digits.count == 8, digits.allSatisfy(\.isHexDigit), let n = UInt64(digits, radix: 16) else { return nil }
        let all = digits.count == 6 ? n << 8 | 0xFF : n
        func byte(_ shift: UInt64) -> Double { Double(all >> shift & 0xFF) / 255 }
        self.init(byte(24), byte(16), byte(8), byte(0))
    }

    /// How bright the color looks, from 0 to 1 (WCAG relative luminance).
    public var luminance: Double {
        func linear(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// True when white text is easier to read on it than black.
    public var isDark: Bool { luminance < 0.179 }

    /// LESS's `mix`: `weight` is this color's share.
    public func mixed(with other: StyleColor, weight: Double = 0.5) -> StyleColor {
        let w = weight * 2 - 1, a = alpha - other.alpha
        let mine = ((w * a == -1 ? w : (w + a) / (1 + w * a)) + 1) / 2
        func blend(_ x: Double, _ y: Double) -> Double { x * mine + y * (1 - mine) }
        return StyleColor(blend(red, other.red), blend(green, other.green), blend(blue, other.blue), alpha * weight + other.alpha * (1 - weight))
    }

    init(hue: Double, saturation: Double, lightness: Double, alpha: Double) {
        let s = min(max(saturation, 0), 1), l = min(max(lightness, 0), 1)
        let h = (hue.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 30
        func channel(_ n: Double) -> Double {
            let k = (n + h).truncatingRemainder(dividingBy: 12)
            return l - s * min(l, 1 - l) * max(-1, min(k - 3, 9 - k, 1))
        }
        self.init(channel(0), channel(8), channel(4), alpha)
    }

    var hsl: (hue: Double, saturation: Double, lightness: Double) {
        let high = max(red, green, blue), low = min(red, green, blue), l = (high + low) / 2, d = high - low
        guard d > 0 else { return (0, 0, l) }
        let h = high == red ? (green - blue) / d : high == green ? (blue - red) / d + 2 : (red - green) / d + 4
        return (h * 60, d / (1 - abs(2 * l - 1)), l)
    }
}

public enum StyleValue: Hashable, Sendable {
    case number(Double, unit: String)
    case color(StyleColor)
    case text(String)

    public var number: Double? { if case .number(let n, _) = self { n } else { nil } }
    public var text: String? { if case .text(let s) = self { s } else { nil } }
    public var color: StyleColor? {
        switch self {
        case .color(let c): c
        case .text(let name): StyleColor.named[name.lowercased()]
        case .number: nil
        }
    }
}

/// Something a rule can match, such as `item` with `data-type="project"`.
public struct StyleNode {
    public let name: String
    public let attributes: [String: String]
    public init(_ name: String, _ attributes: [String: String] = [:]) { self.name = name; self.attributes = attributes }
}

public struct StyleError: LocalizedError {
    public let line: Int
    public let message: String
    public var errorDescription: String? { "Line \(line): \(message)" }
}

/// Reads the part of LESS that TaskPaper themes use: variables, arithmetic, color functions, nesting and attribute selectors.
public struct Stylesheet {
    struct Selector {
        struct Part { var name: String?; var tests: [(name: String, op: String, value: String)]; var isChild: Bool }
        var parts: [Part]
        var specificity: Int { parts.reduce(0) { $0 + ($1.name == nil ? 0 : 1) + $1.tests.count * 10 } }
    }

    private let rules: [(selector: Selector, order: Int, values: [String: StyleValue])]
    /// Lines that were skipped, such as mixins. The rest of the theme still applies.
    public let warnings: [String]
    /// True when the last source has nothing but comments.
    public let isEmpty: Bool

    /// - Parameter sources: Later sheets override earlier ones, including the variables earlier rules use.
    /// - Parameter environment: What names starting with `$` stand for.
    public init(_ sources: [String], environment: [String: StyleValue] = [:]) throws {
        let globals = StyleScope(parent: nil)
        var found: [StyleParser.Rule] = [], skipped: [String] = []
        var added = false
        for (index, source) in sources.enumerated() {
            var parser = StyleParser(source, globals: globals)
            try parser.parse()
            if index == sources.count - 1 { added = parser.count > 0; skipped = parser.skipped }
            found += parser.rules.map { var rule = $0; rule.isLast = index == sources.count - 1; return rule }
        }
        var compiled: [(Selector, Int, [String: StyleValue])] = []
        for rule in found {
            var values: [String: StyleValue] = [:]
            for d in rule.declarations {
                do { values[d.name] = try StyleExpression.value(d.value, in: rule.scope, environment: environment) } catch {
                    if rule.isLast { skipped.append("Line \(d.line): \(error.localizedDescription)") }
                }
            }
            for selector in rule.selectors { compiled.append((selector, compiled.count, values)) }
        }
        rules = compiled.map { (selector: $0.0, order: $0.1, values: $0.2) }
        warnings = skipped
        isEmpty = !added
    }

    /// The values that apply to the last node, given the nodes it is inside.
    public func values(for path: StyleNode...) -> [String: StyleValue] {
        rules.filter { Self.matches($0.selector.parts[...], path[...]) }
            .sorted { ($0.selector.specificity, $0.order) < ($1.selector.specificity, $1.order) }
            .reduce(into: [:]) { result, rule in result.merge(rule.values) { _, new in new } }
    }

    private static func matches(_ parts: ArraySlice<Selector.Part>, _ path: ArraySlice<StyleNode>) -> Bool {
        guard let part = parts.last else { return true }
        guard let node = path.last, part.name == nil || part.name == node.name, part.tests.allSatisfy({ test($0, node) }) else { return false }
        let outer = parts.dropLast()
        guard !outer.isEmpty else { return true }
        if part.isChild { return matches(outer, path.dropLast()) }
        return (path.startIndex..<path.index(before: path.endIndex)).contains { matches(outer, path[path.startIndex...$0]) }
    }

    private static func test(_ test: (name: String, op: String, value: String), _ node: StyleNode) -> Bool {
        guard let actual = node.attributes[test.name] else { return false }
        return switch test.op {
        case "": true
        case "=": actual == test.value
        case "^=": !test.value.isEmpty && actual.hasPrefix(test.value)
        case "$=": !test.value.isEmpty && actual.hasSuffix(test.value)
        case "*=": !test.value.isEmpty && actual.contains(test.value)
        case "~=": actual.split(whereSeparator: { $0 == " " || $0 == "," }).contains { $0 == test.value }
        default: false
        }
    }
}

final class StyleScope {
    var variables: [String: String] = [:]
    let parent: StyleScope?
    init(parent: StyleScope?) { self.parent = parent }
    func find(_ name: String) -> String? { variables[name] ?? parent?.find(name) }
}

/// Splits a sheet into variables and rules, with nested rules flattened.
struct StyleParser {
    struct Rule {
        let selectors: [Stylesheet.Selector]
        let scope: StyleScope
        var declarations: [(name: String, value: String, line: Int)] = []
        var isLast = false
    }

    private let text: [Character]
    private var position = 0
    private let globals: StyleScope
    private(set) var rules: [Rule] = []
    private(set) var skipped: [String] = []
    private(set) var count = 0

    init(_ source: String, globals: StyleScope) {
        text = Self.withoutComments(Array(source.replacingOccurrences(of: "\r\n", with: "\n")))
        self.globals = globals
    }

    mutating func parse() throws { try block(selectors: [], scope: globals, opened: nil) }

    private var line: Int { text[..<min(position, text.count)].reduce(1) { $0 + ($1 == "\n" ? 1 : 0) } }

    private mutating func block(selectors: [Stylesheet.Selector], scope: StyleScope, opened: Int?) throws {
        var rule = Rule(selectors: selectors, scope: scope)
        // Kept in place, so a nested rule comes after the values of the one around it.
        let index = rules.count
        if opened != nil { rules.append(rule) }
        while true {
            while position < text.count, text[position].isWhitespace || text[position] == ";" { position += 1 }
            guard position < text.count else {
                if let opened { throw StyleError(line: opened, message: "This { is never closed.") }
                return
            }
            let start = line
            if text[position] == "}" {
                guard opened != nil else { throw StyleError(line: start, message: "There is a } without a {.") }
                position += 1
                rules[index] = rule
                return
            }
            let (head, end) = try statement()
            count += 1
            let isVariable = head.hasPrefix("@") && !head.hasPrefix("@{")
            if end == "{" {
                if isVariable || head.contains("(") {
                    skipped.append("Line \(start): “\(head)” isn’t supported.")
                    try skipBlock(start)
                    continue
                }
                let inner = StyleScope(parent: scope)
                let nested = try Self.selectors(head, inside: selectors, line: start)
                try block(selectors: nested, scope: inner, opened: start)
            } else if let colon = head.firstIndex(of: ":"), !head.hasPrefix(".") {
                let name = head[..<colon].trimmingCharacters(in: .whitespaces)
                let value = head[head.index(after: colon)...].replacingOccurrences(of: "!important", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
                if isVariable {
                    scope.variables[String(name.dropFirst())] = value
                } else if opened != nil {
                    rule.declarations.append((name, value, start))
                } else {
                    throw StyleError(line: start, message: "“\(name)” has to be inside a rule, such as editor { }.")
                }
            } else {
                skipped.append("Line \(start): “\(head)” isn’t supported.")
            }
        }
    }

    /// Text up to the next `;`, `{` or the `}` that ends the rule.
    private mutating func statement() throws -> (String, Character?) {
        let start = position, startLine = line
        var depth = 0
        var quote: Character?
        while position < text.count {
            let c = text[position]
            if let q = quote {
                if c == q { quote = nil }
            } else if c == "\"" || c == "'" {
                quote = c
            } else if c == "(" || c == "[" {
                depth += 1
            } else if c == ")" || c == "]" {
                depth -= 1
            } else if c == "{", position > start, text[position - 1] == "@" {
                while position < text.count, text[position] != "}" { position += 1 }
            } else if c == ";" || c == "{" || c == "}" {
                guard depth == 0 else { throw StyleError(line: startLine, message: "A bracket is never closed.") }
                let head = String(text[start..<position]).trimmingCharacters(in: .whitespacesAndNewlines)
                if c != "}" { position += 1 }
                return (head, c)
            }
            position += 1
        }
        if quote != nil { throw StyleError(line: startLine, message: "A quotation mark is never closed.") }
        guard depth == 0 else { throw StyleError(line: startLine, message: "A bracket is never closed.") }
        return (String(text[start...]).trimmingCharacters(in: .whitespacesAndNewlines), nil)
    }

    private mutating func skipBlock(_ opened: Int) throws {
        var depth = 1
        while position < text.count {
            if text[position] == "{" { depth += 1 } else if text[position] == "}" { depth -= 1 }
            position += 1
            if depth == 0 { return }
        }
        throw StyleError(line: opened, message: "This { is never closed.")
    }

    /// Blanks comments out, keeping line breaks so errors name the right line.
    private static func withoutComments(_ text: [Character]) -> [Character] {
        var result = text, i = 0
        var quote: Character?
        while i < text.count {
            let c = text[i], next = i + 1 < text.count ? text[i + 1] : " "
            if let q = quote {
                if c == q || c == "\n" { quote = nil }
            } else if c == "\"" || c == "'" {
                quote = c
            } else if c == "/", next == "/", i == 0 || text[i - 1] != ":" {
                while i < text.count, text[i] != "\n" { result[i] = " "; i += 1 }
                continue
            } else if c == "/", next == "*" {
                let start = i
                i += 2
                while i < text.count, !(text[i] == "/" && text[i - 1] == "*" && i > start + 2) { i += 1 }
                for j in start...min(i, text.count - 1) where text[j] != "\n" { result[j] = " " }
            }
            i += 1
        }
        return result
    }

    private static func selectors(_ head: String, inside outer: [Stylesheet.Selector], line: Int) throws -> [Stylesheet.Selector] {
        try split(head, at: ",").flatMap { text -> [Stylesheet.Selector] in
            let joins = text.hasPrefix("&")
            let parts = try self.parts(joins ? String(text.dropFirst()) : text, line: line)
            guard !outer.isEmpty else { return [Stylesheet.Selector(parts: parts)] }
            return outer.map { parent in
                guard joins, let first = parts.first, let last = parent.parts.last, !text.dropFirst().hasPrefix(" ") else {
                    return Stylesheet.Selector(parts: parent.parts + parts)
                }
                let merged = Stylesheet.Selector.Part(name: last.name, tests: last.tests + first.tests, isChild: last.isChild)
                return Stylesheet.Selector(parts: parent.parts.dropLast() + [merged] + parts.dropFirst())
            }
        }
    }

    private static let part = try! NSRegularExpression(pattern: #"\s*(>?)\s*([\w-]+|\*)?((?:\.[\w-]+|\[[^\]]*\])*)"#)
    private static let test = try! NSRegularExpression(pattern: #"\[\s*([\w-]+)\s*(?:([\^$*~]?=)\s*(?:"([^"]*)"|'([^']*)'|([^\]\s]*)))?\s*\]"#)

    private static func parts(_ text: String, line: Int) throws -> [Stylesheet.Selector.Part] {
        let ns = text as NSString
        var result: [Stylesheet.Selector.Part] = [], end = 0
        while end < ns.length {
            guard let m = part.firstMatch(in: text, options: .anchored, range: NSRange(location: end, length: ns.length - end)), m.range.length > 0,
                  m.range(at: 2).location != NSNotFound || m.range(at: 3).length > 0 else {
                throw StyleError(line: line, message: "“\(text)” isn’t a selector this app can read.")
            }
            end = NSMaxRange(m.range)
            let name = m.range(at: 2).location == NSNotFound ? nil : ns.substring(with: m.range(at: 2))
            let rest = ns.substring(with: m.range(at: 3)) as NSString
            let tests = test.matches(in: rest as String, range: NSRange(location: 0, length: rest.length)).map { t in
                let value = (3...5).first { t.range(at: $0).location != NSNotFound }.map { rest.substring(with: t.range(at: $0)) } ?? ""
                return (name: rest.substring(with: t.range(at: 1)), op: t.range(at: 2).location == NSNotFound ? "" : rest.substring(with: t.range(at: 2)), value: value)
            }
            result.append(.init(name: name == "*" ? nil : name, tests: tests, isChild: m.range(at: 1).length > 0))
        }
        guard !result.isEmpty else { throw StyleError(line: line, message: "A rule has no selector.") }
        return result
    }

    /// Splits outside quotes and brackets.
    private static func split(_ text: String, at separator: Character) -> [String] {
        var result = [""], depth = 0
        var quote: Character?
        for c in text {
            if let q = quote { if c == q { quote = nil } } else if c == "\"" || c == "'" { quote = c }
            else if c == "[" || c == "(" { depth += 1 } else if c == "]" || c == ")" { depth -= 1 }
            if c == separator, depth == 0, quote == nil { result.append("") } else { result[result.count - 1].append(c) }
        }
        return result.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }
}

/// Works out a value such as `mix(@text-color, @background-color, 35%)`.
struct StyleExpression {
    struct Failure: LocalizedError { let errorDescription: String?; init(_ s: String) { errorDescription = s } }

    private let text: [Character]
    private var position = 0
    private let scope: StyleScope
    private let environment: [String: StyleValue]
    /// Variables being worked out, to catch one that refers to itself.
    private let pending: Set<String>

    static func value(_ text: String, in scope: StyleScope, environment: [String: StyleValue], pending: Set<String> = []) throws -> StyleValue {
        var parser = StyleExpression(text: Array(text), scope: scope, environment: environment, pending: pending)
        var values: [StyleValue] = []
        repeat {
            values.append(try parser.sum())
            parser.skipSpace()
            // Of a list such as font names, the first is used.
            if parser.peek == "," { break }
        } while parser.position < parser.text.count
        if values.count == 1 { return values[0] }
        return .text(values.map { v in v.text ?? v.number.map { "\($0)" } ?? "" }.joined(separator: " "))
    }

    private init(text: [Character], scope: StyleScope, environment: [String: StyleValue], pending: Set<String>) {
        (self.text, self.scope, self.environment, self.pending) = (text, scope, environment, pending)
    }

    private var peek: Character? { position < text.count ? text[position] : nil }
    private func at(_ i: Int) -> Character? { i < text.count ? text[i] : nil }
    private mutating func skipSpace() { while peek?.isWhitespace == true { position += 1 } }

    private mutating func sum() throws -> StyleValue {
        var left = try product()
        while true {
            let before = position
            skipSpace()
            // "a -b" is two values, "a - b" and "a-b" are subtractions.
            guard let op = peek, op == "+" || op == "-", position == before || at(position + 1)?.isWhitespace == true else { position = before; return left }
            position += 1
            left = try Self.combine(left, try product(), op)
        }
    }

    private mutating func product() throws -> StyleValue {
        var left = try primary()
        while true {
            let before = position
            skipSpace()
            guard let op = peek, op == "*" || op == "/" else { position = before; return left }
            position += 1
            left = try Self.combine(left, try primary(), op)
        }
    }

    private static func combine(_ a: StyleValue, _ b: StyleValue, _ op: Character) throws -> StyleValue {
        guard case .number(let x, let u) = a, case .number(let y, let v) = b else { throw Failure("Only numbers can be calculated with.") }
        if op == "/", y == 0 { throw Failure("Can’t divide by zero.") }
        return .number(op == "+" ? x + y : op == "-" ? x - y : op == "*" ? x * y : x / y, unit: u.isEmpty ? v : u)
    }

    private mutating func name() -> String {
        let start = position
        while let c = peek, c.isLetter || c.isNumber || c == "-" || c == "_" { position += 1 }
        return String(text[start..<position])
    }

    private mutating func primary() throws -> StyleValue {
        skipSpace()
        guard let c = peek else { throw Failure("A value is missing.") }
        if c == "~" { position += 1; return try primary() }
        if c == "(" {
            position += 1
            let value = try sum()
            skipSpace()
            guard peek == ")" else { throw Failure("A bracket is never closed.") }
            position += 1
            return value
        }
        if c == "\"" || c == "'" {
            position += 1
            let start = position
            while let d = peek, d != c { position += 1 }
            let content = String(text[start..<position])
            position += 1
            return .text(try interpolated(content))
        }
        if c == "#" {
            position += 1
            let hex = name()
            guard let color = StyleColor(hex: hex) else { throw Failure("#\(hex) isn’t a color.") }
            return .color(color)
        }
        if c == "@" {
            position += 1
            let isIndirect = peek == "@"
            if isIndirect { position += 1 }
            let value = try variable(name())
            guard isIndirect else { return value }
            guard let target = value.text else { throw Failure("A variable’s name has to be text.") }
            return try variable(target)
        }
        if c == "$" {
            position += 1
            let key = name()
            guard let value = environment[key] else { throw Failure("$\(key) isn’t supported.") }
            return value
        }
        if c.isNumber || c == "." || (c == "-" || c == "+") && (at(position + 1)?.isNumber == true || at(position + 1) == ".") {
            let start = position
            position += 1
            while let d = peek, d.isNumber || d == "." { position += 1 }
            guard let n = Double(String(text[start..<position])) else { throw Failure("“\(String(text[start..<position]))” isn’t a number.") }
            if peek == "%" { position += 1; return .number(n, unit: "%") }
            let unit = position
            while peek?.isLetter == true { position += 1 }
            return .number(n, unit: String(text[unit..<position]))
        }
        if c == "-", at(position + 1) == "@" || at(position + 1) == "(" {
            position += 1
            return try Self.combine(.number(-1, unit: ""), try primary(), "*")
        }
        let word = name()
        guard !word.isEmpty else { throw Failure("“\(c)” isn’t expected here.") }
        guard peek == "(" else { return .text(word) }
        position += 1
        var arguments: [StyleValue] = []
        skipSpace()
        while peek != ")" {
            arguments.append(try sum())
            skipSpace()
            if peek == "," { position += 1 } else if peek != ")", peek == nil { throw Failure("A bracket is never closed.") }
            if peek == "/" { position += 1 }
        }
        position += 1
        return try Self.call(word.lowercased(), arguments)
    }

    private func variable(_ name: String) throws -> StyleValue {
        guard !pending.contains(name) else { throw Failure("@\(name) refers to itself.") }
        guard let source = scope.find(name) else { throw Failure("@\(name) isn’t defined.") }
        return try Self.value(source, in: scope, environment: environment, pending: pending.union([name]))
    }

    private func interpolated(_ s: String) throws -> String {
        var result = "", rest = s[...]
        while let open = rest.range(of: "@{"), let close = rest[open.upperBound...].firstIndex(of: "}") {
            let value = try variable(String(rest[open.upperBound..<close]))
            guard let text = value.text ?? value.number.map({ "\($0)" }) else { throw Failure("A color can’t be part of a name.") }
            result += rest[..<open.lowerBound] + text
            rest = rest[rest.index(after: close)...]
        }
        return result + rest
    }

    private static func call(_ name: String, _ arguments: [StyleValue]) throws -> StyleValue {
        func color(_ i: Int) throws -> StyleColor {
            guard i < arguments.count, let c = arguments[i].color else { throw Failure("\(name)() needs a color.") }
            return c
        }
        /// A share such as `35%` or `0.35`. Bare numbers above 1 count as percentages.
        func share(_ i: Int, default missing: Double? = nil) throws -> Double {
            guard i < arguments.count else {
                if let missing { return missing }
                throw Failure("\(name)() needs a percentage.")
            }
            guard case .number(let n, let unit) = arguments[i] else { throw Failure("\(name)() needs a percentage.") }
            return unit == "%" || abs(n) > 1 ? n / 100 : n
        }
        func number(_ i: Int) throws -> Double {
            guard i < arguments.count, let n = arguments[i].number else { throw Failure("\(name)() needs a number.") }
            return n
        }
        func channel(_ i: Int) throws -> Double {
            guard i < arguments.count, case .number(let n, let unit) = arguments[i] else { throw Failure("\(name)() needs three numbers.") }
            return unit == "%" ? n / 100 : n / 255
        }
        func adjusted(_ change: (inout (hue: Double, saturation: Double, lightness: Double)) -> Void) throws -> StyleValue {
            let c = try color(0)
            var hsl = c.hsl
            change(&hsl)
            return .color(StyleColor(hue: hsl.hue, saturation: hsl.saturation, lightness: hsl.lightness, alpha: c.alpha))
        }
        func faded(_ alpha: (Double) -> Double) throws -> StyleValue {
            var c = try color(0)
            c.alpha = min(max(alpha(c.alpha), 0), 1)
            return .color(c)
        }
        func rounded(_ f: (Double) -> Double) throws -> StyleValue {
            guard case .number(let n, let unit)? = arguments.first else { throw Failure("\(name)() needs a number.") }
            return .number(f(n), unit: unit)
        }
        switch name {
        case "rgb", "rgba":
            if arguments.count <= 2, let c = arguments.first?.color { return .color(StyleColor(c.red, c.green, c.blue, try share(1, default: c.alpha))) }
            return .color(StyleColor(try channel(0), try channel(1), try channel(2), try share(3, default: 1)))
        case "hsl", "hsla":
            return .color(StyleColor(hue: try number(0), saturation: try share(1), lightness: try share(2), alpha: try share(3, default: 1)))
        case "mix": return .color(try color(0).mixed(with: try color(1), weight: try share(2, default: 0.5)))
        case "tint": return .color(StyleColor(1, 1, 1).mixed(with: try color(0), weight: try share(1, default: 0.5)))
        case "shade": return .color(StyleColor(0, 0, 0).mixed(with: try color(0), weight: try share(1, default: 0.5)))
        case "lighten": let n = try share(1); return try adjusted { $0.lightness += n }
        case "darken": let n = try share(1); return try adjusted { $0.lightness -= n }
        case "saturate": let n = try share(1); return try adjusted { $0.saturation += n }
        case "desaturate": let n = try share(1); return try adjusted { $0.saturation -= n }
        case "greyscale": return try adjusted { $0.saturation = 0 }
        case "spin": let n = try number(1); return try adjusted { $0.hue += n }
        case "fade": let n = try share(1); return try faded { _ in n }
        case "fadein": let n = try share(1); return try faded { $0 + n }
        case "fadeout": let n = try share(1); return try faded { $0 - n }
        case "floor": return try rounded { $0.rounded(.down) }
        case "ceil": return try rounded { $0.rounded(.up) }
        case "round": return try rounded { $0.rounded() }
        default: throw Failure("\(name)() isn’t supported.")
        }
    }
}

extension StyleColor {
    /// The CSS color names.
    static let named: [String: StyleColor] = {
        let list = """
        aliceblue f0f8ff antiquewhite faebd7 aqua 00ffff aquamarine 7fffd4 azure f0ffff beige f5f5dc bisque ffe4c4 black 000000 \
        blanchedalmond ffebcd blue 0000ff blueviolet 8a2be2 brown a52a2a burlywood deb887 cadetblue 5f9ea0 chartreuse 7fff00 \
        chocolate d2691e coral ff7f50 cornflowerblue 6495ed cornsilk fff8dc crimson dc143c cyan 00ffff darkblue 00008b darkcyan 008b8b \
        darkgoldenrod b8860b darkgray a9a9a9 darkgreen 006400 darkgrey a9a9a9 darkkhaki bdb76b darkmagenta 8b008b darkolivegreen 556b2f \
        darkorange ff8c00 darkorchid 9932cc darkred 8b0000 darksalmon e9967a darkseagreen 8fbc8f darkslateblue 483d8b darkslategray 2f4f4f \
        darkslategrey 2f4f4f darkturquoise 00ced1 darkviolet 9400d3 deeppink ff1493 deepskyblue 00bfff dimgray 696969 dimgrey 696969 \
        dodgerblue 1e90ff firebrick b22222 floralwhite fffaf0 forestgreen 228b22 fuchsia ff00ff gainsboro dcdcdc ghostwhite f8f8ff \
        gold ffd700 goldenrod daa520 gray 808080 green 008000 greenyellow adff2f grey 808080 honeydew f0fff0 hotpink ff69b4 \
        indianred cd5c5c indigo 4b0082 ivory fffff0 khaki f0e68c lavender e6e6fa lavenderblush fff0f5 lawngreen 7cfc00 lemonchiffon fffacd \
        lightblue add8e6 lightcoral f08080 lightcyan e0ffff lightgoldenrodyellow fafad2 lightgray d3d3d3 lightgreen 90ee90 lightgrey d3d3d3 \
        lightpink ffb6c1 lightsalmon ffa07a lightseagreen 20b2aa lightskyblue 87cefa lightslategray 778899 lightslategrey 778899 \
        lightsteelblue b0c4de lightyellow ffffe0 lime 00ff00 limegreen 32cd32 linen faf0e6 magenta ff00ff maroon 800000 \
        mediumaquamarine 66cdaa mediumblue 0000cd mediumorchid ba55d3 mediumpurple 9370db mediumseagreen 3cb371 mediumslateblue 7b68ee \
        mediumspringgreen 00fa9a mediumturquoise 48d1cc mediumvioletred c71585 midnightblue 191970 mintcream f5fffa mistyrose ffe4e1 \
        moccasin ffe4b5 navajowhite ffdead navy 000080 oldlace fdf5e6 olive 808000 olivedrab 6b8e23 orange ffa500 orangered ff4500 \
        orchid da70d6 palegoldenrod eee8aa palegreen 98fb98 paleturquoise afeeee palevioletred db7093 papayawhip ffefd5 peachpuff ffdab9 \
        peru cd853f pink ffc0cb plum dda0dd powderblue b0e0e6 purple 800080 rebeccapurple 663399 red ff0000 rosybrown bc8f8f \
        royalblue 4169e1 saddlebrown 8b4513 salmon fa8072 sandybrown f4a460 seagreen 2e8b57 seashell fff5ee sienna a0522d silver c0c0c0 \
        skyblue 87ceeb slateblue 6a5acd slategray 708090 slategrey 708090 snow fffafa springgreen 00ff7f steelblue 4682b4 tan d2b48c \
        teal 008080 thistle d8bfd8 tomato ff6347 transparent 00000000 turquoise 40e0d0 violet ee82ee wheat f5deb3 white ffffff \
        whitesmoke f5f5f5 yellow ffff00 yellowgreen 9acd32
        """
        let words = list.split(separator: " ").map(String.init)
        return Dictionary(uniqueKeysWithValues: stride(from: 0, to: words.count - 1, by: 2).compactMap { i in StyleColor(hex: words[i + 1]).map { (words[i], $0) } })
    }()
}
