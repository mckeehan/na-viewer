import SwiftUI
import TaskPaperKit

/// Puts a project on hold, or defers all of it, in the details panel.
struct ProjectStatusRow: View {
    let outline: Outline
    let project: Item
    let error: (String) -> Void
    let set: (ProjectStatus) -> Void

    var body: some View {
        let status = outline.status(of: project.id)
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Status").textFont(.headline)
                    Spacer()
                    Picker("Status", selection: Binding(get: { status.isOnHold }, set: { set(ProjectStatus(isOnHold: $0, until: status.until)) })) {
                        Text("Active").tag(false)
                        Text("On Hold").tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                if !status.isOnHold, let around = outline.holder(of: project.id) {
                    Text("\(around.words) is on hold, so this waits too.").textFont(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            DateRow(label: "Defer", tag: "defer", text: status.until?.text, error: error) { text in
                set(ProjectStatus(isOnHold: status.isOnHold, until: text.flatMap { TagDate($0) }))
            }
        }
    }
}

extension Outline {
    /// The status to show and offer to change. Nil for tasks, notes, and projects that are finished or only keep records.
    func shownStatus(of item: Item) -> ProjectStatus? {
        item.type == .project && isLive(item.id) && !isRecord(item.id) ? status(of: item.id) : nil
    }
}

/// Says beside a project's name that it is set aside.
struct ProjectStatusMark: View {
    let status: ProjectStatus
    let today: Date

    var body: some View {
        if status.isOnHold {
            mark("On Hold", "pause.circle")
        } else if let until = status.until, until.date > today {
            mark("Until " + until.midSentence, "hourglass").help("Deferred until \(until.text)")
        }
    }

    private func mark(_ text: String, _ icon: String) -> some View {
        HStack(spacing: 3) { Image(systemName: icon); Text(text) }
            .textFont(.caption, weight: .medium).foregroundStyle(.secondary).lineLimit(1).fixedSize()
            .padding(.leading, 8)
            .accessibilityElement(children: .combine)
    }
}
