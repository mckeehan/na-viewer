import Foundation

extension Outline {
    /// The tasks finished since an older version of the same file, wherever they are now.
    /// One counts when it was open before and isn't any more, so items that arrive finished, such as those moved from another file, don't.
    public func finished(since old: Outline) -> [Item] {
        func open(_ outline: Outline) -> [Item] { outline.items.filter { $0.type == .task && $0.state != .done && $0.state != .cancelled } }
        func counts(_ keys: [String]) -> [String: Int] { Dictionary(keys.map { ($0, 1) }, uniquingKeysWith: +) }
        let openBefore = open(old), openNow = open(self)
        var gone = counts(openBefore.map(\.words)).merging(counts(openNow.map(\.words))) { $0 - $1 }
        let known = Set(openBefore.map(\.words))
        let ids = Set(openBefore.compactMap(\.doingID)).subtracting(openNow.compactMap(\.doingID))
        var doneBefore = counts(old.items.filter { $0.type == .task && $0.isDone }.map(\.text))
        return items.filter { item in
            guard item.type == .task, item.isDone else { return false }
            if let n = doneBefore[item.text], n > 0 { doneBefore[item.text] = n - 1; return false }
            let isLinked = item.doingID.map(ids.contains) ?? false
            guard isLinked || (known.contains(item.words) && gone[item.words, default: 0] > 0) else { return false }
            gone[item.words, default: 0] -= 1
            return true
        }
    }
}

/// What finishing in the app does besides `@done`, for tasks finished somewhere else: the next occurrence of those that repeat,
/// and `@na` for the next step of something sequential.
public struct FollowUp {
    /// The file as it should become.
    public let text: String
    /// The finished tasks whose next occurrence was added.
    public private(set) var repeated: [Item] = []
    /// The steps made next actions.
    public private(set) var steps: [Item] = []

    /// - Parameters:
    ///   - finished: The lines of the tasks just finished.
    ///   - missing: The lines of finished tasks that should repeat. One whose rule can't be read is left as it is.
    public init(_ source: String, finished: [Int], missing: [Int], now: Date = Date()) throws {
        var text = source, finished = finished.sorted()
        // From the bottom up, so that a subtask has its next occurrence before the task it is in is copied.
        var left = Array(missing.sorted().reversed())
        while !left.isEmpty {
            let id = left.removeFirst(), outline = Outline(text), item = outline.items[id]
            guard item.isMissingNext, item.next(completed: now) != nil else { continue }
            let after = try Edit.makeNext(item).apply(to: text, now: now)
            let added = Outline(after).items.count - outline.items.count
            let at = outline.archived.contains(id) ? outline.inbox.map { $0.id + 1 } ?? 0 : (outline.descendants(of: id).max() ?? id) + 1
            left = left.map { $0 >= at ? $0 + added : $0 }
            finished = finished.map { $0 >= at ? $0 + added : $0 }
            text = after
            repeated.append(item)
        }
        for id in finished {
            guard let step = Outline(text).following(id, onlyInOrder: true, now: now) else { continue }
            text = try Edit.tag(step, "na", value: nil).apply(to: text, now: now)
            steps.append(step)
        }
        self.text = text
    }
}
