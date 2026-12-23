import SwiftUI

@main
struct NAViewerApp: App {
    @State private var library = Library()
    @State private var themes = ThemeStore()
    @State private var sidebar = SidebarStore()
    @State private var reminders = Reminders()
    @State private var calendars = Calendars()
    @AppStorage("fontSize") private var fontSize = 14.0

    var body: some Scene {
        Window("NA Viewer", id: "main") {
            ContentView(library: library, sidebar: sidebar, reminders: reminders, calendars: calendars)
                .themed(themes.current)
                .frame(minWidth: 860, minHeight: 400)
        }
        .defaultSize(width: 1280, height: 760)
        .commands {
            CommandGroup(after: .toolbar) {
                Button("Bigger Text") { fontSize = min(fontSize + 1, 28) }.keyboardShortcut("+")
                Button("Smaller Text") { fontSize = max(fontSize - 1, 9) }.keyboardShortcut("-")
                Button("Actual Size") { fontSize = 14 }.keyboardShortcut("0")
                Divider()
            }
            ItemCommands()
        }
        Settings { SettingsView(themes: themes, sidebar: sidebar, library: library, reminders: reminders, calendars: calendars) }
    }
}
