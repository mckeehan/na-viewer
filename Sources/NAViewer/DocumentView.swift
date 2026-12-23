import SwiftUI
import TaskPaperKit

struct DocumentView: View {
    let library: Library
    let files: [TodoFile]
    let isAll: Bool
    @Binding var query: String
    @Binding var focus: String?
    @State private var collapsed = Set<String>()
    @FocusState private var searching: Bool
    @AppStorage("fontSize") private var fontSize = 14.0

    private struct Line: Identifiable {
        let file: TodoFile
        let item: Item
        /// Shown only to give a match its place in the outline.
        let isContext: Bool
        var id: String { "\(item.id):\(file.url.path)" }
    }

    private struct Results {
        var sections: [(file: TodoFile, lines: [Line])] = []
        var matches: Int?
        var timeSpent: TimeInterval = 0
        var error: String?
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
            let search = trimmed.isEmpty ? nil : try Query(trimmed)
            if search != nil { results.matches = 0 }
            for file in files {
                let outline = file.outline
                let scope = focused.map { [$0.id] + outline.descendants(of: $0.id).sorted() } ?? Array(outline.items.indices)
                let lines: [Line]
                if let search {
                    let found = Set(search.evaluate(outline)).intersection(scope)
                    let shown = found.union(found.flatMap(outline.ancestors(of:))).intersection(scope)
                    lines = shown.sorted().map { Line(file: file, item: outline.items[$0], isContext: !found.contains($0)) }
                    results.matches! += found.count
                    results.timeSpent += found.compactMap { outline.items[$0].timeSpent }.reduce(0, +)
                } else {
                    let hidden = Set(scope.filter { outline.items[$0].type == .project && collapsed.contains(foldKey($0, file)) }
                        .flatMap(outline.descendants(of:)))
                    lines = scope.filter { !hidden.contains($0) }.map { Line(file: file, item: outline.items[$0], isContext: false) }
                }
                if !lines.isEmpty { results.sections.append((file, lines)) }
            }
        } catch {
            return Results(error: error.localizedDescription)
        }
        return results
    }

    private func foldKey(_ id: Int, _ file: TodoFile) -> String { file.url.path + "\n" + file.outline.path(of: id) }

    var body: some View {
        let results = results
        let baseIndent = focused?.indent ?? 0
        VStack(spacing: 0) {
            searchBar(results)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(results.sections, id: \.file.id) { section in
                        if isAll {
                            Text(section.file.name)
                                .font(.system(size: fontSize + 4, weight: .bold))
                                .help(section.file.url.path)
                                .padding(.leading, 14)
                                .padding(.top, 14)
                        }
                        ForEach(section.lines) { line in
                            RowView(item: line.item, isContext: line.isContext,
                                    indent: max(0, line.item.indent - baseIndent), fontSize: fontSize,
                                    fold: fold(line), perform: { edit in Task { await library.perform(edit, on: line.file.url) } })
                                .disabled(library.isBusy)
                        }
                    }
                }
                .padding(.vertical, 14)
                .padding(.trailing, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .overlay {
                if let error = results.error {
                    ContentUnavailableView("Can’t Run This Search", systemImage: "exclamationmark.magnifyingglass", description: Text(error))
                } else if results.sections.isEmpty {
                    ContentUnavailableView(results.matches == nil ? "Empty File" : "No Matches", systemImage: "magnifyingglass")
                }
            }
            .environment(\.openURL, OpenURLAction { url in
                guard url.scheme == TagLink.scheme else { return .systemAction }
                if let q = TagLink.query(from: url) { query = q }
                return .handled
            })
            if library.isBusy {
                Divider()
                HStack { ProgressView().controlSize(.small); Text("Updating doing…"); Spacer() }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
            } else if let change = library.lastChange {
                Divider()
                HStack {
                    Text(change.summary).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("Undo") { Task { await library.undo() } }
                    Button("Dismiss", systemImage: "xmark") { library.dismissChange() }.labelStyle(.iconOnly).buttonStyle(.borderless)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
        }
        // Links activated through accessibility skip the openURL action above and arrive here from the system.
        .onOpenURL { if let q = TagLink.query(from: $0) { query = q } }
    }

    private func fold(_ line: Line) -> RowView.Fold? {
        guard line.item.type == .project, !line.item.children.isEmpty, query.isEmpty else { return nil }
        let key = foldKey(line.item.id, line.file)
        return RowView.Fold(isCollapsed: collapsed.contains(key)) {
            if collapsed.remove(key) == nil { collapsed.insert(key) }
        }
    }

    private func searchBar(_ results: Results) -> some View {
        HStack(spacing: 8) {
            if let focused {
                Button { focus = nil } label: { Label(focused.title, systemImage: "xmark.circle.fill") }
                    .controlSize(.small)
                    .help("Showing only this project. Click to show the whole file.")
            }
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search, e.g. @na and not @done", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 13, design: .monospaced))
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
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background { Button("Find") { searching = true }.keyboardShortcut("f").hidden() }
    }
}

struct RowView: View {
    struct Fold { let isCollapsed: Bool; let toggle: () -> Void }

    let item: Item
    let isContext: Bool
    let indent: Int
    let fontSize: Double
    let fold: Fold?
    let perform: (Edit) -> Void
    @State private var hovering = false

    private var isClosed: Bool { item.state == .done || item.state == .cancelled }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            marker.frame(width: 24)
            Text(ItemText.styled(item))
                .strikethrough(item.type == .task && isClosed, color: .secondary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            time
            Spacer(minLength: 8)
            if item.type == .task && !isClosed { startOrPause.opacity(hovering ? 1 : 0.3) }
        }
        .font(.system(size: item.type == .project ? fontSize + 1 : fontSize, weight: item.type == .project ? .semibold : .regular))
        .foregroundStyle(isClosed || item.type == .note ? .secondary : .primary)
        .opacity(isContext ? 0.5 : 1)
        .padding(.leading, 8 + CGFloat(indent) * fontSize * 1.6)
        .padding(.top, item.type == .project ? fontSize * 0.6 : 2)
        .padding(.bottom, 2)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }

    @ViewBuilder private var marker: some View {
        if let fold {
            Button(action: fold.toggle) {
                Image(systemName: "chevron.right")
                    .font(.system(size: fontSize * 0.65, weight: .semibold))
                    .rotationEffect(.degrees(fold.isCollapsed ? 0 : 90))
                    .frame(width: 20, height: fontSize)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tertiary)
            .accessibilityLabel(fold.isCollapsed ? "Expand" : "Collapse")
        } else if item.type == .task {
            Checkbox(state: item.state, size: fontSize) { perform(item.isDone ? .reopen(item) : .finish(item)) }
        } else {
            Color.clear.frame(height: 1)
        }
    }

    @ViewBuilder private var time: some View {
        if let spent = item.timeSpent {
            Text(Duration.text(spent)).font(.caption).foregroundStyle(.secondary).padding(.leading, 8)
        } else if item.isInProgress, let started = item.started {
            TimelineView(.everyMinute) { context in
                Text(Duration.text(context.date.timeIntervalSince(started))).font(.caption).foregroundStyle(.orange).padding(.leading, 8)
            }
        }
    }

    private var startOrPause: some View {
        Group {
            if item.isInProgress {
                Button("Pause", systemImage: "pause.fill") { perform(.pause(item)) }.help("Pause: remove @started and finish its doing entry")
            } else {
                Button("Start", systemImage: "play.fill") { perform(.start(item)) }.help("Start: add @started with the time")
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
    }
}

/// Shows a task's state in place of its bullet. Clicking finishes the task, or reopens a finished one.
struct Checkbox: View {
    let state: TaskState
    let size: Double
    let toggle: () -> Void

    private var look: (icon: String, name: String, color: Color) {
        switch state {
        case .open: ("circle", "Not started", .secondary)
        case .inProgress: ("circle.lefthalf.filled", "In progress", .orange)
        case .waiting: ("pause.circle", "Waiting", .secondary)
        case .maybe: ("circle.dotted", "Maybe", .secondary)
        case .cancelled: ("xmark.circle", "Cancelled", .secondary)
        case .done: ("checkmark.circle.fill", "Done", .green)
        }
    }

    var body: some View {
        Button(action: toggle) {
            Image(systemName: look.icon).font(.system(size: size)).foregroundStyle(look.color).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(state == .cancelled)
        .help(state == .cancelled ? "Cancelled" : state == .done ? "Done. Click to reopen." : "\(look.name). Click to finish.")
        .accessibilityLabel(look.name)
        .accessibilityHint(state == .done ? "Reopens the item" : "Finishes the item")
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

    static func styled(_ item: Item) -> AttributedString {
        var result = AttributedString()
        var position = item.text.startIndex
        if item.type == .task { position = item.text.index(position, offsetBy: min(2, item.text.count)) }
        for tag in item.tags {
            if tag.range.lowerBound > position { result += linked(String(item.text[position..<tag.range.lowerBound])) }
            result += styled(tag, source: String(item.text[tag.range]))
            position = tag.range.upperBound
        }
        return result + linked(String(item.text[position...]))
    }

    /// Clicking the name searches for the tag; clicking the value searches for that value.
    private static func styled(_ tag: Tag, source: String) -> AttributedString {
        func part(_ s: String, _ query: String) -> AttributedString {
            var a = AttributedString(s)
            a.link = TagLink.url(query)
            a.foregroundColor = tag.name == "done" ? .secondary : .accentColor
            return a
        }
        guard let value = tag.value, !value.isEmpty else { return part(source, "@\(tag.name)") }
        if tag.name == "search" { return part(source, value) }
        let quoted = value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return part("@\(tag.name)", "@\(tag.name)") + part(String(source.dropFirst(tag.name.count + 1)), "@\(tag.name) = \"\(quoted)\"")
    }

    private static func linked(_ s: String) -> AttributedString {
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
