import SwiftUI
import TaskPaperKit
import UniformTypeIdentifiers

struct SettingsView: View {
    let themes: ThemeStore
    let sidebar: SidebarStore
    let library: Library
    let reminders: Reminders
    let calendars: Calendars
    let server: WebServer
    let capture: Capture
    static let tab = "settingsTab"
    @AppStorage(SettingsView.tab) private var tab = "general"

    var body: some View {
        TabView(selection: $tab) {
            GeneralSettings(library: library, reminders: reminders).tabItem { Label("General", systemImage: "gearshape") }.tag("general")
            SidebarSettings(store: sidebar, library: library).tabItem { Label("Left Panel", systemImage: "sidebar.left") }.tag("sidebar")
            CalendarSettings(calendars: calendars).tabItem { Label("Calendars", systemImage: "calendar") }.tag("calendars")
            AppleReminderSettings(reminders: library.reminders).tabItem { Label("Reminders", systemImage: "list.bullet.circle") }.tag("reminders")
            CaptureSettings(capture: capture, library: library).tabItem { Label("Capture", systemImage: "tray.and.arrow.down") }.tag("capture")
            WebSettings(server: server).tabItem { Label("Phone", systemImage: "iphone") }.tag("web")
            ThemeSettings(store: themes).tabItem { Label("Themes", systemImage: "paintpalette") }.tag("themes")
        }
        .frame(width: 540)
    }
}

private struct GeneralSettings: View {
    let library: Library
    let reminders: Reminders
    @AppStorage(Doing.setting) private var usesDoing = true
    @AppStorage(Elsewhere.setting) private var followsUp = false
    @AppStorage(Notice.setting) private var noticeSeconds = Notice.usual
    @AppStorage(ReviewView.setting) private var reviewEvery = ReviewView.usualAtFirst

    var body: some View {
        Form {
            Section {
                Toggle("Use doing", isOn: $usesDoing).disabled(Doing.binary == nil || library.isBusy)
                LabeledContent("Command") {
                    Text(Doing.binary ?? "Not installed").foregroundStyle(.secondary).textSelection(.enabled)
                }
            } footer: {
                Text(Doing.binary == nil
                     ? "Install the doing command to keep a time log of the actions you start and finish here."
                     : "Starting an action also starts an entry in your doing log, finishing or pausing it finishes the entry, and the details panel shows the entries. Agenda shows a day’s log. When off, your doing log is neither read nor changed, and entries already running keep running.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Section {
                Toggle("Follow up on actions finished elsewhere", isOn: $followsUp)
            } footer: {
                Text("When you finish an action in TaskPaper, with na or in a text editor, NA Viewer adds the next one if it repeats, finishes its doing entry, and makes the next step of a sequential project a next action. It has to be running, and changes your files by itself. Turn this on on one Mac only if several share your files.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Section {
                Picker("Hide messages about changes", selection: $noticeSeconds) {
                    ForEach(Notice.choices, id: \.self) { Text(Notice.name($0)).tag($0) }
                }
            } footer: {
                Text("The message at the bottom of the window, with its Undo button. It stays while the pointer is on it. Afterwards you can still choose Edit > Undo (⌘Z).")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            ReminderSettings(reminders: reminders)
            Section {
                Picker("Review projects", selection: $reviewEvery) {
                    ForEach(ReviewView.choices, id: \.self) { Text($0.capitalizedFirst).tag($0) }
                    Divider()
                    Text("Only those with their own schedule").tag("")
                }
            } footer: {
                Text("Projects with open actions appear in Review this often. You can choose differently for each project there. Dates are kept in the todo file, under “\(Outline.reviewSection)”.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct ThemeSettings: View {
    let store: ThemeStore
    @State private var importing = false
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            TextSizeRow(themeScale: store.current.scale)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    group("Built In", .builtin)
                    group("Your Themes", .own)
                    group("From TaskPaper", .taskPaper)
                    ForEach(store.problems, id: \.name) { problem in
                        Label("\(problem.name) can’t be used. \(problem.message)", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                    if !store.current.warnings.isEmpty {
                        DisclosureGroup("Parts of \(store.current.name) that were skipped") {
                            Text(store.current.warnings.joined(separator: "\n")).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(20)
            }
            Divider()
            HStack {
                Text("TaskPaper stylesheets (.less) work as themes.").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Show Folder") {
                    try? FileManager.default.createDirectory(at: ThemeStore.folder, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(ThemeStore.folder)
                }
                .help("Edit or remove the themes you added. Changes show when you return to the app.")
                Button("Add Theme…") { importing = true }
            }
            .padding(12)
        }
        .frame(height: 530)
        .onAppear(perform: store.reload)
        .fileImporter(isPresented: $importing, allowedContentTypes: ["less", "css"].compactMap { UTType(filenameExtension: $0) }) { result in
            do { try store.add(try result.get()) } catch { self.error = error.localizedDescription }
        }
        .alert("Couldn’t Add the Theme", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
        } message: { Text(error ?? "") }
    }

    @ViewBuilder private func group(_ title: String, _ source: Theme.Source) -> some View {
        let themes = store.themes.filter { $0.source == source }
        if !themes.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.headline)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                    ForEach(themes) { theme in
                        Button { store.selected = theme.id } label: { ThemeTile(theme: theme, isSelected: store.current.id == theme.id) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(theme.name)
                            .accessibilityAddTraits(store.current.id == theme.id ? .isSelected : [])
                    }
                }
            }
        }
    }
}

/// Chooses the size of the text of actions, which the rest of the main window follows.
private struct TextSizeRow: View {
    /// What the theme makes of it.
    let themeScale: Double
    @AppStorage(TextSize.setting) private var size = TextSize.usual

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Text("Text Size").font(.headline)
                Text("A").font(.system(size: 11)).accessibilityHidden(true)
                Slider(value: Binding(get: { size }, set: { size = $0.rounded() }), in: TextSize.range) { Text("Text Size") }.labelsHidden()
                Text("A").font(.system(size: 19)).accessibilityHidden(true)
                Text("\(Int((size * themeScale).rounded())) pt").monospacedDigit().frame(width: 44, alignment: .trailing)
                Button("Reset") { size = TextSize.usual }.disabled(size == TextSize.usual)
                    .help("Go back to the usual size (⌘0)")
            }
            Text("This is the size of your actions. Everything else in the window grows and shrinks with it.").font(.callout).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }
}

/// A small picture of the window in the theme's colors.
private struct ThemeTile: View {
    let theme: Theme
    let isSelected: Bool

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 0) {
                Rectangle().fill(theme.sidebar ?? Color(nsColor: .windowBackgroundColor)).frame(width: 30)
                    .overlay(alignment: .top) {
                        VStack(spacing: 5) { ForEach(0..<3, id: \.self) { i in Circle().fill(i == 0 ? theme.tint : theme.secondary).frame(width: 8, height: 8) } }.padding(.top, 10)
                    }
                VStack(alignment: .leading, spacing: 5) {
                    Text("Project").font(theme.font(11, weight: .bold)).foregroundStyle(theme.text)
                    Capsule().fill(theme.text).frame(width: 76, height: 4)
                    Capsule().fill(theme.secondary).frame(width: 54, height: 4)
                    Capsule().fill(theme.tint).frame(width: 30, height: 4)
                }
                .padding(8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(theme.background)
            }
            .frame(height: 66)
            .environment(\.colorScheme, theme.isDark ?? Theme.macIsDark ? .dark : .light)
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.2), lineWidth: isSelected ? 3 : 1))
            Text(theme.name).font(.callout).fontWeight(isSelected ? .semibold : .regular).lineLimit(1).truncationMode(.middle)
        }
        .contentShape(Rectangle())
    }
}
