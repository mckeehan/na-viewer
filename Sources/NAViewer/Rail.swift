import SwiftUI
import TaskPaperKit

/// The compact strip of icons on the far left: Todos, Tags, then the views that gather actions from every file.
struct Rail: View {
    let library: Library
    @Binding var selection: String

    static let width = 84.0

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

    private var entries: [Entry] {
        [Entry(id: ContentView.todos, title: "Todos", icon: "checklist", color: .blue, help: "Todo files and their projects")]
        + ActionView.all.map { view in
            Entry(id: view.id, title: view.title, icon: view.icon, color: view.tint.color,
                  count: library.count(view.query), help: view.query)
        }
        + [Entry(id: ContentView.tags, title: "Tags", icon: "tag.fill", color: .purple, help: "Tags from every todo file")]
    }

    var body: some View {
        let _ = today
        ScrollView(showsIndicators: false) {
            VStack(spacing: 4) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    if index < 9 {
                        button(entry).keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
                    } else {
                        button(entry)
                    }
                }
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 6)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SettingsLink {
                Label("Settings", systemImage: "gearshape").labelStyle(.iconOnly).font(.system(size: 17)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 10).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .help("Settings (⌘,)")
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in today = Date() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in today = Date() }
        .frame(width: Self.width)
        .frame(maxHeight: .infinity)
        .background(SidebarBackground())
    }

    private func button(_ entry: Entry) -> some View {
        let selected = selection == entry.id
        return Button { selection = entry.id } label: {
            VStack(spacing: 5) {
                Image(systemName: entry.icon)
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(entry.color)
                    .frame(height: 26)
                    .overlay(alignment: .topTrailing) {
                        if entry.count > 0 {
                            Text("\(entry.count)")
                                .font(.system(size: 10, weight: .semibold)).monospacedDigit()
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .frame(minWidth: 16, minHeight: 16)
                                .background { Capsule().fill(entry.color).overlay(Capsule().fill(.black.opacity(0.35))) }
                                .fixedSize()
                                .offset(x: 13, y: -6)
                        }
                    }
                Text(entry.title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(selected ? .primary : .secondary)
                    .lineLimit(1)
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
    var body: some View { Text(title).foregroundStyle(.secondary) }
}

extension View {
    /// A count at the end of a sidebar row, in the theme's colors. List badges ignore them.
    func counted(_ count: Int) -> some View {
        HStack(spacing: 6) {
            self
            Spacer(minLength: 0)
            if count > 0 {
                Text("\(count)").font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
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
                    Label(row.name, systemImage: "tag").lineLimit(1).counted(row.count).tag(row.name)
                }
            } header: { SidebarHeading("Tags") }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .background(SidebarBackground())
        .safeAreaInset(edge: .bottom) {
            Toggle("Include finished", isOn: $includeFinished)
                .toggleStyle(.checkbox)
                .controlSize(.small)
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
