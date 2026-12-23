import Foundation

/// Whether a project as a whole is set aside. Kept beside its reviews, since na doesn't recognize a project whose line has tags:
///
///     Project Reviews:
///         Home:Garden @reviewed(2026-12-23) @onhold @deferuntil(2027-03-01)
///
/// Tags on the project's own line, as in an OmniFocus export, count as well.
public struct ProjectStatus: Equatable {
    public var isOnHold: Bool
    /// Its actions wait until then.
    public var until: TagDate?

    public init(isOnHold: Bool = false, until: TagDate? = nil) { (self.isOnHold, self.until) = (isOnHold, until) }

    /// What the project's own line may say instead.
    static let ownTags: Set = ["waiting", "hold", "blocked", "maybe", "someday", "defer"]
}

extension Outline {
    /// The project's own status; it may also be inside one that is set aside.
    public func status(of project: Int) -> ProjectStatus {
        let item = items[project], line = records[project].map { items[$0] }
        return ProjectStatus(isOnHold: line?.tag("onhold") != nil || item.state == .waiting || item.state == .maybe,
                             until: line?.tag("deferuntil")?.value.flatMap { TagDate($0) } ?? item.deferred)
    }

    /// Whether an item is part of na's searches or the reviews, rather than something to do.
    public func isRecord(_ id: Int) -> Bool { ([id] + ancestors(of: id)).contains { Self.recordSections.contains(items[$0].title) } }

    /// The date an item itself is put off until.
    public func deferral(of id: Int) -> TagDate? { items[id].type == .project ? status(of: id).until : items[id].deferred }

    /// The project on hold that an item is in, or is.
    public func holder(of id: Int) -> Item? {
        ([id] + ancestors(of: id)).first { items[$0].type == .project && status(of: $0).isOnHold }.map { items[$0] }
    }
}
