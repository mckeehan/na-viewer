import SwiftUI
import TaskPaperKit

struct ContentView: View {
    let library: Library
    let sidebar: SidebarStore
    let reminders: Reminders
    let calendars: Calendars
    @AppStorage(Calendars.setting) private var showsEvents = false
    @AppStorage(AppleReminders.setting) private var showsReminders = false
    @AppStorage(Reminders.setting) private var reminds = false
    @AppStorage(Reminders.dayTime) private var reminderTime = Reminders.usualDayTime
    @AppStorage("selectedView") private var selectedView = ContentView.todos
    @AppStorage("selectedFile") private var selectedFile = ContentView.allFiles
    @State private var query = ""
    @State private var focus: String?
    /// What is typed into the search field of an action view. Kept apart so Todos is unchanged on return.
    @State private var viewQuery = ""
    @State private var adding = false
    /// The day the action being added is due, when it is added from one.
    @State private var newDue: Date?
    /// The day the agenda shows. Nil follows today.
    @State private var agendaDay: Date?
    @State private var selection: [Selection] = []
    @AppStorage("detailsWidth") private var detailsWidth = 290.0
    @AppStorage("filterListWidth") private var filterListWidth = 210.0

    @AppStorage("tagListWidth") private var tagListWidth = 190.0
    @AppStorage("selectedTag") private var storedTag = ""
    @AppStorage("tagsIncludeFinished") private var includeFinished = false

    static let todos = "todos"
    static let tags = "tags"
    static let allFiles = "*"

    @State private var reviewing: ReviewView.Project?
    @AppStorage(ReviewView.setting) private var reviewEvery = ReviewView.usualAtFirst
    private var isReview: Bool { selectedView == ReviewView.id }
    private var isAgenda: Bool { selectedView == AgendaView.id }
    private var isReminders: Bool { showsReminders && selectedView == RemindersView.id }
    /// The project under review, which is where new actions go.
    private var reviewed: ReviewView.Row? { isReview ? ReviewView.current(library.reviews(every: reviewEvery), reviewing) : nil }

    private var isTags: Bool { selectedView == Self.tags }
    /// The tag last chosen, or the first one with open items when that tag is gone.
    private var tag: String? {
        let names = library.tagNames
        if names.contains(storedTag) { return storedTag }
        return names.first { library.count(ActionView.tag($0, includeFinished: includeFinished).query) > 0 } ?? names.first
    }
    private var view: ActionView? {
        isTags ? tag.map { .tag($0, includeFinished: includeFinished) } : sidebar.rows(library.savedSearches).first { $0.id == selectedView && $0.problem == nil }?.view
    }
    private var railSelection: Binding<String> {
        Binding(get: { isTags || isReview || isAgenda || isReminders || view != nil ? selectedView : Self.todos }, set: { selectedView = $0 })
    }
    private var isAll: Bool { selectedFile == Self.allFiles }
    private var files: [TodoFile] {
        if let reviewed { return [reviewed.file] }
        return view != nil || isReview || isAgenda || isReminders || isAll ? library.files : library.files.filter { $0.url.path == selectedFile }
    }
    private var title: String { isReview ? "Review" : isAgenda ? "Agenda" : isReminders ? "Reminders" : isTags && view == nil ? "Tags" : view?.title ?? (isAll ? "All Files" : files.first?.name ?? "NA Viewer") }
    private var singleFile: TodoFile? { view == nil && !isReview && !isAgenda && !isReminders && !isAll ? files.first : nil }

    var body: some View {
        HStack(spacing: 0) {
            Rail(library: library, sidebar: sidebar, selection: railSelection)
            Divider()
            if isTags {
                tags
            } else if isAgenda {
                AgendaView(library: library, sidebar: sidebar, calendars: calendars, chosenDay: $agendaDay, selection: $selection) { tag in
                    (selectedView, selectedFile) = (Self.todos, Self.allFiles)
                    // Changing the file sets its own search first.
                    DispatchQueue.main.async { query = tag }
                } add: { day in
                    newDue = day
                    adding = true
                }
            } else if isReview {
                ReviewView(library: library, chosen: $reviewing, selection: $selection)
            } else if isReminders {
                RemindersView(library: library)
            } else if let view {
                document(view)
            } else {
                todos
            }
            if selection.count > 1 {
                ColumnDivider(width: $detailsWidth, range: 250...460, resizesRight: true)
                SeveralPanel(library: library, selections: selection) { selection = [] }
                    .panelWidth(detailsWidth)
            } else if let one = selection.first, let found = library.find(one) {
                ColumnDivider(width: $detailsWidth, range: 250...460, resizesRight: true)
                DetailsPanel(library: library, selection: one, file: found.file, item: found.item) { selection = [] }
                    .id(one.id)
                    .panelWidth(detailsWidth)
            } else {
                ReminderPanel(library: library, width: $detailsWidth)
            }
        }
        .navigationTitle(title)
        .navigationSubtitle(singleFile?.folder ?? "")
        .toolbar {
            Button("New Action", systemImage: "plus") { newDue = nil; adding = true }
                .keyboardShortcut("n")
                .help(isReminders ? "Add a reminder (⌘N)" : "Add a next action (⌘N)")
                .disabled(files.isEmpty && !isReminders)
            if let singleFile { FileActions(url: singleFile.url) }
        }
        .sheet(isPresented: $adding) {
            AddActionSheet(library: library, files: files, focus: isReview ? .constant(reviewed?.id.path) : view == nil && !isAgenda && !isReminders ? $focus : .constant(nil), due: $newDue, addsReminder: isReminders)
        }
        .alert("Couldn’t Make the Change", isPresented: Binding(get: { library.error != nil }, set: { if !$0 { library.error = nil } })) {
        } message: { Text(library.error ?? "") }
        .modifier(Requests(library: library, files: files, selection: $selection))
        .modifier(ShowsReminders(library: library, view: selectedView, selection: $selection))
        .onChange(of: library.files) {
            // A drop-down can't show a file that is gone.
            if !isAll, files.isEmpty, view == nil, !isReview, !isAgenda, !isReminders { selectedFile = Self.allFiles }
            @MainActor func followed(_ old: Selection) -> Selection? {
                library.find(old).map { file, item in
                    var new = old
                    new.ref = ItemRef(item, in: file.outline)
                    return new
                }
            }
            selection = selection.compactMap(followed)
            if let opened = library.opened { library.opened = followed(opened) }
        }
        .onChange(of: selectedView) { selection = []; reviewing = nil; agendaDay = nil }
        .onChange(of: selectedFile) { selection = []; focus = nil; query = isAll ? Filters.next : "" }
        .onChange(of: view?.id) { viewQuery = "" }
        .onChange(of: ReminderKey(files: library.files, isOn: reminds, time: reminderTime, day: Calendar.current.startOfDay(for: library.now)), initial: true) { _, key in
            reminders.sync(key.files, isOn: key.isOn, dayTime: key.time)
        }
        .task(id: showsEvents ? AgendaView.span(agendaDay, now: library.now) : nil) { await calendars.show(showsEvents ? AgendaView.span(agendaDay, now: library.now) : nil) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if calendars.isDenied { Task { await calendars.show(showsEvents ? AgendaView.span(agendaDay, now: library.now) : nil) } }
            // Notifications may have been allowed in System Settings meanwhile.
            if reminders.isDenied { reminders.sync(library.files, isOn: reminds, dayTime: reminderTime) }
        }
        .onChange(of: reminders.opened, initial: true) { _, info in
            guard let info else { return }
            reminders.opened = nil
            show(info)
        }
        .onOpenURL { url in if let link = ItemLink(url) { open(link) } }
        .onAppear {
            // What the agenda has replaced.
            if selectedView == "forecast" { selectedView = AgendaView.id }
            if !isAll, !library.files.contains(where: { $0.url.path == selectedFile }) { selectedFile = Self.allFiles }
            if isAll { query = Filters.next }
        }
    }

    private struct ReminderKey: Equatable { let files: [TodoFile], isOn: Bool, time: Int, day: Date }

    /// Goes to Today, where whatever a reminder was about is listed, and opens its details if it was about one thing.
    private func show(_ info: [String: String]) {
        if let today = sidebar.rows(library.savedSearches).first(where: { $0.problem == nil && $0.defaultTitle == ActionView.today.title }) { selectedView = today.id }
        guard let path = info["file"], let text = info["text"], let file = library.files.first(where: { $0.url.path == path }),
              let item = file.outline.items.first(where: { $0.text == text }) else { return }
        // Changing the view clears the selection first.
        DispatchQueue.main.async { selection = [Selection(file: file.url, ref: ItemRef(item, in: file.outline))] }
    }

    /// Shows an item in its own project, with everything in it, whatever was on screen.
    private func open(_ link: ItemLink) {
        // na may have changed the file just before.
        library.refresh()
        guard let (file, item) = link.find(in: library) else { return }
        (selectedView, selectedFile) = (Self.todos, file.url.path)
        let outline = file.outline
        for id in outline.ancestors(of: item.id) { library.collapsed.remove(DocumentView.foldKey("todos", file, id)) }
        // Changing the view and the file clears these first.
        DispatchQueue.main.async {
            query = ""
            focus = outline.project(containing: item.id).map { outline.path(of: $0.id) }
            let this = Selection(file: file.url, ref: ItemRef(item, in: outline))
            selection = [this]
            library.opened = this
        }
    }

    private func document(_ view: ActionView) -> some View {
        DocumentView(library: library, files: files, isAll: true, view: view, query: $viewQuery, focus: .constant(nil), selection: $selection)
            .id(view.id)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var tags: some View {
        if let view, let tag {
            TagList(library: library, selection: Binding(get: { tag }, set: { storedTag = $0 }), includeFinished: $includeFinished)
                .panelWidth(tagListWidth)
            ColumnDivider(width: $tagListWidth, range: 160...320)
            document(view)
        } else {
            ContentUnavailableView("No Tags", systemImage: "tag", description: Text("Tags you add to your todos appear here."))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var todos: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                FilePicker(library: library, selection: $selectedFile)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                FilterList(library: library, outlines: files.map(\.outline), isAll: isAll, url: singleFile?.url, ask: { library.request = $0 }, query: $query, focus: $focus)
                    .scrollContentBackground(.hidden)
            }
            .background(SidebarBackground())
            .panelWidth(filterListWidth)
            ColumnDivider(width: $filterListWidth, range: 170...340)
            Group {
                if files.isEmpty {
                    ContentUnavailableView("No Todo Files", systemImage: "tray",
                        description: Text(library.registryFound ? "None of the files na knows about exist any more."
                                          : "na has no list of files yet. Run na in a folder with a todo file."))
                } else {
                    DocumentView(library: library, files: files, isAll: isAll, view: nil, query: $query, focus: $focus, selection: $selection).id(selectedFile)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// A line that resizes the column on its left, or on its right. HSplitView would share the window evenly and squeeze the actions.
struct ColumnDivider: View {
    @Binding var width: Double
    let range: ClosedRange<Double>
    var resizesRight = false
    @State private var start: Double?
    @Environment(\.textScale) private var scale

    var body: some View {
        Divider()
            .overlay {
                Color.clear.frame(width: 9).contentShape(Rectangle())
                    .onHover { $0 ? NSCursor.resizeLeftRight.push() : NSCursor.pop() }
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .onChanged { drag in
                            let from = start ?? width
                            start = from
                            width = min(max(from + (resizesRight ? -1 : 1) * drag.translation.width / TextSize.panels(scale), range.lowerBound), range.upperBound)
                        }
                        .onEnded { _ in start = nil })
            }
            .zIndex(1)
    }
}

/// Chooses which todo file the searches and actions below come from, with each file's open next actions.
struct FilePicker: View {
    let library: Library
    @Binding var selection: String

    var body: some View {
        ScaledPicker(title: "Todo File", selection: $selection, current: current) {
            Text(label("All Files", library.files.reduce(0) { $0 + $1.openActions(now: library.now) })).tag(ContentView.allFiles)
            Divider()
            ForEach(library.files) { file in Text(label(name(file), file.openActions(now: library.now))).tag(file.url.path) }
        }
        .controlSize(.large)
        .frame(maxWidth: .infinity)
        .help("Todo file, with its open next actions")
    }

    private var current: String {
        library.files.first { $0.url.path == selection }.map { label(name($0), $0.openActions(now: library.now)) }
            ?? label("All Files", library.files.reduce(0) { $0 + $1.openActions(now: library.now) })
    }

    private func label(_ name: String, _ count: Int) -> String { count > 0 ? "\(name) (\(count))" : name }

    /// Adds the folder when two files share a name.
    private func name(_ file: TodoFile) -> String {
        library.files.filter { $0.name == file.name }.count > 1 ? "\(file.name) – \(file.folder)" : file.name
    }
}

/// Adds a next action the way `na add` does, but always indented to match the project it goes into.
struct AddActionSheet: View {
    let library: Library
    let files: [TodoFile]
    @Binding var focus: String?
    /// A day to make it due, unless the user clears it.
    @Binding var due: Date?
    /// Starts with a list of Reminders rather than a file.
    var addsReminder = false
    @Environment(\.dismiss) private var dismiss
    @State private var isDue = true
    @State private var text = ""
    @State private var target: AddTarget?
    @State private var project = ""
    @State private var atEnd = false
    /// When a reminder is due, in words.
    @State private var typedDue = ""
    @State private var problem: String?

    private var lists: [Source] { library.reminders.writable }
    /// The list chosen, if it isn't a file.
    private var list: String? { if case .list(let id) = target { id } else { nil } }
    private var file: TodoFile? { files.first { .file($0.url) == target } ?? files.first }
    private var inboxPath: String { file.flatMap { f in f.outline.inbox.map { f.outline.path(of: $0.id) } } ?? "" }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(list == nil ? "New Action" : "New Reminder").textFont(.headline)
            Form {
                TextField(list == nil ? "Action" : "Reminder", text: $text, prompt: Text(list == nil ? "What to do, with any @tags" : "What to do"))
                if files.count + lists.count > 1 {
                    Picker(lists.isEmpty ? "File" : "Add to", selection: Binding(get: { target ?? file.map { .file($0.url) } }, set: { target = $0; project = inboxPath; problem = nil })) {
                        AddTargets(files: files, lists: lists)
                    }
                }
                if list == nil {
                    Picker("Project", selection: $project) {
                        if inboxPath.isEmpty { Text("Inbox (new)").tag("") }
                        ForEach(choices, id: \.path) { Text($0.label).tag($0.path) }
                    }
                    Picker("Position", selection: $atEnd) {
                        Text("Top").tag(false)
                        Text("Bottom").tag(true)
                    }
                    .pickerStyle(.segmented)
                } else {
                    TextField("Due", text: $typedDue, prompt: Text("tomorrow, fri 17:00, next week…"))
                }
                if list == nil, let due { Toggle("Due \(due.formatted(.dateTime.weekday(.wide).month().day()))", isOn: $isDue) }
            }
            if let problem { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Text(list == nil ? "@na is added for you." : "It goes to Apple Reminders, not a todo file.").textFont(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add", action: add).keyboardShortcut(.defaultAction)
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty || (list == nil && file == nil))
            }
        }
        .padding(20)
        .frame(width: 480)
        .onAppear {
            project = focus ?? inboxPath
            if let due { typedDue = TagDate(due, hasTime: false).text }
            if addsReminder { target = (library.reminders.chosen.map(\.listID).flatMap { id in lists.first { $0.id == id }?.id } ?? library.reminders.usualList).map(AddTarget.list) }
        }
    }

    private var choices: [(path: String, label: String)] {
        guard let outline = file?.outline else { return [] }
        return outline.projects.filter { !Outline.recordSections.contains($0.title) }.map {
            let path = outline.path(of: $0.id)
            return (path, path.replacingOccurrences(of: "\u{1F}", with: " › "))
        }
    }

    private func add() {
        if let list {
            do {
                try library.add(AppleReminders.Fields(title: text, typedDue: typedDue, list: list))
                dismiss()
            } catch { problem = error.localizedDescription }
            return
        }
        guard let file else { return }
        let target = file.outline.project(at: project).map { file.outline.items[$0] }
        var text = text
        if let due, isDue, Outline("- " + text).items.first?.tag("due") == nil { text += " @due(\(TagDate(due, hasTime: false).text))" }
        dismiss()
        Task { [text] in await library.perform(.add(text, project: target, at: atEnd ? .end : .start), on: file.url) }
    }
}

struct FileActions: View {
    let url: URL
    var body: some View {
        Button("Open in Default Editor", systemImage: "square.and.pencil") { NSWorkspace.shared.open(url) }
        Button("Show in Finder", systemImage: "folder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }
}

/// Projects, saved searches and tags, like TaskPaper's sidebar. All Files has no projects or saved searches of its own.
struct FilterList: View {
    let library: Library
    let outlines: [Outline]
    let isAll: Bool
    /// The one file shown.
    let url: URL?
    let ask: (Request) -> Void
    @Binding var query: String
    @Binding var focus: String?

    enum Row: Hashable { case home, project(String), search(String), tag(String) }

    private var saved: [SavedSearch] { isAll ? [] : (outlines.first?.savedSearches ?? []).filter { $0.query != Filters.stockNext } }
    private var builtin: [(title: String, icon: String, query: String)] {
        Filters.builtin.filter { b in !saved.contains { $0.query == b.query } }
    }
    private var tags: [(name: String, count: Int)] {
        Dictionary(outlines.flatMap { $0.tagCounts(without: library.showsArchive ? [] : $0.archived) }.map { ($0.name, $0.count) }, uniquingKeysWith: +)
            .map { ($0.key, $0.value) }.sorted { $0.0.localizedStandardCompare($1.0) == .orderedAscending }
    }

    private var selection: Binding<Row?> {
        Binding {
            if query.isEmpty { return focus.map(Row.project) ?? .home }
            if focus != nil { return nil }
            if (saved.map(\.query) + builtin.map(\.query)).contains(query) { return .search(query) }
            return tags.first { "@\($0.name)" == query }.map { .tag($0.name) }
        } set: { row in
            switch row {
            case .home: focus = nil; query = ""
            case .project(let path): focus = path; query = ""
            case .search(let q): focus = nil; query = q
            case .tag(let name): focus = nil; query = "@\(name)"
            case nil: break
            }
        }
    }

    var body: some View {
        List(selection: selection) {
            Label("Everything", systemImage: "house").listRowFont().tag(Row.home)
            if !isAll, let outline = outlines.first {
                Section {
                    ForEach(projects(outline)) { p in
                        Text(p.title)
                            .listRowFont()
                            .lineLimit(1)
                            .padding(.leading, CGFloat(depth(p.id, in: outline)) * 12)
                            .contextMenu { projectMenu(p, outline) }
                            .tag(Row.project(outline.path(of: p.id)))
                    }
                } header: { SidebarHeading("Projects") }
            }
            Section {
                ForEach(saved) { row($0.title, "magnifyingglass", $0.query) }
                ForEach(builtin, id: \.query) { row($0.title, $0.icon, $0.query) }
            } header: { SidebarHeading("Searches") }
            if !tags.isEmpty {
                Section {
                    ForEach(tags, id: \.name) { t in
                        Text("@\(t.name)").listRowFont().lineLimit(1).counted(t.count).tag(Row.tag(t.name))
                    }
                } header: { SidebarHeading("Tags") }
            }
        }
        .listStyle(.sidebar)
    }

    /// Archive and what is in it stay listed while one of them is on screen, as after opening a link.
    private func projects(_ outline: Outline) -> [Item] {
        guard !library.showsArchive else { return outline.projects }
        let archived = outline.archived
        if let focus, let id = outline.project(at: focus), archived.contains(id) { return outline.projects }
        return outline.projects.filter { !archived.contains($0.id) }
    }

    @ViewBuilder private func projectMenu(_ project: Item, _ outline: Outline) -> some View {
        if let url {
            let this = Selection(file: url, ref: ItemRef(project, in: outline))
            Button("New Project…") { ask(.project(nil)) }
            Button("New Project Inside…") { ask(.project(this)) }
            Divider()
            Button("Delete…") { ask(.delete([this])) }
        }
    }

    private func row(_ title: String, _ icon: String, _ query: String) -> some View {
        let compiled = try? Query(query)
        return Label(title, systemImage: icon).listRowFont().lineLimit(1)
            .counted(compiled.map { compiled in outlines.reduce(0) { $0 + library.matches(compiled, query, in: $1).count } } ?? 0)
            .help(query)
            .tag(Row.search(query))
    }

    private func depth(_ id: Int, in outline: Outline) -> Int {
        outline.ancestors(of: id).filter { outline.items[$0].type == .project }.count
    }
}

extension Outline {
    /// Identifies a project by its names from the root down, so it survives edits that shift line numbers.
    func path(of id: Int) -> String {
        ([id] + ancestors(of: id)).reversed().map { items[$0].title }.joined(separator: "\u{1F}")
    }

    func project(at path: String) -> Int? { projects.first { self.path(of: $0.id) == path }?.id }
}
