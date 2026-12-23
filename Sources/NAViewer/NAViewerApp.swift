import SwiftUI

@main
struct NAViewerApp: App {
    @State private var library = Library()
    @AppStorage("fontSize") private var fontSize = 14.0

    var body: some Scene {
        Window("NA Viewer", id: "main") {
            ContentView(library: library)
                .frame(minWidth: 760, minHeight: 400)
        }
        .defaultSize(width: 1160, height: 760)
        .commands {
            CommandGroup(after: .toolbar) {
                Button("Bigger Text") { fontSize = min(fontSize + 1, 28) }.keyboardShortcut("+")
                Button("Smaller Text") { fontSize = max(fontSize - 1, 9) }.keyboardShortcut("-")
                Button("Actual Size") { fontSize = 14 }.keyboardShortcut("0")
                Divider()
            }
        }
    }
}
