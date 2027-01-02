import AppKit
import Observation
import TaskPaperKit

struct TodoFile: Identifiable, Equatable {
    let url: URL
    let outline: Outline
    let modified: Date
    let size: Int

    var id: URL { url }
    var name: String { url.deletingPathExtension().lastPathComponent }
    var folder: String { (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath }

    private static let next = try! Query(Filters.next)
    func openActions(now: Date) -> Int { Self.next.evaluate(outline, now: now).count }

    static func == (a: TodoFile, b: TodoFile) -> Bool { a.url == b.url && a.modified == b.modified && a.size == b.size }
}

/// Every todo file na knows about, kept current as na or an editor changes them.
/// Writes only when the user makes or undoes a change.
@MainActor @Observable
final class Library {
    private(set) var files: [TodoFile] = [] { didSet { counts = [:] } }
    private(set) var registryFound = true
    /// The searches saved with `na … --save`, by name.
    private(set) var savedSearches: [NaSearch] = []
    /// The changes made here since the app was opened.
    var history = History<Change>()
    var lastChange: Change? { history.done.last }
    /// The change the bar at the bottom tells about, until its time is up.
    var notice: Notice?
    /// The pointer is on the bar, so it stays.
    @ObservationIgnored var holdsNotice = false
    /// The current minute. Lists read it, so deferred items appear and dates change color when their time comes.
    private(set) var now = Date() { didSet { counts = [:] } }
    /// What `count` found since either of those changed. Every redraw of the left panel asks again.
    @ObservationIgnored fileprivate var counts: [String: Int] = [:]
    /// What is in Apple's Reminders app, if the user wants it here.
    let reminders = AppleReminders()
    var error: String?
    /// A dialog a row, a menu or a panel has asked for.
    var request: Request?
    /// What a link opened, until it is finished or left as it is.
    var opened: Selection?
    private var timer: Timer?
    /// Where following up on what is finished elsewhere has got to.
    @ObservationIgnored var elsewhere = Elsewhere()
    /// Files where so much was finished at once that the user is asked first, and how much.
    var questions: [URL: Int] = [:]

    /// True while waiting for `doing`, which takes about a second.
    var isBusy = false

    /// Files and projects folded in the list, kept between launches. JSON, because the keys contain control characters.
    var collapsed: Set<String> = (UserDefaults.standard.data(forKey: "collapsed")).flatMap { try? JSONDecoder().decode(Set<String>.self, from: $0) } ?? [] {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(collapsed), forKey: "collapsed") }
    }

    /// Whether lists include what is in Archive.
    var showsArchive = UserDefaults.standard.bool(forKey: "showsArchive") {
        didSet { UserDefaults.standard.set(showsArchive, forKey: "showsArchive") }
    }

    struct Change {
        /// What undoing has to do to the linked `doing` entry.
        enum DoingUndo { case cancel(String), resume(String) }
        struct File { let url: URL, before: Data, after: Data }
        let id = UUID()
        let files: [File]
        let summary: String
        let doing: [(DoingUndo, URL)]
        let made = Date()
        /// The line this change finished, so unchecking it straight away can undo it exactly.
        var finished: Int?
        /// The step to offer as the next action, when this change closed the last one in its project.
        var following: Item?
        /// What this did in Apple’s Reminders app. There are files too only when the reminder was moved to one.
        var reminder: AppleReminders.Step?
    }

    /// The step after the action just closed, while it is still as it was then.
    var following: (file: TodoFile, item: Item)? {
        guard let change = lastChange, let next = change.following, let file = files.first(where: { $0.url == change.files[0].url }),
              file.outline.items.indices.contains(next.id), file.outline.items[next.id].text == next.text else { return nil }
        return (file, next)
    }

    /// The task a link opened, while all that is left is to finish it.
    var finishable: (file: TodoFile, item: Item)? {
        guard let opened, let (file, item) = find(opened), item.type == .task, item.state == .open || item.isInProgress, file.outline.stepsAreDone(of: item.id) else { return nil }
        return (file, item)
    }

    /// na records each todo file it has seen here, one path per line.
    static let registry = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library/Application Support/na/tdlist.txt")

    init() {
        refresh()
        // Editors and na replace files rather than rewriting them, which breaks file watchers; a stat per second does not.
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refresh()
                self?.followUp()
                self?.ageNotice()
            }
        }
    }

    func refresh() {
        if Int(Date().timeIntervalSinceReferenceDate / 60) != Int(now.timeIntervalSinceReferenceDate / 60) { now = Date() }
        let registry = try? String(contentsOf: Self.registry, encoding: .utf8)
        if registryFound != (registry != nil) { registryFound = registry != nil }
        let known = Dictionary(files.map { ($0.url, $0) }, uniquingKeysWith: { a, _ in a })
        let paths = Set((registry ?? "").split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) })
        let updated = paths.filter { !$0.isEmpty }
            .compactMap { path in Self.load(URL(filePath: path), cached: known[URL(filePath: path)]) }
            .sorted { ($0.name.lowercased(), $0.url.path) < ($1.name.lowercased(), $1.url.path) }
        if updated != files { files = updated }
        let searches = Self.loadSearches(savedSearches)
        if searches != savedSearches { savedSearches = searches }
    }

    /// Makes an edit, along with its counterpart in `doing` when the item is linked to an entry.
    @discardableResult
    func perform(_ edit: Edit, on url: URL) async -> Bool {
        if case .reopen(let item) = edit, let last = lastChange, last.files.count == 1, last.files[0].url == url, last.finished == item.id,
           (try? Data(contentsOf: url)) == last.files[0].after {
            await self.undo()
            return error == nil
        }
        return await perform([(edit, url)], summary: Self.summary(edit))
    }

    /// Makes one edit per file, all or none of them. Undo reverses them together. Returns whether it worked.
    @discardableResult
    func perform(_ edits: [(edit: Edit, url: URL)], summary: String) async -> Bool {
        guard !isBusy else { return false }
        do {
            try await make(edits, summary: summary)
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    /// Makes an edit for a device, which is told itself when it doesn't work.
    func make(_ edit: Edit, on url: URL) async throws -> Change? { try await make([(edit, url)], summary: Self.summary(edit)) }

    /// Waits for a change being made to finish.
    func whenFree() async throws {
        let start = Date()
        while isBusy {
            guard Date().timeIntervalSince(start) < 20 else { throw EditError("NA Viewer is busy. Try again.") }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    /// - Parameter step: What to do in Reminders once the files are written. They are put back if it fails.
    /// - Returns: The change, or nil if the files were that way already.
    @discardableResult
    func make(_ edits: [(edit: Edit, url: URL)], summary: String, along step: (() throws -> AppleReminders.Step)? = nil) async throws -> Change? {
        isBusy = true
        defer { isBusy = false }
        var edits = edits
        var undo: [(Change.DoingUndo, URL)] = []
        var note = ""
        do {
            // Check the edits are possible before `doing` records anything.
            for (edit, url) in edits { _ = try Self.edited(edit, url) }
            if Doing.isOn {
                if edits.count == 1, let item = edits[0].edit.starts {
                    let id = DoingLink.newID(), url = edits[0].url
                    guard await Doing.start(DoingLink.title(item, file: url), id: id, for: url) else {
                        throw EditError("doing couldn’t start an entry, so the item wasn’t started.")
                    }
                    edits[0].edit = edits[0].edit.linked(to: id)
                    undo.append((.cancel(id), url))
                    note = " · doing entry started"
                }
                let linked = edits.flatMap { edit, url in edit.stops.compactMap(\.doingID).map { ($0, url) } }
                for (id, url) in linked where await Doing.finish(id, for: url) { undo.append((.resume(id), url)) }
                if !linked.isEmpty { note = undo.isEmpty ? " · no running doing entry found" : undo.count == 1 ? " · doing entry finished" : " · \(undo.count) doing entries finished" }
            }
            // Read again: the files may have changed while `doing` ran.
            let files = try edits.map { edit, url in
                let (before, after) = try Self.edited(edit, url)
                return Change.File(url: url, before: before, after: after)
            }.filter { $0.before != $0.after }
            guard !files.isEmpty else { return nil }
            try Self.write(files)
            let reminder: AppleReminders.Step?
            do { reminder = try step?() } catch {
                try Self.write(files.map { .init(url: $0.url, before: $0.after, after: $0.before) })
                throw error
            }
            elsewhere.noteOwn(files)
            var change = Change(files: files, summary: summary + note, doing: undo, finished: nil, reminder: reminder)
            if edits.count == 1 {
                if case .finish(let item) = edits[0].edit { change.finished = item.id }
                change.following = edits[0].edit.closes.flatMap { Outline(String(decoding: files[0].after, as: UTF8.self)).following($0.id) }
            }
            self.note(change)
            refresh()
            return change
        } catch {
            for (undo, url) in undo { await Self.revert(undo, for: url) }
            throw error
        }
    }

    /// Changes several items the same way, as one change.
    @discardableResult
    func update(_ selections: [Selection], _ summary: (Int) -> String, _ edit: (Item) -> Edit?) async -> Bool {
        var count = 0
        let edits: [(Edit, URL)] = found(selections).compactMap { file, items in
            let edits = items.compactMap(edit)
            count += edits.count
            return edits.isEmpty ? nil : (.several(edits), file.url)
        }
        return edits.isEmpty ? true : await perform(edits, summary: summary(count))
    }

    /// Edits an item from the details panel. Waits its turn, then works on the item as it is by then.
    func update(_ selection: Selection, _ edit: @escaping (Item) -> Edit?) {
        Task {
            while isBusy { try? await Task.sleep(for: .milliseconds(50)) }
            guard let (_, item) = find(selection) else { return error = "That item is no longer in the file, so nothing was changed." }
            if let edit = edit(item) { await perform(edit, on: selection.file) }
        }
    }

    /// Adds an action below another, or at the bottom of a project, and returns it to be selected, so that the next one can go below it.
    func add(_ text: String, below selection: Selection) async -> Selection? {
        while isBusy { try? await Task.sleep(for: .milliseconds(50)) }
        guard let (file, item) = find(selection) else {
            error = "That item is no longer in the file, so nothing was added."
            return nil
        }
        let line = file.outline.lineBelow(item.id)
        guard await perform(.addBelow(text, item), on: file.url), let outline = files.first(where: { $0.url == file.url })?.outline, outline.items.indices.contains(line) else { return nil }
        return Selection(file: file.url, ref: ItemRef(outline.items[line], in: outline))
    }

    func undo() async {
        guard !isBusy else { return }
        do { try await takeBack() } catch { self.error = error.localizedDescription }
    }

    func redo() async {
        guard !isBusy else { return }
        do { try await putBack() } catch { self.error = error.localizedDescription }
    }

    /// Remembers a change that was made, and tells about it.
    func note(_ change: Change) {
        history.add(change)
        tell(Notice(change: change))
    }

    private func tell(_ notice: Notice) {
        holdsNotice = false
        self.notice = notice
    }

    func takeBack() async throws {
        guard let change = lastChange else { return }
        isBusy = true
        defer { isBusy = false }
        let files = change.files.map { Change.File(url: $0.url, before: $0.after, after: $0.before) }
        try check(files, "undoing")
        if let step = change.reminder { try await reach(change) { try await reminders.undo(step) } }
        try swap(files, "undoing")
        history.stepBack()
        tell(Notice(change: change, isUndone: true))
        refresh()
        var failed = false
        for (doing, url) in change.doing where await !Self.revert(doing, for: url) { failed = true }
        if failed { throw EditError("The todo file was restored, but its doing entry couldn’t be changed back.") }
    }

    /// Makes the change again that was undone last.
    private func putBack() async throws {
        guard let change = history.undone.last else { return }
        isBusy = true
        defer { isBusy = false }
        try check(change.files, "redoing")
        if let step = change.reminder { try await reach(change) { try reminders.redo(step) } }
        try swap(change.files, "redoing")
        history.stepForward()
        tell(Notice(change: change))
        refresh()
        var failed = false
        for (doing, url) in change.doing where await !Self.repeated(doing, at: change.made, for: url) { failed = true }
        if failed { throw EditError("The todo file was changed again, but its doing entry couldn’t be.") }
    }

    /// Changes a reminder back or again. One that can't be is forgotten, so that it doesn't stand in the way of other changes.
    private func reach(_ change: Change, _ work: () async throws -> Void) async throws {
        do { try await work() } catch {
            history.forget { $0.id == change.id }
            notice = nil
            throw error
        }
    }

    /// Refuses files that aren't as they were left.
    private func check(_ files: [Change.File], _ what: String) throws {
        for file in files where try Data(contentsOf: file.url) != file.before {
            // Nor can anything else that was done to it, so don't let it stand in the way of other files.
            history.forget { $0.files.contains { $0.url == file.url } }
            notice = nil
            throw EditError("\(file.url.lastPathComponent) has changed since, so \(what) would lose newer edits.")
        }
    }

    private func swap(_ files: [Change.File], _ what: String) throws {
        try check(files, what)
        guard !files.isEmpty else { return }
        try Self.write(files)
        elsewhere.noteOwn(files)
    }

    /// Does to a `doing` entry what `revert` took back.
    private static func repeated(_ undo: Change.DoingUndo, at time: Date, for file: URL) async -> Bool {
        switch undo {
        case .cancel(let id): await Doing.resume(id, for: file)
        case .resume(let id): await Doing.finish(id, at: time, for: file)
        }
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

    func dismissNotice() {
        holdsNotice = false
        notice = nil
    }

    /// Saves the previous contents where na keeps its own backup, so `na undo` reverts edits made here too.
    private static func backUp(_ data: Data, for url: URL) throws {
        let backup = URL(filePath: registry.deletingLastPathComponent().path + "/backup" + url.path + ".bak")
        try FileManager.default.createDirectory(at: backup.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: backup, options: .atomic)
    }

    /// Writes every file, or puts back those already written.
    static func write(_ files: [Change.File]) throws {
        for (n, file) in files.enumerated() {
            do {
                try backUp(file.before, for: file.url)
                try write(file.after, to: file.url)
            } catch {
                for file in files[..<n] { try? write(file.before, to: file.url) }
                throw error
            }
        }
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
            return "Finished “\(i.plainTitle)”\(spent)\(comesBack(i))"
        case .makeNext(let i): return "Added the next “\(i.plainTitle)”"
        case .status(let i, .done, _): return "Finished “\(i.plainTitle)”\(comesBack(i))"
        case .status(let i, let state, _): return "Marked “\(i.plainTitle)” \(state.name.lowercased())"
        case .rename(let i, _): return "Renamed “\(i.plainTitle)”"
        case .tag(let i, "na", _) where i.tag("na") == nil: return "Made “\(i.plainTitle)” a next action"
        case .tag(let i, let name, let value):
            return i.tag(name) == nil ? "Added \(TagInput.text(name, value)) to “\(i.plainTitle)”" : "Changed @\(name) on “\(i.plainTitle)”"
        case .untag(let i, let name): return "Removed @\(name) from “\(i.plainTitle)”"
        case .note(let i, _): return "Changed the note on “\(i.plainTitle)”"
        case .move(let i, let project): return "Moved “\(i.plainTitle)” to \(project.words)"
        case .moveAll(let items, let project): return "Moved \(items.count) items to \(project.words)"
        case .delete(let i): return "Deleted “\(i.plainTitle)”"
        case .addProject(let name, let parent): return "Added the project \(name)" + (parent.map { " to \($0.words)" } ?? "")
        case .addSubtask(let text, let i): return "Added “\(text)” to “\(i.plainTitle)”"
        case .addBelow(let text, let i): return i.type == .project ? "Added “\(text)” to \(i.words)" : "Added “\(text)” below “\(i.plainTitle)”"
        case .several(let edits): return "Changed \(edits.count) items"
        case .review(let p, _, .some): return "Reviewed \(p.words)"
        case .review(let p, _, nil): return "Changed how often \(p.words) is reviewed"
        case .setStatus(let p, let status):
            if status.isOnHold { return "\(p.words) is on hold" + (status.until.map { ", deferred until \($0.midSentence)" } ?? "") }
            return status.until.map { "Deferred \(p.words) until \($0.midSentence)" } ?? "\(p.words) is active"
        case .place(let i, _, _): return "Moved “\(i.plainTitle)”"
        case .add(let text, let project, _, _): return "Added “\(text)” to \(project?.title ?? "Inbox")"
        }
    }

    private static func comesBack(_ item: Item) -> String {
        guard let next = item.next(completed: Date()) else { return "" }
        return next.due.map { " · next due " + $0.relative() } ?? next.deferred.map { " · back " + $0.relative() } ?? ""
    }

    /// na keeps each saved search in a text file of its own.
    private static func loadSearches(_ known: [NaSearch]) -> [NaSearch] {
        let folder = registry.deletingLastPathComponent().appending(path: "searches")
        return ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { $0.hasSuffix(".txt") && !$0.hasPrefix(".") }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .compactMap { file in
                guard let text = try? String(contentsOf: folder.appending(path: file), encoding: .utf8) else { return nil }
                let name = String(file.dropLast(4)), command = text.trimmingCharacters(in: .whitespacesAndNewlines)
                return known.first { $0.name == name && $0.command == command } ?? NaSearch(name: name, command: command)
            }
    }

    /// Returns nil for files that have since been deleted; na leaves those in its list.
    private static func load(_ url: URL, cached: TodoFile?) -> TodoFile? {
        guard let info = try? FileManager.default.attributesOfItem(atPath: url.path),
              let modified = info[.modificationDate] as? Date, let size = info[.size] as? Int else { return nil }
        if let cached, cached.modified == modified, cached.size == size { return cached }
        guard let data = try? Data(contentsOf: url) else { return cached }
        let outline = Outline(String(decoding: data, as: UTF8.self))
        return TodoFile(url: url, outline: outline, modified: modified, size: size)
    }
}

enum Filters {
    /// The `Next` search na writes into every new file. Next Actions replaces it in the sidebar.
    static let stockNext = "@na and not @done and not project = \"Archive\""
    /// Items put off until later stay out of the searches for what to do now.
    static let available = "not @deferred"
    /// The same search with those items in it, for the left panel, where a switch decides.
    static func withDeferred(_ query: String) -> String {
        let ending = " and \(available)"
        return query.hasSuffix(ending) ? String(query.dropLast(ending.count)) : query
    }
    static let next = "@na and not @done and not @cancelled and not @canceled and not project = \"Archive\" and \(available)"
    static let notFinished = "not @done and not @cancelled and not @canceled"
    static let inProgress = "(@started or @doing) and \(notFinished) and \(available)"
    /// Marked for today, due today, or overdue.
    static let today = "(@today or @due < tomorrow) and \(notFinished) and \(available)"
    static let flagged = "@flagged and \(notFinished) and \(available)"
    static let deferred = "@type = task and @deferred and \(notFinished)"
    static let notDone = "@type = task and \(notFinished) and \(available)"
    static let builtin = [
        (title: "Next Actions", icon: "arrow.right.circle", query: next),
        (title: "In Progress", icon: "circle.lefthalf.filled", query: inProgress),
        (title: "Today", icon: "star", query: today),
        (title: "Flagged", icon: "flag", query: flagged),
        (title: "Deferred", icon: "hourglass", query: deferred),
        (title: "Not Done", icon: "circle", query: notDone),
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
    var plainTitle: String { words }
}

extension Edit {
    /// The item this edit begins work on.
    var starts: Item? {
        switch self {
        case .start(let item, _), .status(let item, .inProgress, _): item
        default: nil
        }
    }

    /// The items this edit ends work on, so their `doing` entries should finish too.
    var stops: [Item] {
        switch self {
        case .finish(let item), .pause(let item): [item]
        case .status(let item, _, _) where item.isInProgress: [item]
        case .delete(let item) where item.isInProgress: [item]
        case .several(let edits): edits.flatMap(\.stops)
        default: []
        }
    }

    /// The item this edit finishes or cancels.
    var closes: Item? {
        switch self {
        case .finish(let item), .status(let item, .done, _), .status(let item, .cancelled, _): item
        default: nil
        }
    }

    func linked(to id: String) -> Edit {
        switch self {
        case .start(let item, _): .start(item, doingID: id)
        case .status(let item, let state, _): .status(item, state, doingID: id)
        default: self
        }
    }
}

/// The item shown in the details panel, followed as its file changes.
struct Selection: Equatable {
    /// Stays the same while the item's text and line change, so the panel keeps what is being typed.
    let id = UUID()
    let file: URL
    var ref: ItemRef
}

extension Library {
    /// How many items match across every file, counting those in Archive only while it is shown, unless told otherwise.
    func count(_ search: String, withArchive: Bool? = nil) -> Int {
        // Reading these also has the view that asks redrawn when they change.
        let (files, _) = (files, now), withArchive = withArchive ?? showsArchive
        let key = (withArchive ? "+" : "-") + search
        if let known = counts[key] { return known }
        guard let query = try? Query(search) else { return 0 }
        let count = files.reduce(0) { $0 + matches(query, search, in: $1.outline, withArchive: withArchive).count }
        counts[key] = count
        return count
    }

    /// What a search lists in one file.
    func matches(_ query: Query, _ search: String, in outline: Outline, withArchive: Bool? = nil) -> Set<Int> {
        let found = outline.listed(query.evaluate(outline, now: now))
        return withArchive ?? showsArchive ? found : found.subtracting(outline.hiddenArchive(from: [search]))
    }

    func find(_ selection: Selection) -> (file: TodoFile, item: Item)? {
        guard let file = files.first(where: { $0.url == selection.file }) else { return nil }
        return selection.ref.find(in: file.outline).map { (file, $0) }
    }

    /// The selection after clicking an item: that item alone, or with ⌘ or ⇧ held, along with others in the list.
    func selecting(_ item: Item, in file: TodoFile, from old: [Selection], listed: [(file: TodoFile, item: Item)], keys: NSEvent.ModifierFlags) -> [Selection] {
        func isSame(_ a: (file: TodoFile, item: Item), _ b: (file: TodoFile, item: Item)) -> Bool { a.item.id == b.item.id && a.file.url == b.file.url }
        func isThis(_ selection: Selection) -> Bool { find(selection).map { isSame($0, (file, item)) } ?? false }
        let new = Selection(file: file.url, ref: ItemRef(item, in: file.outline))
        // Only tasks are changed together, so that a project isn't caught up in it.
        let tasks = item.type == .task && old.allSatisfy { find($0)?.item.type == .task }
        if keys.contains(.command), tasks { return old.contains(where: isThis) ? old.filter { !isThis($0) } : old + [new] }
        if keys.contains(.shift), tasks, let anchor = old.last.flatMap(find) {
            let listed = listed.filter { $0.item.type == .task }
            guard let from = listed.firstIndex(where: { isSame($0, anchor) }), let to = listed.firstIndex(where: { isSame($0, (file, item)) }) else { return old }
            // The one clicked first stays last, so another Shift-click counts from it again.
            var taken = old.compactMap(find)
            let added = listed[min(from, to)...max(from, to)].filter { new in
                guard !taken.contains(where: { isSame($0, new) }) else { return false }
                taken.append(new)
                return true
            }
            return added.map { Selection(file: $0.file.url, ref: ItemRef($0.item, in: $0.file.outline)) } + old
        }
        return old.count == 1 && isThis(old[0]) ? old : [new]
    }

    /// The selected items that still exist, by file and in file order.
    func found(_ selections: [Selection]) -> [(file: TodoFile, items: [Item])] {
        files.compactMap { file in
            let ids = Set(selections.filter { $0.file == file.url }.compactMap { $0.ref.find(in: file.outline)?.id })
            return ids.isEmpty ? nil : (file, ids.sorted().map { file.outline.items[$0] })
        }
    }

    /// A repeating item finished with na or an editor, which leave no next occurrence.
    var missingNext: (file: TodoFile, item: Item)? {
        for file in files { if let item = file.outline.items.first(where: { $0.isMissingNext && !willFollowUp($0, in: file) }) { return (file, item) } }
        return nil
    }

    /// Every tag in use, how often, and its values, for completing tags as they are typed.
    var knownTags: [String: (count: Int, values: [String: Int])] {
        var known: [String: (count: Int, values: [String: Int])] = [:]
        for file in files {
            for item in file.outline.items {
                for tag in item.tags where !Outline.recordTags.contains(tag.name) {
                    known[tag.name, default: (0, [:])].count += 1
                    if let value = tag.value, !value.isEmpty { known[tag.name]!.values[value, default: 0] += 1 }
                }
            }
        }
        return known
    }

    var tagNames: [String] {
        Set(files.flatMap { $0.outline.tagCounts(without: showsArchive ? [] : $0.outline.archived).map(\.name) }).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}
