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
            Button("Create a Todo File…", action: create).buttonStyle(.borderedProminent)
        }
    }

    private func create() {
        let config = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Preferences/na/na.rc")
        let ext = NewFile.fileExtension(config: try? String(contentsOf: config, encoding: .utf8))
        let panel = NSSavePanel()
        panel.title = "Create a Todo File"
        panel.prompt = "Create"
        panel.message = "Choose a name and a folder for your todo file."
        panel.nameFieldStringValue = "Todo." + ext
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser
        // Finder's tags, easily taken for those of an action.
        panel.showsTagField = false
        let finish = { (response: NSApplication.ModalResponse) in
            guard response == .OK, let chosen = panel.url else { return }
            do {
                try NewFile.create(at: chosen.deletingLastPathComponent().appending(path: NewFile.named(chosen.lastPathComponent, ext)), registry: Library.registry)
                library.refresh()
            } catch { library.error = error.localizedDescription }
        }
        // On its own the panel can open on another screen than the window.
        if let window = NSApp.mainWindow ?? NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) { panel.beginSheetModal(for: window, completionHandler: finish) } else { finish(panel.runModal()) }
    }
}
