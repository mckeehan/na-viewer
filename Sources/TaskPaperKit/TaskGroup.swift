import Foundation

extension Item {
    /// Where or how it is done: the first tag without a value that isn't a mark of status, such as `office` for `@office`.
    public var context: String? {
        let marks: Set = ["na", "flagged", "today", "started", "doing", "done", "waiting", "hold", "blocked", "maybe", "someday", "cancelled", "canceled"]
        return tags.first { $0.value == nil && !marks.contains($0.name) }?.name
    }

    /// What is due first, then by name.
    public static func byDue(_ a: Item, _ b: Item) -> Bool {
        let (x, y) = (a.due?.date ?? .distantFuture, b.due?.date ?? .distantFuture)
        return x == y ? a.words.localizedStandardCompare(b.words) == .orderedAscending : x < y
    }
}

extension Item {
    /// What is flagged and not finished, then what is due first, then by name.
    static func byFlag(_ a: Item, _ b: Item) -> Bool {
        let (x, y) = (a.isFlagged && !a.isClosed, b.isFlagged && !b.isClosed)
        return x == y ? byDue(a, b) : x
    }

    private var isClosed: Bool { state == .done || state == .cancelled }
}

/// Tasks found in several files that belong under one heading.
public struct TaskGroup: Identifiable {
    public enum Kind: String, CaseIterable { case file, project, context }

    public struct Entry: Identifiable {
        /// Which of the files it is in.
        public let file: Int
        public let item: Item
        public var id: [Int] { [file, item.id] }
    }

    /// The same as long as the heading is, to remember which ones are folded.
    public let id: String
    public let title: String
    /// The file a project is in.
    public let detail: String?
    public private(set) var entries: [Entry] = []

    /// - Parameter files: Each file's path, name and outline, with the tasks found in it.
    public static func groups(_ files: [(path: String, name: String, outline: Outline, found: [Item])], by kind: Kind) -> [TaskGroup] {
        var groups: [TaskGroup] = [], places: [String: Int] = [:]
        for (index, file) in files.enumerated() {
            for item in file.found {
                let id: String, title: String
                var detail: String?
                switch kind {
                case .file: (id, title) = (file.path, file.name)
                case .project:
                    let path = file.outline.project(containing: item.id).map { file.outline.naPath(of: $0.id) } ?? ""
                    (id, title) = (file.path + "\n" + path, path.isEmpty ? file.name : path.replacingOccurrences(of: ":", with: " › "))
                    detail = title == file.name ? nil : file.name
                case .context:
                    let context = item.context ?? ""
                    (id, title) = (context, context.isEmpty ? "Other" : context.prefix(1).uppercased() + context.dropFirst())
                }
                if places[id] == nil {
                    places[id] = groups.count
                    groups.append(TaskGroup(id: kind.rawValue + "\n" + id, title: title, detail: detail))
                }
                groups[places[id]!].entries.append(Entry(file: index, item: item))
            }
        }
        guard kind == .context else { return groups }
        for i in groups.indices { groups[i].entries.sort { Item.byFlag($0.item, $1.item) } }
        let other = kind.rawValue + "\n"
        return groups.filter { $0.id != other } + groups.filter { $0.id == other }
    }
}
