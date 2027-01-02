import Foundation

extension Edit {
    /// Removes an item with everything below it.
    static func delete(_ item: Item, from lines: inout [String]) throws {
        let outline = Outline(lines.joined(separator: "\n"))
        guard item.type != .note else { throw EditError("Only tasks and projects can be deleted here.") }
        // Its reviews go too, or a new project of the same name would inherit them.
        let path = item.type == .project ? outline.naPath(of: item.id) : nil
        lines.removeSubrange(item.id...(outline.descendants(of: item.id).max() ?? item.id))
        let left = Outline(lines.joined(separator: "\n"))
        guard let path, !left.projects.contains(where: { left.naPath(of: $0.id) == path }) else { return }
        for line in left.reviewLines.filter({ $0.key == path || $0.key.hasPrefix(path + ":") }).map(\.value.id).sorted(by: >) {
            lines.remove(at: line)
        }
    }

    /// Adds a project at the end of another, or at the top level above the archive and na's searches.
    static func addProject(_ name: String, in parent: Item?, to lines: inout [String]) throws {
        var name = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        while name.hasSuffix(":") { name.removeLast() }
        guard !name.isEmpty else { throw EditError("Type a name for the project.") }
        guard Outline(name + ":").items.first?.type == .project, !name.contains(":") else { throw EditError("A project’s name can’t start with “- ” or contain a colon.") }
        guard TagParser.parse(name).isEmpty else { throw EditError("na doesn’t recognize a project whose line has tags, so leave them out of its name.") }

        let outline = Outline(lines.joined(separator: "\n"))
        guard !outline.projects.contains(where: { $0.parent == parent?.id && $0.title == name }) else { throw EditError("There is already a project called “\(name)” there.") }
        if let parent {
            guard parent.type == .project else { throw EditError("A project can only go into another project.") }
            let sibling = outline.items[parent.id].children.last { outline.items[$0].type == .project }
            lines.insert((sibling.map { indentation(lines[$0]) } ?? indentation(lines[parent.id]) + "\t") + name + ":", at: (outline.descendants(of: parent.id).max() ?? parent.id) + 1)
        } else {
            let last = outline.projects.first { $0.parent == nil && ($0.title == Outline.archive || Outline.recordSections.contains($0.title)) }?.id
            lines.insert(name + ":", at: last ?? (lines.last?.isEmpty == true ? lines.count - 1 : lines.count))
        }
    }

    /// Adds a task below another's subtasks. It isn't made a next action, because the task it belongs to may be one.
    static func addSubtask(_ text: String, to task: Item, in lines: inout [String]) throws {
        var text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if text.hasPrefix("- ") { text.removeFirst(2) }
        guard !text.isEmpty else { throw EditError("Type something to add.") }
        guard task.type == .task else { throw EditError("Subtasks can only be added to a task.") }
        let outline = Outline(lines.joined(separator: "\n"))
        let sibling = outline.items[task.id].children.last { outline.items[$0].type == .task }
        lines.insert((sibling.map { indentation(lines[$0]) } ?? indentation(lines[task.id]) + "\t") + "- " + text, at: (outline.descendants(of: task.id).max() ?? task.id) + 1)
    }

    /// Adds a task after another, past its note and subtasks, or after a project's own tasks. It is only made a next action when its text says so.
    static func addBelow(_ text: String, _ item: Item, in lines: inout [String]) throws {
        var text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if text.hasPrefix("- ") { text.removeFirst(2) }
        guard !text.isEmpty else { throw EditError("Type something to add.") }
        guard item.type != .note else { throw EditError("Select an action or a project to add one below it.") }
        let outline = Outline(lines.joined(separator: "\n"))
        let indent = item.type == .task ? indentation(lines[item.id]) : String(repeating: "\t", count: slot(.end, in: outline.items[item.id], outline).indent)
        lines.insert(indent + "- " + text, at: outline.lineBelow(item.id))
    }

    /// Moves items, each with everything below it, to the end of a project's own items, in the order they are in.
    static func move(_ items: [Item], to project: Item, in lines: inout [String]) throws {
        let outline = Outline(lines.joined(separator: "\n"))
        let chosen = Set(items.map(\.id))
        let moving = chosen.sorted().filter { id in outline.items[id].parent != project.id && !outline.ancestors(of: id).contains(where: chosen.contains) }
        guard project.type == .project, !chosen.contains(project.id), !outline.ancestors(of: project.id).contains(where: chosen.contains) else {
            throw EditError("An item can’t be moved into itself.")
        }
        let blocks = moving.map { $0...(outline.descendants(of: $0).max() ?? $0) }
        let texts = blocks.map { Array(lines[$0]) }
        for block in blocks.reversed() { lines.removeSubrange(block) }

        let left = Outline(lines.joined(separator: "\n"))
        let target = left.items[project.id - blocks.filter { $0.lowerBound < project.id }.reduce(0) { $0 + $1.count }]
        let (at, indent) = slot(.end, in: target, left)
        lines.insert(contentsOf: texts.flatMap { block in
            let old = indentation(block[0])
            return block.map { $0.hasPrefix(old) && !$0.allSatisfy(\.isWhitespace) ? String(repeating: "\t", count: indent) + $0.dropFirst(old.count) : $0 }
        }, at: at)
    }
}

extension Outline {
    /// Where `Edit.addBelow` puts a new task: after a task and everything below it, or after a project's own tasks.
    public func lineBelow(_ id: Int) -> Int {
        items[id].type == .project ? Edit.slot(.end, in: items[id], self).at : (descendants(of: id).max() ?? id) + 1
    }
}
