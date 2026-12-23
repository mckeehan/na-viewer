import SwiftUI

/// A saved search across every todo file, shown as an icon in the leftmost rail.
/// The rail and the results are driven entirely by these values, so user-defined views only need to be added to `all`.
struct ActionView: Identifiable, Hashable, Codable {
    enum Tint: String, Codable {
        case blue, orange, purple, green, red, yellow, gray

        var color: Color {
            switch self {
            case .blue: .blue
            case .orange: .orange
            case .purple: .purple
            case .green: .green
            case .red: .red
            case .yellow: .yellow
            case .gray: .gray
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

    static let inProgress = ActionView(
        id: "in-progress", title: "In Progress", icon: "circle.lefthalf.filled", tint: .orange, query: Filters.inProgress,
        emptyTitle: "Nothing In Progress", emptyMessage: "Actions you start appear here until they are done.")

    static let today = ActionView(
        id: "today", title: "Today", icon: "star.fill", tint: .yellow, query: Filters.today,
        emptyTitle: "Nothing for Today", emptyMessage: "Actions tagged @today, due today or overdue appear here.")

    static let all = [inProgress, today]

    /// The items carrying one tag, for the Tags screen.
    static func tag(_ name: String, includeFinished: Bool) -> ActionView {
        ActionView(id: "tag:\(name)", title: "@\(name)", icon: "tag", tint: .purple,
                   query: includeFinished ? "@\(name)" : "@\(name) and \(Filters.notFinished)",
                   emptyTitle: "Nothing Tagged @\(name)",
                   emptyMessage: includeFinished ? "No item has this tag." : "Every item with this tag is done or cancelled.")
    }
}
