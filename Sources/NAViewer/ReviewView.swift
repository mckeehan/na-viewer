import SwiftUI
import TaskPaperKit

/// The Review screen: projects waiting to be looked over, and the actions of the one chosen.
struct ReviewView: View {
    let library: Library
    /// The project on screen. Nil shows the first one due.
    @Binding var chosen: Project?
    @Binding var selection: [Selection]
    @AppStorage(ReviewView.setting) private var usual = ReviewView.usualAtFirst
    @AppStorage("reviewListWidth") private var width = 260.0

    static let id = "review"
    /// How often projects without a schedule of their own are reviewed. Empty leaves them out.
    static let setting = "reviewEvery"
    static let usualAtFirst = "every week"
    static let choices = ["every week", "every 2 weeks", "every month", "every 3 months", "every year"]

    /// Names a project in a way that survives edits to its file.
    struct Project: Hashable {
        let file: URL
        let path: String
    }

    struct Row: Identifiable {
        let file: TodoFile
        let review: ProjectReview
        var project: Item { file.outline.items[review.project] }
        var id: Project { Project(file: file.url, path: file.outline.path(of: review.project)) }
        /// The projects around it, then its file.
        var place: String { (file.outline.ancestors(of: review.project).reversed().map { file.outline.items[$0].title } + [file.name]).joined(separator: " · ") }
    }

    static func current(_ rows: [Row], _ chosen: Project?) -> Row? { rows.first { $0.id == chosen } ?? rows.first(where: \.review.isDue) }

    var body: some View {
        let rows = library.reviews(every: usual)
        let current = Self.current(rows, chosen)
        HStack(spacing: 0) {
            list(rows, current)
                .panelWidth(width)
            ColumnDivider(width: $width, range: 200...400)
            if let current {
                VStack(spacing: 0) {
                    header(current, rows)
                    Divider()
                    ReviewActions(library: library, row: current, selection: $selection).id(current.id)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 0) {
                    ContentUnavailableView(rows.isEmpty ? "No Projects" : "Nothing to Review", systemImage: rows.isEmpty ? "tray" : "checkmark.seal",
                                           description: Text(rows.isEmpty ? "Projects with open actions appear here." : "Choose a project on the left to look at it anyway."))
                        .frame(maxHeight: .infinity)
                    ChangeBar(library: library)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onChange(of: current?.id) { selection = [] }
    }

    private func list(_ rows: [Row], _ current: Row?) -> some View {
        List(selection: Binding<Project?>(get: { current?.id }, set: { if let id = $0 { chosen = id } })) {
            section("To Review", rows.filter(\.review.isDue))
            section("Later", rows.filter { !$0.review.isDue && $0.review.every != nil }.sorted { ($0.review.next?.date ?? .distantFuture) < ($1.review.next?.date ?? .distantFuture) })
            section("Not Scheduled", rows.filter { $0.review.every == nil })
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .background(SidebarBackground())
    }

    @ViewBuilder private func section(_ title: String, _ rows: [Row]) -> some View {
        if !rows.isEmpty {
            Section {
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(row.project.words).listRowFont().lineLimit(1)
                            Spacer(minLength: 4)
                            if !row.review.isDue, let next = row.review.next { Text(next.relative()).textFont(.caption).foregroundStyle(.secondary).help("Next review \(next.text)") }
                        }
                        Text(row.place).textFont(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        StepLabel(step: row.review.step).textFont(.caption)
                    }
                    .padding(.vertical, 3)
                    .tag(row.id)
                }
            } header: { SidebarHeading(title) }
        }
    }

    private func header(_ row: Row, _ rows: [Row]) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(row.project.words).textFont(.title3, weight: .semibold).lineLimit(1).truncationMode(.middle)
                HStack(spacing: 10) {
                    StepLabel(step: row.review.step)
                    Text(row.review.lastText).foregroundStyle(.secondary)
                }
                .textFont(.callout)
                .lineLimit(1)
            }
            Spacer(minLength: 0)
            Text("Review").fixedSize()
            FrequencyPicker(review: row.review, usual: usual, fills: false) { rule in
                chosen = row.id
                Task { await library.perform(.review(row.project, every: rule), on: row.file.url) }
            }
            .fixedSize()
            let status = row.file.outline.status(of: row.review.project)
            Button(status.isOnHold ? "Make Active" : "Put on Hold") {
                chosen = row.id
                Task { await library.perform(.setStatus(row.project, ProjectStatus(isOnHold: !status.isOnHold, until: status.until)), on: row.file.url) }
            }
            .fixedSize()
            .help(status.isOnHold ? "Show its actions in Next Actions and the other lists again" : "Keep its actions out of Next Actions and the other lists")
            Button("Mark Reviewed") { reviewed(row, rows) }
                .keyboardShortcut("r")
                .help("Record today as the last review and go to the next project (⌘R)")
        }
        .disabled(library.isBusy)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func reviewed(_ row: Row, _ rows: [Row]) {
        // On to the one below it, or back to the first that is left.
        let due = rows.filter(\.review.isDue).map(\.id)
        let next = due.firstIndex(of: row.id).flatMap { due.indices.contains($0 + 1) ? due[$0 + 1] : nil }
        Task {
            await library.perform(.review(row.project, reviewed: Date()), on: row.file.url)
            if library.error == nil { chosen = next }
        }
    }
}

/// The open actions of the project under review.
private struct ReviewActions: View {
    let library: Library
    let row: ReviewView.Row
    @Binding var selection: [Selection]
    @State private var query = ""

    var body: some View {
        DocumentView(library: library, files: [row.file], isAll: false,
                     view: ActionView(id: ReviewView.id, title: row.project.words, icon: "checkmark.circle", tint: .green,
                                      query: "@type = task and \(Filters.notFinished)", emptyTitle: "Nothing Left to Do",
                                      emptyMessage: "Every action in this project is done or cancelled."),
                     query: $query, focus: .constant(row.id.path), selection: $selection)
    }
}

/// Whether a project can move forward, flagging one that has no next action.
struct StepLabel: View {
    let step: NextStep

    var body: some View {
        switch step {
        case .ready: Label(step.words, systemImage: "arrow.right.circle").foregroundStyle(.secondary)
        case .missing: Label(step.words, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            .help("It has actions to do, but none is tagged @na. Right-click one and choose Make Next Action.")
        case .later: Label(step.words, systemImage: "hourglass").foregroundStyle(.secondary)
        case .onHold: Label(step.words, systemImage: "pause.circle").foregroundStyle(.secondary)
        case .empty: Label(step.words, systemImage: "checkmark.circle").foregroundStyle(.secondary)
        }
    }
}

extension NextStep {
    var words: String {
        switch self {
        case .ready(let n): n == 1 ? "1 next action" : "\(n) next actions"
        case .missing: "No next action"
        case .later(let date): "Deferred until " + TagDate(date, hasTime: false).midSentence
        case .onHold: "On hold"
        case .empty: "Nothing left to do"
        }
    }
}

struct FrequencyPicker: View {
    let review: ProjectReview
    let usual: String
    var fills = true
    /// Empty goes back to the usual.
    let set: (String) -> Void

    private var current: String {
        guard let own = review.own, !own.isEmpty else { return usual.isEmpty ? "Not scheduled" : "As usual (\(usual))" }
        return own == Outline.neverReviewed ? "Never" : review.every == nil ? "Can’t read “\(own)”" : own.capitalizedFirst
    }

    var body: some View {
        ScaledPicker(title: "Review", selection: Binding(get: { review.own ?? "" }, set: { if $0 != review.own ?? "" { set($0) } }), current: current, fills: fills) {
            Text(usual.isEmpty ? "Not scheduled" : "As usual (\(usual))").tag("")
            Divider()
            ForEach(ReviewView.choices, id: \.self) { Text($0.capitalizedFirst).tag($0) }
            if let own = review.own, !own.isEmpty, own != Outline.neverReviewed, !ReviewView.choices.contains(own) {
                Text(review.every == nil ? "Can’t read “\(own)”" : own.capitalizedFirst).tag(own)
            }
            Divider()
            Text("Never").tag(Outline.neverReviewed)
        }
        .help("How often to review this project")
    }
}

/// A project's review schedule in the details panel.
struct ReviewRow: View {
    let review: ProjectReview
    let perform: (_ every: String?, _ reviewed: Date?) -> Void
    @AppStorage(ReviewView.setting) private var usual = ReviewView.usualAtFirst

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Review").textFont(.headline)
                Spacer()
                if review.isDue { Text("Due").foregroundStyle(.secondary) } else if let next = review.next { Text(next.relative()).foregroundStyle(.secondary) }
            }
            FrequencyPicker(review: review, usual: usual) { perform($0, nil) }
            StepLabel(step: review.step).textFont(.callout)
            HStack {
                Text(review.lastText).textFont(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Mark Reviewed") { perform(nil, Date()) }.smallControl()
            }
        }
    }
}

extension ProjectReview {
    var lastText: String { last.map { "Reviewed " + $0.midSentence } ?? "Never reviewed" }
}

extension TagDate {
    /// The date as it reads inside a sentence: “today”, but “Monday”.
    var midSentence: String {
        let text = relative()
        return ["Today", "Tomorrow", "Yesterday"].contains { text.hasPrefix($0) } ? text.prefix(1).lowercased() + text.dropFirst() : text
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

extension Library {
    func reviews(every usual: String) -> [ReviewView.Row] {
        files.flatMap { file in file.outline.reviews(every: usual.isEmpty ? nil : usual, now: now).map { ReviewView.Row(file: file, review: $0) } }
    }
}
