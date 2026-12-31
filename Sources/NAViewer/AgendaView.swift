import SwiftUI
import TaskPaperKit

/// The Agenda screen: one day's events and dated items, what `doing` logged on it, and the results of a search the user picks.
struct AgendaView: View {
    let library: Library
    let sidebar: SidebarStore
    let calendars: Calendars
    /// Midnight at the start of the day shown. Nil follows today.
    @Binding var chosenDay: Date?
    @Binding var selection: [Selection]
    /// Shows the items with a tag that was clicked.
    let search: (String) -> Void
    /// Adds an action that is due on a day.
    let add: (Date) -> Void
    @AppStorage(Calendars.setting) private var showsEvents = false
    @AppStorage(Doing.setting) private var usesDoing = true
    @AppStorage("agendaFolded") private var foldsAgenda = false
    @AppStorage("agendaFoldedDoing") private var foldsDoing = false
    @AppStorage("agendaFoldedTasks") private var foldsTasks = false
    /// The search whose results are listed at the bottom.
    @AppStorage(AgendaLine.searchSetting) private var chosenSearch = ""
    @AppStorage("agendaGroup") private var grouping = TaskGroup.Kind.file
    @AppStorage(TextSize.setting) private var chosenSize = TextSize.usual
    @Environment(\.theme) private var theme
    @State private var choosingDay = false
    @State private var width = 800.0

    static let id = "agenda"
    private var fontSize: Double { chosenSize * theme.scale }
    private var today: Date { Calendar.current.startOfDay(for: library.now) }
    private var day: Date { chosenDay ?? today }

    /// The events to read: those of a day, and of its neighbors so that stepping to them shows no gap.
    static func span(_ day: Date?, now: Date) -> DateInterval {
        let calendar = Calendar.current
        let day = day ?? calendar.startOfDay(for: now)
        return DateInterval(start: calendar.date(byAdding: .day, value: -1, to: day) ?? day, end: calendar.date(byAdding: .day, value: 2, to: day) ?? day)
    }

    var body: some View {
        let files = library.files
        let day = day
        let lines = AgendaLine.lines(files.map(\.outline), calendars.events, library.reminders.open, on: day, now: library.now)
        let rows = sidebar.rows(library.savedSearches).filter { $0.problem == nil }
        let chosen = AgendaLine.search(rows, chosenSearch)
        let tasks = chosen.map { tasks($0.view, files) } ?? []
        let columns = [Self.untimed: lines.filter { $0.time == nil }, Self.timed: lines.filter { $0.time != nil }]
        let selected = library.found(selection)
        // Only what can be seen, for selecting a range.
        let listed = [Self.untimed, Self.timed].filter { !isFolded($0) }.flatMap { columns[$0] ?? [] }.compactMap { line -> (file: TodoFile, item: Item)? in
            guard case .entry(let entry) = line else { return nil }
            return (files[entry.file], files[entry.file].outline.items[entry.item])
        } + tasks.filter { !isFolded($0.id) }.flatMap { group in group.entries.map { (files[$0.file], $0.item) } }
        VStack(spacing: 0) {
            dayBar
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    heading.padding(.horizontal, 6).padding(.bottom, 2)
                    AgendaCard(title: "Agenda", icon: "calendar.badge.clock", fontSize: fontSize, count: lines.count, isFolded: $foldsAgenda, whenFolded: next(lines, files)) {
                        Button("New Action for This Day", systemImage: "plus") { add(day) }
                            .labelStyle(.iconOnly).disabled(files.isEmpty).help("Add an action due on this day")
                    } content: {
                        agenda(lines, files, listed, selected)
                        if !showsEvents || calendars.isDenied { calendarNote }
                        if library.reminders.isDenied { RemindersDenied().padding(.horizontal, 12).padding(.top, 10) }
                    }
                    if usesDoing {
                        DoingDay(day: day, today: today, minute: library.now, isBusy: library.isBusy, fontSize: fontSize, isFolded: $foldsDoing)
                    }
                    AgendaCard(title: "Tasks", icon: "checklist", fontSize: fontSize, count: tasks.reduce(0) { $0 + $1.entries.count }, isFolded: $foldsTasks) {
                        Picker("Group By", selection: $grouping) {
                            ForEach(TaskGroup.Kind.allCases, id: \.self) { Text("By " + $0.rawValue.capitalized).tag($0) }
                        }
                        .labelsHidden()
                        .fixedSize()
                        .help("What the tasks are grouped by. A context is the first tag that says where or how, such as @phone.")
                        Picker("Search", selection: Binding(get: { chosen?.id ?? "" }, set: { chosenSearch = $0 })) {
                            ForEach(rows) { Label($0.view.title, systemImage: $0.view.icon).tag($0.id) }
                        }
                        .labelsHidden()
                        .fixedSize()
                        .help("The search whose results are listed here")
                    } content: {
                        if tasks.isEmpty { empty(chosen?.view.emptyTitle ?? "No Searches") }
                        ForEach(tasks) { group in
                            // One file needs no heading.
                            if grouping != .file || files.count > 1 { header(group.id, group.title, group.detail, count: group.entries.count) }
                            if !isFolded(group.id) || (grouping == .file && files.count == 1) {
                                ForEach(group.entries) { entry in
                                    let file = files[entry.file]
                                    row(entry.item, file, listed, selected, place: grouping == .project ? nil : place(entry.item, file))
                                }
                            }
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: 1100)
                .frame(maxWidth: .infinity)
            }
            // Another day starts at the top, where its date is.
            .id(day)
            .background(theme.background)
            .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
            ChangeBar(library: library)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.openURL, OpenURLAction { url in
            guard url.scheme == TagLink.scheme else { return .systemAction }
            if let q = TagLink.query(from: url) { search(q) }
            return .handled
        })
    }

    // MARK: Choosing the day

    /// How many days from today the shown one is.
    private var offset: Int { Calendar.current.dateComponents([.day], from: today, to: day).day ?? 0 }

    private func show(_ offset: Int) { chosenDay = offset == 0 ? nil : Calendar.current.date(byAdding: .day, value: offset, to: today) }

    private var dayBar: some View {
        HStack(spacing: 8) {
            Button("Choose a Day", systemImage: "calendar") { choosingDay = true }
                .labelStyle(.iconOnly)
                .help("Choose a day")
                .popover(isPresented: $choosingDay, arrowEdge: .bottom) {
                    DatePicker("Day", selection: Binding(get: { day }, set: { picked in
                        show(Calendar.current.dateComponents([.day], from: today, to: Calendar.current.startOfDay(for: picked)).day ?? 0)
                        choosingDay = false
                    }), displayedComponents: .date)
                    .datePickerStyle(.graphical).labelsHidden().padding(12)
                }
            Spacer()
            Button("Previous Day", systemImage: "chevron.left") { show(offset - 1) }
                .labelStyle(.iconOnly).buttonStyle(.borderless).keyboardShortcut("[").help("Previous day (⌘[)")
            HStack(spacing: 2) {
                ForEach([(-1, "Yesterday"), (0, "Today"), (1, "Tomorrow")], id: \.0) { days, name in
                    let isShown = offset == days
                    Button { show(days) } label: {
                        Text(name).fontWeight(isShown ? .semibold : .regular).foregroundStyle(isShown ? AnyShapeStyle(theme.onTint) : AnyShapeStyle(.secondary))
                            .padding(.horizontal, 14).padding(.vertical, 4)
                            .background(isShown ? AnyShapeStyle(theme.tint) : AnyShapeStyle(.clear), in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isShown ? .isSelected : [])
                }
            }
            .padding(2)
            .background(Color.primary.opacity(0.08), in: Capsule())
            Button("Next Day", systemImage: "chevron.right") { show(offset + 1) }
                .labelStyle(.iconOnly).buttonStyle(.borderless).keyboardShortcut("]").help("Next day (⌘])")
            Spacer()
            // Balances the button on the left, so the days stay in the middle.
            Color.clear.frame(width: 28, height: 1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(distance.uppercased()).font(.system(size: fontSize * 0.85, weight: .semibold)).kerning(1).foregroundStyle(theme.tint)
            Text(day.formatted(.dateTime.weekday(.wide).month(.wide).day().year())).font(.system(size: fontSize * 1.9, weight: .bold, design: .serif))
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var distance: String {
        switch offset {
        case -1: "Yesterday"
        case 0: "Today"
        case 1: "Tomorrow"
        case let days: days < 0 ? "\(-days) days ago" : "In \(days) days"
        }
    }

    // MARK: Agenda

    /// What the folded agenda shows: the next thing to start or fall due, or on another day the first.
    private func next(_ lines: [AgendaLine], _ files: [TodoFile]) -> Text? {
        let timed = lines.filter { $0.isAhead(on: day) }
        guard let next = timed.first(where: { day != today || $0.time ?? day > library.now }), let time = next.time else {
            return timed.isEmpty ? nil : Text("Nothing more today").foregroundStyle(.secondary)
        }
        let title = switch next {
        case .event(let event, _): Text(event.title).foregroundStyle(EventColor(color: event.color))
        case .entry(let entry): Text(files[entry.file].outline.items[entry.item].plainTitle)
        case .reminder(let reminder, _): Text(reminder.title)
        }
        return Text(time.formatted(date: .omitted, time: .shortened) + "  ").foregroundStyle(.secondary) + title
    }

    @ViewBuilder private func agenda(_ lines: [AgendaLine], _ files: [TodoFile], _ listed: [(file: TodoFile, item: Item)], _ selected: [(file: TodoFile, items: [Item])]) -> some View {
        let whole = lines.filter { $0.time == nil }, timed = lines.filter { $0.time != nil }
        let isWide = width > 620 * max(1, fontSize / 14)
        let layout = isWide ? AnyLayout(HStackLayout(alignment: .top, spacing: 12)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
        layout {
            column(Self.untimed, whole, files, listed, selected)
            if isWide { Divider() }
            column(Self.timed, timed, files, listed, selected)
        }
        // The line between the columns would otherwise take all the height it is offered.
        .fixedSize(horizontal: false, vertical: true)
    }

    private func column(_ title: String, _ lines: [AgendaLine], _ files: [TodoFile], _ listed: [(file: TodoFile, item: Item)], _ selected: [(file: TodoFile, items: [Item])]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            header(title, title, nil, count: lines.count)
            if lines.isEmpty, !isFolded(title) { empty("Nothing") }
            ForEach(isFolded(title) ? [] : lines) { line in
                switch line {
                case .event(let event, let time): eventRow(event, isTimed: time != nil)
                case .reminder(let reminder, let time): ReminderRow(library: library, reminder: reminder, fontSize: fontSize, place: .agenda(time: time))
                case .entry(let entry):
                    let file = files[entry.file], item = file.outline.items[entry.item]
                    row(item, file, listed, selected, summary: summary(entry, item, file))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private static let untimed = "All Day + No Time", timed = "Timed"

    private func foldKey(_ id: String) -> String { "agenda\n" + id }
    private func isFolded(_ id: String) -> Bool { library.collapsed.contains(foldKey(id)) }

    /// A heading that folds up what is under it.
    private func header(_ id: String, _ title: String, _ detail: String?, count: Int) -> some View {
        let isFolded = isFolded(id)
        return Button { if library.collapsed.remove(foldKey(id)) == nil { library.collapsed.insert(foldKey(id)) } } label: {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right").font(.system(size: fontSize * 0.65, weight: .semibold)).rotationEffect(.degrees(isFolded ? 0 : 90)).frame(width: 12)
                Text(title).fontWeight(.semibold).foregroundStyle(.primary)
                if let detail { Text(detail) }
                if isFolded { HiddenCount(count: count) }
                Spacer(minLength: 0)
            }
            .font(.system(size: fontSize * 0.85))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .headingBand()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 4)
        .accessibilityLabel(title)
        .accessibilityValue(isFolded ? "Collapsed" : "Expanded")
        .accessibilityAddTraits(.isHeader)
        .help(isFolded ? "Show \(title)" : "Hide \(title)")
    }

    private func empty(_ text: String) -> some View { Text(text).font(.system(size: fontSize)).foregroundStyle(.tertiary).padding(.leading, 12).padding(.vertical, 6) }

    private func eventRow(_ event: CalendarEvent, isTimed: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Image(systemName: isTimed ? "clock" : "calendar").font(.system(size: fontSize * 15 / 14)).foregroundStyle(.secondary).frame(width: max(24, fontSize * 1.7)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(event.title).foregroundStyle(EventColor(color: event.color)).fixedSize(horizontal: false, vertical: true)
                (Text(isTimed ? event.times(on: day) + " · " : "").foregroundStyle(.secondary) + Text(event.calendar).foregroundStyle(EventColor(color: event.color)))
                    .font(.system(size: fontSize * 0.85)).lineLimit(1)
            }
        }
        .font(theme.font(fontSize))
        .padding(.leading, 8)
        .padding(.vertical, 6)
        .help(event.details)
        .accessibilityElement(children: .combine)
    }

    /// When it is due, or why else it is listed, then its project and file.
    private func summary(_ entry: AgendaEntry, _ item: Item, _ file: TodoFile) -> Text {
        let project = file.outline.project(containing: entry.item)?.title
        let time = entry.time?.formatted(date: .omitted, time: .shortened)
        let isLate = (entry.reason == .overdue || entry.reason == .due) && item.due?.isPast(library.now) == true
        let reason: String? = switch entry.reason {
        case .overdue: "Overdue" + (item.due.map { " · " + $0.relative(to: library.now) } ?? "")
        case .due: [time, isLate ? "Overdue" : time == nil ? "Due" : nil].compactMap { $0 }.joined(separator: " · ")
        case .today: "Today"
        case .available: time.map { "Available from \($0)" } ?? "Available"
        }
        let place = [project, file.name == project ? nil : file.name].compactMap { $0 }.joined(separator: " · ")
        return Text(reason ?? "").foregroundStyle(isLate ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary)) + Text(place.isEmpty ? "" : " · " + place).foregroundStyle(.secondary)
    }

    private var calendarNote: some View {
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
        .padding(.horizontal, 12)
        .padding(.top, 10)
    }

    // MARK: Items

    /// What a search finds, under the headings chosen.
    private func tasks(_ view: ActionView, _ files: [TodoFile]) -> [TaskGroup] {
        guard let query = try? Query(view.fullQuery) else { return [] }
        return TaskGroup.groups(files.map { file in
            let found = library.matches(query, view.fullQuery, in: file.outline).sorted().map { file.outline.items[$0] }.filter { $0.type == .task }
            return (file.url.path, file.name, file.outline, found)
        }, by: grouping)
    }

    /// Its project, and its file where the heading doesn't say so.
    private func place(_ item: Item, _ file: TodoFile) -> String? {
        let project = file.outline.project(containing: item.id)?.title
        guard grouping == .context, library.files.count > 1, file.name != project else { return project }
        return [project, file.name].compactMap { $0 }.joined(separator: " · ")
    }

    private func row(_ item: Item, _ file: TodoFile, _ listed: [(file: TodoFile, item: Item)], _ selected: [(file: TodoFile, items: [Item])],
                     place: String? = nil, summary: Text? = nil) -> some View {
        let outline = file.outline
        let isSelected = selected.contains { $0.file.url == file.url && $0.items.contains { $0.id == item.id } }
        return RowView(item: item, isContext: false, indent: 0, fontSize: fontSize, today: library.now,
                       hasNote: !outline.noteLines(of: item.id).isEmpty, isDeferred: summary == nil && outline.isDeferred(item.id, now: library.now), fold: nil,
                       this: Selection(file: file.url, ref: ItemRef(item, in: outline)), isSelected: isSelected, others: selection.count > 1 && isSelected ? selection : [],
                       ask: { library.request = $0 },
                       select: { extending in
                           selection = library.selecting(item, in: file, from: selection, listed: listed, keys: extending ? NSEvent.modifierFlags : [])
                       },
                       perform: { edit in Task { await library.perform(edit, on: file.url) } },
                       place: place, summary: summary, status: outline.shownStatus(of: item))
            .disabled(library.isBusy)
    }
}

/// A calendar's color, moved toward the text color so that pale ones can be read on white and dark ones on black.
struct EventColor: ShapeStyle {
    let color: Color

    func resolve(in environment: EnvironmentValues) -> Color {
        let isDark = environment.colorScheme == .dark
        return Color(nsColor: NSColor(color).blended(withFraction: isDark ? 0.25 : 0.45, of: isDark ? .white : .black) ?? NSColor(color))
    }
}

/// A section of the Agenda screen that folds up under its title.
struct AgendaCard<Accessory: View, Content: View>: View {
    let title: String
    let icon: String
    let fontSize: Double
    /// Shown while it is folded.
    let count: Int
    @Binding var isFolded: Bool
    /// Shown beside the title while it is folded.
    var whenFolded: Text?
    @ViewBuilder let accessory: Accessory
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Button { isFolded.toggle() } label: {
                    HStack(spacing: 8) {
                        Image(systemName: icon).font(.system(size: fontSize * 1.15)).frame(width: max(26, fontSize * 1.8))
                        Text(title).font(.system(size: fontSize * 1.35, weight: .bold, design: .serif))
                        Image(systemName: "chevron.right").font(.system(size: fontSize * 0.75, weight: .semibold)).foregroundStyle(.secondary)
                            .rotationEffect(.degrees(isFolded ? 0 : 90))
                        if isFolded { HiddenCount(count: count).padding(.leading, -8) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(title)
                .accessibilityValue(isFolded ? "Collapsed" : "Expanded")
                .accessibilityAddTraits(.isHeader)
                .help(isFolded ? "Show \(title)" : "Hide \(title)")
                Spacer(minLength: 12)
                if isFolded, let whenFolded { whenFolded.font(.system(size: fontSize)).lineLimit(1).padding(.trailing, 4) }
                accessory
            }
            .padding(.horizontal, 6)
            if !isFolded {
                // Lazy, because a search can find hundreds of tasks.
                LazyVStack(alignment: .leading, spacing: 0) { content }.padding(.top, 10)
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Color.primary.opacity(0.1)) }
    }
}

/// The usual pin of a map, which SF Symbols doesn't have. The same as on the phone page, on a grid of 24.
private struct MapPin: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 12, y: 21))
        path.addCurve(to: CGPoint(x: 5, y: 9.5), control1: CGPoint(x: 12, y: 21), control2: CGPoint(x: 5, y: 14.8))
        path.addArc(center: CGPoint(x: 12, y: 9.5), radius: 7, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
        path.addCurve(to: CGPoint(x: 12, y: 21), control1: CGPoint(x: 19, y: 14.8), control2: CGPoint(x: 12, y: 21))
        path.closeSubpath()
        path.addEllipse(in: CGRect(x: 9.5, y: 7, width: 5, height: 5))
        return path.applying(CGAffineTransform(translationX: rect.minX, y: rect.minY).scaledBy(x: rect.width / 24, y: rect.height / 24))
    }
}

/// What `doing` logged on a day.
private struct DoingDay: View {
    let day: Date
    let today: Date
    /// Changes every minute, when today's log is read again.
    let minute: Date
    let isBusy: Bool
    let fontSize: Double
    @Binding var isFolded: Bool
    @State private var entries: [DoingEntry]?
    @State private var failed = false
    @State private var reloads = 0
    @Environment(\.theme) private var theme

    private struct Key: Equatable { let minute: Date?, isBusy: Bool, reloads: Int }

    var body: some View {
        AgendaCard(title: "Doing", icon: "pencil.and.scribble", fontSize: fontSize, count: entries?.count ?? 0, isFolded: $isFolded) {
            Button("Reload", systemImage: "arrow.clockwise") { reloads += 1 }.labelStyle(.iconOnly).buttonStyle(.borderless).help("Read the doing log again")
        } content: {
            if Doing.binary == nil {
                message("doing isn’t installed.")
            } else if day > today {
                message("Nothing logged yet.")
            } else if failed {
                message("Couldn’t read the doing log.")
            } else if let entries {
                if entries.isEmpty { message(day == today ? "Nothing logged yet today." : "Nothing was logged.") }
                ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in row(entry) }
            } else {
                ProgressView().controlSize(.small).padding(.leading, 12)
            }
        }
        .task(id: Key(minute: day == today ? minute : nil, isBusy: isBusy, reloads: reloads)) {
            // The log is still changing while an edit is under way, and needn't be read for a window nobody sees.
            guard !isBusy, Doing.binary != nil, day <= today, entries == nil || NSApp.occlusionState.contains(.visible) else { return }
            let found = await Doing.entries(on: day)
            guard !Task.isCancelled else { return }
            failed = found == nil
            entries = found
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in reloads += 1 }
    }

    private func message(_ text: String) -> some View { Text(text).font(.system(size: fontSize)).foregroundStyle(.tertiary).padding(.leading, 12).padding(.vertical, 4) }

    private func row(_ entry: DoingEntry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            // The widest time there is keeps the titles in line.
            ZStack(alignment: .trailing) {
                Text(Self.widest).hidden()
                Text(entry.start.formatted(date: .omitted, time: .shortened)).foregroundStyle(.secondary)
            }
            .monospacedDigit()
            icon(entry)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(ItemText.linked(entry.title)).fontWeight(.medium).fixedSize(horizontal: false, vertical: true)
                    Text(entry.section).font(.system(size: fontSize * 0.8)).foregroundStyle(.secondary).lineLimit(1)
                }
                ForEach(Array(entry.noteLines.enumerated()), id: \.offset) { _, line in
                    Text("•  ").foregroundStyle(.tertiary) + Text(ItemText.linked(line)).foregroundStyle(.secondary)
                }
                .font(theme.font(fontSize * 0.9))
                .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .font(theme.font(fontSize))
        .tint(theme.linkColor)
        .textSelection(.enabled)
        .padding(.leading, 12)
        .padding(.vertical, 5)
        .help(entry.end.map { "Finished \($0.formatted(date: Calendar.current.isDate($0, inSameDayAs: day) ? .omitted : .abbreviated, time: .shortened))" } ?? "")
    }

    private func icon(_ entry: DoingEntry) -> some View {
        let (name, words, color): (String, String, Color) = switch entry.mark {
        case .place: ("", "Place", .teal)
        case .later: ("lightbulb", "For later", .yellow)
        case .meeting: ("calendar", entry.isRunning ? "Meeting, in progress" : "Meeting", entry.isRunning ? .orange : .blue)
        case .done: ("checkmark.circle.fill", "Finished", .green)
        case .flagged: ("star.fill", "Flagged, in progress", .orange)
        case .running: ("circle.lefthalf.filled", "In progress", .orange)
        }
        return Group {
            if entry.mark == .place {
                MapPin().stroke(style: StrokeStyle(lineWidth: fontSize * 0.1, lineCap: .round, lineJoin: .round))
                    .frame(width: fontSize * 1.2, height: fontSize * 1.2)
                    .alignmentGuide(.firstTextBaseline) { $0.height * 0.82 }
                    .contentShape(Rectangle())
                    .accessibilityElement()
            } else {
                Image(systemName: name)
            }
        }
        .foregroundStyle(color).frame(width: fontSize * 1.4).help(words).accessibilityLabel(words)
    }

    private static let widest = Calendar.current.date(bySettingHour: 22, minute: 58, second: 0, of: Date())!.formatted(date: .omitted, time: .shortened)
}
