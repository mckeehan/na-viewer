import SwiftUI
import TaskPaperKit

/// Something that needs a name or a confirmation before it is done.
enum Request {
    /// A new project, inside the one given or at the top level.
    case project(Selection?)
    case subtask(Selection)
    case below(Selection)
    case delete([Selection])
}

/// What the Item menu can ask for, given what is selected.
struct ItemRequests {
    /// Adds an action, or a reminder while those are shown.
    let new: (() -> Void)?
    let addsReminder: Bool
    let project: () -> Void
    let subtask: (() -> Void)?
    let below: (() -> Void)?
    let delete: (() -> Void)?
}

private struct ItemRequestsKey: FocusedValueKey { typealias Value = ItemRequests }

extension FocusedValues {
    var itemRequests: ItemRequests? {
        get { self[ItemRequestsKey.self] }
        set { self[ItemRequestsKey.self] = newValue }
    }
}

/// Answers `library.request` with a sheet, a question, or by just doing it.
struct Requests: ViewModifier {
    let library: Library
    /// Where a new project can go.
    let files: [TodoFile]
    @Binding var selection: [Selection]
    let addsReminder: Bool
    let add: () -> Void

    private struct Deletion { let selections: [Selection], title: String, message: String }

    private var deletion: Deletion? {
        guard case .delete(let selections) = library.request else { return nil }
        let found = library.found(selections)
        let count = found.reduce(0) { $0 + $1.items.count }
        guard let first = found.first?.items.first else { return nil }
        // What goes along with the selected items, without counting any of them.
        let more = found.reduce(0) { sum, found in
            let chosen = Set(found.items.map(\.id))
            return sum + Set(found.items.flatMap { found.file.outline.descendants(of: $0.id) }).subtracting(chosen).filter { found.file.outline.items[$0].type != .note }.count
        }
        let title = count == 1 ? "Delete “\(first.plainTitle)”?" : "Delete \(count) items?"
        return Deletion(selections: selections, title: title, message: more == 0 ? "You can undo this." : "\(more == 1 ? "1 more item" : "\(more) more items") inside will be deleted too. You can undo this.")
    }

    func body(content: Content) -> some View {
        let deletion = deletion, one = selection.count == 1 ? selection[0] : nil, type = one.flatMap { library.find($0)?.item.type }
        let below = type == .task || type == .project ? one.map { one in { library.request = .below(one) } } : nil
        content
            .focusedSceneValue(\.itemRequests, ItemRequests(
                new: files.isEmpty && !addsReminder ? nil : add,
                addsReminder: addsReminder,
                project: { library.request = .project(nil) },
                subtask: type == .task ? one.map { one in { library.request = .subtask(one) } } : nil,
                below: below,
                delete: !selection.isEmpty ? { library.request = .delete(selection) } : library.reminders.chosen.map { chosen in { library.reminders.deleting = chosen } }))
            // A menu item can only have one shortcut, so this is the second one of Add Action Below.
            .background { Button("Add Action Below") { below?() }.keyboardShortcut("n", modifiers: [.command, .shift]).disabled(below == nil).hidden() }
            .sheet(isPresented: Binding(get: { if case .delete = library.request { false } else { library.request != nil } }, set: { if !$0 { library.request = nil } })) {
                switch library.request {
                case .project(let parent): NewProjectSheet(library: library, files: files, parent: parent)
                case .subtask(let task): SubtaskSheet(library: library, task: task)
                case .below(let item): BelowSheet(library: library, item: item, selection: $selection)
                case .delete, nil: EmptyView()
                }
            }
            .alert(deletion?.title ?? "", isPresented: Binding(get: { deletion != nil }, set: { if !$0 { library.request = nil } })) {
                Button("Delete", role: .destructive) { if let deletion { delete(deletion.selections) } }
                Button("Cancel", role: .cancel) {}
            } message: { Text(deletion?.message ?? "") }
    }

    private func delete(_ selections: [Selection]) {
        let single = selections.count == 1 ? library.find(selections[0])?.item.plainTitle : nil
        let before = selection
        // Otherwise the selection could move on to another item with the same text.
        selection = []
        Task {
            if await !library.update(selections, { single.map { "Deleted “\($0)”" } ?? "Deleted \($0) items" }, Edit.delete) { selection = before }
        }
    }
}

struct NewProjectSheet: View {
    let library: Library
    let files: [TodoFile]
    let parent: Selection?
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var problem: String?
    @State private var fileID: URL?
    /// The path of the project it goes into. Empty is the top level.
    @State private var inside = ""

    private var file: TodoFile? { files.first { $0.url == fileID } ?? files.first }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("New Project").textFont(.headline)
            Form {
                TextField("Name", text: $name)
                if files.count > 1 {
                    Picker("File", selection: Binding(get: { file?.url }, set: { fileID = $0; inside = "" })) {
                        ForEach(files) { Text($0.name).tag(Optional($0.url)) }
                    }
                }
                Picker("Inside", selection: $inside) {
                    Text("Top level").tag("")
                    if let outline = file?.outline {
                        ForEach(outline.projects.filter { !Outline.recordSections.contains($0.title) }) { p in
                            Text(outline.path(of: p.id).replacingOccurrences(of: "\u{1F}", with: " › ")).tag(outline.path(of: p.id))
                        }
                    }
                }
            }
            if let problem { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).textFont(.callout).fixedSize(horizontal: false, vertical: true) }
            SheetButtons(title: "Add", isReady: !name.trimmingCharacters(in: .whitespaces).isEmpty) { dismiss() } done: {
                guard let file else { return }
                // A name that can't be used is put right here; anything else is reported once the sheet is gone.
                do { _ = try Edit.addProject(name, in: nil).apply(to: "") } catch { return problem = error.localizedDescription }
                let target = inside.isEmpty ? nil : file.outline.project(at: inside).map { file.outline.items[$0] }
                dismiss()
                Task { await library.perform(.addProject(name, in: target), on: file.url) }
            }
        }
        .padding(20)
        .frame(width: 440)
        .onAppear {
            guard let parent, let (file, item) = library.find(parent) else { return }
            fileID = file.url
            inside = file.outline.path(of: item.id)
        }
    }
}

struct SubtaskSheet: View {
    let library: Library
    let task: Selection
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add to “\(library.find(task)?.item.plainTitle ?? "")”").textFont(.headline).lineLimit(2)
            TextField("Subtask", text: $text, prompt: Text("What to do, with any @tags"))
            SheetButtons(title: "Add", isReady: !text.trimmingCharacters(in: .whitespaces).isEmpty) { dismiss() } done: {
                library.update(task) { .addSubtask(text, to: $0) }
                dismiss()
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}

struct BelowSheet: View {
    let library: Library
    /// An action, or a project to add one at the bottom of.
    let item: Selection
    @Binding var selection: [Selection]
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        let item = library.find(item)?.item
        VStack(alignment: .leading, spacing: 16) {
            Text(item?.type == .project ? "Add to \(item?.words ?? "")" : "Add Below “\(item?.plainTitle ?? "")”").textFont(.headline).lineLimit(2)
            TextField("Action", text: $text, prompt: Text("What to do, with any @tags"))
            Text("Type @na to make it a next action.").textFont(.caption).foregroundStyle(.secondary)
            SheetButtons(title: "Add", isReady: !text.trimmingCharacters(in: .whitespaces).isEmpty) { dismiss() } done: {
                dismiss()
                Task { [text] in if let new = await library.add(text, below: self.item) { selection = [new] } }
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}

struct SheetButtons: View {
    let title: String
    let isReady: Bool
    let cancel: () -> Void
    let done: () -> Void

    var body: some View {
        HStack {
            Spacer()
            Button("Cancel", role: .cancel, action: cancel).keyboardShortcut(.cancelAction)
            Button(title, action: done).keyboardShortcut(.defaultAction).disabled(!isReady)
        }
    }
}
