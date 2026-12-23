import SwiftUI
import TaskPaperKit

/// The Forecast screen: the coming days, with what is due, what comes off deferral and calendar events.
struct ForecastView: View {
    let library: Library
    let calendars: Calendars
    @Binding var selection: [Selection]
    /// Shows the items with a tag that was clicked.
    let search: (String) -> Void
    @AppStorage(Calendars.setting) private var showsEvents = false
    @AppStorage("forecastListWidth") private var width = 195.0
    @AppStorage("fontSize") private var chosenSize = 14.0
    @Environment(\.theme) private var theme
    @State private var chosen: String?

    static let id = "forecast"
    static let count = 28
    private var fontSize: Double { chosenSize * theme.scale }

    static func span(_ now: Date) -> DateInterval {
        let today = Calendar.current.startOfDay(for: now)
        return DateInterval(start: today, end: Calendar.current.date(byAdding: .day, value: count, to: today) ?? today)
    }

    private struct Day: Identifiable {
        let day: ForecastDay
        let events: [CalendarEvent]
        var id: String { day.date.map { String(Int($0.timeIntervalSince1970)) } ?? "past" }
        var isEmpty: Bool { day.entries.isEmpty && events.isEmpty }
        var dueCount: Int { day.entries.count { $0.reason == .due } }
    }

    var body: some View {
        let files = library.files
        let found = ForecastDay.days(files.map(\.outline), count: Self.count, now: library.now)
        let days = found.days.map { day in Day(day: day, events: day.date.map { date in calendars.events.filter { $0.falls(on: date) } } ?? []) }
            .filter { $0.day.date != nil || !$0.isEmpty }
        let selected = library.found(selection)
        HStack(spacing: 0) {
            List(selection: $chosen) {
                ForEach(days) { dayRow($0).tag($0.id) }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .background(SidebarBackground())
            .frame(width: width)
            ColumnDivider(width: $width, range: 140...280)
            VStack(spacing: 0) {
                // Keeps the list's background out of the title bar.
                Divider()
                // Around this list alone: the days on the left have the same ids.
                ScrollViewReader { proxy in
                    ScrollView {
                        // Not lazy, so that choosing a day lands exactly on it.
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(days) { day in
                                section(day, files, days, selected).id(day.id)
                            }
                            if found.later > 0 {
                                Text(found.later == 1 ? "1 more item is due after that." : "\(found.later) more items are due after that.")
                                    .foregroundStyle(.secondary).padding(.horizontal, 12).padding(.top, 20)
                            }
                        }
                        .padding(.bottom, 14)
                        .padding(.trailing, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .background(theme.background)
                    .onChange(of: chosen) { _, id in if let id { withAnimation { proxy.scrollTo(id, anchor: .top) } } }
                }
                if !showsEvents || calendars.isDenied { calendarBar }
                ChangeBar(library: library)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .environment(\.openURL, OpenURLAction { url in
            guard url.scheme == TagLink.scheme else { return .systemAction }
            if let q = TagLink.query(from: url) { search(q) }
            return .handled
        })
    }

    private var calendarBar: some View {
        VStack(spacing: 0) {
            Divider()
            HStack {
                if showsEvents {
                    Label("macOS isn’t letting NA Viewer read your calendars.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Spacer()
                    Button("Open System Settings", action: Calendars.openSystemSettings)
                } else {
                    Label("Your calendar events can be shown here too.", systemImage: "calendar").foregroundStyle(.secondary)
                    Spacer()
                    Button("Show Events") { showsEvents = true }.help("macOS asks for permission first. You can turn this off in Settings.")
                }
            }
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
    }

    private func dayRow(_ day: Day) -> some View {
        HStack(spacing: 6) {
            Text(day.day.date.map(Self.short) ?? "Past Due").lineLimit(1).foregroundStyle(day.isEmpty ? .secondary : .primary)
            Spacer(minLength: 0)
            // One dot per calendar with something on.
            ForEach(Array(Set(day.events.map(\.color)).prefix(3)), id: \.self) { Circle().fill($0).frame(width: 5, height: 5) }
                .accessibilityHidden(true)
            if day.dueCount > 0 {
                Text("\(day.dueCount)").font(.caption.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(day.day.date == nil ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(day.day.date == nil ? AnyShapeStyle(.red) : AnyShapeStyle(Color.primary.opacity(0.1)), in: Capsule())
                    .accessibilityLabel("\(day.dueCount) due")
            }
        }
    }

    /// “Today”, “Tomorrow”, then “Fri, Dec 25”.
    private static func short(_ date: Date) -> String {
        Calendar.current.isDateInToday(date) ? "Today" : Calendar.current.isDateInTomorrow(date) ? "Tomorrow" : date.formatted(.dateTime.weekday(.abbreviated).month().day())
    }

    private func section(_ day: Day, _ files: [TodoFile], _ days: [Day], _ selected: [(file: TodoFile, items: [Item])]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let date = day.day.date {
                    let isNear = Calendar.current.isDateInToday(date) || Calendar.current.isDateInTomorrow(date)
                    Text(isNear ? Self.short(date) : date.formatted(.dateTime.weekday(.wide))).font(.system(size: fontSize * 1.15, weight: .semibold))
                        .foregroundStyle(day.isEmpty ? .secondary : .primary)
                    Text(date.formatted(.dateTime.month().day())).foregroundStyle(.secondary)
                    if day.isEmpty { Text("Nothing").foregroundStyle(.tertiary) }
                } else {
                    Text("Past Due").font(.system(size: fontSize * 1.15, weight: .semibold)).foregroundStyle(.red)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, day.isEmpty ? 8 : 18)
            .padding(.bottom, 4)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ForEach(day.events) { event in eventRow(event, on: day.day.date) }
            ForEach(Array(day.day.entries.enumerated()), id: \.offset) { _, entry in
                row(entry, files[entry.file], files, days, selected)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func eventRow(_ event: CalendarEvent, on day: Date?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(event.color).frame(width: 4, height: fontSize)
            Text(event.title).lineLimit(1)
            Text(time(event, on: day)).foregroundStyle(.secondary).lineLimit(1).layoutPriority(1)
        }
        .font(.system(size: fontSize))
        .padding(.leading, 16)
        .padding(.vertical, 3)
        .help(event.details)
        .accessibilityElement(children: .combine)
    }

    private func time(_ event: CalendarEvent, on day: Date?) -> String {
        guard !event.isAllDay, let day else { return "all day" }
        let calendar = Calendar.current
        let startsToday = calendar.isDate(event.start, inSameDayAs: day), endsToday = event.falls(on: day) && event.end <= calendar.date(byAdding: .day, value: 1, to: day) ?? day
        func text(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
        switch (startsToday, endsToday) {
        case (true, true): return event.start == event.end ? text(event.start) : "\(text(event.start)) – \(text(event.end))"
        case (true, false): return "from \(text(event.start))"
        case (false, true): return "until \(text(event.end))"
        case (false, false): return "all day"
        }
    }

    private func row(_ entry: ForecastDay.Entry, _ file: TodoFile, _ files: [TodoFile], _ days: [Day], _ selected: [(file: TodoFile, items: [Item])]) -> some View {
        let outline = file.outline
        let item = outline.items[entry.item]
        let isSelected = selected.contains { $0.file.url == file.url && $0.items.contains { $0.id == item.id } }
        return RowView(item: item, isContext: false, indent: 0, fontSize: fontSize, today: library.now,
                       hasNote: !outline.noteLines(of: item.id).isEmpty, isDeferred: outline.isDeferred(item.id, now: library.now), fold: nil,
                       this: Selection(file: file.url, ref: ItemRef(item, in: outline)), isSelected: isSelected, others: selection.count > 1 && isSelected ? selection : [],
                       ask: { library.request = $0 },
                       select: { extending in
                           let listed = days.flatMap(\.day.entries).map { (file: files[$0.file], item: files[$0.file].outline.items[$0.item]) }
                           selection = library.selecting(item, in: file, from: selection, listed: listed, keys: extending ? NSEvent.modifierFlags : [])
                       },
                       perform: { edit in Task { await library.perform(edit, on: file.url) } },
                       place: place(entry, file), status: outline.shownStatus(of: item))
            .disabled(library.isBusy)
    }

    /// Why it is listed when that isn't plain from its due date, then its project and file.
    private func place(_ entry: ForecastDay.Entry, _ file: TodoFile) -> String {
        let project = file.outline.project(containing: entry.item)?.title
        return [entry.reason == .available ? "Available" + (entry.time.map { " from " + $0.formatted(date: .omitted, time: .shortened) } ?? "") : nil, project, file.name == project ? nil : file.name]
            .compactMap { $0 }.joined(separator: " · ")
    }
}
