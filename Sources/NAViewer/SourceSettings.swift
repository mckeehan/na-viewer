import SwiftUI

/// A calendar or a reminders list.
struct Source: Identifiable, Equatable {
    let id: String
    let title: String
    let account: String
    let color: Color
    var isWritable = true
}

/// Turns something from another app on, and chooses which of its calendars or lists it comes from.
struct SourceSettings: View {
    let title: String, detail: String
    let off: String, icon: String, offDetail: String
    let denied: String, deniedDetail: String
    /// What they are called, as in “3 of 5 calendars shown”.
    let noun: String
    @Binding var isOn: Bool
    let isDenied: Bool
    let all: [Source]
    let hidden: Set<String>
    let setHidden: ([String], Bool) -> Void
    let openSystemSettings: () -> Void

    private struct Account: Identifiable {
        let id: String
        let sources: [Source]
    }

    private var accounts: [Account] {
        Dictionary(grouping: all, by: \.account).map { Account(id: $0.key, sources: $0.value) }.sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    Text(detail).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle(title, isOn: $isOn).toggleStyle(.switch).labelsHidden()
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            Divider()
            if !isOn {
                ContentUnavailableView(off, systemImage: icon, description: Text(offDetail))
            } else if isDenied {
                ContentUnavailableView {
                    Label(denied, systemImage: "exclamationmark.triangle")
                } description: {
                    Text(deniedDetail)
                } actions: {
                    Button("Open System Settings", action: openSystemSettings)
                }
            } else {
                List {
                    ForEach(accounts) { account in
                        Section { ForEach(account.sources) { row($0) } } header: { header(account) }
                    }
                }
                Divider()
                HStack {
                    let shown = all.count { !hidden.contains($0.id) }
                    Text("\(shown) of \(all.count) \(noun) shown").font(.callout).foregroundStyle(.secondary).monospacedDigit()
                    Spacer()
                }
                .padding(12)
            }
        }
        .frame(height: 470)
    }

    private func row(_ source: Source) -> some View {
        Toggle(isOn: Binding(get: { !hidden.contains(source.id) }, set: { setHidden([source.id], !$0) })) {
            HStack(spacing: 8) {
                Circle().fill(source.color).frame(width: 11, height: 11).accessibilityHidden(true)
                Text(source.title).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .padding(.leading, 4)
            .contentShape(Rectangle())
        }
        .toggleStyle(.checkbox)
        .padding(.vertical, 2)
    }

    private func header(_ account: Account) -> some View {
        let ids = account.sources.map(\.id), allShown = hidden.isDisjoint(with: ids)
        return HStack {
            Text(account.id.isEmpty ? "Other" : account.id)
            Spacer()
            Button(allShown ? "Hide All" : "Show All") { setHidden(ids, allShown) }.buttonStyle(.link).font(.callout)
                .accessibilityLabel("\(allShown ? "Hide" : "Show") all \(noun) in \(account.id)")
        }
    }
}
