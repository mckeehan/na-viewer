import SwiftUI
import TaskPaperKit

/// A link that shows an item in its file: `naviewer://item?file=<path>&line=<number, from 0>&text=<the line>`.
/// Any app or web page can open one, so it only ever shows something. Files na doesn't know are left alone.
struct ItemLink {
    static let scheme = "naviewer"
    let file: String
    let line: Int?
    let text: String

    init?(_ url: URL) {
        guard url.scheme == Self.scheme, url.host() == "item",
              let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        func value(_ name: String) -> String? { query.first { $0.name == name }?.value }
        guard let file = value("file"), let text = value("text") else { return nil }
        (self.file, line, self.text) = (file, value("line").flatMap { Int($0) }, text.trimmingCharacters(in: .whitespaces))
    }

    @MainActor func find(in library: Library) -> (file: TodoFile, item: Item)? {
        let path = URL(filePath: file).resolvingSymlinksInPath().path
        guard let file = library.files.first(where: { $0.url.resolvingSymlinksInPath().path == path }) else { return nil }
        let items = file.outline.items
        let found = line.flatMap { items.indices.contains($0) && items[$0].text == text ? items[$0] : nil } ?? items.first { $0.text == text }
        return found.map { (file, $0) }
    }
}

/// Offers to finish a task whose steps are all done, for one that was opened with a link.
struct FinishBar: View {
    let library: Library

    var body: some View {
        if let (file, item) = library.finishable {
            let next = item.next(completed: library.now)
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle").foregroundStyle(.tint).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Every step of “\(item.plainTitle)” is done.").lineLimit(1).truncationMode(.middle)
                    if let next, let when = next.due.map({ "due " + $0.relative() }) ?? next.deferred.map({ "back " + $0.relative() }) {
                        Text("Repeats: next \(when)").textFont(.callout).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button("Not Yet") { library.opened = nil }
                Button(next == nil ? "Finish" : "Finish and Repeat") {
                    Task { if await library.perform(.finish(item), on: file.url) { library.opened = nil } }
                }
                .buttonStyle(.borderedProminent)
            }
            .disabled(library.isBusy)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.headingBand)
            Divider()
        }
    }
}
