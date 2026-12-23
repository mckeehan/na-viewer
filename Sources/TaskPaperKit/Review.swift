import Foundation

/// Whether a project has something to do next.
public enum NextStep: Equatable {
    /// How many actions can be done now.
    case ready(Int)
    /// There are actions to do, but none is a next action.
    case missing
    /// Everything left is deferred, the first until this date.
    case later(Date)
    /// Everything left is waiting or maybe.
    case onHold
    /// Nothing is left to do.
    case empty
}

public struct ProjectReview: Equatable {
    public let project: Int
    /// The project's names from the root down, as na writes them: `Home:Garden`.
    public let path: String
    /// The rule for this project alone, if it has one.
    public let own: String?
    /// How often it is reviewed. Nil when it isn't.
    public let every: String?
    public let last: TagDate?
    public let next: TagDate?
    public let isDue: Bool
    public let step: NextStep
}

/// When projects were reviewed is kept in a section of its own, the way na keeps searches in `Search Definitions:`:
///
///     Project Reviews:
///         Home:Garden @review(every 2 weeks) @reviewed(2026-12-23)
///
/// Tags on the project's own line would be simpler, but na doesn't recognize a project whose line has tags.
extension Outline {
    public static let reviewSection = "Project Reviews"
    /// Turns reviews off for a project.
    public static let neverReviewed = "never"
    /// Projects that only hold records: na's searches and these reviews.
    public static let recordSections: Set = ["Search Definitions", reviewSection]

    /// A project's names from the root down, as na writes them.
    public func naPath(of project: Int) -> String {
        ([project] + ancestors(of: project)).reversed().map { items[$0].title }.joined(separator: ":")
    }

    var reviewLines: [String: Item] {
        guard let section = projects.first(where: { $0.title == Self.reviewSection }) else { return [:] }
        let lines = section.children.map { items[$0] }.filter { $0.type == .note }
        return Dictionary(lines.map { (TagParser.withoutTrailingTags($0.text, $0.tags), $0) }, uniquingKeysWith: { a, _ in a })
    }

    /// The projects with open tasks directly in them, and any with a rule of their own.
    /// - Parameter usual: How often projects without a rule are reviewed. Nil leaves them out until they get one.
    public func reviews(every usual: String?, now: Date = Date()) -> [ProjectReview] {
        let lines = reviewLines
        var open: [Int: [Item]] = [:]
        for item in items where item.type == .task && item.state != .done && item.state != .cancelled {
            if let project = project(containing: item.id) { open[project.id, default: []].append(item) }
        }
        let live = projects.filter { p in
            p.state != .done && p.state != .cancelled && !([p.id] + ancestors(of: p.id)).contains { items[$0].title == "Archive" || Self.recordSections.contains(items[$0].title) }
        }
        // In a file that doesn't use @na, everything that can be done now is a next action.
        let usesNa = live.contains { open[$0.id]?.contains { $0.tag("na") != nil } == true }

        return live.compactMap { project in
            let path = naPath(of: project.id)
            let line = lines[path]
            let own = line?.tag("review")?.value
            guard own != nil || open[project.id] != nil else { return nil }
            let every = (own ?? usual).flatMap { RepeatRule($0) == nil ? nil : $0 }
            let last = line?.tag("reviewed")?.value.flatMap { TagDate($0, now: now) }
            let next = every.flatMap(RepeatRule.init).flatMap { rule in last.flatMap { rule.next(due: nil, deferred: $0, completed: $0.date).deferred } }
            return ProjectReview(project: project.id, path: path, own: own, every: every, last: last, next: next,
                                 isDue: every != nil && next.map { $0.date <= now } ?? true, step: step(open[project.id] ?? [], usesNa: usesNa, now: now))
        }
    }

    private func step(_ open: [Item], usesNa: Bool, now: Date) -> NextStep {
        guard !open.isEmpty else { return .empty }
        let active = open.filter { $0.state == .open || $0.state == .inProgress }
        let available = active.filter { !isDeferred($0.id, now: now) }
        let next = available.filter { !usesNa || $0.tag("na") != nil || $0.state == .inProgress }
        if !next.isEmpty { return .ready(next.count) }
        if !available.isEmpty { return .missing }
        // A project's own date can hold back its tasks, so look at both.
        let dates = active.compactMap { item in ([item.id] + ancestors(of: item.id)).compactMap { items[$0].deferred?.date }.max() }
        return dates.min().map(NextStep.later) ?? .onHold
    }
}

extension Edit {
    static func review(_ project: Item, every: String?, reviewed: Date?, in lines: inout [String]) throws {
        let outline = Outline(lines.joined(separator: "\n"))
        guard project.type == .project else { throw EditError("Only projects are reviewed.") }
        let path = outline.naPath(of: project.id)
        let old = outline.reviewLines[path]
        let rule = every ?? old?.tag("review")?.value
        let date = reviewed.map { String(stamp($0).prefix(10)) } ?? old?.tag("reviewed")?.value
        let tags = [rule.flatMap { $0.isEmpty ? nil : TagInput.text("review", $0) }, date.map { TagInput.text("reviewed", $0) }].compactMap { $0 }
        let line = ([path] + tags).joined(separator: " ")

        if let old {
            if tags.isEmpty { lines.remove(at: old.id) } else { lines[old.id] = indentation(lines[old.id]) + line }
        } else if tags.isEmpty {
            return
        } else if let section = outline.projects.first(where: { $0.title == Outline.reviewSection }) {
            let last = section.children.last
            lines.insert((last.map { indentation(lines[$0]) } ?? "\t") + line, at: (last ?? section.id) + 1)
        } else {
            let new = [Outline.reviewSection + ":", "\t" + line]
            // Above na's searches, or at the end but before the final line break.
            let searches = outline.projects.first { $0.title == "Search Definitions" && $0.indent == 0 }?.id
            lines.insert(contentsOf: new, at: searches ?? (lines.last?.isEmpty == true ? lines.count - 1 : lines.count))
        }
    }

    /// Keeps the reviews of a project, and of those in it, when it gets a new name.
    static func renameReviews(from old: String, to new: String, in lines: inout [String]) {
        for (path, item) in Outline(lines.joined(separator: "\n")).reviewLines where path == old || path.hasPrefix(old + ":") {
            lines[item.id] = indentation(lines[item.id]) + new + item.text.dropFirst(old.count)
        }
    }
}
