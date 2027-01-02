import SwiftUI
import TaskPaperKit

struct DocumentView: View {
    @Environment(\.theme) private var theme
    let library: Library
    let files: [TodoFile]
    let isAll: Bool
    /// When set, only this view's matches are shown and `query` narrows them further.
    let view: ActionView?
    @Binding var query: String
    @Binding var focus: String?
    @Binding var selection: [Selection]
    @FocusState private var searching: Bool
    private var today: Date { library.now }
    @State private var dragging: DraggedItem?
    @AppStorage(TextSize.setting) private var chosenSize = TextSize.usual
    private var fontSize: Double { chosenSize * theme.scale }

    private struct Line: Identifiable {
        let file: TodoFile
        let item: Item
        let row: OutlineRow
        var id: String { "\(item.id):\(file.url.path)" }
    }

    private struct Section: Identifiable {
        let file: TodoFile
        let lines: [Line]
        let isCollapsed: Bool
        /// What a collapsed file is hiding.
        let hidden: Int
        var id: URL { file.url }
    }

    private struct Results {
        var sections: [Section] = []
        var matches: Int?
        var timeSpent: TimeInterval = 0
        var error: String?
        /// Whether Archive could be shown or hidden here, and what it holds that would otherwise be listed.
        var hasArchive = false
        var archived = 0
    }

    /// The project being shown on its own. Only a single file can be focused.
    private var focused: Item? {
        guard !isAll, let focus, let outline = files.first?.outline else { return nil }
        return outline.project(at: focus).map { outline.items[$0] }
    }

    private var results: Results {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        var results = Results()
        do {
            let texts = [view?.fullQuery, trimmed.isEmpty ? nil : trimmed].compactMap { $0 }
            let searches = try texts.map { try Query($0) }
            if !searches.isEmpty { results.matches = 0 }
            for file in files {
                let outline = file.outline
                let notes = outline.noteOwners
                var scope = focused.map { [$0.id] + outline.descendants(of: $0.id).sorted() } ?? Array(outline.items.indices)
                let archive = outline.hiddenArchive(from: texts, in: focused?.id).intersection(scope)
                results.hasArchive = results.hasArchive || !archive.isEmpty
                var found: Set<Int>?
                if !searches.isEmpty {
                    var matches = outline.listed(searches.reduce(Set(scope)) { $0.intersection($1.evaluate(outline, now: today)) })
                    results.archived += matches.intersection(archive).count
                    if !library.showsArchive { matches.subtract(archive) }
                    results.matches! += matches.count
                    results.timeSpent += matches.compactMap { outline.items[$0].timeSpent }.reduce(0, +)
                    found = matches
                }
                if searches.isEmpty { results.archived += archive.count { outline.items[$0].type == .task } }
                if !library.showsArchive { scope.removeAll(where: archive.contains) }
                let rows = outline.rows(in: scope.filter { notes[$0] == nil }, found: found, heading: isAll ? file.name : nil) { library.collapsed.contains(foldKey(file, $0)) }
                guard !rows.isEmpty else { continue }
                let isCollapsed = isAll && library.collapsed.contains(foldKey(file))
                results.sections.append(Section(file: file, lines: isCollapsed ? [] : rows.map { Line(file: file, item: outline.items[$0.id], row: $0) },
                                                isCollapsed: isCollapsed, hidden: outline.countable(found).intersection(scope).count))
            }
        } catch {
            return Results(error: error.localizedDescription)
        }
        return results
    }

    /// Each screen folds on its own, so closing a project in Todos doesn't hide what is due in Today.
    private func foldKey(_ file: TodoFile, _ project: Int? = nil) -> String {
        Self.foldKey(view.map { $0.id.hasPrefix("tag:") ? "tags" : $0.id } ?? "todos", file, project)
    }

    static func foldKey(_ screen: String, _ file: TodoFile, _ project: Int?) -> String {
        [screen, file.url.path, project.map(file.outline.path(of:)) ?? ""].joined(separator: "\n")
    }

    private func toggle(_ key: String) {
        if library.collapsed.remove(key) == nil { library.collapsed.insert(key) }
    }

    var body: some View {
        let results = results
        let baseIndent = focused?.indent ?? 0
        let selected = library.found(selection)
        VStack(spacing: 0) {
            searchBar(results)
            Divider()
            if view == nil { FinishBar(library: library) }
            ScrollViewReader { scroller in ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(results.sections) { section in
                        if isAll {
                            FileHeader(file: section.file, isCollapsed: section.isCollapsed, hidden: section.hidden, fontSize: fontSize) {
                                toggle(foldKey(section.file))
                            }
                        }
                        let parents = Set(section.lines.compactMap(\.item.parent))
                        ForEach(section.lines) { line in
                            RowView(item: line.item, isContext: line.row.isContext,
                                    indent: max(0, line.row.indent - baseIndent), fontSize: fontSize, today: today,
                                    hasNote: !line.file.outline.noteLines(of: line.item.id).isEmpty && line.item.type != .note,
                                    isDeferred: line.file.outline.isDeferred(line.item.id, now: today),
                                    fold: fold(line), this: Selection(file: line.file.url, ref: ItemRef(line.item, in: line.file.outline)), isSelected: isSelected(line, selected), others: selection.count > 1 && isSelected(line, selected) ? selection : [], ask: { library.request = $0 },
                                    select: { select(line, in: results, extending: $0) }, perform: { edit in Task { await library.perform(edit, on: line.file.url) } },
                                    status: line.file.outline.shownStatus(of: line.item))
                                .modifier(Reorderable(item: line.item, file: line.file, hasItemsBelow: parents.contains(line.item.id), dragging: $dragging) { item, place in
                                    Task { await library.perform(.place(item, place, line.item), on: line.file.url) }
                                })
                                .disabled(library.isBusy)
                        }
                    }
                }
                .padding(.vertical, 14)
                .padding(.trailing, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: library.opened?.id, initial: true) {
                guard view == nil, let opened = library.opened, let (file, item) = library.find(opened) else { return }
                // Once its rows are there.
                DispatchQueue.main.async { scroller.scrollTo("\(item.id):\(file.url.path)", anchor: UnitPoint(x: 0, y: 0.15)) }
            }
            }
            .background(theme.background)
            .overlay {
                if let error = results.error {
                    ContentUnavailableView("Can’t Run This Search", systemImage: "exclamationmark.magnifyingglass", description: Text(error))
                } else if results.sections.isEmpty, results.archived > 0 {
                    ContentUnavailableView {
                        Label("Only in Archive", systemImage: "archivebox")
                    } description: {
                        Text(results.archived == 1 ? "1 item is in Archive, which is hidden." : "\(results.archived) items are in Archive, which is hidden.")
                    } actions: {
                        Button("Show Archive") { library.showsArchive = true }
                    }
                } else if results.sections.isEmpty, !files.contains(where: { $0.outline.items.contains { $0.type == .task } }) {
                    ContentUnavailableView("No Actions Yet", systemImage: "plus.circle", description: Text("Press ⌘N to add the first one."))
                } else if results.sections.isEmpty, let view, query.isEmpty {
                    ContentUnavailableView(view.emptyTitle, systemImage: view.icon, description: Text(view.emptyMessage))
                } else if results.sections.isEmpty {
                    ContentUnavailableView(results.matches == nil ? "Empty File" : "No Matches", systemImage: "magnifyingglass")
                }
            }
            .environment(\.openURL, OpenURLAction { url in
                guard url.scheme == TagLink.scheme else { return .systemAction }
                if let q = TagLink.query(from: url) { query = q }
                return .handled
            })
            if let (file, item) = library.missingNext {
                Divider()
                HStack {
                    Image(systemName: "repeat").foregroundStyle(.secondary).accessibilityHidden(true)
                    Text("“\(item.plainTitle)” repeats, but was finished outside NA Viewer.").lineLimit(1).truncationMode(.middle).help(file.url.path)
                    Spacer()
                    Button("Create Next") { Task { await library.perform(.makeNext(item), on: file.url) } }
                    Button("Stop Repeating") { Task { await library.perform(.untag(item, "repeat"), on: file.url) } }
                }
                .disabled(library.isBusy)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            ChangeBar(library: library)
        }
        .focusedSceneValue(\.moveItem, MoveItem(up: mover(-1, results), down: mover(1, results)))
        // Links activated through accessibility skip the openURL action above and arrive here from the system.
        .onOpenURL { if $0.scheme == TagLink.scheme, let q = TagLink.query(from: $0) { query = q } }
    }

    /// A note belongs to the item above it, so clicking one selects that item.
    private func select(_ line: Line, in results: Results, extending: Bool) {
        searching = false
        let outline = line.file.outline
        guard let item = ([line.item.id] + outline.ancestors(of: line.item.id)).map({ outline.items[$0] }).first(where: { $0.type != .note }) else { return }
        let listed = results.sections.flatMap(\.lines).filter { !$0.row.isContext }.map { (file: $0.file, item: $0.item) }
        selection = library.selecting(item, in: line.file, from: selection, listed: listed, keys: extending ? NSEvent.modifierFlags : [])
    }

    private func isSelected(_ line: Line, _ selected: [(file: TodoFile, items: [Item])]) -> Bool {
        selected.contains { $0.file.url == line.file.url && $0.items.contains { $0.id == line.item.id } }
    }

    /// What moves the selected action past the one listed above (-1) or below (1) it, among those at its own level.
    private func mover(_ step: Int, _ results: Results) -> (() -> Void)? {
        guard !library.isBusy, selection.count == 1, let (file, item) = library.find(selection[0]), item.type == .task,
              let section = results.sections.first(where: { $0.file.url == file.url }) else { return nil }
        let level = section.lines.map(\.item).filter { $0.type == .task && $0.parent == item.parent }
        guard let i = level.firstIndex(where: { $0.id == item.id }), level.indices.contains(i + step) else { return nil }
        return { Task { await library.perform(.place(item, step < 0 ? .before : .after, level[i + step]), on: file.url) } }
    }

    private func fold(_ line: Line) -> RowView.Fold? {
        guard line.row.isFoldable else { return nil }
        return RowView.Fold(isCollapsed: line.row.isCollapsed, hidden: line.row.hidden) { toggle(foldKey(line.file, line.item.id)) }
    }

    private func searchBar(_ results: Results) -> some View {
        HStack(spacing: 8) {
            if view == nil, let focused {
                Button { focus = nil } label: { Label(focused.title, systemImage: "xmark.circle.fill") }
                    .smallControl()
                    .help("Showing only this project. Click to show the whole file.")
            }
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(view.map { "Search in \($0.title)" } ?? "Search, e.g. @na and not @done", text: $query)
                .textFieldStyle(.plain)
                .textFont(size: 13, design: .monospaced)
                .autocorrectionDisabled()
                .focused($searching)
                .onExitCommand { query = ""; searching = false }
            if let n = results.matches {
                Text((n == 1 ? "1 match" : "\(n) matches") + (results.timeSpent > 0 ? " · \(Duration.text(results.timeSpent)) spent" : ""))
                    .foregroundStyle(.secondary).monospacedDigit()
            }
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                    .accessibilityLabel("Clear search")
            }
            if results.hasArchive {
                Toggle(isOn: Binding(get: { library.showsArchive }, set: { library.showsArchive = $0 })) {
                    Label("Archive", systemImage: library.showsArchive ? "archivebox.fill" : "archivebox")
                }
                .toggleStyle(.button)
                .smallControl()
                .help(library.showsArchive ? "Archive is included in every list. Click to hide it."
                      : results.archived > 0 ? "Include what is in Archive (\(results.archived) more here)" : "Include what is in Archive")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background { Button("Find") { searching = true }.keyboardShortcut("f").hidden() }
    }
}

/// Says what was just changed, with a way to undo it.
struct ChangeBar: View {
    let library: Library
    @AppStorage(Doing.setting) private var usesDoing = true

    var body: some View {
        if let (url, count) = library.questions.min(by: { $0.key.path < $1.key.path }) {
            Divider()
            HStack {
                Text("\(count) actions in \(url.deletingPathExtension().lastPathComponent) were finished outside NA Viewer.").lineLimit(1).truncationMode(.middle)
                Spacer()
                Button("Follow Up") { library.answer(url, true) }
                    .help("Add the next of those that repeat, finish their doing entries, and make the next steps next actions")
                Button("Leave Them") { library.answer(url, false) }
            }
            .disabled(library.isBusy)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        if library.isBusy {
            Divider()
            HStack { ProgressView().controlSize(.small); Text(usesDoing && Doing.binary != nil ? "Updating doing…" : "Saving…"); Spacer() }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
        } else if let notice = library.notice {
            VStack(spacing: 0) {
                Divider()
                if !notice.isUndone, notice.change.id == library.lastChange?.id, let (file, item) = library.following {
                    HStack {
                        Image(systemName: "arrow.right.circle").foregroundStyle(.secondary).accessibilityHidden(true)
                        Text("Next step: “\(item.plainTitle)”").lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text("⌃⌘N").textFont(.callout).foregroundStyle(.secondary).accessibilityHidden(true)
                        Button("Make Next Action") { Task { await library.perform(.tag(item, "na", value: nil), on: file.url) } }
                            .keyboardShortcut("n", modifiers: [.command, .control])
                            .help("Tag it @na, since its project has no next action left (⌃⌘N)")
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 6)
                }
                HStack {
                    Text(notice.isUndone ? "Undone: \(notice.change.summary)" : notice.change.summary).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    if notice.isUndone {
                        Button("Redo") { Task { await library.redo() } }
                    } else {
                        Button("Undo") { Task { await library.undo() } }
                    }
                    Button("Dismiss", systemImage: "xmark") { library.dismissNotice() }.labelStyle(.iconOnly).buttonStyle(.borderless)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            .contentShape(Rectangle())
            .onHover { library.holdsNotice = $0 }
            .onDisappear { library.holdsNotice = false }
        }
    }
}

struct RowView: View {
    struct Fold { let isCollapsed: Bool; let hidden: Int; let toggle: () -> Void }

    let item: Item
    let isContext: Bool
    let indent: Int
    let fontSize: Double
    let today: Date
    /// Notes are only shown in the details panel, so the row says that there is one.
    let hasNote: Bool
    /// Put off until later, by its own date or its project's.
    let isDeferred: Bool
    let fold: Fold?
    let this: Selection
    let isSelected: Bool
    /// Everything selected, when this is one of several.
    let others: [Selection]
    let ask: (Request) -> Void
    /// Selects it, along with others when ⌘ or ⇧ is held and that is allowed here.
    let select: (Bool) -> Void
    let perform: (Edit) -> Void
    /// Where it is, for lists that don't show its project above it.
    var place: String?
    /// Takes the place of its tags, for lists that only say why it is there.
    var summary: Text?
    /// Nil for anything but a project that can be set aside.
    var status: ProjectStatus?
    @State private var hovering = false
    @Environment(\.theme) private var theme

    private var isClosed: Bool { item.state == .done || item.state == .cancelled }
    /// A project above its own items, rather than one listed for its date.
    private var isHeading: Bool { item.type == .project && summary == nil }
    private var isWaitingToStart: Bool { !isClosed && !item.isInProgress && isDeferred }

    var body: some View {
        let look = theme.look(item, size: fontSize)
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            marker.frame(width: max(24, fontSize * 1.7))
            if item.type == .task {
                VStack(alignment: .leading, spacing: 4) {
                    Text(ItemText.linked(item.words))
                        .strikethrough(look.strikethrough ?? isClosed, color: look.strikethroughColor ?? .secondary)
                        .foregroundStyle(titleStyle(look))
                        .fixedSize(horizontal: false, vertical: true)
                    if let summary {
                        summary.font(.system(size: fontSize * 0.85)).lineLimit(1)
                    } else if item.tags.contains(where: { $0.name != "flagged" }) { ItemTags(item: item, isClosed: isClosed, today: today, fontSize: fontSize) }
                    if let place { Text(place).font(.system(size: fontSize * 0.8)).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength: 8)
                buttons
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text(summary == nil ? ItemText.styled(item, theme: theme) : AttributedString(item.title)).foregroundStyle(titleStyle(look)).fixedSize(horizontal: false, vertical: true)
                    if let summary { summary.font(.system(size: fontSize * 0.85)).lineLimit(1) }
                }
                if let fold, fold.isCollapsed { HiddenCount(count: fold.hidden) }
                if let status { ProjectStatusMark(status: status, today: today) }
                if let place { Text(place).font(.system(size: fontSize * 0.8)).foregroundStyle(.secondary).lineLimit(1).padding(.leading, 8) }
                Spacer(minLength: 8)
                if hasNote { noteButton }
            }
        }
        .font(look.font)
        .opacity(isContext ? 0.5 : 1)
        .padding(.vertical, item.type == .task ? 6 : 3)
        .padding(.trailing, 6)
        .background(isSelected ? theme.selection : look.background ?? (isHeading ? .headingBand : .clear), in: RoundedRectangle(cornerRadius: 6))
        .padding(.leading, 8 + CGFloat(indent) * fontSize * 1.6)
        .padding(.top, isHeading ? fontSize * 0.6 : 0)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { select(true) }
        .contextMenu {
            if others.count > 1 {
                Button("Delete \(others.count) Items…") { ask(.delete(others)) }
            } else {
                single
            }
        }
        .accessibilityAction(named: "Show Details") { select(false) }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder private var single: some View {
        Button("Show Details") { select(false) }
        if item.type == .task, !isClosed {
            let isNext = item.tag("na") != nil
            Button(isNext ? "Remove from Next Actions" : "Make Next Action") { perform(isNext ? .untag(item, "na") : .tag(item, "na", value: nil)) }
        }
        if let status {
            Button(status.isOnHold ? "Make Active" : "Put on Hold") { perform(.setStatus(item, ProjectStatus(isOnHold: !status.isOnHold, until: status.until))) }
        }
        Button("Copy") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(item.text, forType: .string)
        }
        if item.type != .note {
            Divider()
            Button("Add Action Below…") { ask(.below(this)) }
            if item.type == .task { Button("Add Subtask…") { ask(.subtask(this)) } } else { Button("New Project Inside…") { ask(.project(this)) } }
            Button("Delete…") { ask(.delete([this])) }
        }
    }

    private func titleStyle(_ look: Theme.Look) -> AnyShapeStyle {
        if let color = look.color { return AnyShapeStyle(isWaitingToStart ? color.opacity(0.6) : color) }
        return isClosed || isWaitingToStart || item.type == .note ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary)
    }

    private var noteButton: some View {
        Button("Has a Note", systemImage: "note.text") { select(false) }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .help("Has a note. Click to show it in the details panel.")
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            if hasNote { noteButton }
            if !isClosed {
                startOrPause.opacity(hovering ? 1 : 0.3)
                Button(item.isFlagged ? "Remove Flag" : "Flag", systemImage: item.isFlagged ? "flag.fill" : "flag") {
                    perform(item.isFlagged ? .untag(item, "flagged") : .tag(item, "flagged", value: nil))
                }
                .foregroundStyle(item.isFlagged ? Color.orange : .secondary)
                .opacity(item.isFlagged || hovering ? 1 : 0.3)
                .help(item.isFlagged ? "Remove @flagged" : "Add @flagged")
            } else if item.isFlagged {
                Image(systemName: "flag.fill").foregroundStyle(.secondary).accessibilityLabel("Flagged")
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
    }

    @ViewBuilder private var marker: some View {
        if let fold {
            FoldButton(isCollapsed: fold.isCollapsed, name: item.title, size: fontSize, toggle: fold.toggle)
        } else if item.type == .task {
            Checkbox(state: item.state, size: fontSize * 15 / 14, highlight: urgency) { perform(item.isDone ? .reopen(item) : .finish(item)) }
        } else {
            Color.clear.frame(height: 1)
        }
    }

    /// Colors the circle of an item that hasn't been started: red when overdue, orange when flagged or due today.
    private var urgency: Color? {
        guard item.state == .open else { return nil }
        if let due = item.due {
            if due.isPast(today) { return .red }
            if Calendar.current.isDate(due.date, inSameDayAs: today) { return .orange }
        }
        return item.isFlagged ? .orange : nil
    }

    private var startOrPause: some View {
        Group {
            if item.isInProgress {
                Button("Pause", systemImage: "pause.fill") { perform(.pause(item)) }.help(Doing.isOn ? "Pause: remove @started and finish its doing entry" : "Pause: remove @started")
            } else {
                Button("Start", systemImage: "play.fill") { perform(.start(item)) }.help("Start: add @started with the time")
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
    }
}

/// A file's name above its items. Clicking anywhere on it folds the file.
struct FileHeader: View {
    let file: TodoFile
    let isCollapsed: Bool
    let hidden: Int
    let fontSize: Double
    let toggle: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            FoldButton(isCollapsed: isCollapsed, name: file.name, size: fontSize, toggle: toggle).frame(width: 24)
            Text(file.name).font(theme.font(fontSize * 18 / 14, weight: .bold))
            if isCollapsed { HiddenCount(count: hidden) }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .headingBand()
        .padding(.leading, 4)
        .padding(.top, 14)
        .contentShape(Rectangle())
        .onTapGesture(perform: toggle)
        .help(file.url.path)
    }
}

struct FoldButton: View {
    let isCollapsed: Bool
    let name: String
    let size: Double
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            Image(systemName: "chevron.right")
                .font(.system(size: size * 0.7, weight: .semibold))
                .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                .frame(width: 20, height: size)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .accessibilityLabel("\(isCollapsed ? "Expand" : "Collapse") \(name)")
    }
}

/// How many items a folded file or project is hiding.
struct HiddenCount: View {
    let count: Int

    var body: some View {
        if count > 0 {
            Text("\(count)").textFont(.caption, weight: .semibold).monospacedDigit().foregroundStyle(.secondary)
                .padding(.horizontal, 6).padding(.vertical, 1)
                .background(Color.primary.opacity(0.12), in: Capsule())
                .padding(.leading, 8)
                .accessibilityLabel("\(count) hidden")
        }
    }
}

/// Shows a task's state in place of its bullet. Clicking finishes the task, or reopens a finished one.
struct Checkbox: View {
    let state: TaskState
    let size: Double
    var highlight: Color?
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            Image(systemName: state.icon).font(.system(size: size)).foregroundStyle(highlight ?? state.color).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(state == .cancelled)
        .help(state == .cancelled ? "Cancelled" : state == .done ? "Done. Click to reopen." : "\(state.name). Click to finish.")
        .accessibilityLabel(state.name)
        .accessibilityHint(state == .done ? "Reopens the item" : "Finishes the item")
    }
}

/// The line under an action: its conventional tags as symbols and dates, the rest as pills. Each runs a search when clicked.
struct ItemTags: View {
    let item: Item
    let isClosed: Bool
    let today: Date
    let fontSize: Double
    @Environment(\.openURL) private var openURL
    @Environment(\.theme) private var theme

    var body: some View {
        FlowLayout(spacing: 6) {
            if item.isToday { mark("star.fill", "Today", isClosed ? .secondary : .gold, "@today") }
            if let p = item.priority { mark("exclamationmark.circle.fill", p, priorityColor(p), Self.query("priority", p), "Priority \(p)") }
            if let due = item.due {
                let isDueToday = Calendar.current.isDate(due.date, inSameDayAs: today)
                mark("calendar", due.relative(to: today), isClosed ? .secondary : due.isPast(today) ? .red : isDueToday ? .orange : .secondary, "@due",
                     "Due \(due.text)")
            }
            if let start = item.deferred { mark("arrow.turn.up.right", start.relative(to: today), .secondary, "@defer", "Deferred until \(start.text)") }
            if let rule = item.repeats, RepeatRule(rule) != nil { mark("repeat", rule, .secondary, "@repeat", "Repeats \(rule)") }
            ForEach(Array(pills.enumerated()), id: \.offset) { _, tag in pill(tag) }
            if let done = date("done") { mark("checkmark", done.relative(to: today), .secondary, "@done", "Finished \(done.text)") }
            time
        }
        .font(theme.font(fontSize * 12 / 14))
        .foregroundStyle(isClosed ? .secondary : .primary)
    }

    /// Tags with no symbol of their own, including conventional ones whose value can't be read.
    private var pills: [TaskPaperKit.Tag] {
        item.tags.filter { tag in
            switch tag.name {
            case "today", "flagged": false
            case "priority": item.priority == nil
            case "due": item.due == nil
            case "defer": item.deferred == nil
            case "repeat": item.repeats.flatMap(RepeatRule.init) == nil
            case "started": item.started == nil
            case "done": date("done") == nil
            default: true
            }
        }
    }

    private func date(_ name: String) -> TagDate? { item.tag(name)?.value.flatMap { TagDate($0) } }

    private func priorityColor(_ p: String) -> Color {
        guard !isClosed, let n = Double(p) else { return .secondary }
        return n >= 5 ? .red : n >= 4 ? .orange : n >= 3 ? .gold : .secondary
    }

    private static func query(_ name: String, _ value: String) -> String {
        "@\(name) = \"\(value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))\""
    }

    private func search(_ query: String) { if let url = TagLink.url(query) { openURL(url) } }

    private func mark(_ icon: String, _ text: String, _ color: Color, _ query: String, _ help: String? = nil) -> some View {
        Button { search(query) } label: {
            HStack(spacing: 3) { Image(systemName: icon).imageScale(.small); Text(text) }.foregroundStyle(color).padding(.vertical, 1.5)
        }
        .buttonStyle(.plain)
        .help(help ?? query)
        .accessibilityLabel(help ?? text)
    }

    private func pill(_ tag: TaskPaperKit.Tag) -> some View {
        let colors = theme.color(of: tag, on: item)
        return HStack(spacing: 4) {
            Button(tag.name) { search("@\(tag.name)") }.foregroundStyle(colors.text.map(AnyShapeStyle.init) ?? AnyShapeStyle(.primary)).help("Show @\(tag.name)")
            // The id in @doing(id) means nothing to a reader; the details panel shows the entries.
            if let value = tag.value, !value.isEmpty, tag.name != "doing" {
                Button(value) { search(Self.query(tag.name, value)) }.foregroundStyle(.secondary).help("Show @\(tag.name)(\(value))")
            }
        }
        .lineLimit(1)
        .buttonStyle(.plain)
        .padding(.horizontal, 7).padding(.vertical, 1.5)
        .background(colors.background ?? Color.primary.opacity(isClosed ? 0.08 : 0.15), in: Capsule())
    }

    @ViewBuilder private var time: some View {
        if let spent = item.timeSpent {
            Text(Duration.text(spent)).foregroundStyle(.secondary).padding(.vertical, 1.5).help("Time spent")
        } else if let started = date("started"), item.started != nil {
            if item.isInProgress {
                TimelineView(.everyMinute) { context in
                    mark("play.fill", Duration.text(context.date.timeIntervalSince(started.date)), .orange, "@started", "Started \(started.text)")
                }
            } else {
                mark("play.fill", started.relative(to: today), .secondary, "@started", "Started \(started.text)")
            }
        }
    }
}

extension TaskState {
    var icon: String { look.icon }
    var name: String { look.name }
    var color: Color { look.color }

    private var look: (icon: String, name: String, color: Color) {
        switch self {
        case .open: ("circle", "Not started", .secondary)
        case .inProgress: ("circle.lefthalf.filled", "In progress", .orange)
        case .waiting: ("pause.circle", "Waiting", .secondary)
        case .maybe: ("circle.dotted", "Maybe", .secondary)
        case .cancelled: ("xmark.circle", "Cancelled", .secondary)
        case .done: ("checkmark.circle.fill", "Done", .green)
        }
    }
}

/// Tags are links that run a search.
enum TagLink {
    static let scheme = "naviewer-search"

    static func url(_ query: String) -> URL? {
        var c = URLComponents()
        c.scheme = scheme
        c.host = "q"
        c.queryItems = [URLQueryItem(name: "q", value: query)]
        return c.url
    }

    static func query(from url: URL) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value
    }
}

enum ItemText {
    private static let links = try! NSRegularExpression(pattern: #"\[([^\]]+)\]\((https?://[^)\s]+)\)|https?://[^\s<>]*[^\s<>.,;:!?)\]]"#)

    static func styled(_ item: Item, theme: Theme) -> AttributedString {
        var result = AttributedString()
        var position = item.text.startIndex
        if item.type == .task { position = item.text.index(position, offsetBy: min(2, item.text.count)) }
        for tag in item.tags {
            if tag.range.lowerBound > position { result += linked(String(item.text[position..<tag.range.lowerBound])) }
            result += styled(tag, source: String(item.text[tag.range]), color: theme.color(of: tag, on: item).text ?? (tag.name == "done" ? .secondary : theme.linkColor))
            position = tag.range.upperBound
        }
        return result + linked(String(item.text[position...]))
    }

    /// Clicking the name searches for the tag; clicking the value searches for that value.
    private static func styled(_ tag: Tag, source: String, color: Color) -> AttributedString {
        func part(_ s: String, _ query: String) -> AttributedString {
            var a = AttributedString(s)
            a.link = TagLink.url(query)
            a.foregroundColor = color
            return a
        }
        guard let value = tag.value, !value.isEmpty else { return part(source, "@\(tag.name)") }
        if tag.name == "search" { return part(source, value) }
        let quoted = value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return part("@\(tag.name)", "@\(tag.name)") + part(String(source.dropFirst(tag.name.count + 1)), "@\(tag.name) = \"\(quoted)\"")
    }

    static func linked(_ s: String) -> AttributedString {
        let ns = s as NSString
        var result = AttributedString()
        var position = 0
        for m in links.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            result += AttributedString(ns.substring(with: NSRange(location: position, length: m.range.location - position)))
            let isMarkdown = m.range(at: 1).location != NSNotFound
            var link = AttributedString(ns.substring(with: isMarkdown ? m.range(at: 1) : m.range))
            link.link = URL(string: ns.substring(with: isMarkdown ? m.range(at: 2) : m.range))
            link.underlineStyle = .single
            result += link
            position = NSMaxRange(m.range)
        }
        return result + AttributedString(ns.substring(from: position))
    }
}
