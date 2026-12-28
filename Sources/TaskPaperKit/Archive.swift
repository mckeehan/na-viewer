import Foundation

extension Outline {
    /// The project na moves finished items to.
    public static let archive = "Archive"

    /// Everything in Archive, and Archive itself.
    public var archived: Set<Int> {
        projects.filter { $0.title == Self.archive }.reduce(into: []) { $0.formUnion([$1.id] + descendants(of: $1.id)) }
    }

    /// What a list leaves out while Archive is hidden. A search that names the project decides for itself, and nothing is left out of a project in Archive.
    public func hiddenArchive(from searches: [String], in project: Int? = nil) -> Set<Int> {
        guard !searches.contains(where: Self.namesArchive) else { return [] }
        let archived = archived
        return project.map(archived.contains) == true ? [] : archived
    }

    /// Whether a search asks about the project Archive, as in `project = "Archive"` or `/Archive//*`.
    public static func namesArchive(_ search: String) -> Bool {
        search.range(of: #"(\bproject\s*([=!<>]+|\w+\s)?|/)\s*(\[\w+\]\s*)?"?archive\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }
}
