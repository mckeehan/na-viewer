import AppKit
import TaskPaperKit

/// What the bar at the bottom says about the latest change. It goes away by itself; the change can still be undone from the Edit menu.
struct Notice {
    let change: Library.Change
    /// It was just undone, so the bar offers to redo it.
    var isUndone = false
    /// Seconds it has been on screen.
    var age = 0

    static let setting = "noticeSeconds"
    static let usual = 15
    /// 0 keeps it until it is dismissed.
    static let choices = [5, 10, 15, 30, 60, 0]
    static var seconds: Int { UserDefaults.standard.object(forKey: setting) == nil ? usual : UserDefaults.standard.integer(forKey: setting) }

    static func name(_ seconds: Int) -> String {
        switch seconds {
        case 0: "When dismissed"
        case 60: "After 1 minute"
        default: "After \(seconds) seconds"
        }
    }
}

extension Library {
    var canUndo: Bool { !isBusy && !history.done.isEmpty }
    var canRedo: Bool { !isBusy && !history.undone.isEmpty }

    /// Called every second. Time counts only while the bar can be seen and the pointer isn't on it.
    func ageNotice() {
        guard notice != nil, !holdsNotice, !isBusy, NSApp.windows.contains(where: { $0.identifier?.rawValue == "main" && $0.occlusionState.contains(.visible) }) else { return }
        notice?.age += 1
        if Notice.seconds > 0, let age = notice?.age, age >= Notice.seconds { notice = nil }
    }
}
