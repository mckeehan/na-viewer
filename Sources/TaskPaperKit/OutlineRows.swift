import Foundation

/// The lines of an outline to list, with folded projects closed up.
public struct OutlineRow: Equatable {
    public let id: Int
    /// Shown only to give a match its place in the outline.
    public let isContext: Bool
    public let indent: Int
    /// A project with something listed below it.
    public let isFoldable: Bool
    public let isCollapsed: Bool
    /// What a collapsed project is hiding: matches in a search, otherwise unfinished tasks.
    public let hidden: Int
}

extension Outline {
    /// The lines the details panel shows as an item's note, with the item each belongs to. Lists leave them out.
    /// Other notes, such as text above the first item or below a subtask, appear nowhere else and are not included.
    public var noteOwners: [Int: Int] {
        var owners: [Int: Int] = [:]
        for item in items.dropLast() where item.type != .note && items[item.id + 1].type == .note {
            for line in noteLines(of: item.id) { owners[line] = item.id }
        }
        return owners
    }

    /// A search's matches as they are listed: a match in an item's note counts as that item.
    public func listed(_ matches: some Sequence<Int>) -> Set<Int> {
        let owners = noteOwners
        return Set(matches.map { owners[$0] ?? $0 })
    }

    /// - Parameters:
    ///   - scope: The lines to consider, in order.
    ///   - found: The matches of a search, listed with the projects they are in. Nil lists everything.
    ///   - heading: The name already shown above these lines. A top-level project that only repeats it is left out, unless it has a note to point out.
    public func rows(in scope: [Int], found: Set<Int>?, heading: String? = nil, isCollapsed: (Int) -> Bool) -> [OutlineRow] {
        var shown = Set(scope)
        if let found { shown.formIntersection(found.union(found.flatMap(ancestors(of:)))) }
        let ids = shown.sorted()
        let counted = countable(found).intersection(shown)
        let withContent = Set(ids.flatMap(ancestors(of:)))

        let repeated = Set(ids.filter { id in
            guard let heading, items[id].type == .project, items[id].parent == nil, items[id].tags.isEmpty,
                  Self.simplified(items[id].title) == Self.simplified(heading), found?.contains(id) != true,
                  found != nil || noteLines(of: id).isEmpty else { return false }
            // Its own tasks would seem to belong to the project above, so then it is only left out at the top.
            return id == ids.first || !items[id].children.contains { shown.contains($0) && items[$0].type != .project }
        })
        let collapsed = Set(ids.filter { items[$0].type == .project && withContent.contains($0) && !repeated.contains($0) && isCollapsed($0) })

        return ids.compactMap { id in
            let above = ancestors(of: id)
            guard !repeated.contains(id), !above.contains(where: collapsed.contains) else { return nil }
            let outdent = above.contains { repeated.contains($0) && items[$0].indent < items[id].indent } ? 1 : 0
            return OutlineRow(id: id, isContext: found.map { !$0.contains(id) } ?? false, indent: items[id].indent - outdent,
                              isFoldable: items[id].type == .project && withContent.contains(id), isCollapsed: collapsed.contains(id),
                              hidden: collapsed.contains(id) ? counted.intersection(descendants(of: id)).count : 0)
        }
    }

    /// What is worth counting when hidden: the matches of a search, otherwise unfinished tasks.
    public func countable(_ found: Set<Int>?) -> Set<Int> {
        found ?? Set(items.filter { $0.type == .task && $0.state != .done && $0.state != .cancelled }.map(\.id))
    }

    private static func simplified(_ name: String) -> String { name.lowercased().filter { $0.isLetter || $0.isNumber } }
}
