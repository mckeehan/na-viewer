import AppKit
import Carbon.HIToolbox

/// Keys that work in every app. macOS needs no permission for these.
struct Hotkey: Codable, Equatable {
    let code: UInt32
    /// Carbon's flags.
    let modifiers: UInt32
    /// The key as the keyboard had it when it was chosen.
    let name: String

    static let setting = "captureHotkey"
    static var saved: Hotkey? {
        get { UserDefaults.standard.data(forKey: setting).flatMap { try? JSONDecoder().decode(Hotkey.self, from: $0) } }
        set { UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: setting) }
    }

    /// Nil when it has none of ⌃, ⌥ and ⌘, as those keys are for typing.
    init?(_ event: NSEvent) {
        let flags = event.modifierFlags
        guard !flags.isDisjoint(with: [.control, .option, .command]) else { return nil }
        code = UInt32(event.keyCode)
        modifiers = [(.control, controlKey), (.option, optionKey), (.shift, shiftKey), (.command, cmdKey)]
            .reduce(0) { (sum, pair: (NSEvent.ModifierFlags, Int)) in flags.contains(pair.0) ? sum | UInt32(pair.1) : sum }
        name = Self.names[Int(event.keyCode)] ?? event.characters(byApplyingModifiers: [])?.uppercased() ?? "Key \(event.keyCode)"
    }

    var title: String {
        [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")].filter { modifiers & UInt32($0.0) != 0 }.map(\.1).joined() + name
    }

    private static let names: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌤", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Escape: "⎋",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10",
        kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
    ]
}

/// Listens for one hotkey at a time.
@MainActor
final class HotkeyListener {
    private var registered: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let run: () -> Void

    init(run: @escaping () -> Void) {
        self.run = run
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetEventDispatcherTarget(), { _, _, me in
            guard let me else { return OSStatus(eventNotHandledErr) }
            MainActor.assumeIsolated { Unmanaged<HotkeyListener>.fromOpaque(me).takeUnretainedValue().run() }
            return noErr
        }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    /// Listens for this one from now on, or for none. Returns whether macOS allows it.
    func listen(for hotkey: Hotkey?) -> Bool {
        if let registered { UnregisterEventHotKey(registered) }
        registered = nil
        guard let hotkey else { return true }
        // "NAVc"
        let id = EventHotKeyID(signature: 0x4E41_5663, id: 1)
        return RegisterEventHotKey(hotkey.code, hotkey.modifiers, id, GetEventDispatcherTarget(), 0, &registered) == noErr
    }
}
