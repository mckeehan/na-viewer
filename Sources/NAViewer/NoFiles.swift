import AppKit
import SwiftUI
import TaskPaperKit

/// Stands in for the list while there is no todo file to show, and makes the first one.
struct NoFiles: View {
    let library: Library

    var body: some View {
        ContentUnavailableView {
            Label("No Todo Files", systemImage: "tray")
        } description: {
            Text(library.registryFound ? "None of the files na knows about exist any more."
                 : "Your todos are kept in a plain text file. Create one to get started.")
        } actions: {
            Button("Create a Todo File…", action: library.createFile).buttonStyle(.borderedProminent)
        }
    }
}

/// New Todo File in the File menu.
struct FileCommands: Commands {
    let library: Library

    var body: some Commands {
        CommandGroup(after: .newItem) { Button("New Todo File…", action: library.createFile) }
    }
}

extension Library {
    /// Asks where to put a new todo file, makes it, and shows it.
    func createFile() {
        let window = NSApp.windows.first { $0.identifier?.rawValue == "main" && $0.isVisible }
        guard window?.attachedSheet == nil else { return NSSound.beep() }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let ext = NewFile.fileExtension(config: try? String(contentsOf: home.appending(path: "Library/Preferences/na/na.rc"), encoding: .utf8))
        let usual = "Todo." + ext, isFirst = files.isEmpty
        let panel = NSSavePanel()
        panel.title = "Create a Todo File"
        panel.prompt = "Create"
        panel.message = "Choose a name and a folder for your todo file."
        panel.nameFieldStringValue = FileManager.default.fileExists(atPath: home.appending(path: usual).path) ? "Untitled." + ext : usual
        panel.directoryURL = home
        // Finder's tags, easily taken for those of an action.
        panel.showsTagField = false
        let finish = { (response: NSApplication.ModalResponse) in
            guard response == .OK, let chosen = panel.url else { return }
            let url = chosen.deletingLastPathComponent().appending(path: NewFile.named(chosen.lastPathComponent, ext))
            do {
                try NewFile.create(at: url, registry: Self.registry)
                self.refresh()
                // Having nothing in it, it wouldn't be seen among the others.
                if !isFirst {
                    UserDefaults.standard.set(url.path, forKey: "selectedFile")
                    UserDefaults.standard.set(ContentView.todos, forKey: "selectedView")
                }
            } catch { self.error = error.localizedDescription }
        }
        // On its own the panel can open on another screen than the window.
        if let window { panel.beginSheetModal(for: window, completionHandler: finish) } else { finish(panel.runModal()) }
    }
}
