import SwiftUI
import TaskPaperKit
import UserNotifications

/// Keeps the Mac's scheduled notifications in step with the due dates in the todo files.
/// macOS delivers them even while the app is closed, as things stood when it was last open.
@MainActor @Observable
final class Reminders: NSObject, UNUserNotificationCenterDelegate {
    static let setting = "reminders"
    static let dayTime = "reminderTime"
    static let usualDayTime = 9 * 60
    /// macOS keeps only the soonest 64.
    private static let limit = 60

    private(set) var isDenied = false
    /// The notification just clicked, until the window shows what it is about.
    var opened: [String: String]?
    /// Set again before each run, so only the newest state is scheduled.
    @ObservationIgnored private var running: Task<Void, Never>?

    /// Nil when run outside an app bundle, where asking for the center crashes.
    @ObservationIgnored private let center = Bundle.main.bundleIdentifier == nil ? nil : UNUserNotificationCenter.current()

    override init() {
        super.init()
        center?.delegate = self
    }

    /// Asks for permission the first time.
    func sync(_ files: [TodoFile], isOn: Bool, dayTime: Int) {
        guard let center else { return }
        let previous = running
        running = Task {
            await previous?.value
            guard isOn else {
                isDenied = false
                return center.removeAllPendingNotificationRequests()
            }
            let allowed = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            isDenied = !allowed
            guard allowed else { return }
            let all = Reminder.all(files.map { ($0.url, $0.outline) }, dayTime: dayTime)
            let now = Date()
            let wanted = Dictionary(all.filter { $0.date > now }.prefix(Self.limit).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            let pending = Set(await center.pendingNotificationRequests().map(\.identifier))
            center.removePendingNotificationRequests(withIdentifiers: pending.filter { wanted[$0] == nil })
            for (id, reminder) in wanted where !pending.contains(id) {
                try? await center.add(UNNotificationRequest(identifier: id, content: Self.content(reminder), trigger: UNCalendarNotificationTrigger(
                    dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.date), repeats: false)))
            }
            // Clear the ones already shown for things since finished or put off.
            let due = Set(all.map(\.id))
            center.removeDeliveredNotifications(withIdentifiers: await center.deliveredNotifications().map(\.request.identifier).filter { !due.contains($0) })
        }
    }

    private static func content(_ reminder: Reminder) -> UNNotificationContent {
        let content = UNMutableNotificationContent()
        let names = reminder.entries.map(\.words)
        if let only = reminder.entries.first, names.count == 1 {
            content.title = only.words
            content.body = (reminder.hasTime ? "Due now" : "Due today") + " · " + only.file.deletingPathExtension().lastPathComponent
            content.userInfo = ["file": only.file.path, "text": only.text]
        } else {
            content.title = "\(names.count) things due " + (reminder.hasTime ? "now" : "today")
            content.body = names.joined(separator: "\n")
        }
        content.sound = .default
        return content
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo as? [String: String] ?? [:]
        await MainActor.run { opened = info }
    }

    static func openSystemSettings() {
        let id = Bundle.main.bundleIdentifier ?? ""
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)") { NSWorkspace.shared.open(url) }
    }
}

struct ReminderSettings: View {
    let reminders: Reminders
    @AppStorage(Reminders.setting) private var isOn = false
    @AppStorage(Reminders.dayTime) private var dayTime = Reminders.usualDayTime

    var body: some View {
        Section {
            Toggle("Remind me when something is due", isOn: $isOn)
            if isOn {
                DatePicker("Items due on a day, at", selection: Binding {
                    Calendar.current.date(bySettingHour: dayTime / 60, minute: dayTime % 60, second: 0, of: Date()) ?? Date()
                } set: {
                    let time = Calendar.current.dateComponents([.hour, .minute], from: $0)
                    dayTime = (time.hour ?? 0) * 60 + (time.minute ?? 0)
                }, displayedComponents: .hourAndMinute)
                if reminders.isDenied {
                    HStack {
                        Label("macOS isn’t letting NA Viewer show notifications.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Spacer()
                        Button("Open System Settings", action: Reminders.openSystemSettings)
                    }
                }
            }
        } footer: {
            Text("Items with a time in @due(…) are announced at that time. Reminders arrive even while NA Viewer is closed, but it has to be open to notice changes made to your todo files.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
