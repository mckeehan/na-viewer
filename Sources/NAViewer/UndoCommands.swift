import AppKit
import SwiftUI

/// Undo and Redo in the Edit menu. While text is being edited they undo typing first, as in any app, and otherwise changes to the todo files.
struct UndoCommands: Commands {
    let library: Library
    let typing: Typing

    var body: some Commands {
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") {
                if let text = Typing.manager, text.canUndo { text.undo() } else if Typing.isInMain { Task { await library.undo() } }
            }
            .keyboardShortcut("z").disabled(!typing.canUndo && !(typing.isInMain && library.canUndo))
            Button("Redo") {
                if let text = Typing.manager, text.canRedo { text.redo() } else if Typing.isInMain { Task { await library.redo() } }
            }
            .keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!typing.canRedo && !(typing.isInMain && library.canRedo))
        }
    }
}

/// Whether there is typing to undo, which SwiftUI has no way to observe.
@MainActor @Observable
final class Typing {
    private(set) var canUndo = false
    private(set) var canRedo = false
    /// Whether the main window has the keyboard, rather than Settings, a sheet or the capture panel.
    private(set) var isInMain = false
    @ObservationIgnored private var isWaiting = false

    static var isInMain: Bool { NSApp.keyWindow?.identifier?.rawValue == "main" }
    static var manager: UndoManager? {
        guard let text = NSApp.keyWindow?.firstResponder as? NSTextView, text.isEditable else { return nil }
        return text.undoManager
    }

    init() {
        // Not the undo manager's checkpoint, which is sent for merely asking what it can do.
        let names: [Notification.Name] = [.NSUndoManagerDidCloseUndoGroup, .NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange,
                                          NSText.didBeginEditingNotification, NSText.didChangeNotification, NSText.didEndEditingNotification,
                                          NSTextView.didChangeSelectionNotification, NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification]
        for name in names {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        }
        // SwiftUI brings a menu up to date only when it is opened, so its keys would go by how things were then.
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers?.lowercased() == "z" { MainActor.assumeIsolated { Self.refreshMenu() } }
            return event
        }
    }

    private static func refreshMenu() {
        for menu in (NSApp.mainMenu?.items ?? []).compactMap(\.submenu) where menu.items.contains(where: { $0.keyEquivalent.lowercased() == "z" }) {
            menu.delegate?.menuNeedsUpdate?(menu)
        }
    }

    /// Looks once things have settled: these come before the change they are about is complete.
    private func look() {
        guard !isWaiting else { return }
        isWaiting = true
        DispatchQueue.main.async { [self] in
            isWaiting = false
            let manager = Self.manager, undo = manager?.canUndo ?? false, redo = manager?.canRedo ?? false, main = Self.isInMain
            if canUndo != undo { canUndo = undo }
            if canRedo != redo { canRedo = redo }
            if isInMain != main { isInMain = main }
        }
    }
}
