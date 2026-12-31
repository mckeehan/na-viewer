import AppKit
import Network
import NAWeb
import SwiftUI
import TaskPaperKit

/// Serves the web API and the page for phones, when the user turns that on. Every request for data needs the key of a paired device.
@MainActor @Observable
final class WebServer {
    static let setting = "webAccess", portSetting = "webPort", networkSetting = "webFromNetwork"
    static let usualPort = 8470
    private static let devicesKey = "webDevices", additionsKey = "webAdditions"

    enum Status: Equatable { case off, starting, on(port: Int), failed(String) }
    private(set) var status = Status.off
    private(set) var devices: [Device] {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(devices), forKey: Self.devicesKey) }
    }
    @ObservationIgnored private var additions: Additions {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(additions), forKey: Self.additionsKey) }
    }
    /// The code on screen while a device is being paired.
    private(set) var pairing: PairingCode?

    @ObservationIgnored private let library: Library
    @ObservationIgnored private let sidebar: SidebarStore
    @ObservationIgnored private let calendars: Calendars
    /// What was logged, by day, as read lately, since phones ask again every half minute and `doing` takes a second when the log can’t be read directly.
    @ObservationIgnored private var logs: [String: (read: Date, log: Log)] = [:]
    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var connections: [ObjectIdentifier: NWConnection] = [:]
    @ObservationIgnored private var activity: NSObjectProtocol?

    init(library: Library, sidebar: SidebarStore, calendars: Calendars) {
        (self.library, self.sidebar, self.calendars) = (library, sidebar, calendars)
        devices = UserDefaults.standard.data(forKey: Self.devicesKey).flatMap { try? JSONDecoder().decode([Device].self, from: $0) } ?? []
        additions = UserDefaults.standard.data(forKey: Self.additionsKey).flatMap { try? JSONDecoder().decode(Additions.self, from: $0) } ?? Additions()
        restart()
    }

    // MARK: Turning it on and off

    /// Follows the settings: stops, and starts again if it is turned on.
    func restart() {
        listener?.stateUpdateHandler = nil
        listener?.cancel()
        connections.values.forEach { $0.cancel() }
        connections = [:]
        (listener, status) = (nil, .off)
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil

        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: Self.setting) else { return pairing = nil }
        let number = defaults.object(forKey: Self.portSetting) == nil ? Self.usualPort : defaults.integer(forKey: Self.portSetting)
        guard (1024...65535).contains(number), let port = NWEndpoint.Port(rawValue: UInt16(number)) else { return status = .failed("Choose a port from 1024 to 65535.") }
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        let isForAll = defaults.bool(forKey: Self.networkSetting)
        if !isForAll { parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: port) }
        do {
            let listener = isForAll ? try NWListener(using: parameters, on: port) : try NWListener(using: parameters)
            listener.newConnectionHandler = { [weak self] connection in MainActor.assumeIsolated { self?.accept(connection) } }
            listener.stateUpdateHandler = { [weak self] state in MainActor.assumeIsolated { self?.changed(to: state, number) } }
            self.listener = listener
            status = .starting
            listener.start(queue: .main)
            // Answers promptly in the background, but lets the Mac sleep as usual.
            activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Serving the web app")
        } catch { status = .failed(error.localizedDescription) }
    }

    private func changed(to state: NWListener.State, _ port: Int) {
        switch state {
        case .ready: status = .on(port: port)
        case .waiting(let error), .failed(let error):
            listener?.cancel()
            listener = nil
            status = .failed(error == .posix(.EADDRINUSE) ? "Another program is using port \(port). Choose a different one." : error.localizedDescription)
        default: break
        }
    }

    // MARK: Devices

    func startPairing() { pairing = PairingCode() }
    func stopPairing() { pairing = nil }
    func remove(_ device: Device) { devices.removeAll { $0.id == device.id || $0.owner == device.id } }

    private struct Pairing: Decodable {
        let code: String, name: String
        /// `read` for a key that can't change anything.
        let only: String?
    }

    private func pair(_ request: HTTPRequest) throws -> HTTPResponse {
        let sent = try request.json(Pairing.self)
        guard sent.only == nil || sent.only == "read" else { throw HTTPResponse.problem(400, "“only” can be “read”, or left out.") }
        guard pairing?.isOver() == false else {
            pairing = nil
            throw HTTPResponse.problem(403, "Choose Pair a Device in NA Viewer’s settings on your Mac, then type the code it shows.")
        }
        guard pairing?.accepts(sent.code) == true else {
            if pairing?.isSpent == true { pairing = nil }
            throw HTTPResponse.problem(403, "That isn’t the code on your Mac.")
        }
        pairing = nil
        let (device, key) = Device.new(sent.name, onlyReads: sent.only == "read")
        devices.append(device)
        return .json(["key": key])
    }

    /// A key for a Shortcut on that device, which can only add actions.
    private func shortcut(for owner: Device) throws -> [String: String] {
        guard let file = Capture.file(in: library) else { throw HTTPResponse.problem(404, "na doesn’t know any todo files yet.") }
        let (device, key) = Device.new("Shortcut on \(owner.name)", onlyAddsFor: owner.id)
        // A new one takes the place of any made before.
        devices = devices.filter { $0.owner != owner.id } + [device]
        return ["key": key, "file": file.name]
    }

    /// The paired device whose key the request has.
    private func sender(of request: HTTPRequest) -> Device? {
        guard let key = request.key, let i = devices.firstIndex(where: { $0.has(key) }) else { return nil }
        // Saved at most once a minute.
        if devices[i].seen.map({ Date().timeIntervalSince($0) > 60 }) ?? true { devices[i].seen = Date() }
        return devices[i]
    }

    // MARK: Connections

    private func accept(_ connection: NWConnection) {
        guard connections.count < 40 else { return connection.cancel() }
        let id = ObjectIdentifier(connection)
        connections[id] = connection
        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                switch state {
                case .failed: connection.cancel()
                case .cancelled: self?.connections[id] = nil
                default: break
                }
            }
        }
        connection.start(queue: .main)
        receive(on: connection, Data())
        // One that never finishes its request, or never takes the answer, isn't kept.
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { connection.cancel() }
    }

    private func receive(on connection: NWConnection, _ earlier: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isOver, error in
            MainActor.assumeIsolated {
                guard let self else { return connection.cancel() }
                let all = earlier + (data ?? Data())
                do {
                    if let request = try HTTPRequest.read(all) {
                        Task { self.send(await self.answer(request), on: connection) }
                    } else if isOver || error != nil {
                        connection.cancel()
                    } else {
                        self.receive(on: connection, all)
                    }
                } catch { self.send(error as? HTTPResponse ?? .problem(400, "The request can’t be read."), on: connection) }
            }
        }
    }

    private func send(_ response: HTTPResponse, on connection: NWConnection) {
        connection.send(content: response.data, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
    }

    // MARK: Requests

    private func answer(_ request: HTTPRequest) async -> HTTPResponse {
        do {
            guard request.path.hasPrefix("/api/") else {
                guard request.method == "GET" else { throw HTTPResponse.problem(405, "Only GET works here.") }
                return try WebPage.file(request.path, icon: Self.icon)
            }
            if request.method == "POST", request.path == "/api/pair" { return try pair(request) }
            guard let sender = sender(of: request) else { throw HTTPResponse.problem(401, "This device isn’t paired with NA Viewer.") }
            guard sender.may(request) else { throw HTTPResponse.problem(403, "This key can \(sender.limit ?? "").") }
            library.refresh()
            switch (request.method, request.path) {
            case ("GET", "/api/home"): return .json(home)
            case ("GET", "/api/everything"): return .json(try await everything())
            case ("GET", "/api/list"): return .json(try list(request.query))
            case ("GET", "/api/markdown"): return HTTPResponse(type: "text/markdown", body: Data(try markdown(request.query).utf8))
            case ("GET", "/api/agenda"): return .json(agenda([try day(request.query)])[0])
            case ("GET", "/api/doing"): return .json(await log(try day(request.query)))
            case ("POST", "/api/add"): return .json(try await add(try request.json(WebAddition.self)))
            case ("POST", "/api/capture"): return .text(try await add(try request.json(WebAddition.self)).summary)
            case ("POST", "/api/shortcut"): return .json(try shortcut(for: sender))
            case ("POST", "/api/change"): return .json(try await change(try request.json(WebChange.self)))
            case ("POST", "/api/project"): return .json(try await change(try request.json(WebProjectChange.self)))
            case ("POST", "/api/reminder"): return .json(try await tick(try request.json(Ticking.self)))
            case ("POST", "/api/undo"): return .json(try await undo(try request.json(Undo.self)))
            default: throw HTTPResponse.problem(404, "There is nothing here.")
            }
        } catch {
            let problem = error as? HTTPResponse ?? .problem(400, error.localizedDescription)
            return ["/api/capture", "/api/markdown"].contains(request.path) ? problem.inWords : problem
        }
    }

    private static func icon(_ size: Int) -> Data? {
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        // Phones round the corners themselves, and show transparent ones as black.
        NSColor(red: 0.11, green: 0.12, blue: 0.16, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: size, height: size).fill()
        NSApp.applicationIconImage.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
        return bitmap.representation(using: .png, properties: [:])
    }

    // MARK: Reading

    private struct Home: Encodable {
        struct View: Encodable { let id: String, title: String, color: String, count: Int, isShown: Bool }
        struct Review: Encodable {
            let isDue: Bool, last: WebItem.When?, next: WebItem.When?
            /// Its own schedule, or empty for the usual one.
            let every: String
            let isScheduled: Bool, step: String, isStuck: Bool
        }
        struct Project: Encodable { let path: String, title: String, depth: Int, count: Int, status: String?, isOnHold: Bool, until: WebItem.When?, review: Review? }
        struct File: Encodable { let file: String, name: String, count: Int, projects: [Project] }
        let views: [View], files: [File]
        /// The list under the agenda, unless the device has its own choice.
        let agendaView: String?
        /// How often projects are reviewed unless they say otherwise, and what else there is to choose.
        let usualReview: String, reviewChoices: [String]
    }

    private var home: Home {
        let open = try! Query("@type = task and \(Filters.notFinished)")
        let rows = sidebar.rows(library.savedSearches).filter { $0.problem == nil }, now = library.now
        let usual = UserDefaults.standard.string(forKey: ReviewView.setting) ?? ReviewView.usualAtFirst
        return Home(
            views: rows.map {
                .init(id: $0.id, title: $0.view.title, color: $0.view.tint.rawValue, count: library.count($0.view.fullQuery, withArchive: false), isShown: $0.isShown)
            },
            files: library.files.map { file in
                let outline = file.outline, tasks = Set(open.evaluate(outline, now: now))
                let reviews = Dictionary(outline.reviews(every: usual.isEmpty ? nil : usual, now: now).map { ($0.project, $0) }, uniquingKeysWith: { a, _ in a })
                let projects = outline.projects.filter { outline.isLive($0.id) && !outline.isRecord($0.id) }.map { project in
                    let status = outline.status(of: project.id)
                    return Home.Project(path: outline.naPath(of: project.id), title: project.words, depth: outline.ancestors(of: project.id).count,
                                        count: tasks.intersection(outline.descendants(of: project.id)).count,
                                        status: status.isOnHold ? "On hold" : status.until.flatMap { $0.date > now ? "Until " + $0.midSentence : nil },
                                        isOnHold: status.isOnHold, until: status.until.map { .init($0, now) },
                                        review: reviews[project.id].map { review in
                                            .init(isDue: review.isDue, last: review.last.map { .init($0, now) }, next: review.next.map { .init($0, now) }, every: review.own ?? "",
                                                  isScheduled: review.every != nil, step: review.step.words, isStuck: review.step == .missing)
                                        })
                }
                return .init(file: file.url.path, name: file.name, count: tasks.filter(outline.isLive).count, projects: projects)
            },
            agendaView: AgendaLine.search(rows, UserDefaults.standard.string(forKey: AgendaLine.searchSetting) ?? "")?.id,
            usualReview: usual, reviewChoices: ReviewView.choices)
    }

    private struct List: Encodable {
        struct Section: Encodable { let title: String, items: [WebItem] }
        let title: String, empty: String, count: Int, sections: [Section]
        /// How many more there are in Archive, or how many of these are when it was asked for.
        let archived: Int
    }
    private static let limit = 500

    /// Whether to include Archive. Devices choose for themselves, whatever the window shows.
    private func wantsArchive(_ query: [String: String]) -> Bool { query["archive"] == "1" }

    /// The items of a view, a file or a project, those matching a search, or a mix of these.
    private func list(_ query: [String: String]) throws -> List {
        var title = "Search", empty = "Nothing matches.", searches: [String] = []
        if let id = query["view"] {
            guard let view = sidebar.rows(library.savedSearches).first(where: { $0.id == id && $0.problem == nil })?.view else { throw HTTPResponse.problem(404, "That list is no longer there.") }
            (title, empty) = (view.title, view.emptyMessage)
            searches.append(view.fullQuery)
        }
        var files = library.files
        if let path = query["file"] {
            files = [try file(path)]
            (title, empty) = (files[0].name, "Nothing is left to do here.")
        }
        if let q = query["q"]?.trimmingCharacters(in: .whitespaces), !q.isEmpty { searches.append(q) }
        else if query["view"] == nil { searches.append("@type = task and \(Filters.notFinished)") }
        let queries = try searches.map { try Query($0) }

        var count = 0, archived = 0
        var sections: [List.Section] = []
        for file in files {
            let outline = file.outline
            var scope = Set(outline.items.indices)
            if let path = query["project"] {
                guard let project = outline.projects.first(where: { outline.naPath(of: $0.id) == path }) else { throw HTTPResponse.problem(404, "That project is no longer there.") }
                scope = Set(outline.descendants(of: project.id))
                title = project.words
            }
            let archive = outline.hiddenArchive(from: searches)
            var found = outline.listed(queries.reduce(scope) { $0.intersection($1.evaluate(outline, now: library.now)) }).sorted()
                .filter { outline.items[$0].type != .note && !outline.isRecord($0) && (query["file"] == nil || outline.isLive($0) || archive.contains($0)) }
            archived += found.count(where: archive.contains)
            if !wantsArchive(query) { found.removeAll(where: archive.contains) }
            count += found.count
            let items = found.prefix(max(0, Self.limit - sections.reduce(0) { $0 + $1.items.count })).map { web(outline.items[$0], file) }
            if !items.isEmpty { sections.append(.init(title: file.name, items: Array(items))) }
        }
        return List(title: title, empty: empty, count: count, sections: sections, archived: archived)
    }

    /// One of the lists as Markdown, by its name or id: na's saved search `available` unless another is asked for, or Next Actions without it.
    private func markdown(_ query: [String: String]) throws -> String {
        guard let grouping = MarkdownList.Grouping(rawValue: query["by"] ?? "tag") else { throw HTTPResponse.problem(400, "“by” can be “tag” or “project”.") }
        let views = sidebar.rows(library.savedSearches).filter { $0.problem == nil }
        func named(_ name: String) -> ActionView? {
            (views.first { [name, "na:" + name].contains($0.id) } ?? views.first { $0.view.title.caseInsensitiveCompare(name) == .orderedSame })?.view
        }
        guard let view = query["view"].map(named) ?? named("available") ?? named("next") else {
            throw HTTPResponse.problem(404, "There is no such list. There are: \(views.map { $0.id.hasPrefix("na:") ? String($0.id.dropFirst(3)) : $0.id }.joined(separator: ", ")).")
        }
        let search = try Query(view.fullQuery)
        let files = library.files.map { file in
            let outline = file.outline, archive = wantsArchive(query) ? [] : outline.hiddenArchive(from: [view.fullQuery])
            return MarkdownList.File(name: file.name, outline: outline, found: search.evaluate(outline, now: library.now).filter { !archive.contains($0) && outline.items[$0].type == .task && !outline.isRecord($0) }.sorted())
        }
        return MarkdownList(files, now: library.now).text(title: view.title, empty: view.emptyMessage, by: grouping)
    }

    /// What a device keeps, to show when the Mac can't be reached. The agenda is that of yesterday and the days ahead, by date.
    private struct Everything: Encodable { let home: Home, views: [String: List], files: [String: List], agenda: [String: Agenda], doing: [String: Log] }

    private func everything() async throws -> Everything {
        let calendar = Calendar.current, today = calendar.startOfDay(for: library.now)
        let days = (-1...7).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        // First, as the files can change while `doing` runs.
        var doing: [String: Log] = [:]
        for day in days.prefix(2) { doing[Self.name(day)] = await log(day) }
        let home = home
        return Everything(home: home, views: Dictionary(try home.views.map { ($0.id, try list(["view": $0.id])) }, uniquingKeysWith: { a, _ in a }),
                          files: Dictionary(try home.files.map { ($0.file, try list(["file": $0.file])) }, uniquingKeysWith: { a, _ in a }),
                          agenda: Dictionary(agenda(days).map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a }), doing: doing)
    }

    private struct Agenda: Encodable {
        struct Event: Encodable { let title: String, calendar: String, details: String, color: String }
        struct Reminder: Encodable {
            let id: String, title: String, note: String, list: String, color: String, due: WebItem.When?, repeats: String?
            /// As in the Reminders app: 1 is the highest, 9 the lowest and 0 none.
            let priority: Int
        }
        /// An event, a reminder, or an item and why it is listed.
        struct Line: Encodable {
            var event: Event?, reminder: Reminder?, item: WebItem?, reason: String?
            /// When it is, in words and in milliseconds since 1970. Nil for the whole day.
            let label: String?, clock: String?, time: Double?
            /// Whether it is something to be ready for.
            let isAhead: Bool
        }
        /// As in 2026-12-24.
        let day: String, lines: [Line]
        /// `on`, `off`, or `denied` by macOS.
        let events: String
        /// Whether there is a doing log to ask for.
        let hasLog: Bool
    }

    private static func name(_ day: Date) -> String { TagDate(day, hasTime: false).text }

    /// The day asked for, or today.
    private func day(_ query: [String: String]) throws -> Date {
        guard let text = query["day"], !text.isEmpty else { return Calendar.current.startOfDay(for: library.now) }
        guard text.wholeMatch(of: #/\d{4}-\d{2}-\d{2}/#) != nil, let day = DateParser().parse(text) else { throw HTTPResponse.problem(400, "“day” is a date such as 2026-12-24.") }
        return day
    }

    /// The agenda of some days in a row.
    private func agenda(_ days: [Date]) -> [Agenda] {
        guard let first = days.first, let last = days.last, let end = Calendar.current.date(byAdding: .day, value: 1, to: last) else { return [] }
        let files = library.files, found = calendars.events(in: DateInterval(start: first, end: end))
        let events = !UserDefaults.standard.bool(forKey: Calendars.setting) ? "off" : found == nil ? "denied" : "on"
        return days.map { day in
            let lines = AgendaLine.lines(files.map(\.outline), found ?? [], library.reminders.open, on: day, now: library.now).compactMap { line -> Agenda.Line? in
                let clock = line.time?.formatted(date: .omitted, time: .shortened), time = line.time.map { $0.timeIntervalSince1970 * 1000 }, isAhead = line.isAhead(on: day)
                switch line {
                case .event(let event, _):
                    return .init(event: .init(title: event.title, calendar: event.calendar, details: event.details, color: Self.hex(event.color)),
                                 label: clock == nil ? nil : event.times(on: day), clock: clock, time: time, isAhead: isAhead)
                case .entry(let entry):
                    let file = files[entry.file]
                    return .init(item: web(file.outline.items[entry.item], file), reason: "\(entry.reason)", label: clock, clock: clock, time: time, isAhead: isAhead)
                case .reminder(let reminder, _):
                    return .init(reminder: .init(id: reminder.id, title: reminder.title, note: reminder.note, list: reminder.list, color: Self.hex(reminder.color),
                                                 due: reminder.due.map { .init($0, library.now) }, repeats: reminder.repeats, priority: reminder.priority),
                                 label: clock, clock: clock, time: time, isAhead: isAhead)
                }
            }
            return Agenda(day: Self.name(day), lines: lines, events: events, hasLog: Doing.isOn)
        }
    }

    private static func hex(_ color: Color) -> String {
        guard let c = NSColor(color).usingColorSpace(.sRGB) else { return "#808080" }
        return "#" + [c.redComponent, c.greenComponent, c.blueComponent].map { String(format: "%02x", Int((min(max($0, 0), 1) * 255).rounded())) }.joined()
    }

    /// What `doing` logged on a day. Without entries when it can't be read.
    private struct Log: Encodable {
        struct Entry: Encodable { let time: String, title: String, section: String, notes: [String], mark: String, isRunning: Bool }
        let entries: [Entry]?
    }

    private func log(_ day: Date) async -> Log {
        let name = Self.name(day)
        guard Doing.isOn, day <= library.now else { return Log(entries: []) }
        if let kept = logs[name], Date().timeIntervalSince(kept.read) < 20 { return kept.log }
        let log = Log(entries: await Doing.entries(on: day)?.map {
            .init(time: $0.start.formatted(date: .omitted, time: .shortened), title: $0.title, section: $0.section, notes: $0.noteLines, mark: $0.mark.rawValue, isRunning: $0.isRunning)
        })
        logs = logs.filter { Date().timeIntervalSince($0.value.read) < 20 }
        logs[name] = (Date(), log)
        return log
    }

    private func web(_ item: Item, _ file: TodoFile) -> WebItem { WebItem(item, in: file.outline, file: file.url.path, now: library.now) }

    /// Only the todo files na knows can be reached.
    private func file(_ path: String) throws -> TodoFile {
        guard let file = library.files.first(where: { $0.url.path == path }) else { throw HTTPResponse.problem(404, "That todo file is no longer there.") }
        return file
    }

    // MARK: Changing

    private struct Done: Encodable {
        let summary: String
        /// Names the change, to undo it.
        let change: UUID?
        /// The item as it is now, if it is still there.
        let item: WebItem?
        /// What could become its project's next action, now that this one is closed.
        var next: WebItem?
    }
    private struct Undo: Decodable { let change: UUID }
    /// A reminder as the device saw it.
    private struct Ticking: Decodable { let id: String, title: String, due: String? }

    /// Finishes a reminder. Only those in the lists shown can be reached.
    private func tick(_ ticking: Ticking) async throws -> Done {
        try await library.whenFree()
        await library.reminders.settle()
        // One that repeats keeps its id, so asking twice would skip a time.
        guard let reminder = library.reminders.open.first(where: { $0.id == ticking.id }), reminder.title == ticking.title, reminder.due?.text == ticking.due else {
            throw HTTPResponse.problem(409, "That reminder has changed since, so nothing was saved. Here is how it is now.")
        }
        let change = try library.tickNow(reminder)
        await library.reminders.settle()
        return done(change, nil)
    }

    private func add(_ addition: WebAddition) async throws -> Done {
        try await library.whenFree()
        if let id = addition.id {
            guard (1...64).contains(id.count) else { throw HTTPResponse.problem(400, "That id is too long.") }
            if additions.has(id) { return Done(summary: "Already added", change: nil, item: nil) }
        }
        guard let file = try addition.file.map(file) ?? Capture.file(in: library) else { throw HTTPResponse.problem(404, "na doesn’t know any todo files yet.") }
        let change = try await library.make(try addition.edit(in: file.outline), on: file.url)
        if let id = addition.id { additions.add(id) }
        return done(change, nil)
    }

    private func change(_ change: WebChange) async throws -> Done {
        try await library.whenFree()
        let old = try file(change.file), item = try change.item(in: old.outline)
        guard let edit = try change.edit(in: old.outline) else { return Done(summary: "Nothing to change", change: nil, item: web(item, old)) }
        let made = try await library.make(edit, on: old.url)
        let new = try file(change.file), items = new.outline.items
        // It stays on its line, unless it was moved.
        let now = if case .move = edit { items.first { $0.text == item.text } } else { items.indices.contains(item.id) ? items[item.id] : nil }
        logs = [:]
        var done = done(made, now.map { web($0, new) })
        if let made, made.id == library.lastChange?.id { done.next = library.following.map { web($0.item, $0.file) } }
        return done
    }

    private func change(_ change: WebProjectChange) async throws -> Done {
        try await library.whenFree()
        let file = try file(change.file)
        return done(try await library.make(try change.edit(in: file.outline), on: file.url), nil)
    }

    private func done(_ change: Library.Change?, _ item: WebItem?) -> Done { Done(summary: change?.summary ?? "Nothing to change", change: change?.id, item: item) }

    private func undo(_ undo: Undo) async throws -> [String: String] {
        try await library.whenFree()
        guard library.lastChange?.id == undo.change else { throw HTTPResponse.problem(409, "Something else has changed since, so that can’t be undone here.") }
        try await library.takeBack()
        await library.reminders.settle()
        logs = [:]
        return ["summary": "Undone"]
    }
}
