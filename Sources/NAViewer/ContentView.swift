import SwiftUI
import TaskPaperKit

struct ContentView: View {
    let library: Library
    @AppStorage("selectedFile") private var selected = ContentView.allFiles
    @State private var query = ""
    @State private var focus: String?
    @State private var adding = false

    static let allFiles = "*"

    private var isAll: Bool { selected == Self.allFiles }
    private var files: [TodoFile] { isAll ? library.files : library.files.filter { $0.url.path == selected } }

    var body: some View {
        NavigationSplitView {
            FileList(library: library, selection: Binding(get: { selected }, set: { if let s = $0 { selected = s } }))
                .navigationSplitViewColumnWidth(min: 190, ideal: 240)
        } content: {
            FilterList(outlines: files.map(\.outline), isAll: isAll, query: $query, focus: $focus)
                .navigationSplitViewColumnWidth(min: 170, ideal: 210)
        } detail: {
            if files.isEmpty {
                ContentUnavailableView("No File Selected", systemImage: "checklist", description: Text("Choose a todo file on the left."))
            } else {
                DocumentView(library: library, files: files, isAll: isAll, query: $query, focus: $focus).id(selected)
            }
        }
        .navigationTitle(isAll ? "All Files" : files.first?.name ?? "NA Viewer")
        .navigationSubtitle(isAll ? "" : files.first?.folder ?? "")
        .toolbar {
            Button("New Action", systemImage: "plus") { adding = true }
                .keyboardShortcut("n")
                .help("Add a next action (⌘N)")
                .disabled(files.isEmpty)
            if !isAll, let file = files.first { FileActions(url: file.url) }
        }
        .sheet(isPresented: $adding) {
            AddActionSheet(library: library, files: files, focus: $focus)
        }
        .alert("Couldn’t Change the File", isPresented: Binding(get: { library.error != nil }, set: { if !$0 { library.error = nil } })) {
        } message: { Text(library.error ?? "") }
        .onChange(of: selected) { focus = nil; query = isAll ? Filters.next : "" }
        .onAppear {
            if files.isEmpty { selected = Self.allFiles }
            if isAll { query = Filters.next }
        }
    }
}

struct FileList: View {
    let library: Library
    @Binding var selection: String?

    var body: some View {
        List(selection: $selection) {
            Label("All Files", systemImage: "tray.full")
                .badge(library.files.reduce(0) { $0 + $1.openActions })
                .tag(ContentView.allFiles)
            Section("Todo Files") {
                ForEach(library.files) { file in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(file.name).lineLimit(1)
                        Text(file.folder).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
                    }
                    .badge(file.openActions)
                    .help("\(file.url.path)\n\(file.openActions) open next actions")
                    .contextMenu { FileActions(url: file.url) }
                    .tag(file.url.path)
                }
            }
        }
        .overlay {
            if library.files.isEmpty {
                ContentUnavailableView("No Todo Files", systemImage: "tray",
                    description: Text(library.registryFound ? "None of the files na knows about exist any more."
                                      : "na has no list of files yet. Run na in a folder with a .taskpaper file."))
            }
        }
    }
}

/// Adds a next action the way `na add` does, but always indented to match the project it goes into.
struct AddActionSheet: View {
    let library: Library
    let files: [TodoFile]
    @Binding var focus: String?
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var fileID: URL?
    @State private var project = ""
    @State private var atEnd = false

    private var file: TodoFile? { files.first { $0.url == fileID } ?? files.first }
    private var inboxPath: String { file.flatMap { f in f.outline.inbox.map { f.outline.path(of: $0.id) } } ?? "" }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("New Action").font(.headline)
            Form {
                TextField("Action", text: $text, prompt: Text("What to do, with any @tags"))
                if files.count > 1 {
                    Picker("File", selection: Binding(get: { file?.url }, set: { fileID = $0; project = inboxPath })) {
                        ForEach(files) { Text($0.name).tag(Optional($0.url)) }
                    }
                }
                Picker("Project", selection: $project) {
                    if inboxPath.isEmpty { Text("Inbox (new)").tag("") }
                    ForEach(choices, id: \.path) { Text($0.label).tag($0.path) }
                }
                Picker("Position", selection: $atEnd) {
                    Text("Top").tag(false)
                    Text("Bottom").tag(true)
                }
                .pickerStyle(.segmented)
            }
            HStack {
                Text("@na is added for you.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add", action: add).keyboardShortcut(.defaultAction)
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 480)
        .onAppear { project = focus ?? inboxPath }
    }

    private var choices: [(path: String, label: String)] {
        guard let outline = file?.outline else { return [] }
        return outline.projects.filter { $0.title != "Search Definitions" }.map {
            let path = outline.path(of: $0.id)
            return (path, path.replacingOccurrences(of: "\u{1F}", with: " › "))
        }
    }

    private func add() {
        guard let file else { return }
        let target = file.outline.project(at: project).map { file.outline.items[$0] }
        dismiss()
        Task { await library.perform(.add(text, project: target, at: atEnd ? .end : .start), on: file.url) }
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
    let outlines: [Outline]
    let isAll: Bool
    @Binding var query: String
    @Binding var focus: String?

    enum Row: Hashable { case home, project(String), search(String), tag(String) }

    private var saved: [SavedSearch] { isAll ? [] : (outlines.first?.savedSearches ?? []).filter { $0.query != Filters.stockNext } }
    private var builtin: [(title: String, icon: String, query: String)] {
        Filters.builtin.filter { b in !saved.contains { $0.query == b.query } }
    }
    private var tags: [(name: String, count: Int)] {
        Dictionary(outlines.flatMap(\.tagCounts).map { ($0.name, $0.count) }, uniquingKeysWith: +)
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
            Label("Everything", systemImage: "house").tag(Row.home)
            if !isAll, let outline = outlines.first {
                Section("Projects") {
                    ForEach(outline.projects) { p in
                        Text(p.title)
                            .lineLimit(1)
                            .padding(.leading, CGFloat(depth(p.id, in: outline)) * 12)
                            .tag(Row.project(outline.path(of: p.id)))
                    }
                }
            }
            Section("Searches") {
                ForEach(saved) { row($0.title, "magnifyingglass", $0.query) }
                ForEach(builtin, id: \.query) { row($0.title, $0.icon, $0.query) }
            }
            if !tags.isEmpty {
                Section("Tags") {
                    ForEach(tags, id: \.name) { t in
                        Text("@\(t.name)").lineLimit(1).badge(t.count).tag(Row.tag(t.name))
                    }
                }
            }
        }
        .listStyle(.sidebar)
    }

    private func row(_ title: String, _ icon: String, _ query: String) -> some View {
        let compiled = try? Query(query)
        return Label(title, systemImage: icon).lineLimit(1)
            .badge(outlines.reduce(0) { $0 + (compiled?.evaluate($1).count ?? 0) })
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
