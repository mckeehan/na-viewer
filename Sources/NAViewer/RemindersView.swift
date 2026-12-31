import SwiftUI
import TaskPaperKit

/// The Reminders screen: everything still to be done in the lists shown, by list.
struct RemindersView: View {
    let library: Library
    @AppStorage(TextSize.setting) private var chosenSize = TextSize.usual
    @Environment(\.theme) private var theme

    static let id = "apple-reminders"
    private var fontSize: Double { chosenSize * theme.scale }
    private func foldKey(_ id: String) -> String { "reminders\n" + id }

    var body: some View {
        let reminders = library.reminders, open = AppleReminder.sorted(reminders.open)
        let lists = reminders.all.compactMap { list in
            let found = open.filter { $0.listID == list.id }
            return found.isEmpty ? nil : (list: list, reminders: found)
        }
        VStack(spacing: 0) {
            HStack {
                let due = open.count { $0.isDue(library.now) }
                Text("\(open.count) open" + (due > 0 ? " · \(due) due" : "")).foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                Button("Open Reminders", systemImage: "arrow.up.forward.app", action: AppleReminders.openApp).help("Open Apple’s Reminders app")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            Divider()
            if reminders.isDenied {
                RemindersDenied().padding(12)
                Spacer()
            } else if lists.isEmpty {
                Group {
                    if reminders.isLoaded {
                        ContentUnavailableView("No Reminders", systemImage: "checkmark.circle", description: Text("Nothing is left to do in the lists you show here."))
                    } else { ProgressView() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(lists, id: \.list.id) { list, found in
                            heading(list, found.count)
                            if !library.collapsed.contains(foldKey(list.id)) {
                                ForEach(found) { ReminderRow(library: library, reminder: $0, fontSize: fontSize, place: .list) }
                            }
                        }
                    }
                    .padding(12)
                }
            }
            ChangeBar(library: library)
        }
        .background(theme.background)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func heading(_ list: Source, _ count: Int) -> some View {
        let key = foldKey(list.id), isFolded = library.collapsed.contains(key)
        return Button { if library.collapsed.remove(key) == nil { library.collapsed.insert(key) } } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right").font(.system(size: fontSize * 0.65, weight: .semibold)).foregroundStyle(.secondary).rotationEffect(.degrees(isFolded ? 0 : 90)).frame(width: 12)
                Circle().fill(list.color).frame(width: fontSize * 0.7, height: fontSize * 0.7)
                Text(list.title).fontWeight(.semibold)
                if isFolded { HiddenCount(count: count) }
                Spacer(minLength: 0)
            }
            .font(.system(size: fontSize))
            .lineLimit(1)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .headingBand()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, 10).padding(.bottom, 4)
        .accessibilityLabel(list.title)
        .accessibilityValue(isFolded ? "Collapsed" : "Expanded")
        .accessibilityAddTraits(.isHeader)
        .help(isFolded ? "Show \(list.title)" : "Hide \(list.title)")
    }
}

/// A reminder, laid out like an action.
struct ReminderRow: View {
    enum Place { case list, agenda(time: Date?) }

    let library: Library
    let reminder: AppleReminder
    let fontSize: Double
    let place: Place
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Checkbox(state: .open, size: fontSize * 15 / 14, highlight: urgency) { library.tick(reminder) }
                .frame(width: max(24, fontSize * 1.7))
            VStack(alignment: .leading, spacing: 4) {
                (Text(marks).foregroundStyle(.orange) + Text(reminder.title)).fixedSize(horizontal: false, vertical: true)
                if !reminder.note.isEmpty, case .list = place {
                    Text(ItemText.linked(reminder.note)).font(.system(size: fontSize * 0.85)).foregroundStyle(.secondary).lineLimit(2)
                }
                if let summary { summary.font(.system(size: fontSize * 0.85)).lineLimit(1) }
            }
            Spacer(minLength: 8)
            if let rule = reminder.repeats { Image(systemName: "repeat").font(.system(size: fontSize * 0.85)).foregroundStyle(.secondary).help(rule).accessibilityLabel("Repeats: \(rule)") }
        }
        .font(theme.font(fontSize))
        .tint(theme.linkColor)
        .padding(.vertical, 6)
        .padding(.trailing, 6)
        .background(isSelected ? theme.selection : .clear, in: RoundedRectangle(cornerRadius: 6))
        .padding(.leading, 8)
        .contentShape(Rectangle())
        .onTapGesture { select() }
        .contextMenu {
            Button("Show Details", action: select)
            Button("Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(reminder.title, forType: .string)
            }
            Button("Open Reminders", action: AppleReminders.openApp)
            Divider()
            Button("Move to na…") { library.reminders.moving = reminder }.disabled(!library.reminders.canChange(reminder))
            Button("Delete…") { library.reminders.deleting = reminder }
        }
        .accessibilityAction(named: "Show Details", select)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .disabled(library.isBusy)
    }

    private var isSelected: Bool { library.reminders.chosen?.id == reminder.id }
    private func select() { library.reminders.selected = reminder.id }

    /// As in the Reminders app.
    private var marks: String {
        switch reminder.priority {
        case 1...4: "!!! "
        case 5: "!! "
        case 6...9: "! "
        default: ""
        }
    }

    private var isLate: Bool { reminder.due?.isPast(library.now) == true }
    private var urgency: Color? { isLate ? .red : reminder.isDue(library.now) ? .orange : nil }

    private var summary: Text? {
        let style = isLate ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary)
        switch place {
        case .list: return reminder.due.map { Text($0.relative(to: library.now)).foregroundStyle(style) }
        case .agenda(let time):
            let when = time?.formatted(date: .omitted, time: .shortened)
            let isEarlier = reminder.due.map { $0.date < Calendar.current.startOfDay(for: library.now) } ?? false
            let words = isLate ? (when.map { "\($0) · Overdue" } ?? "Overdue" + (isEarlier ? reminder.due.map { " · " + $0.relative(to: library.now) } ?? "" : "")) : when ?? "Due"
            return Text(words).foregroundStyle(style) + Text(" · ").foregroundStyle(.secondary) + Text(reminder.list).foregroundStyle(EventColor(color: reminder.color))
        }
    }
}

extension AppleReminder {
    /// Whether it is due today or overdue.
    func isDue(_ now: Date) -> Bool { due.map { $0.date < now || Calendar.current.isDate($0.date, inSameDayAs: now) } ?? false }
}

struct RemindersDenied: View {
    var body: some View {
        HStack {
            Label("macOS isn’t letting NA Viewer use your reminders.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Spacer()
            Button("Open System Settings", action: AppleReminders.openSystemSettings)
        }
    }
}

/// Reads the reminders while the setting is on, and looks after the one selected.
struct ShowsReminders: ViewModifier {
    let library: Library
    /// The view on screen.
    let view: String
    /// The actions selected. Only one of the two has details at a time.
    @Binding var selection: [Selection]
    @AppStorage(AppleReminders.setting) private var isOn = false
    private var reminders: AppleReminders { library.reminders }

    func body(content: Content) -> some View {
        content
            .onChange(of: view) { reminders.selected = nil }
            .onChange(of: reminders.selected) { _, new in if new != nil { selection = [] } }
            .onChange(of: selection.isEmpty) { _, isEmpty in if !isEmpty { reminders.selected = nil } }
            .alert(reminders.deleting.map { "Delete “\($0.title)”?" } ?? "", isPresented: Binding(get: { reminders.deleting != nil }, set: { if !$0 { reminders.deleting = nil } }),
                   presenting: reminders.deleting) { reminder in
                Button("Delete", role: .destructive) { library.delete(reminder) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in Text("It is deleted from Reminders on all your devices. Undo brings it back, but without any tags, subtasks or images it has there.") }
            .sheet(item: Binding(get: { reminders.moving }, set: { reminders.moving = $0 })) { MoveReminderSheet(library: library, reminder: $0) }
            .task(id: isOn) { await reminders.show(isOn) }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                // They may have been allowed in System Settings meanwhile.
                if reminders.isDenied { Task { await reminders.show(isOn) } }
            }
    }
}
