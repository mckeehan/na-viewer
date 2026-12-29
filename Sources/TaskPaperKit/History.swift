/// What can be undone and redone, latest last. Holds the changes; making and reversing them is up to its owner.
public struct History<Change> {
    public private(set) var done: [Change] = []
    public private(set) var undone: [Change] = []
    private let most: Int

    public init(most: Int = 50) { self.most = most }

    /// A new change. What was undone before it can't be redone any more.
    public mutating func add(_ change: Change) {
        done = (done + [change]).suffix(most)
        undone = []
    }

    /// Notes that the latest change was undone.
    public mutating func stepBack() { if let change = done.popLast() { undone.append(change) } }

    /// Notes that the change undone last was made again.
    public mutating func stepForward() { if let change = undone.popLast() { done.append(change) } }

    /// Forgets changes that can no longer be undone or redone.
    public mutating func forget(where isGone: (Change) -> Bool) {
        done.removeAll(where: isGone)
        undone.removeAll(where: isGone)
    }
}
