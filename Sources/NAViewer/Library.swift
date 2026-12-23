import Foundation
import Observation
import TaskPaperKit

struct TodoFile: Identifiable, Equatable {
    let url: URL
    let outline: Outline
    let modified: Date
    let size: Int
    let openActions: Int

    var id: URL { url }
    var name: String { url.deletingPathExtension().lastPathComponent }
    var folder: String { (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath }

    static func == (a: TodoFile, b: TodoFile) -> Bool { a.url == b.url && a.modified == b.modified && a.size == b.size }
}

/// Every todo file na knows about, kept current as na or an editor changes them.
/// Writes only when the user adds, starts, pauses, finishes or undoes.
@MainActor @Observable
final class Library {
    private(set) var files: [TodoFile] = []
    private(set) var registryFound = true
    private(set) var lastChange: Change?
    var error: String?
    private var timer: Timer?

    /// True while waiting for `doing`, which takes about a second.
    private(set) var isBusy = false

    struct Change {
        /// What undoing has to do to the linked `doing` entry.
        enum DoingUndo { case cancel(String), resume(String) }
        let url: URL
        let before: Data
        let after: Data
        let summary: String
        let doing: DoingUndo?
        /// The line this change finished, so unchecking it straight away can undo it exactly.
        let finished: Int?
    }

    /// na records each todo file it has seen here, one path per line.
    static let registry = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library/Application Support/na/tdlist.txt")

    init() {
        refresh()
        // Editors and na replace files rather than rewriting them, which breaks file watchers; a stat per second does not.
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func refresh() {
        let registry = try? String(contentsOf: Self.registry, encoding: .utf8)
        if registryFound != (registry != nil) { registryFound = registry != nil }
        let known = Dictionary(files.map { ($0.url, $0) }, uniquingKeysWith: { a, _ in a })
        let paths = Set((registry ?? "").split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) })
        let updated = paths.filter { !$0.isEmpty }
            .compactMap { path in Self.load(URL(filePath: path), cached: known[URL(filePath: path)]) }
            .sorted { ($0.name.lowercased(), $0.url.path) < ($1.name.lowercased(), $1.url.path) }
        if updated != files { files = updated }
    }

    /// Makes an edit, along with its counterpart in `doing` when the item is linked to an entry.
    func perform(_ edit: Edit, on url: URL) async {
        guard !isBusy else { return }
        if case .reopen(let item) = edit, let last = lastChange, last.url == url, last.finished == item.id,
           (try? Data(contentsOf: url)) == last.after {
            return await self.undo()
        }
        isBusy = true
        defer { isBusy = false }
        var edit = edit
        var undo: Change.DoingUndo?
        var note = ""
        do {
            // Check the edit is possible before `doing` records anything.
            _ = try Self.edited(edit, url)
            switch edit {
            case .start(let item, _) where Doing.binary != nil:
                let id = DoingLink.newID()
                guard await Doing.start(DoingLink.title(item, file: url), id: id, for: url) else {
                    throw EditError("doing couldn’t start an entry, so the item wasn’t started.")
                }
                edit = .start(item, doingID: id)
                undo = .cancel(id)
                note = " · doing entry started"
            case .finish(let item), .pause(let item):
                guard let id = item.doingID else { break }
                if await Doing.finish(id, for: url) {
                    undo = .resume(id)
                    note = " · doing entry finished"
                } else {
                    note = " · no running doing entry found"
                }
            default: break
            }
            // Read again: the file may have changed while `doing` ran.
            let (before, after) = try Self.edited(edit, url)
            try Self.backUp(before, for: url)
            try Self.write(after, to: url)
            var finished: Int?
            if case .finish(let item) = edit { finished = item.id }
            lastChange = Change(url: url, before: before, after: after, summary: Self.summary(edit) + note, doing: undo, finished: finished)
            refresh()
        } catch {
            if let undo { await Self.revert(undo, for: url) }
            self.error = error.localizedDescription
        }
    }

    func undo() async {
        guard !isBusy, let change = lastChange else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            guard try Data(contentsOf: change.url) == change.after else {
                throw EditError("\(change.url.lastPathComponent) has changed since, so undoing would lose newer edits.")
            }
            try Self.backUp(change.after, for: change.url)
            try Self.write(change.before, to: change.url)
            lastChange = nil
            refresh()
            if let doing = change.doing, await !Self.revert(doing, for: change.url) {
                throw EditError("The todo file was restored, but its doing entry couldn’t be changed back.")
            }
        } catch { self.error = error.localizedDescription }
    }

    @discardableResult
    private static func revert(_ undo: Change.DoingUndo, for file: URL) async -> Bool {
        switch undo {
        case .cancel(let id): await Doing.cancel(id, for: file)
        case .resume(let id): await Doing.resume(id, for: file)
        }
    }

    /// Applies an edit to what is on disk now, not the copy on screen.
    private static func edited(_ edit: Edit, _ url: URL) throws -> (before: Data, after: Data) {
        let before = try Data(contentsOf: url)
        guard let source = String(data: before, encoding: .utf8) else { throw EditError("This file isn’t UTF-8 text, so it can’t be edited here.") }
        return (before, Data(try edit.apply(to: source).utf8))
    }

    func dismissChange() { lastChange = nil }

    /// Saves the previous contents where na keeps its own backup, so `na undo` reverts edits made here too.
    private static func backUp(_ data: Data, for url: URL) throws {
        let backup = URL(filePath: registry.deletingLastPathComponent().path + "/backup" + url.path + ".bak")
        try FileManager.default.createDirectory(at: backup.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: backup, options: .atomic)
    }

    private static func write(_ data: Data, to url: URL) throws {
        try data.write(to: url.resolvingSymlinksInPath(), options: .atomic)
    }

    private static func summary(_ edit: Edit) -> String {
        switch edit {
        case .start(let i, _): return "Started “\(i.plainTitle)”"
        case .pause(let i): return "Paused “\(i.plainTitle)”"
        case .reopen(let i): return "Reopened “\(i.plainTitle)”"
        case .finish(let i):
            let spent = i.started.map { " after " + Duration.text(Date().timeIntervalSince($0)) } ?? ""
            return "Finished “\(i.plainTitle)”\(spent)"
        case .add(let text, let project, _): return "Added “\(text)” to \(project?.title ?? "Inbox")"
        }
    }

    /// Returns nil for files that have since been deleted; na leaves those in its list.
    private static func load(_ url: URL, cached: TodoFile?) -> TodoFile? {
        guard let info = try? FileManager.default.attributesOfItem(atPath: url.path),
              let modified = info[.modificationDate] as? Date, let size = info[.size] as? Int else { return nil }
        if let cached, cached.modified == modified, cached.size == size { return cached }
        guard let data = try? Data(contentsOf: url) else { return cached }
        let outline = Outline(String(decoding: data, as: UTF8.self))
        let next = (try? Query(Filters.next))?.evaluate(outline).count ?? 0
        return TodoFile(url: url, outline: outline, modified: modified, size: size, openActions: next)
    }
}

enum Filters {
    /// The `Next` search na writes into every new file. Next Actions replaces it in the sidebar.
    static let stockNext = "@na and not @done and not project = \"Archive\""
    static let next = "@na and not @done and not @cancelled and not @canceled and not project = \"Archive\""
    static let builtin = [
        (title: "Next Actions", icon: "arrow.right.circle", query: next),
        (title: "In Progress", icon: "circle.lefthalf.filled", query: "(@started or @doing) and not @done"),
        (title: "Not Done", icon: "circle", query: "@type = task and not @done and not @cancelled and not @canceled"),
        (title: "Done", icon: "checkmark.circle", query: "@done"),
    ]
}

enum Duration {
    static func text(_ seconds: TimeInterval) -> String {
        let minutes = max(0, Int(seconds / 60))
        let (d, h, m) = (minutes / 1440, minutes / 60 % 24, minutes % 60)
        if d > 0 { return h > 0 ? "\(d)d \(h)h" : "\(d)d" }
        if h > 0 { return m > 0 ? "\(h)h \(m)m" : "\(h)h" }
        return "\(m)m"
    }
}

extension Item {
    /// The task's words without any tags.
    var plainTitle: String {
        tags.reversed().reduce(text) { s, tag in s.replacingOccurrences(of: String(text[tag.range]), with: "") }
            .replacingOccurrences(of: "^- ", with: "", options: .regularExpression)
            .split(separator: " ").joined(separator: " ")
    }
}
