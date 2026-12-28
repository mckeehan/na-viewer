import Foundation
import TaskPaperKit

/// What is known about files changed outside the app, to do there what finishing an action here does.
struct Elsewhere {
    static let setting = "followsUp"
    static var isOn: Bool { UserDefaults.standard.bool(forKey: setting) }
    /// Seconds a file has to stay as it is, so that nobody is still writing it.
    static let quiet = 5.0
    /// With more than this at once, it is more likely a file that was restored or synced, so the user is asked.
    static let most = 5

    private static let handledKey = "followedUp"

    /// Each file as it was when last followed up.
    var settled: [URL: Outline] = [:]
    /// The version of each file seen last, and since when.
    var seen: [URL: (modified: Date, size: Int, since: Date, isDealtWith: Bool)] = [:]
    /// The tasks finished here since then, which have had all this done.
    var own: [URL: Set<String>] = [:]
    /// Repeating tasks that were dealt with once. If undoing brings one back, it is left alone.
    private(set) var handled = UserDefaults.standard.stringArray(forKey: handledKey) ?? []

    static func key(_ item: Item, _ url: URL) -> String { url.path + "\n" + item.text }

    mutating func handle(_ items: [Item], in url: URL) {
        guard !items.isEmpty else { return }
        handled = (handled + items.map { Self.key($0, url) }).suffix(500)
        UserDefaults.standard.set(handled, forKey: Self.handledKey)
    }

    mutating func noteOwn(_ files: [Library.Change.File]) {
        guard Self.isOn else { return }
        for file in files {
            let before = Outline(String(decoding: file.before, as: UTF8.self)), after = Outline(String(decoding: file.after, as: UTF8.self))
            own[file.url, default: []].formUnion(after.finished(since: before).map(\.text))
        }
    }

    /// Whether a file has been left alone for long enough, and hasn't been looked at since.
    mutating func isReady(_ file: TodoFile, now: Date) -> Bool {
        if let last = seen[file.url], last.modified == file.modified, last.size == file.size { return !last.isDealtWith && now.timeIntervalSince(last.since) >= Self.quiet }
        seen[file.url] = (file.modified, file.size, now, false)
        return false
    }
}

extension Library {
    /// Whether the next occurrence of a finished task is added by itself, or asked about with others.
    func willFollowUp(_ item: Item, in file: TodoFile) -> Bool {
        Elsewhere.isOn && item.next(completed: now) != nil && !elsewhere.handled.contains(Elsewhere.key(item, file.url))
    }

    /// Finishes the work on tasks that were finished elsewhere, one file at a time.
    func followUp() {
        guard Elsewhere.isOn else {
            if !elsewhere.seen.isEmpty { (elsewhere.settled, elsewhere.seen, elsewhere.own) = ([:], [:], [:]) }
            if !questions.isEmpty { questions = [:] }
            return
        }
        let time = Date()
        for file in files {
            if elsewhere.settled[file.url] == nil { elsewhere.settled[file.url] = file.outline }
            guard elsewhere.isReady(file, now: time), !isBusy else { continue }
            let (finished, missing) = pending(file)
            let count = Set((finished.filter { $0.doingID != nil || file.outline.following($0.id, onlyInOrder: true) != nil } + missing).map(\.id)).count
            if count > Elsewhere.most {
                if questions[file.url] != count { questions[file.url] = count }
                continue
            }
            if questions[file.url] != nil { questions[file.url] = nil }
            follow(file, finished, missing)
        }
    }

    /// What the user wants done about many tasks finished at once.
    func answer(_ url: URL, _ isWanted: Bool) {
        refresh()
        questions[url] = nil
        guard !isBusy, let file = files.first(where: { $0.url == url }) else { return }
        let (finished, missing) = pending(file)
        if isWanted { return follow(file, finished, missing) }
        elsewhere.handle(missing, in: url)
        settle(file)
    }

    private func settle(_ file: TodoFile) {
        (elsewhere.settled[file.url], elsewhere.own[file.url]) = (file.outline, nil)
        elsewhere.seen[file.url]?.isDealtWith = true
    }

    private func pending(_ file: TodoFile) -> (finished: [Item], missing: [Item]) {
        let own = elsewhere.own[file.url] ?? []
        let finished = elsewhere.settled[file.url].map { file.outline.finished(since: $0).filter { !own.contains($0.text) } } ?? []
        return (finished, file.outline.items.filter { $0.isMissingNext && willFollowUp($0, in: file) })
    }

    private func follow(_ file: TodoFile, _ finished: [Item], _ missing: [Item]) {
        let url = file.url
        do {
            // Only the version that was looked at is changed. Any other is looked at again when it is quiet.
            let before = try Data(contentsOf: url)
            guard let source = String(data: before, encoding: .utf8), Outline(source).items.map(\.text) == file.outline.items.map(\.text) else { return }
            let result = try FollowUp(source, finished: finished.map(\.id), missing: missing.map(\.id))
            let written = Change.File(url: url, before: before, after: Data(result.text.utf8))
            if written.before != written.after { try Self.write([written]) }
            elsewhere.handle(missing, in: url)
            settle(file)
            elsewhere.settled[url] = Outline(result.text)
            refresh()

            let ids = Doing.isOn ? finished.compactMap(\.doingID) : []
            guard written.before != written.after || !ids.isEmpty else { return }
            isBusy = !ids.isEmpty
            Task {
                var undo: [(Change.DoingUndo, URL)] = []
                for id in ids where await Doing.finish(id, for: url) { undo.append((.resume(id), url)) }
                isBusy = false
                guard written.before != written.after || !undo.isEmpty else { return }
                let about = Dictionary((finished + missing).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }).values
                var parts = [about.count == 1 ? "“\(about.first!.plainTitle)” was finished elsewhere" : "\(about.count) actions were finished elsewhere"]
                if !result.repeated.isEmpty { parts.append(result.repeated.count == 1 ? "added the next one" : "added the next \(result.repeated.count)") }
                if !result.steps.isEmpty { parts.append(result.steps.count == 1 ? "next step: “\(result.steps[0].plainTitle)”" : "\(result.steps.count) next steps") }
                if !undo.isEmpty { parts.append(undo.count == 1 ? "doing entry finished" : "\(undo.count) doing entries finished") }
                lastChange = Change(files: [written], summary: parts.joined(separator: " · "), doing: undo, finished: nil)
            }
        } catch {
            // Not tried again until the file changes, or the message would come back every second.
            settle(file)
            elsewhere.handle(missing, in: url)
            self.error = "NA Viewer couldn’t follow up on what was finished in \(file.name). \(error.localizedDescription)"
        }
    }
}
