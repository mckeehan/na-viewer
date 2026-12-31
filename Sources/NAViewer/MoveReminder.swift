import SwiftUI
import TaskPaperKit

extension AppleReminders {
    func canChange(_ reminder: AppleReminder) -> Bool { all.first { $0.id == reminder.listID }?.isWritable == true }
}

extension AppleReminder {
    /// The action it becomes, with what the user made of its title. Tags typed there win over its own date and priority.
    func action(_ title: String) -> String {
        let typed = Set(Outline("- " + title).items.first?.tags.map(\.name) ?? [])
        var text = title
        if let due, !typed.contains("due") { text += " " + TagInput.text("due", due.text) }
        if let naPriority, !typed.contains("priority") { text += " " + TagInput.text("priority", naPriority) }
        return text
    }

    /// In na 5 is the highest. In Reminders it is 1.
    var naPriority: String? {
        switch priority {
        case 1...4: "5"
        case 5: "3"
        case 6...9: "1"
        default: nil
        }
    }

    /// Its note, and the address if that isn't in it.
    var fullNote: String {
        guard let url, !note.contains(url.absoluteString) else { return note }
        return note.isEmpty ? url.absoluteString : note + "\n" + url.absoluteString
    }
}

extension Library {
    /// Makes a reminder an action, and ticks it off in Reminders. Undo reverses both.
    /// - Parameter project: As na writes it, such as `Home:Garden`. Empty for the Inbox.
    func move(_ reminder: AppleReminder, as title: String, to url: URL, project: String) async throws {
        try await whenFree()
        await reminders.settle()
        guard reminders.open.contains(reminder) else { throw EditError("“\(reminder.title)” has changed in Reminders since. Close this and try again.") }
        guard let file = files.first(where: { $0.url == url }) else { throw EditError("That todo file is no longer there.") }
        let target = file.outline.projects.first { file.outline.naPath(of: $0.id) == project && !file.outline.isRecord($0.id) }
        guard target != nil || project.isEmpty else { throw EditError("The project \(project) is no longer there.") }
        guard !title.allSatisfy(\.isWhitespace) else { throw EditError("Type something to add.") }
        let edit = Edit.add(reminder.action(title), project: target, at: .start, note: reminder.fullNote)
        try await make([(edit, url)], summary: "Moved “\(reminder.title)” from Reminders to \(target?.title ?? file.name)") { .ticked(try self.reminders.tick(reminder.id)) }
    }
}

/// Asks where a reminder goes, and lets its words be changed on the way.
struct MoveReminderSheet: View {
    let library: Library
    let reminder: AppleReminder
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var fileID: URL?
    @State private var project = ""
    @State private var problem: String?
    @State private var isMoving = false

    init(library: Library, reminder: AppleReminder) {
        (self.library, self.reminder) = (library, reminder)
        _title = State(initialValue: reminder.title)
    }

    private var file: TodoFile? { library.files.first { $0.url == fileID } ?? Capture.file(in: library) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Move to na").textFont(.headline)
            Form {
                TextField("Action", text: $title, prompt: Text("What to do, with any @tags"))
                if library.files.count > 1 {
                    Picker("File", selection: Binding(get: { file?.url }, set: { fileID = $0; project = "" })) {
                        ForEach(library.files) { Text($0.name).tag(Optional($0.url)) }
                    }
                }
                Picker("Project", selection: $project) {
                    Text("Inbox").tag("")
                    if let outline = file?.outline {
                        ForEach(outline.projects.filter { $0.id != outline.inbox?.id && outline.isLive($0.id) && !outline.isRecord($0.id) }) { p in
                            Text(outline.naPath(of: p.id).replacingOccurrences(of: ":", with: " › ")).tag(outline.naPath(of: p.id))
                        }
                    }
                }
            }
            Text(explanation).textFont(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let problem { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).textFont(.callout).fixedSize(horizontal: false, vertical: true) }
            SheetButtons(title: "Move", isReady: !isMoving && file != nil && !title.allSatisfy(\.isWhitespace)) { dismiss() } done: { move() }
        }
        .padding(20)
        .frame(width: 440)
        .onChange(of: title) { problem = nil }
    }

    private var explanation: String {
        let along = [reminder.due.map { "due date (\($0.relative(to: library.now)))" }, reminder.naPriority.map { _ in "priority" }, reminder.fullNote.isEmpty ? nil : "note"].compactMap { $0 }
        let first = along.isEmpty ? "" : "Its \(along.formatted()) \(along.count == 1 ? "goes" : "go") along. "
        return first + (reminder.repeats == nil ? "The reminder is then ticked off in Reminders." : "It repeats, so only this one moves. The next one stays in Reminders.")
    }

    private func move() {
        guard let file, !isMoving else { return }
        isMoving = true
        Task {
            defer { isMoving = false }
            do {
                try await library.move(reminder, as: title, to: file.url, project: project)
                dismiss()
            } catch { problem = error.localizedDescription }
        }
    }
}
