import SwiftUI
import TaskPaperKit

/// Stands in for the details panel while several tasks are selected, and changes them together. Each change is one step to undo.
struct SeveralPanel: View {
    let library: Library
    let selections: [Selection]
    let close: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        let found = library.found(selections)
        let items = found.flatMap(\.items)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("\(items.count) items selected").textFont(.title3)
                    Spacer()
                    Button("Clear Selection", systemImage: "xmark", action: close)
                        .labelStyle(.iconOnly).buttonStyle(.borderless).keyboardShortcut(.cancelAction)
                        .help("Clear the selection (Esc)")
                }
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(items.prefix(8).enumerated()), id: \.offset) { _, item in
                        Label(item.plainTitle, systemImage: item.state.icon).lineLimit(1)
                    }
                    if items.count > 8 { Text("and \(items.count - 8) more") }
                }
                .textFont(.callout).foregroundStyle(.secondary)
                Divider()
                status(items)
                Divider()
                HStack {
                    Text("Priority").textFont(.headline)
                    Spacer()
                    ScaledPicker(title: "Priority", selection: Binding(get: { common(items, "priority") ?? (isMixed(items, "priority") ? "mixed" : "") }, set: { p in if p != "mixed" { set("priority", p.isEmpty ? nil : p) } }), current: common(items, "priority") ?? (isMixed(items, "priority") ? "Mixed" : "None"), fills: false) {
                        if isMixed(items, "priority") { Text("Mixed").tag("mixed") }
                        Text("None").tag("")
                        ForEach(["5", "4", "3", "2", "1"], id: \.self) { Text($0).tag($0) }
                        if let p = common(items, "priority"), !["1", "2", "3", "4", "5"].contains(p) { Text(p).tag(p) }
                    }
                }
                Divider()
                ForEach([("Due", "due"), ("Defer", "defer")], id: \.1) { label, tag in
                    DateRow(label: label, tag: tag, text: common(items, tag), prompt: isMixed(items, tag) ? "Mixed" : "None", error: { library.error = $0 }) { set(tag, $0) }
                }
                Divider()
                project(found)
                Divider()
                tags(items)
                Divider()
                Button("Delete \(items.count) Items…", role: .destructive) { library.request = .delete(selections) }.smallControl()
            }
            .padding(14)
        }
        .disabled(library.isBusy)
        .frame(maxHeight: .infinity)
        .background(SidebarBackground())
    }

    private func count(_ n: Int) -> String { n == 1 ? "1 item" : "\(n) items" }

    private func change(_ summary: @escaping (Int) -> String, _ edit: @escaping (Item) -> Edit?) {
        Task { await library.update(selections, summary, edit) }
    }

    /// Nil removes the tag.
    private func set(_ name: String, _ value: String?) {
        change({ value == nil ? "Removed @\(name) from \(count($0))" : "Set \(TagInput.text(name, value)) on \(count($0))" }) { item in
            guard let value else { return item.tag(name) == nil ? nil : .untag(item, name) }
            return item.tag(name)?.value == value ? nil : .tag(item, name, value: value)
        }
    }

    /// The value they all have.
    private func common(_ items: [Item], _ name: String) -> String? {
        let values = Set(items.map { $0.tag(name).map { $0.value ?? "" } })
        return values.count == 1 ? values.first! : nil
    }

    private func isMixed(_ items: [Item], _ name: String) -> Bool { Set(items.map { $0.tag(name).map { $0.value ?? "" } }).count > 1 }

    private func status(_ items: [Item]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Status").textFont(.headline)
            HStack(spacing: 2) {
                // Starting is left out: work is timed one item at a time.
                ForEach(TaskState.allCases.filter { $0 != .inProgress }, id: \.self) { state in
                    let isCurrent = items.allSatisfy { $0.state == state }
                    Button { change({ "Marked \(count($0)) \(state.name.lowercased())" }) { $0.edit(to: state) } } label: {
                        Image(systemName: state.icon)
                            .foregroundStyle(isCurrent ? AnyShapeStyle(theme.onTint) : AnyShapeStyle(.primary))
                            .frame(maxWidth: .infinity, minHeight: 24)
                            .background(isCurrent ? theme.tint : .clear, in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help(state.name).accessibilityLabel(state.name)
                }
            }
            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
            HStack(spacing: 6) {
                toggle(items, "Next", "na", "arrow.right.circle.fill", .blue)
                toggle(items, "Flagged", "flagged", "flag.fill", .orange)
                toggle(items, "Today", "today", "star.fill", .gold)
            }
        }
    }

    /// Adds the tag to those without it, or removes it once they all have it.
    private func toggle(_ items: [Item], _ title: String, _ tag: String, _ icon: String, _ color: Color) -> some View {
        let isOn = items.allSatisfy { $0.tag(tag) != nil }
        return Button {
            change({ isOn ? "Removed @\(tag) from \(count($0))" : "Added @\(tag) to \(count($0))" }) { item in
                isOn ? .untag(item, tag) : item.tag(tag) == nil ? .tag(item, tag, value: nil) : nil
            }
        } label: {
            Label { Text(title) } icon: { Image(systemName: icon).foregroundStyle(isOn ? color : .secondary) }
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 24)
                .background(isOn ? color.opacity(0.25) : Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(isOn ? "Remove @\(tag)" : "Add @\(tag)")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    @ViewBuilder private func project(_ found: [(file: TodoFile, items: [Item])]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Project").textFont(.headline)
            if found.count == 1, let (file, items) = found.first {
                let outline = file.outline
                let current = Set(items.map { outline.project(containing: $0.id)?.id })
                ScaledPicker(title: "Project", selection: Binding(get: { current.count == 1 ? current.first! : nil }, set: { id in
                    guard let id, current != [id] else { return }
                    Task { await library.perform(.moveAll(items, to: outline.items[id]), on: file.url) }
                }), current: current.count > 1 ? "Mixed" : current.first!.map { outline.path(of: $0).replacingOccurrences(of: "\u{1F}", with: " › ") } ?? "None") {
                    if current.count > 1 || current == [nil] { Text(current.count > 1 ? "Mixed" : "None").tag(Int?.none) }
                    ForEach(outline.projects.filter { !Outline.recordSections.contains($0.title) }) { p in
                        Text(outline.path(of: p.id).replacingOccurrences(of: "\u{1F}", with: " › ")).tag(Optional(p.id))
                    }
                }
            } else {
                Text("Items from different files can’t be moved together.").textFont(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private func tags(_ items: [Item]) -> some View {
        let shown = Set(items.flatMap { $0.tags.map(\.name) }).subtracting(DetailsPanel.bookkeeping).subtracting(["na"]).sorted()
        return VStack(alignment: .leading, spacing: 8) {
            Text("Tags").textFont(.headline)
            if !shown.isEmpty {
                FlowLayout(spacing: 5) {
                    ForEach(shown, id: \.self) { name in
                        let n = items.count { $0.tag(name) != nil }
                        HStack(spacing: 5) {
                            Text(name).lineLimit(1)
                            if n < items.count { Text("\(n)").foregroundStyle(.secondary) }
                            Button("Remove \(name)", systemImage: "xmark") { set(name, nil) }
                                .labelStyle(.iconOnly).buttonStyle(.plain).textFont(size: 8, weight: .bold).foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Color.primary.opacity(0.15), in: RoundedRectangle(cornerRadius: 6))
                        .help(n < items.count ? "On \(n) of them" : "On all of them")
                    }
                }
            }
            TagField(known: library.knownTags, present: []) { name, value in
                let states: [String: TaskState] = ["done": .done, "cancelled": .cancelled, "canceled": .cancelled]
                if value == nil, let state = states[name] { return change({ "Marked \(count($0)) \(state.name.lowercased())" }) { $0.edit(to: state) } }
                if name == "started" || name == "doing" { return library.error = "Items are started one at a time, so nothing was changed." }
                if let typed = value, ["due", "defer"].contains(name), let date = TagDate.upcoming(typed) { return set(name, date.text) }
                change({ "Added \(TagInput.text(name, value)) to \(count($0))" }) { item in
                    value == nil && item.tag(name) != nil ? nil : .tag(item, name, value: value)
                }
            }
        }
    }
}
