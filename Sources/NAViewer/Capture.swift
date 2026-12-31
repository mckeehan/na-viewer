import NAWeb
import SwiftUI
import TaskPaperKit

/// Adds an action from anywhere: a hotkey opens a small window over whatever app is in use.
@MainActor @Observable
final class Capture {
    static let fileSetting = "captureFile"

    /// Where captured actions go: the file chosen in Settings, or the first.
    static func file(in library: Library) -> TodoFile? {
        let chosen = UserDefaults.standard.string(forKey: fileSetting)
        return library.files.first { $0.url.path == chosen } ?? library.files.first
    }

    var hotkey: Hotkey? = Hotkey.saved {
        didSet {
            Hotkey.saved = hotkey
            listen()
        }
    }
    /// While a new one is being typed, the old one must not open the window.
    var isRecording = false { didSet { listen() } }
    private(set) var isRefused = false

    @ObservationIgnored private let library: Library
    @ObservationIgnored private var listener: HotkeyListener?
    @ObservationIgnored private var panel: Panel?

    init(library: Library) {
        self.library = library
        listener = HotkeyListener { [weak self] in self?.toggle() }
        listen()
    }

    private func listen() {
        let isAllowed = listener?.listen(for: isRecording ? nil : hotkey) ?? true
        if !isRecording { isRefused = !isAllowed }
    }

    /// Takes the keyboard without bringing the rest of NA Viewer forward, so that closing it returns to the app in use.
    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { true }
        override func cancelOperation(_ sender: Any?) { orderOut(nil) }
    }

    /// What was typed stays when the window is closed without adding it.
    private func toggle() {
        if let panel, panel.isKeyWindow { return panel.orderOut(nil) }
        library.refresh()
        let panel = panel ?? make()
        if !panel.isVisible, let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main {
            let area = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: area.midX - panel.frame.width / 2, y: area.minY + area.height * 0.72 - panel.frame.height / 2))
        }
        panel.makeKeyAndOrderFront(nil)
    }

    private func make() -> Panel {
        let new = Panel(contentRect: NSRect(x: 0, y: 0, width: 560, height: 170), styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel], backing: .buffered, defer: false)
        new.title = "New Action"
        new.titleVisibility = .hidden
        new.titlebarAppearsTransparent = true
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { new.standardWindowButton(button)?.isHidden = true }
        new.isMovableByWindowBackground = true
        new.level = .floating
        new.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        new.hidesOnDeactivate = false
        new.isReleasedWhenClosed = false
        let content = NSHostingView(rootView: CaptureView(library: library) { [weak new] in new?.orderOut(nil) })
        // The hidden title bar takes no room.
        content.safeAreaRegions = []
        new.contentView = content
        panel = new
        return new
    }
}

private struct CaptureView: View {
    let library: Library
    let close: () -> Void
    @State private var text = ""
    @State private var target: AddTarget?
    /// As na writes it, such as `Home:Garden`. Empty for the Inbox.
    @State private var project = ""
    @State private var due = ""
    @State private var isToday = false
    @State private var isFlagged = false
    @State private var problem: String?
    @State private var isAdding = false
    @FocusState private var isTyping: Bool

    private var lists: [Source] { library.reminders.writable }
    /// The list of Reminders chosen, if it isn't a file.
    private var list: String? { if case .list(let id) = target, lists.contains(where: { $0.id == id }) { id } else { nil } }
    private var file: TodoFile? { library.files.first { .file($0.url) == target } ?? Capture.file(in: library) }
    private var projects: [String] {
        guard let outline = file?.outline else { return [] }
        return outline.projects.filter { $0.id != outline.inbox?.id && outline.isLive($0.id) && !outline.isRecord($0.id) }.map { outline.naPath(of: $0.id) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField(list == nil ? "New action, with any @tags" : "New reminder", text: $text).textFieldStyle(.plain).font(.title2).focused($isTyping)
            Divider()
            HStack {
                Picker("Add to", selection: Binding(get: { list.map(AddTarget.list) ?? file.map { .file($0.url) } }, set: { target = $0; project = ""; problem = nil })) {
                    AddTargets(files: library.files, lists: lists)
                }
                if list == nil {
                    Picker("Project", selection: $project) {
                        Text("Inbox").tag("")
                        ForEach(projects, id: \.self) { Text($0.replacingOccurrences(of: ":", with: " › ")).tag($0) }
                    }
                }
            }
            .labelsHidden()
            HStack {
                TextField("Due", text: $due, prompt: Text("Due: tomorrow, fri, next week…")).textFieldStyle(.roundedBorder).frame(width: 200)
                if list == nil {
                    Toggle("Today", isOn: $isToday)
                    Toggle("Flagged", isOn: $isFlagged)
                }
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Add", action: add).keyboardShortcut(.defaultAction).disabled(isAdding || text.allSatisfy(\.isWhitespace) || (file == nil && list == nil))
            }
            .toggleStyle(.button)
            if let problem { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
        }
        .padding(18)
        .frame(width: 560)
        .fixedSize(horizontal: false, vertical: true)
        .ignoresSafeArea()
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { if ($0.object as? NSWindow)?.title == "New Action" { isTyping = true } }
        .onChange(of: text) { problem = nil }
        .onChange(of: due) { problem = nil }
    }

    private func add() {
        if let list {
            do {
                try library.add(AppleReminders.Fields(title: text, typedDue: due, list: list))
                finish()
            } catch { problem = error.localizedDescription }
            return
        }
        guard let file, !isAdding else { return }
        let addition = WebAddition(file: file.url.path, text: text, project: projects.contains(project) ? project : nil, due: due, isToday: isToday, isFlagged: isFlagged)
        isAdding = true
        Task {
            defer { isAdding = false }
            do {
                try await library.whenFree()
                _ = try await library.make(try addition.edit(in: (library.files.first { $0.url == file.url } ?? file).outline, at: .start), on: file.url)
                finish()
            } catch { problem = error.localizedDescription }
        }
    }

    private func finish() {
        (text, due, isToday, isFlagged, target, project, problem) = ("", "", false, false, nil, "", nil)
        close()
    }
}

struct CaptureSettings: View {
    let capture: Capture
    let library: Library
    @AppStorage(Capture.fileSetting) private var file = ""

    var body: some View {
        Form {
            Section {
                Picker("Captured actions go to", selection: Binding(get: { Capture.file(in: library)?.url.path ?? "" }, set: { file = $0 })) {
                    ForEach(library.files) { Text($0.name).tag($0.url.path) }
                }
                .id(file)
            } footer: { note("They go to the file’s Inbox, both from here and from a Shortcut on your phone. Set the Shortcut up in the phone app, under More.") }
            Section {
                LabeledContent("Shortcut in any app") { HotkeyField(capture: capture) }
                if capture.isRefused { Label("Another app is using this shortcut. Choose a different one.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
            } footer: { note("Opens a small window to add an action, whatever app you are in. NA Viewer has to be running; with a shortcut set, it keeps running when you close its window.") }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func note(_ text: String) -> some View {
        Text(text).foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A button that takes the next keys pressed as the hotkey. Escape leaves it as it was.
private struct HotkeyField: View {
    let capture: Capture
    @State private var monitor: Any?

    var body: some View {
        HStack {
            Button(capture.isRecording ? "Press the keys…" : capture.hotkey?.title ?? "Choose…") { capture.isRecording ? stop() : start() }
                .help("Click, then press keys that include ⌃, ⌥ or ⌘")
            if capture.hotkey != nil, !capture.isRecording { Button("Clear") { capture.hotkey = nil } }
        }
        .onDisappear(perform: stop)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }
    }

    private func start() {
        capture.isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53, event.modifierFlags.isDisjoint(with: [.control, .option, .command]) { stop() }
            else if let hotkey = Hotkey(event) { stop(); capture.hotkey = hotkey }
            else { NSSound.beep() }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if capture.isRecording { capture.isRecording = false }
    }
}
