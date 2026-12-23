import Foundation

/// The link na's StartDoing and FinishDoing plugins use: `@doing(id)` on the action, `na:id` in the `doing` entry's note.
public enum DoingLink {
    public static func newID() -> String { String(format: "%08x", UInt32.random(in: .min ... .max)) }

    public static func note(_ id: String) -> String { "na:\(id)" }

    /// The `doing` entry's title: the action without its bookkeeping tags, plus a tag naming the todo file.
    public static func title(_ item: Item, file: URL) -> String {
        let skip: Set = ["na", "doing", "priority", "start", "started", "done"]
        var text = item.text
        for tag in item.tags.reversed() where skip.contains(tag.name) { text.removeSubrange(tag.range) }
        if text.hasPrefix("- ") { text.removeFirst(2) }
        var name = file.deletingPathExtension().lastPathComponent
        if name.lowercased() == "todo" { name = file.deletingLastPathComponent().lastPathComponent }
        let tag = name.lowercased().replacingOccurrences(of: "[^a-z0-9_]+", with: "_", options: .regularExpression)
        return (text.replacingOccurrences(of: "|", with: "/") + " @\(tag)").split(separator: " ").joined(separator: " ")
    }
}

extension Item {
    public var doingID: String? { tag("doing")?.value.flatMap { $0.isEmpty ? nil : $0 } }
}
