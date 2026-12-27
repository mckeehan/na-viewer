import SwiftUI
import TaskPaperKit

/// What the user has chosen for the left panel: which searches it shows, in what order, and how they look.
@MainActor @Observable
final class SidebarStore {
    /// One search as arranged in Settings. Nil means the search's own name, icon or color.
    struct Entry: Codable, Equatable {
        var id: String
        var isShown: Bool
        var title: String?
        var icon: String?
        var tint: ActionView.Tint?
        var hidesDeferred: Bool?
    }

    /// A search with the user's choices applied.
    struct Row: Identifiable {
        let view: ActionView
        let isShown: Bool
        /// The name used when the user's own is cleared.
        let defaultTitle: String
        /// What it searches for, or the na command behind it.
        let source: String
        /// Why it can't be shown.
        let problem: String?
        var isFromNa: Bool { view.id.hasPrefix("na:") }
        var id: String { view.id }
    }

    private static let key = "sidebar"
    private var entries: [Entry] {
        didSet { if entries != oldValue { UserDefaults.standard.set(try? JSONEncoder().encode(entries), forKey: Self.key) } }
    }

    init() {
        entries = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
    }

    var isCustomized: Bool { !entries.isEmpty }
    func reset() { entries = [] }

    /// Every search, in the user's order. New ones come last and start out under More.
    /// One saved in na under a built-in search's name takes its place and its look.
    func rows(_ saved: [NaSearch]) -> [Row] {
        func replacement(_ builtin: ActionView) -> NaSearch? {
            let names = [builtin.id, builtin.title].map { $0.lowercased().filter(\.isLetter) }
            return saved.first { $0.problem == nil && names.contains($0.name.lowercased().filter(\.isLetter)) }
        }
        let replaced = Dictionary(ActionView.builtin.compactMap { view in replacement(view).map { ($0.name, view) } }, uniquingKeysWith: { a, _ in a })
        let builtin = ActionView.builtin.filter { replacement($0) == nil }
        let known = Dictionary(builtin.map { ($0.id, ($0, $0.query, String?.none)) } + saved.map { search in
            if let old = replaced[search.name] {
                let view = ActionView(id: "na:" + search.name, title: old.title, icon: old.icon, tint: old.tint, query: search.query ?? "",
                                      emptyTitle: old.emptyTitle, emptyMessage: old.emptyMessage,
                                      hidesDeferred: old.hidesDeferred && !search.command.contains("@defer"))
                return (view.id, (view, search.command, search.problem))
            }
            let view = ActionView(id: "na:" + search.name, title: search.title, icon: "magnifyingglass", tint: .gray, query: search.query ?? "",
                                  emptyTitle: "Nothing Found", emptyMessage: "No action in your todo files matches this search.")
            return (view.id, (view, search.command, search.problem))
        }, uniquingKeysWith: { a, _ in a })
        let arranged = entries.filter { known[$0.id] != nil }
        let first = ActionView.builtin.map { view in (id: replacement(view).map { "na:" + $0.name } ?? view.id, isShown: ActionView.shownAtFirst.contains(view.id)) }
        let rest = (first + saved.filter { replaced[$0.name] == nil }.map { (id: "na:" + $0.name, isShown: false) })
            .filter { new in !arranged.contains { $0.id == new.id } }
        return (arranged + rest.map { Entry(id: $0.id, isShown: $0.isShown) }).map { entry in
            var (view, source, problem) = known[entry.id]!
            let title = view.title
            if let own = entry.title { view.title = own }
            if let icon = entry.icon { view.icon = icon }
            if let tint = entry.tint { view.tint = tint }
            if let hides = entry.hidesDeferred { view.hidesDeferred = hides }
            return Row(view: view, isShown: entry.isShown, defaultTitle: title, source: source, problem: problem)
        }
    }

    func update(_ id: String, _ saved: [NaSearch], _ change: (inout Entry) -> Void) {
        var all = arranged(saved)
        guard let i = all.firstIndex(where: { $0.id == id }) else { return }
        change(&all[i])
        entries = all
    }

    func move(_ from: IndexSet, to: Int, _ saved: [NaSearch]) {
        // The list shows only searches that exist now; the others keep their settings at the end.
        let visible = rows(saved).map(\.id)
        var order = visible
        order.move(fromOffsets: from, toOffset: to)
        let all = Dictionary(arranged(saved).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        entries = order.compactMap { all[$0] } + entries.filter { !visible.contains($0.id) }
    }

    /// Moves a search one place up (-1) or down (1).
    func move(_ id: String, by step: Int, _ saved: [NaSearch]) {
        guard let i = rows(saved).firstIndex(where: { $0.id == id }), rows(saved).indices.contains(i + step) else { return }
        move(IndexSet(integer: i), to: step < 0 ? i - 1 : i + 2, saved)
    }

    /// The stored entries, completed with the searches that have none yet. A deleted search's entry stays, in case it returns.
    private func arranged(_ saved: [NaSearch]) -> [Entry] {
        entries + rows(saved).filter { row in !entries.contains { $0.id == row.id } }.map { Entry(id: $0.id, isShown: $0.isShown) }
    }
}

/// Chooses which searches are in the left panel, with their names, icons, colors and order.
struct SidebarSettings: View {
    let store: SidebarStore
    let library: Library

    var body: some View {
        let rows = store.rows(library.savedSearches)
        VStack(spacing: 0) {
            Text("Checked searches are icons in the left panel. The others are under More. Drag to change the order.")
                .font(.callout).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20).padding(.vertical, 12)
            Divider()
            List {
                ForEach(rows) { row in SidebarSettingsRow(row: row, store: store, library: library) }
                    .onMove { store.move($0, to: $1, library.savedSearches) }
            }
            .alternatingRowBackgrounds()
            Divider()
            HStack {
                Text(rows.contains(where: \.isFromNa) ? "Searches you save with na appear here by themselves."
                     : "Save a search with na to see it here: na next --all --save NAME WORD")
                    .font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                Spacer()
                Button("Restore Defaults") { store.reset() }.disabled(!store.isCustomized)
            }
            .padding(12)
        }
        .frame(height: 470)
    }
}

private struct SidebarSettingsRow: View {
    let row: SidebarStore.Row
    let store: SidebarStore
    let library: Library
    @State private var editing = false

    private func update(_ change: (inout SidebarStore.Entry) -> Void) { store.update(row.id, library.savedSearches, change) }

    var body: some View {
        HStack(spacing: 10) {
            Toggle("Show \(row.view.title) in the left panel", isOn: Binding(get: { row.isShown && row.problem == nil }, set: { on in update { $0.isShown = on } }))
                .toggleStyle(.checkbox).labelsHidden()
                .disabled(row.problem != nil)
            Image(systemName: row.view.icon).font(.system(size: 17)).foregroundStyle(row.view.tint.color).frame(width: 26).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(row.view.title).lineLimit(1)
                Text(row.source).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail).help(row.source)
                if let problem = row.problem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            Text(row.isFromNa ? "na" : "Built in").font(.caption).foregroundStyle(.secondary)
            Button("Edit…") { editing = true }
                .accessibilityLabel("Edit \(row.view.title)")
                .popover(isPresented: $editing, arrowEdge: .trailing) {
                    LookEditor(row: row, name: row.view.title,
                               setName: { text in update { $0.title = text.isEmpty || text == row.defaultTitle ? nil : text } },
                               pickIcon: { icon in update { $0.icon = icon } }, pickTint: { tint in update { $0.tint = tint } },
                               hideDeferred: { hides in update { $0.hidesDeferred = hides } },
                               move: { store.move(row.id, by: $0, library.savedSearches) })
                }
        }
        .padding(.vertical, 4)
    }
}

/// Changes a search's name, color and icon. Each change shows in the panel at once.
private struct LookEditor: View {
    let row: SidebarStore.Row
    @State var name: String
    let setName: (String) -> Void
    let pickIcon: (String) -> Void
    let pickTint: (ActionView.Tint) -> Void
    let hideDeferred: (Bool) -> Void
    let move: (Int) -> Void

    private var icon: String { row.view.icon }
    private var tint: ActionView.Tint { row.view.tint }

    static let icons = [
        "magnifyingglass", "star.fill", "flag.fill", "bolt.fill", "flame.fill", "exclamationmark.circle.fill", "bell.fill", "clock.fill",
        "calendar", "hourglass", "sun.max.fill", "moon.fill", "checkmark.circle", "circle", "circle.lefthalf.filled", "arrow.right.circle",
        "arrow.triangle.2.circlepath", "pause.circle", "tray.fill", "folder.fill", "archivebox.fill", "doc.text.fill", "doc.plaintext", "book.fill",
        "list.bullet", "chart.bar.fill", "chart.pie.fill", "tag.fill", "bookmark.fill", "paperclip", "link", "lightbulb.fill",
        "hammer.fill", "wrench.and.screwdriver.fill", "ladybug.fill", "terminal.fill", "server.rack", "key.fill", "lock.fill", "shield.fill",
        "envelope.fill", "phone.fill", "bubble.left.fill", "person.fill", "person.2.fill", "house.fill", "building.2.fill", "cart.fill",
        "creditcard.fill", "briefcase.fill", "graduationcap.fill", "heart.fill", "leaf.fill", "airplane", "car.fill", "globe",
    ]

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 6) {
                TextField("Name", text: $name, prompt: Text(row.defaultTitle))
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: name) { setName(name.trimmingCharacters(in: .whitespaces)) }
                Button("Move Up", systemImage: "chevron.up") { move(-1) }.labelStyle(.iconOnly).help("Move up")
                Button("Move Down", systemImage: "chevron.down") { move(1) }.labelStyle(.iconOnly).help("Move down")
            }
            HStack(spacing: 8) {
                ForEach(ActionView.Tint.allCases, id: \.self) { t in
                    Button { pickTint(t) } label: {
                        Circle().fill(t.color).frame(width: 20, height: 20)
                            .overlay { if t == tint { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white) } }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(t.rawValue.capitalized)
                    .accessibilityAddTraits(t == tint ? .isSelected : [])
                }
            }
            if row.id != "deferred" {
                Toggle("Hide deferred items until their date", isOn: Binding(get: { row.view.hidesDeferred }, set: hideDeferred))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 4), count: 8), spacing: 4) {
                ForEach(Self.icons, id: \.self) { name in
                    Button { pickIcon(name) } label: {
                        Image(systemName: name).font(.system(size: 15))
                            .foregroundStyle(name == icon ? tint.color : .primary)
                            .frame(width: 30, height: 30)
                            .background(name == icon ? tint.color.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(name)
                    .accessibilityAddTraits(name == icon ? .isSelected : [])
                }
            }
        }
        .padding(14)
        .frame(width: 300)
    }
}

/// The searches that aren't icons in the panel.
struct MoreList: View {
    let rows: [SidebarStore.Row]
    let library: Library
    let selection: String
    let select: (String) -> Void
    let close: () -> Void
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            section("Saved in na", rows.filter(\.isFromNa))
            section("Built In", rows.filter { !$0.isFromNa })
            Divider().padding(.vertical, 4)
            Button {
                UserDefaults.standard.set("sidebar", forKey: SettingsView.tab)
                close()
                openSettings()
            } label: { Label("Customize…", systemImage: "slider.horizontal.3").frame(maxWidth: .infinity, alignment: .leading).padding(6).contentShape(Rectangle()) }
                .buttonStyle(.plain)
        }
        .padding(8)
        .panelWidth(250)
    }

    @ViewBuilder private func section(_ title: String, _ rows: [SidebarStore.Row]) -> some View {
        if !rows.isEmpty {
            Text(title).textFont(.caption, weight: .semibold).foregroundStyle(.secondary).padding(.horizontal, 6).padding(.top, 4)
            ForEach(rows) { row in
                Button { select(row.id); close() } label: {
                    Label { Text(row.view.title).lineLimit(1) } icon: { Image(systemName: row.view.icon).foregroundStyle(row.view.tint.color).frame(width: 20) }
                        .counted(row.problem == nil ? library.count(row.view.fullQuery) : 0)
                        .padding(6)
                        .background(row.id == selection ? Color.primary.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(row.problem != nil)
                .help(row.problem ?? row.source)
            }
        }
    }
}
