import SwiftUI
import TaskPaperKit

/// Shows one item's TaskPaper details and edits them in place. Every change is an ordinary edit to the item's line or note.
struct DetailsPanel: View {
    let library: Library
    let selection: Selection
    let file: TodoFile
    let item: Item
    let close: () -> Void
    @AppStorage(Doing.setting) private var usesDoing = true
    @AppStorage(ReviewView.setting) private var usual = ReviewView.usualAtFirst
    @Environment(\.theme) private var theme
    @Environment(\.textScale) private var scale

    /// Tags with controls of their own in the panel.
    static let bookkeeping = Item.conventions.union(["started", "done", "doing"])

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                CommitField(value: item.words, prompt: "Title", isTitle: true) { text in update { .rename($0, text) } }
                if item.type == .task {
                    Divider()
                    status
                    Divider()
                    priority
                    Divider()
                    DateRow(label: "Due", tag: "due", text: item.tag("due").map { $0.value ?? "" }, isDone: item.isDone, error: { library.error = $0 }) { value in update { set("due", value, on: $0) } }
                    DateRow(label: "Defer", tag: "defer", text: item.tag("defer").map { $0.value ?? "" }, isDone: item.isDone, error: { library.error = $0 }) { value in update { set("defer", value, on: $0) } }
                    RepeatRow(item: item, error: { library.error = $0 }) { rule in update { set("repeat", rule, on: $0) } }
                    Divider()
                    project
                } else if item.type == .project, file.outline.isLive(item.id), !file.outline.isRecord(item.id) {
                    Divider()
                    ProjectStatusRow(outline: file.outline, project: item, error: { library.error = $0 }) { status in update { .setStatus($0, status) } }.disabled(library.isBusy)
                    if let review = file.outline.reviews(every: usual.isEmpty ? nil : usual, now: library.now).first(where: { $0.project == item.id }) {
                        Divider()
                        ReviewRow(review: review) { every, date in update { .review($0, every: every, reviewed: date) } }.disabled(library.isBusy)
                    }
                }
                Divider()
                tags
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("Note").textFont(.headline)
                    CommitEditor(value: file.outline.note(of: item.id)) { text in update { .note($0, text) } }
                    LinkList(text: item.text + "\n" + file.outline.note(of: item.id))
                }
                Divider()
                HStack {
                    if item.type == .task { Button("Add Subtask…") { library.request = .subtask(selection) } } else { Button("New Project Inside…") { library.request = .project(selection) } }
                    Spacer()
                    Button("Delete…", role: .destructive) { library.request = .delete([selection]) }
                }
                .smallControl()
                .disabled(library.isBusy)
                let ids = item.tags.filter { $0.name == "doing" }.compactMap(\.value).filter { !$0.isEmpty }
                if usesDoing, !ids.isEmpty {
                    Divider()
                    DoingLog(ids: ids, file: file.url, revision: item.text, isBusy: library.isBusy)
                }
            }
            .padding(14)
        }
        .frame(maxHeight: .infinity)
        .background(SidebarBackground())
    }

    /// Nil removes the tag.
    private func set(_ name: String, _ value: String?, on item: Item) -> Edit? {
        if let value { return .tag(item, name, value: value) }
        return item.tag(name) == nil ? nil : .untag(item, name)
    }

    private func toggle(_ name: String) { update { $0.tag(name) == nil ? .tag($0, name, value: nil) : .untag($0, name) } }

    private var priority: some View {
        HStack(spacing: 8) {
            Text("Priority").textFont(.headline)
            Spacer()
            ScaledPicker(title: "Priority", selection: Binding(get: { item.priority ?? "" }, set: { p in update { set("priority", p.isEmpty ? nil : p, on: $0) } }), current: item.priority ?? "None", fills: false) {
                Text("None").tag("")
                ForEach(["5", "4", "3", "2", "1"], id: \.self) { p in Text(p == "5" ? "5 (highest)" : p == "1" ? "1 (lowest)" : p).tag(p) }
                if let p = item.priority, !["1", "2", "3", "4", "5"].contains(p) { Text(p).tag(p) }
            }
        }
        .disabled(library.isBusy)
    }

    private func update(_ edit: @escaping (Item) -> Edit?) { library.update(selection, edit) }

    private var header: some View {
        HStack {
            Text("\(file.name), line \(item.id + 1)").textFont(.caption).foregroundStyle(.secondary).lineLimit(1).help(file.url.path)
            Spacer()
            Button("Close Details", systemImage: "xmark", action: close)
                .labelStyle(.iconOnly).buttonStyle(.borderless).keyboardShortcut(.cancelAction)
                .help("Close details (Esc)")
        }
    }

    private var status: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Status").textFont(.headline)
                Spacer()
                Text(item.state.name).foregroundStyle(.secondary)
            }
            HStack(spacing: 2) {
                ForEach(TaskState.allCases, id: \.self) { state in
                    let isCurrent = item.state == state
                    Button { update { $0.edit(to: state) } } label: {
                        Image(systemName: state.icon)
                            .foregroundStyle(isCurrent ? AnyShapeStyle(theme.onTint) : AnyShapeStyle(.primary))
                            .frame(maxWidth: .infinity, minHeight: 24)
                            .background(isCurrent ? theme.tint : .clear, in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(state.name)
                    .accessibilityLabel(state.name)
                    .accessibilityAddTraits(isCurrent ? .isSelected : [])
                }
            }
            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
            .disabled(library.isBusy)
            HStack(spacing: 6) {
                switchButton("Flagged", "flagged", "flag.fill", .orange, isOn: item.isFlagged)
                switchButton("Today", "today", "star.fill", .gold, isOn: item.isToday)
            }
            .disabled(library.isBusy)
            time("Started", "started")
            time("Finished", "done")
            if let spent = item.timeSpent { LabeledContent("Time spent", value: Duration.text(spent)).foregroundStyle(.secondary) }
        }
    }

    private func switchButton(_ title: String, _ tag: String, _ icon: String, _ color: Color, isOn: Bool) -> some View {
        Button { toggle(tag) } label: {
            Label { Text(title) } icon: { Image(systemName: icon).foregroundStyle(isOn ? color : .secondary) }
                .frame(maxWidth: .infinity, minHeight: 24)
                .background(isOn ? color.opacity(0.25) : Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(isOn ? "Remove @\(tag)" : "Add @\(tag)")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// The date in a tag, editable in any form the searches accept, such as `-2h`.
    @ViewBuilder private func time(_ label: String, _ name: String) -> some View {
        if let tag = item.tag(name) {
            HStack {
                Text(label).foregroundStyle(.secondary).frame(width: 60 * scale, alignment: .leading)
                CommitField(value: tag.value ?? "", prompt: "No time recorded") { text in
                    let typed = text.trimmingCharacters(in: .whitespaces)
                    guard !typed.isEmpty else { return update { .tag($0, name, value: nil) } }
                    guard let date = DateParser().parse(typed) else {
                        library.error = "“\(typed)” isn’t a date, so it wasn’t saved. Try 2026-12-23 14:30, yesterday, or -2h."
                        return
                    }
                    let isDay = typed.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil
                    update { .tag($0, name, value: isDay ? typed : Edit.stamp(date)) }
                }
            }
        }
    }

    private var project: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Project").textFont(.headline)
            let outline = file.outline
            let current = outline.project(containing: item.id)
            ScaledPicker(title: "Project", selection: Binding(get: { current?.id }, set: { id in
                guard let id, id != current?.id else { return }
                update { .move($0, to: outline.items[id]) }
            }), current: current.map { outline.path(of: $0.id).replacingOccurrences(of: "\u{1F}", with: " › ") } ?? "None") {
                if current == nil { Text("None").tag(Int?.none) }
                ForEach(outline.projects.filter { !Outline.recordSections.contains($0.title) || $0.id == current?.id }) { p in
                    Text(outline.path(of: p.id).replacingOccurrences(of: "\u{1F}", with: " › ")).tag(Optional(p.id))
                }
            }
            .disabled(library.isBusy)
        }
    }

    private var tags: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Tags").textFont(.headline)
            let shown = item.tags.filter { !Self.bookkeeping.contains($0.name) }
            if !shown.isEmpty {
                FlowLayout(spacing: 5) {
                    ForEach(Array(shown.enumerated()), id: \.offset) { _, tag in
                        TagChip(tag: tag, setValue: { value in update { .tag($0, tag.name, value: value) } }, remove: { update { .untag($0, tag.name) } })
                    }
                }
            }
            TagField(known: library.knownTags, present: Set(item.tags.map(\.name))) { name, value in
                update { item in
                    // Typing a status tag does what choosing that status does.
                    let states: [String: TaskState] = ["started": .inProgress, "done": .done, "cancelled": .cancelled, "canceled": .cancelled]
                    if value == nil, item.type == .task, let state = states[name] { return item.edit(to: state) }
                    // Dates are typed in words but saved as dates, since “friday” would mean a different day next week.
                    if let typed = value, ["due", "defer"].contains(name), let date = TagDate.upcoming(typed) { return .tag(item, name, value: date.text) }
                    // Naming a tag that is already there shouldn't clear its value.
                    if value == nil, item.tag(name) != nil { return nil }
                    return .tag(item, name, value: value)
                }
            }
        }
    }
}

/// The addresses written out in a text, to click.
struct LinkList: View {
    let text: String

    var body: some View { ForEach(links, id: \.self) { Link($0.absoluteString, destination: $0).lineLimit(1).truncationMode(.middle).help($0.absoluteString) } }

    private var links: [URL] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
        var seen = Set<URL>()
        return detector.matches(in: text, range: NSRange(text.startIndex..., in: text))
            // The detector also turns names like “Parse.ly” into links; keep only addresses written out in full.
            .compactMap { match in Range(match.range, in: text).flatMap { text[$0].lowercased().hasPrefix("http") ? match.url : nil } }
            .filter { seen.insert($0).inserted }
    }
}

/// Sets a date tag: typed, picked from a calendar, or moved by a day, a week or a month.
struct DateRow: View {
    let label: String
    let tag: String
    let text: String?
    var isDone = false
    var prompt = "None"
    /// What the clear button does, when there is no tag to name.
    var clearHelp: String?
    let error: (String) -> Void
    /// Nil removes the tag.
    let set: (String?) -> Void
    @State private var choosing = false

    private var date: TagDate? { text.flatMap { TagDate($0) } }
    private var today: TagDate { TagDate(Calendar.current.startOfDay(for: Date()), hasTime: false) }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(label).textFont(.headline)
                Spacer()
                if let date { Text(date.relative()).foregroundStyle(tag == "due" && !isDone && date.isPast() ? .red : .secondary) }
            }
            HStack(spacing: 6) {
                CommitField(value: text ?? "", prompt: prompt) { typed in
                    let typed = typed.trimmingCharacters(in: .whitespaces)
                    if typed.isEmpty { return set(nil) }
                    guard let date = TagDate.upcoming(typed) else {
                        return error("“\(typed)” isn’t a date, so it wasn’t saved. Try 2026-12-30, tomorrow, or today +3 days.")
                    }
                    set(date.text)
                }
                Button("Choose \(label) Date", systemImage: "calendar") { choosing = true }
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
                    .popover(isPresented: $choosing, arrowEdge: .bottom) {
                        DatePicker(label, selection: Binding(get: { (date ?? today).date }, set: { picked in
                            choosing = false
                            set(TagDate(picked, hasTime: date?.hasTime ?? false).text)
                        }), displayedComponents: .date)
                        .datePickerStyle(.graphical).labelsHidden().padding(10)
                    }
            }
            HStack(spacing: 2) {
                step("Today") { today }
                step("+1d") { (date ?? today).adding(.day, 1) }
                step("+1w") { (date ?? today).adding(.day, 7) }
                step("+1m") { (date ?? today).adding(.month, 1) }
                Button { set(nil) } label: { Image(systemName: "xmark").frame(maxWidth: .infinity, minHeight: 20).contentShape(Rectangle()) }
                    .disabled(text == nil && prompt == "None").help(clearHelp ?? "Remove @\(tag)").accessibilityLabel("Clear \(label)")
            }
            .buttonStyle(.plain)
            .textFont(.callout)
            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
        }
    }

    private func step(_ title: String, _ date: @escaping () -> TagDate) -> some View {
        Button { set(date().text) } label: { Text(title).frame(maxWidth: .infinity, minHeight: 20).contentShape(Rectangle()) }
            .accessibilityLabel("\(label) \(title)")
    }
}

/// Sets `@repeat(rule)`: chosen from common rules or typed.
private struct RepeatRow: View {
    let item: Item
    let error: (String) -> Void
    /// Nil removes the tag.
    let set: (String?) -> Void

    private static let common = ["every day", "every weekday", "every week", "every 2 weeks", "every month", "every 3 months", "every year"]
    private static let suffix = " after completion"
    private var text: String { item.repeats ?? "" }
    private var rule: RepeatRule? { RepeatRule(text) }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("Repeat").textFont(.headline)
                Spacer()
                if !item.isDone, let next = item.next(completed: Date()) {
                    let date = next.due ?? next.deferred
                    Text("then " + (date?.relative() ?? "")).foregroundStyle(.secondary).lineLimit(1)
                        .help("The next one is \(next.due == nil ? "deferred until" : "due") \(date?.text ?? "") if you finish this one now")
                }
            }
            HStack(spacing: 6) {
                CommitField(value: text, prompt: "Never") { typed in
                    let typed = typed.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                    if typed.isEmpty { return set(nil) }
                    guard RepeatRule(typed) != nil else {
                        return error("“\(typed)” isn’t a repeat rule NA Viewer can read, so it wasn’t saved. Try every month, every 2 weeks after completion, or every week on monday.")
                    }
                    set(typed)
                }
                Menu("Choose Repeat", systemImage: "repeat") {
                    ForEach(Self.common, id: \.self) { rule in
                        Button(rule.prefix(1).uppercased() + rule.dropFirst()) { set(rule + (self.rule?.afterCompletion == true ? Self.suffix : "")) }
                    }
                    Divider()
                    Button("Never") { set(nil) }
                }
                .labelStyle(.iconOnly).menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }
            if let rule {
                Toggle("Count from the day it’s finished", isOn: Binding(get: { rule.afterCompletion }, set: { on in
                    guard on != rule.afterCompletion else { return }
                    set(on ? text + Self.suffix : text.split(separator: " ").dropLast(2).joined(separator: " "))
                }))
                .textFont(.callout)
            } else if !text.isEmpty {
                Label("NA Viewer can’t read this rule.", systemImage: "exclamationmark.triangle.fill").textFont(.caption).foregroundStyle(.orange)
            }
        }
    }
}

/// The `doing` log entries linked to an item.
private struct DoingLog: View {
    let ids: [String]
    let file: URL
    /// The item's line. Starting or finishing changes it, and the log with it.
    let revision: String
    let isBusy: Bool
    @State private var entries: [DoingEntry]?
    @State private var failed = false
    @State private var reloads = 0

    private struct Key: Equatable { let ids: [String], file: URL, revision: String, isBusy: Bool, reloads: Int }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Doing Log").textFont(.headline)
                Spacer()
                Text(ids.joined(separator: ", ")).textFont(.caption, design: .monospaced).foregroundStyle(.secondary).textSelection(.enabled)
                Button("Reload", systemImage: "arrow.clockwise") { reloads += 1 }.labelStyle(.iconOnly).buttonStyle(.borderless)
            }
            if Doing.binary == nil {
                Text("doing isn’t installed.").foregroundStyle(.secondary)
            } else if failed {
                Text("Couldn’t read the doing log.").foregroundStyle(.secondary)
            } else if let entries {
                if entries.isEmpty { Text("No entries in the log have this ID.").foregroundStyle(.secondary) }
                ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in row(entry) }
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .task(id: Key(ids: ids, file: file, revision: revision, isBusy: isBusy, reloads: reloads)) {
            // The entry is still changing while an edit is under way.
            guard !isBusy, Doing.binary != nil else { return }
            var found: [DoingEntry]? = []
            for id in ids {
                let more = await Doing.entries(id, for: file)
                found = found.flatMap { a in more.map { a + $0 } }
            }
            guard !Task.isCancelled else { return }
            failed = found == nil
            entries = found
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in reloads += 1 }
    }

    private func row(_ entry: DoingEntry) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(entry.title)
            HStack {
                Text(times(entry)).foregroundStyle(.secondary)
                Spacer()
                if let end = entry.end {
                    Text(Duration.text(end.timeIntervalSince(entry.start))).foregroundStyle(.secondary)
                } else {
                    TimelineView(.everyMinute) { Text(Duration.text($0.date.timeIntervalSince(entry.start))).foregroundStyle(.orange) }
                }
            }
            .textFont(.caption)
            if !entry.note.isEmpty { Text(entry.note).textFont(.caption).foregroundStyle(.secondary) }
        }
        .textSelection(.enabled)
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
        .help("In \(entry.section)")
    }

    private func times(_ entry: DoingEntry) -> String {
        let start = entry.start.formatted(date: .abbreviated, time: .shortened)
        guard let end = entry.end else { return "\(start) – running" }
        let sameDay = Calendar.current.isDate(entry.start, inSameDayAs: end)
        return "\(start) – \(end.formatted(date: sameDay ? .omitted : .abbreviated, time: .shortened))"
    }
}

/// A text field that saves on Return, on losing focus and when it goes away, but only if its text was changed.
struct CommitField: View {
    @Environment(\.theme) private var theme
    let value: String
    let prompt: String
    var isTitle = false
    let commit: (String) -> Void
    @State private var draft = Draft()
    @FocusState private var focused: Bool

    var body: some View {
        TextField(prompt, text: $draft.text, axis: isTitle ? .vertical : .horizontal)
            .textFieldStyle(.plain)
            .textFont(isTitle ? .title3 : .body)
            .focused($focused)
            .padding(.horizontal, 7).padding(.vertical, 5)
            .background(theme.background, in: RoundedRectangle(cornerRadius: 6))
            .onSubmit { draft.save(commit); focused = false }
            .onExitCommand { draft.text = draft.saved; focused = false }
            .follows(value, $draft, focused, commit)
    }
}

/// The same for the note, where Return starts a new line.
struct CommitEditor: View {
    @Environment(\.theme) private var theme
    let value: String
    let commit: (String) -> Void
    @State private var draft = Draft()
    @FocusState private var focused: Bool

    var body: some View {
        TextEditor(text: $draft.text)
            .textFont(.body)
            .scrollContentBackground(.hidden)
            .focused($focused)
            .frame(minHeight: 90)
            .fixedSize(horizontal: false, vertical: true)
            .padding(5)
            .background(theme.background, in: RoundedRectangle(cornerRadius: 6))
            .accessibilityLabel("Note")
            .follows(value, $draft, focused, commit)
    }
}

private struct Draft {
    var text = ""
    /// The text last loaded or saved.
    var saved = ""

    mutating func save(_ commit: (String) -> Void) {
        guard text != saved else { return }
        saved = text
        commit(text)
    }
}

private extension View {
    /// Loads a field's value, keeps up with outside changes unless it is being edited, and saves it on the way out.
    func follows(_ value: String, _ draft: Binding<Draft>, _ focused: Bool, _ commit: @escaping (String) -> Void) -> some View {
        onAppear { draft.wrappedValue = Draft(text: value, saved: value) }
            .onChange(of: value) {
                if draft.wrappedValue.text == draft.wrappedValue.saved { draft.wrappedValue.text = value }
                draft.wrappedValue.saved = value
            }
            .onChange(of: focused) { if !focused { draft.wrappedValue.save(commit) } }
            .onDisappear { draft.wrappedValue.save(commit) }
    }
}

private struct TagChip: View {
    let tag: TaskPaperKit.Tag
    let setValue: (String) -> Void
    let remove: () -> Void
    @State private var editing = false
    @State private var value = ""

    var body: some View {
        HStack(spacing: 5) {
            Button { value = tag.value ?? ""; editing = true } label: {
                HStack(spacing: 4) {
                    Text(tag.name)
                    if let value = tag.value, !value.isEmpty { Text(value).foregroundStyle(.secondary) }
                }
                .lineLimit(1)
            }
            .buttonStyle(.plain)
            .help("Click to set a value")
            .accessibilityLabel("Edit \(tag.name)")
            Button("Remove \(tag.name)", systemImage: "xmark", action: remove)
                .labelStyle(.iconOnly).buttonStyle(.plain).textFont(size: 8, weight: .bold).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(Color.primary.opacity(0.15), in: RoundedRectangle(cornerRadius: 6))
        .popover(isPresented: $editing, arrowEdge: .bottom) {
            HStack {
                Text("@\(tag.name)")
                TextField("Value", text: $value).frame(width: 160).onSubmit(save)
                Button("Set", action: save)
            }
            .padding(12)
        }
    }

    private func save() { editing = false; if value != tag.value ?? "" { setValue(value) } }
}

/// Adds a tag, completing it from the tags and values already used in the todo files.
struct TagField: View {
    @Environment(\.theme) private var theme
    let known: [String: (count: Int, values: [String: Int])]
    let present: Set<String>
    let add: (String, String?) -> Void
    @State private var text = ""
    @State private var highlighted = 0
    @FocusState private var focused: Bool

    /// Existing tags that match, then what was typed when it is something new.
    private var choices: [String] {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return [] }
        let found = TagInput.suggestions(text, known: known, excluding: present.union(["doing"]))
        guard let typed = TagInput.parse(text) else { return found }
        let plain = String(TagInput.text(typed.name, typed.value).dropFirst())
        return found.contains(plain) ? [plain] + found.filter { $0 != plain } : found + [plain]
    }

    var body: some View {
        let choices = choices
        VStack(alignment: .leading, spacing: 0) {
            TextField("Add tag, e.g. rotate or priority(3)", text: $text)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .focused($focused)
                .padding(.horizontal, 7).padding(.vertical, 5)
                .onChange(of: text) { highlighted = 0 }
                .onSubmit { if choices.indices.contains(highlighted) { choose(choices[highlighted]) } }
                .onKeyPress(.downArrow) { highlighted = min(highlighted + 1, max(choices.count - 1, 0)); return .handled }
                .onKeyPress(.upArrow) { highlighted = max(highlighted - 1, 0); return .handled }
                .onKeyPress(.tab) {
                    guard choices.indices.contains(highlighted) else { return .ignored }
                    choose(choices[highlighted])
                    return .handled
                }
                .onExitCommand { text = "" }
            if !text.isEmpty {
                Divider()
                if choices.isEmpty {
                    Text("Tag names can use letters, numbers, “-”, “_” and “.”.")
                        .textFont(.caption).foregroundStyle(.secondary).padding(7)
                }
                ForEach(Array(choices.enumerated()), id: \.element) { index, choice in
                    Button { choose(choice) } label: {
                        HStack {
                            Text("@\(choice)").lineLimit(1)
                            Spacer()
                            Text(label(choice)).textFont(.caption).foregroundStyle(.secondary).monospacedDigit()
                        }
                        .padding(.horizontal, 7).padding(.vertical, 4)
                        .background(index == highlighted ? theme.tint.opacity(0.35) : .clear)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { if $0 { highlighted = index } }
                }
            }
        }
        .background(theme.background, in: RoundedRectangle(cornerRadius: 6))
    }

    private func label(_ choice: String) -> String {
        guard let (name, value) = TagInput.parse(choice), let tag = known[name] else { return "New tag" }
        guard let value else { return "\(tag.count)" }
        return tag.values[value].map { "\($0)" } ?? "New value"
    }

    private func choose(_ choice: String) {
        guard let (name, value) = TagInput.parse(choice) else { return }
        text = ""
        focused = true
        add(name, value)
    }
}

/// Lays views out in rows, wrapping like words.
struct FlowLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let frames = frames(width, subviews)
        return CGSize(width: proposal.width ?? frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, frames(bounds.width, subviews)) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func frames(_ width: CGFloat, _ subviews: Subviews) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        return subviews.map { view in
            var size = view.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            if x > 0, x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            defer { x += size.width + spacing; rowHeight = max(rowHeight, size.height) }
            return CGRect(origin: CGPoint(x: x, y: y), size: size)
        }
    }
}
