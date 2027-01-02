import SwiftUI
import TaskPaperKit
import UniformTypeIdentifiers

struct DraggedItem {
    let item: Item
    let file: URL
    /// The item and everything that moves with it.
    let block: Set<Int>
}

/// Lets a task be dragged to another place in its file. A line shows where it will land; a tint, what it will go into.
struct Reorderable: ViewModifier {
    let item: Item
    let file: TodoFile
    /// Whether tasks of its own are listed right below, so the space there is inside it.
    let hasItemsBelow: Bool
    @Binding var dragging: DraggedItem?
    let move: (Item, Edit.Place) -> Void
    @State private var place: Edit.Place?
    @State private var height = 1.0
    @Environment(\.theme) private var theme

    @ViewBuilder func body(content: Content) -> some View {
        switch item.type {
        case .note: content
        case .project: target(content)
        case .task:
            target(content).onDrag {
                dragging = DraggedItem(item: item, file: file.url, block: Set([item.id] + file.outline.descendants(of: item.id)))
                return NSItemProvider(object: item.text as NSString)
            } preview: {
                Text(item.words).lineLimit(1).padding(.horizontal, 10).padding(.vertical, 6)
                    .background(theme.background, in: RoundedRectangle(cornerRadius: 6))
            }
        }
    }

    private func target(_ content: Content) -> some View {
        content
            .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
            .overlay(alignment: place == .before ? .top : .bottom) {
                if place == .before || place == .after { Capsule().fill(theme.tint).frame(height: 3).offset(y: place == .before ? -1.5 : 1.5).allowsHitTesting(false) }
            }
            .overlay { if place == .inside { RoundedRectangle(cornerRadius: 6).strokeBorder(theme.tint, lineWidth: 2).allowsHitTesting(false) } }
            .onDrop(of: [.text], delegate: Target(row: self))
    }

    private struct Target: DropDelegate {
        let row: Reorderable

        /// The task being dragged, if it can land here. Todo files are kept apart, so only within one file.
        private var item: Item? {
            guard let d = row.dragging, d.file == row.file.url, !d.block.contains(row.item.id) else { return nil }
            return d.item
        }

        private func place(_ info: DropInfo) -> Edit.Place {
            if row.item.type == .project { return .inside }
            return info.location.y < row.height / 2 ? .before : row.hasItemsBelow ? .inside : .after
        }

        func validateDrop(info: DropInfo) -> Bool { item != nil }
        func dropEntered(info: DropInfo) { if item != nil { row.place = place(info) } }
        func dropUpdated(info: DropInfo) -> DropProposal? {
            guard item != nil else { return DropProposal(operation: .forbidden) }
            if row.place != place(info) { row.place = place(info) }
            return DropProposal(operation: .move)
        }
        func dropExited(info: DropInfo) { row.place = nil }

        func performDrop(info: DropInfo) -> Bool {
            row.place = nil
            guard let item, let provider = info.itemProviders(for: [.text]).first else { return false }
            row.dragging = nil
            let place = place(info), move = row.move
            // An abandoned drag leaves `dragging` set, so make sure this isn't text from another app.
            _ = provider.loadObject(ofClass: NSString.self) { text, _ in
                guard text as? String == item.text else { return }
                Task { @MainActor in move(item, place) }
            }
            return true
        }
    }
}

/// What Move Up and Move Down do to the selected action. Nil when it can go no further.
struct MoveItem {
    let up: (() -> Void)?
    let down: (() -> Void)?
}

private struct MoveItemKey: FocusedValueKey { typealias Value = MoveItem }

extension FocusedValues {
    var moveItem: MoveItem? {
        get { self[MoveItemKey.self] }
        set { self[MoveItemKey.self] = newValue }
    }
}

struct ItemCommands: Commands {
    @FocusedValue(\.moveItem) private var moveItem
    @FocusedValue(\.itemRequests) private var requests

    var body: some Commands {
        CommandMenu("Item") {
            Button("Move Up") { moveItem?.up?() }.keyboardShortcut(.upArrow, modifiers: [.command, .option]).disabled(moveItem?.up == nil)
            Button("Move Down") { moveItem?.down?() }.keyboardShortcut(.downArrow, modifiers: [.command, .option]).disabled(moveItem?.down == nil)
            Divider()
            Button(requests?.addsReminder == true ? "New Reminder…" : "New Action…") { requests?.new?() }.keyboardShortcut("n").disabled(requests?.new == nil)
            Button("New Project…") { requests?.project() }.keyboardShortcut("n", modifiers: [.command, .option]).disabled(requests == nil)
            Button("Add Action Below…") { requests?.below?() }.keyboardShortcut(.return).disabled(requests?.below == nil)
            Button("Add Subtask…") { requests?.subtask?() }.keyboardShortcut(.return, modifiers: [.command, .shift]).disabled(requests?.subtask == nil)
            Divider()
            Button("Delete…") {
                // While typing, the same keys delete to the start of the line.
                if let text = NSApp.keyWindow?.firstResponder as? NSTextView, text.isEditable { text.deleteToBeginningOfLine(nil) } else { requests?.delete?() }
            }
            .keyboardShortcut(.delete).disabled(requests == nil)
        }
    }
}
