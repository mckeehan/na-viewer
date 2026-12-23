import SwiftUI

/// A saved search across every todo file, shown as an icon in the leftmost rail.
/// The rail and the results are driven entirely by these values. `SidebarStore` adds the searches saved in na.
struct ActionView: Identifiable, Hashable, Codable {
    enum Tint: String, Codable, CaseIterable {
        case red, orange, yellow, green, teal, blue, purple, pink, gray

        var color: Color {
            switch self {
            case .blue: .blue
            case .orange: .orange
            case .purple: .purple
            case .green: .green
            case .red: .red
            case .yellow: .yellow
            case .gray: .gray
            case .teal: .teal
            case .pink: .pink
            }
        }
    }

    let id: String
    var title: String
    var icon: String
    var tint: Tint
    var query: String
    /// Shown when nothing matches.
    var emptyTitle: String
    var emptyMessage: String
    /// Leaves out what is put off until later. The user can change it for each search.
    var hidesDeferred = false

    /// The search to run, with the user's choice about deferred items applied.
    var fullQuery: String { hidesDeferred ? "(\(query)) except @deferred" : query }

    static let inProgress = ActionView(
        id: "in-progress", title: "In Progress", icon: "circle.lefthalf.filled", tint: .orange, query: Filters.withDeferred(Filters.inProgress),
        emptyTitle: "Nothing In Progress", emptyMessage: "Actions you start appear here until they are done.", hidesDeferred: true)

    static let today = ActionView(
        id: "today", title: "Today", icon: "star.fill", tint: .yellow, query: Filters.withDeferred(Filters.today),
        emptyTitle: "Nothing for Today", emptyMessage: "Actions tagged @today, due today or overdue appear here.", hidesDeferred: true)

    /// In the panel until the user chooses otherwise. The other searches start under More.
    static let shownAtFirst: Set = [inProgress.id, today.id]

    static let builtin = [
        inProgress, today,
        ActionView(id: "next", title: "Next Actions", icon: "arrow.right.circle", tint: .blue, query: Filters.withDeferred(Filters.next),
                   emptyTitle: "No Next Actions", emptyMessage: "Open actions tagged @na appear here.", hidesDeferred: true),
        ActionView(id: "flagged", title: "Flagged", icon: "flag.fill", tint: .orange, query: Filters.withDeferred(Filters.flagged),
                   emptyTitle: "Nothing Flagged", emptyMessage: "Actions tagged @flagged appear here until they are done.", hidesDeferred: true),
        ActionView(id: "deferred", title: "Deferred", icon: "hourglass", tint: .teal, query: Filters.deferred,
                   emptyTitle: "Nothing Deferred", emptyMessage: "Actions with a @defer date still to come, or in a project that is deferred or on hold, wait here."),
        ActionView(id: "not-done", title: "Not Done", icon: "circle", tint: .gray, query: Filters.withDeferred(Filters.notDone),
                   emptyTitle: "Everything Is Done", emptyMessage: "Every action in your todo files is done, cancelled or deferred.", hidesDeferred: true),
        ActionView(id: "done", title: "Done", icon: "checkmark.circle", tint: .green, query: "@done",
                   emptyTitle: "Nothing Done", emptyMessage: "Actions you finish appear here."),
    ]

    /// The items carrying one tag, for the Tags screen.
    static func tag(_ name: String, includeFinished: Bool) -> ActionView {
        ActionView(id: "tag:\(name)", title: "@\(name)", icon: "tag", tint: .purple,
                   query: includeFinished ? "@\(name)" : "@\(name) and \(Filters.notFinished)",
                   emptyTitle: "Nothing Tagged @\(name)",
                   emptyMessage: includeFinished ? "No item has this tag." : "Every item with this tag is done or cancelled.")
    }
}
