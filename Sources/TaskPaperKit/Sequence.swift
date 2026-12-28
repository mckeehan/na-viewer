import Foundation

/// How a project's actions relate, in the words of an OmniFocus export's `@projecttype`.
enum ProjectType: String { case sequential, parallel, singleaction }

extension Item {
    var projectType: ProjectType? { tag("projecttype")?.value.flatMap { ProjectType(rawValue: $0.lowercased()) } }
}

extension Outline {
    /// Whether a task has steps, and none is left to do. What is inside a closed one went with it.
    public func stepsAreDone(of id: Int) -> Bool {
        let steps = items[id].children.map { items[$0] }.filter { $0.type == .task }
        return !steps.isEmpty && steps.allSatisfy { $0.state == .done || $0.state == .cancelled }
    }

    /// The task to make the next action now that this one is closed. Nil when its project still has a next action, or the order of its tasks doesn't matter.
    /// A task with a `@projecttype` of its own counts as the project of what is in it.
    ///
    /// Subtasks come before the task they belong to. After the last task, it is the first one passed over. What is put off until later is skipped.
    /// - Parameter onlyInOrder: Ask only about what is sequential.
    public func following(_ id: Int, onlyInOrder: Bool = false, now: Date = Date()) -> Item? {
        let closed = items[id]
        guard closed.type == .task, closed.state == .done || closed.state == .cancelled, holder(of: id) == nil, let project = project(containing: id) else { return nil }
        let group = ancestors(of: id).map { items[$0] }.first { $0.type == .task && $0.projectType != nil } ?? project
        guard group.type == .project || group.state == .open || group.state == .inProgress else { return nil }
        let type = group.projectType
        guard type == .sequential || (!onlyInOrder && type == nil && closed.tag("na") != nil) else { return nil }

        var order: [Int] = []
        // What is inside a closed task went with it, and what is inside a waiting one waits too.
        func visit(_ i: Int) {
            guard items[i].type == .task else { return }
            if i == id { return order.append(i) }
            guard items[i].state == .open || items[i].state == .inProgress else { return }
            items[i].children.forEach(visit)
            order.append(i)
        }
        group.children.forEach(visit)
        // A closed task inside another closed one is not in the order; nothing follows it.
        guard let at = order.firstIndex(of: id) else { return nil }
        let open = order[(at + 1)...] + order[..<at]
        guard !open.contains(where: { items[$0].tag("na") != nil || items[$0].state == .inProgress }) else { return nil }
        return open.first { !isDeferred($0, now: now) }.map { items[$0] }
    }
}
