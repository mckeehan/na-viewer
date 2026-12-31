import SwiftUI
import TaskPaperKit

/// The details of the reminder selected, at the right of the window like those of an action. Nothing when none is.
struct ReminderPanel: View {
    let library: Library
    @Binding var width: Double

    var body: some View {
        if let reminder = library.reminders.chosen {
            ColumnDivider(width: $width, range: 250...460, resizesRight: true)
            ReminderDetails(library: library, reminder: reminder).id(reminder.id).panelWidth(width)
        }
    }
}

private struct ReminderDetails: View {
    let library: Library
    let reminder: AppleReminder

    private static let priorities = [(0, "None"), (1, "High"), (5, "Medium"), (9, "Low")]
    /// Apps can use any number from 1 to 9. Reminders has three.
    private var priority: Int { reminder.priority == 0 ? 0 : reminder.priority < 5 ? 1 : reminder.priority == 5 ? 5 : 9 }

    var body: some View {
        let list = library.reminders.all.first { $0.id == reminder.listID }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Apple Reminders").textFont(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Close Details", systemImage: "xmark") { library.reminders.selected = nil }
                        .labelStyle(.iconOnly).buttonStyle(.borderless).keyboardShortcut(.cancelAction).help("Close details (Esc)")
                }
                Group {
                    CommitField(value: reminder.title, prompt: "Title", isTitle: true) { text in edit("Renamed") { $0.title = text } }
                    Divider()
                    DateRow(label: "Due", tag: "due", text: reminder.due?.text, clearHelp: "Remove the date", error: { library.error = $0 }) { value in
                        edit(value == nil ? "Removed the date of" : "Changed the date of") { $0.due = value.flatMap { TagDate($0) } }
                    }
                    if let rule = reminder.repeats {
                        LabeledContent("Repeats", value: rule).foregroundStyle(.secondary).help("Change how it repeats in Reminders")
                    }
                    Divider()
                    HStack(spacing: 8) {
                        Text("Priority").textFont(.headline)
                        Spacer()
                        ScaledPicker(title: "Priority", selection: Binding(get: { priority }, set: { p in edit("Changed the priority of") { $0.priority = p } }),
                                     current: Self.priorities.first { $0.0 == priority }?.1 ?? "None", fills: false) {
                            ForEach(Self.priorities, id: \.0) { Text($0.1).tag($0.0) }
                        }
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("List").textFont(.headline)
                        ScaledPicker(title: "List", selection: Binding(get: { reminder.listID }, set: { id in edit("Moved") { $0.list = id } }), current: reminder.list) {
                            // Reminders can't move one to another account.
                            ForEach(library.reminders.all.filter { $0.id == reminder.listID || ($0.isWritable && $0.account == list?.account) }) { Text($0.title).tag($0.id) }
                        }
                    }
                    Divider()
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Note").textFont(.headline)
                        CommitEditor(value: reminder.note) { text in edit("Changed the note on") { $0.note = text } }
                        LinkList(text: reminder.title + "\n" + reminder.note)
                    }
                    Divider()
                    Button("Move to na…") { library.reminders.moving = reminder }.help("Make it an action in a todo file, and tick it off in Reminders").smallControl()
                    HStack {
                        Button("Open Reminders", action: AppleReminders.openApp).help("For its tags, subtasks, images and how it repeats")
                        Spacer()
                        Button("Delete…", role: .destructive) { library.reminders.deleting = reminder }
                    }
                    .smallControl()
                }
                .disabled(list?.isWritable == false)
                if list?.isWritable == false { Text("This list can’t be changed.").textFont(.callout).foregroundStyle(.secondary) }
            }
            .padding(14)
        }
        .frame(maxHeight: .infinity)
        .background(SidebarBackground())
    }

    private func edit(_ summary: String, _ change: @escaping (inout AppleReminders.Fields) -> Void) { library.edit(reminder, summary, change) }
}

/// Where something new can go: a todo file, or a list in Reminders.
enum AddTarget: Hashable { case file(URL), list(String) }

/// The files and, when there are any, the lists of Reminders, for a picker.
struct AddTargets: View {
    let files: [TodoFile]
    let lists: [Source]

    var body: some View {
        if lists.isEmpty {
            ForEach(files) { Text($0.name).tag(Optional(AddTarget.file($0.url))) }
        } else {
            Section("Todo Files") { ForEach(files) { Text($0.name).tag(Optional(AddTarget.file($0.url))) } }
            Section("Apple Reminders") { ForEach(lists) { Text($0.title).tag(Optional(AddTarget.list($0.id))) } }
        }
    }
}

extension AppleReminders.Fields {
    /// A new one, with a date typed in words.
    init(title: String, typedDue: String, list: String) throws {
        let typed = typedDue.trimmingCharacters(in: .whitespaces), due = TagDate.upcoming(typed)
        guard typed.isEmpty || due != nil else { throw EditError("“\(typed)” isn’t a date. Try 2026-12-30, tomorrow, or friday 17:00.") }
        self.init(title: title, due: typed.isEmpty ? nil : due, list: list)
    }
}
