import AppKit
import SwiftUI

/// Opens the main window where it was when the app was quit. SwiftUI keeps the place, but on another screen than the main one it uses only the size.
struct WindowPlace: NSViewRepresentable {
    /// As SwiftUI saved it. Read at launch, before it is overwritten with where the window is first put.
    @MainActor static var saved: String?

    @MainActor static func read() { saved = UserDefaults.standard.string(forKey: "NSWindow Frame main") }

    final class Finder: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            // SwiftUI places the window once its content is there.
            DispatchQueue.main.async { [weak self] in self?.window.map(WindowPlace.restore) }
        }
    }

    func makeNSView(context: Context) -> NSView { Finder() }
    func updateNSView(_ view: NSView, context: Context) {}

    @MainActor private static func restore(_ window: NSWindow) {
        guard let text = saved else { return }
        saved = nil
        let parts = text.split(separator: " ").compactMap { Double($0) }
        guard parts.count >= 4 else { return }
        let frame = NSRect(x: parts[0], y: parts[1], width: parts[2], height: parts[3])
        // Its title bar has to be within reach, as the screen may be gone or arranged differently.
        let bar = NSRect(x: frame.minX, y: frame.maxY - 28, width: frame.width, height: 28)
        guard NSScreen.screens.contains(where: { $0.frame.intersection(bar).width >= 100 && $0.frame.intersection(bar).height >= 20 }) else { return }
        window.setFrame(frame, display: true)
    }
}
