import SwiftUI
import TaskPaperKit

/// The compact strip of icons on the far left: Agenda, Todos, the searches chosen in Settings, Tags, Review, then More with the other searches.
struct Rail: View {
    let library: Library
    let sidebar: SidebarStore
    @Binding var selection: String
    @State private var showingMore = false
    @AppStorage(AppleReminders.setting) private var showsReminders = false
    @AppStorage(ReviewView.setting) private var usual = ReviewView.usualAtFirst

    @Environment(\.textScale) private var scale

    /// Read by `body`, so counts that depend on the date are taken again when the day changes.
    @State private var today = Date()

    private struct Entry: Identifiable {
        let id: String
        let title: String
        let icon: String
        let color: Color
        var count = 0
        var help: String
    }

    /// `current` is a search opened from More, which has an icon only while it is open.
    private func entries(_ rows: [SidebarStore.Row], current: SidebarStore.Row?) -> [Entry] {
        [Entry(id: AgendaView.id, title: "Agenda", icon: "calendar", color: .teal, help: "A day's events and dated items, what you were doing, and a task list"),
         Entry(id: ContentView.todos, title: "Todos", icon: "checklist", color: .blue, help: "Todo files and their projects")]
        + rows.map(entry)
        + [Entry(id: ContentView.tags, title: "Tags", icon: "tag.fill", color: .purple, help: "Tags from every todo file")]
        + [Entry(id: ReviewView.id, title: "Review", icon: "cup.and.saucer.fill", color: .brown, count: library.reviews(every: usual).count(where: \.review.isDue),
                 help: "Projects to look over")]
        + (showsReminders ? [Entry(id: RemindersView.id, title: "Reminders", icon: "list.bullet.circle.fill", color: .orange,
                                   count: library.reminders.open.count(where: { $0.isDue(library.now) }), help: "Apple Reminders. The number is those due today or overdue.")] : [])
        + (current.map { [entry($0)] } ?? [])
    }

    private func entry(_ row: SidebarStore.Row) -> Entry {
        Entry(id: row.id, title: row.view.title, icon: row.view.icon, color: row.view.tint.color,
              count: library.count(row.view.fullQuery), help: "\(row.view.title): \(row.source)")
    }

    var body: some View {
        let _ = today
        let rows = sidebar.rows(library.savedSearches)
        let shown = rows.filter { $0.isShown && $0.problem == nil }
        let others = rows.filter { !$0.isShown || $0.problem != nil }
        ScrollView(showsIndicators: false) {
            VStack(spacing: 4) {
                ForEach(Array(entries(shown, current: others.first { $0.id == selection && $0.problem == nil }).enumerated()), id: \.element.id) { index, entry in
                    if index < 9 {
                        button(entry).keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
                    } else {
                        button(entry)
                    }
                }
                if !others.isEmpty { more(others) }
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 6)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SettingsLink {
                Label("Settings", systemImage: "gearshape").labelStyle(.iconOnly).textFont(size: 17).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 10).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .help("Settings (⌘,)")
            .background(SidebarBackground())
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in today = Date() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in today = Date() }
        .frame(width: 84 * TextSize.panels(scale))
        .frame(maxHeight: .infinity)
        .background(SidebarBackground())
    }

    private func more(_ rows: [SidebarStore.Row]) -> some View {
        button(Entry(id: "more", title: "More", icon: "ellipsis.circle", color: .secondary, help: "More searches")) { showingMore = true }
            .popover(isPresented: $showingMore, arrowEdge: .trailing) {
                MoreList(rows: rows, library: library, selection: selection, select: { selection = $0 }) { showingMore = false }
            }
    }

    private func button(_ entry: Entry, action: (() -> Void)? = nil) -> some View {
        let selected = selection == entry.id
        return Button { if let action { action() } else { selection = entry.id } } label: {
            VStack(spacing: 5) {
                Image(systemName: entry.icon)
                    .textFont(size: 21, weight: .medium)
                    .foregroundStyle(entry.color)
                    .frame(height: 26 * scale)
                    .overlay(alignment: .topTrailing) {
                        if entry.count > 0 {
                            Text("\(entry.count)")
                                .textFont(size: 10, weight: .semibold).monospacedDigit()
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .frame(minWidth: 16 * scale, minHeight: 16 * scale)
                                .background { Capsule().fill(entry.color).overlay(Capsule().fill(.black.opacity(0.35))) }
                                .fixedSize()
                                .offset(x: 13, y: -6)
                        }
                    }
                Text(entry.title)
                    .textFont(size: 11, weight: .medium)
                    .foregroundStyle(selected ? .primary : .secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(selected ? Color.primary.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help(entry.help)
        .accessibilityLabel(entry.count > 0 ? "\(entry.title), \(entry.count)" : entry.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The background sidebar lists use, which SwiftUI offers only inside a List.
struct SidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// A sidebar's section title. The theme's text color would otherwise make it as strong as the rows.
struct SidebarHeading: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View { Text(title).nativeFont(size: 11, weight: .semibold).foregroundStyle(.secondary) }
}

extension View {
    /// A count at the end of a sidebar row, in the theme's colors. List badges ignore them.
    func counted(_ count: Int) -> some View {
        HStack(spacing: 6) {
            self
            Spacer(minLength: 0)
            if count > 0 {
                Text("\(count)").textFont(.caption, weight: .semibold).monospacedDigit().foregroundStyle(.secondary)
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(Color.primary.opacity(0.1), in: Capsule())
            }
        }
    }
}

/// Every tag in use across the todo files. Choosing one shows the items that carry it.
struct TagList: View {
    let library: Library
    @Binding var selection: String
    @Binding var includeFinished: Bool

    var body: some View {
        List(selection: Binding<String?>(get: { selection }, set: { if let s = $0 { selection = s } })) {
            Section {
                ForEach(rows, id: \.name) { row in
                    Label(row.name, systemImage: "tag").listRowFont().lineLimit(1).counted(row.count).tag(row.name)
                }
            } header: { SidebarHeading("Tags") }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .background(SidebarBackground())
        .safeAreaInset(edge: .bottom) {
            Toggle("Include finished", isOn: $includeFinished)
                .toggleStyle(.checkbox)
                .smallControl()
                .help("Also count and show done and cancelled items")
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
        }
    }

    /// The selected tag stays listed after its last open item is finished, so the selection never vanishes.
    private var rows: [(name: String, count: Int)] {
        library.tagNames.map { ($0, library.count(ActionView.tag($0, includeFinished: includeFinished).query)) }
            .filter { $0.1 > 0 || $0.0 == selection }
    }
}
