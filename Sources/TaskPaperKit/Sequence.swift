import Foundation

/// How a project's actions relate, in the words of an OmniFocus export's `@projecttype`.
enum ProjectType: String { case sequential, parallel, singleaction }

extension Outline {
    /// The task to make the next action now that this one is closed. Nil when its project still has a next action, or the order of its tasks doesn't matter.
    ///
    /// Subtasks come before the task they belong to. After the last task, it is the first one passed over. What is put off until later is skipped.
    public func following(_ id: Int, now: Date = Date()) -> Item? {
        let closed = items[id]
        guard closed.type == .task, closed.state == .done || closed.state == .cancelled, holder(of: id) == nil, let project = project(containing: id) else { return nil }
        let type = project.tag("projecttype")?.value.flatMap { ProjectType(rawValue: $0.lowercased()) }
        guard type == .sequential || (type == nil && closed.tag("na") != nil) else { return nil }

        var order: [Int] = []
        // What is inside a closed task went with it, and what is inside a waiting one waits too.
        func visit(_ i: Int) {
            guard items[i].type == .task else { return }
            if i == id { return order.append(i) }
            guard items[i].state == .open || items[i].state == .inProgress else { return }
            items[i].children.forEach(visit)
            order.append(i)
        }
        project.children.forEach(visit)
        // A closed task inside another closed one is not in the order; nothing follows it.
        guard let at = order.firstIndex(of: id) else { return nil }
        let open = order[(at + 1)...] + order[..<at]
        guard !open.contains(where: { items[$0].tag("na") != nil || items[$0].state == .inProgress }) else { return nil }
        return open.first { !isDeferred($0, now: now) }.map { items[$0] }
    }
}
