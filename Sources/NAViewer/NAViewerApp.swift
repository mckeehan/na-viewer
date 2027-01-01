import SwiftUI

@main
struct NAViewerApp: App {
    @NSApplicationDelegateAdaptor private var delegate: Delegate
    @State private var library: Library
    @State private var themes = ThemeStore()
    @State private var sidebar: SidebarStore
    @State private var server: WebServer
    @State private var capture: Capture
    @State private var reminders = Reminders()
    @State private var calendars: Calendars
    @State private var typing = Typing()
    @AppStorage(TextSize.setting) private var fontSize = TextSize.usual

    init() {
        WindowPlace.read()
        let library = Library(), sidebar = SidebarStore(), calendars = Calendars()
        _library = State(initialValue: library)
        _sidebar = State(initialValue: sidebar)
        _calendars = State(initialValue: calendars)
        _capture = State(initialValue: Capture(library: library))
        // Not in a view, so that it runs without a window.
        _server = State(initialValue: WebServer(library: library, sidebar: sidebar, calendars: calendars))
    }

    final class Delegate: NSObject, NSApplicationDelegate {
        /// Paired devices and the capture shortcut need it running after its window is closed.
        func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !UserDefaults.standard.bool(forKey: WebServer.setting) && Hotkey.saved == nil }

        /// SwiftUI doesn't bring a closed window back by itself when the Dock icon is clicked.
        func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
            if !hasVisibleWindows { sender.windows.first { $0.identifier?.rawValue == "main" }?.makeKeyAndOrderFront(nil) }
            return true
        }
    }

    var body: some Scene {
        Window("NA Viewer", id: "main") {
            ContentView(library: library, sidebar: sidebar, reminders: reminders, calendars: calendars)
                .themed(themes.current)
                .textScaled(TextSize.scale(fontSize))
                .frame(minWidth: 860 * TextSize.panels(TextSize.scale(fontSize)), minHeight: 400)
                .background(WindowPlace())
        }
        .defaultSize(width: 1280, height: 760)
        .commands {
            FileCommands(library: library)
            UndoCommands(library: library, typing: typing)
            CommandGroup(after: .toolbar) {
                Button("Bigger Text") { fontSize = min(fontSize + 1, TextSize.range.upperBound) }.keyboardShortcut("+")
                Button("Smaller Text") { fontSize = max(fontSize - 1, TextSize.range.lowerBound) }.keyboardShortcut("-")
                Button("Actual Size") { fontSize = TextSize.usual }.keyboardShortcut("0")
                Divider()
                Toggle("Show Archive", isOn: Binding(get: { library.showsArchive }, set: { library.showsArchive = $0 }))
                Divider()
            }
            ItemCommands()
        }
        Settings { SettingsView(themes: themes, sidebar: sidebar, library: library, reminders: reminders, calendars: calendars, server: server, capture: capture) }
    }
}
