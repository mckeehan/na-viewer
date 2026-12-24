import XCTest
import TaskPaperKit
@testable import NAWeb

final class HTTPTests: XCTestCase {
    private func read(_ text: String) throws -> HTTPRequest? { try HTTPRequest.read(Data(text.utf8)) }
    private func status(_ text: String) -> Int? {
        do { _ = try read(text); return nil } catch { return (error as? HTTPResponse)?.status }
    }

    func testReadsARequest() throws {
        let whole = "POST /api/list?view=na%3Awork&q=a+b HTTP/1.1\r\nHost: x\r\nAuthorization: Bearer abc\r\nContent-Type: application/json\r\nContent-Length: 9\r\n\r\n{\"a\":\"é\"}"
        // Arriving in pieces: nothing until the last byte.
        for n in 0..<whole.utf8.count { if n != whole.utf8.count - 1 { XCTAssertNil(try HTTPRequest.read(Data(whole.utf8.prefix(n)))) } }
        let request = try XCTUnwrap(read(whole))
        XCTAssertEqual(request.method, "POST")
        XCTAssertEqual(request.path, "/api/list")
        XCTAssertEqual(request.query, ["view": "na:work", "q": "a b"])
        XCTAssertEqual(request.key, "abc")
        XCTAssertEqual(request.body.count, 9)
    }

    func testRefusesWhatItCantRead() {
        XCTAssertEqual(status("nonsense\r\n\r\n"), 400)
        XCTAssertEqual(status("GET http://elsewhere/ HTTP/1.1\r\n\r\n"), 400)
        XCTAssertEqual(status("GET / HTTP/1.1\r\nBad Name: x\r\n\r\n"), 400)
        for length in ["-1", "+5", "x", "", "99999999999999999999"] { XCTAssertEqual(status("POST / HTTP/1.1\r\nContent-Length: \(length)\r\n\r\n"), 400, length) }
        XCTAssertEqual(status("POST / HTTP/1.1\r\nContent-Length: 1\r\nContent-Length: 2\r\n\r\n"), 400)
        XCTAssertEqual(status("POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n"), 411)
        XCTAssertEqual(status("POST / HTTP/1.1\r\nContent-Length: 9999999\r\n\r\n"), 413)
        XCTAssertEqual(status("GET / HTTP/1.1\r\nX: " + String(repeating: "a", count: 20_000)), 431)
    }

    func testOnlyTakesJSON() throws {
        let form = try XCTUnwrap(read("POST / HTTP/1.1\r\nContent-Type: text/plain\r\nContent-Length: 2\r\n\r\n{}"))
        XCTAssertThrowsError(try form.json([String: String].self)) { XCTAssertEqual(($0 as? HTTPResponse)?.status, 415) }
    }
}

final class DeviceTests: XCTestCase {
    func testKeys() throws {
        let (device, key) = Device.new("  My\niPhone ")
        XCTAssertEqual(device.name, "My iPhone")
        XCTAssertGreaterThan(key.count, 40)
        XCTAssertTrue(device.has(key))
        XCTAssertFalse(device.has(key + "x"))
        XCTAssertFalse(device.has(""))
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(device), as: UTF8.self).contains(key))
        XCTAssertNotEqual(Device.new("a").key, Device.new("a").key)
    }

    func testPairingCodeEnds() {
        let now = Date()
        var code = PairingCode(now: now)
        XCTAssertTrue(code.accepts(code.spaced.lowercased(), now: now))
        XCTAssertFalse(code.accepts(code.code, now: now.addingTimeInterval(301)))
        for _ in 0..<10 { XCTAssertFalse(code.accepts("nope", now: now)) }
        XCTAssertFalse(code.accepts(code.code, now: now))
    }
}

final class MessageTests: XCTestCase {
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 15))!
    private let text = "Inbox:\nHome:\n\t- paint @na @due(2026-12-24) @color(red)\n\t\tby the door\n\t\t- buy paint\n\tGarden:\n\t\t- dig\n\t\t- dig\nProject Reviews:\n\tHome:Garden @onhold\n"

    private func change(_ json: String, in source: String? = nil) throws -> String {
        let source = source ?? text, outline = Outline(source)
        let change = try JSONDecoder().decode(WebChange.self, from: Data(json.utf8))
        return try change.edit(in: outline, now: now)?.apply(to: source, now: now) ?? source
    }
    private func add(_ json: String) throws -> String {
        try JSONDecoder().decode(WebAddition.self, from: Data(json.utf8)).edit(in: Outline(text), now: now).apply(to: text, now: now)
    }
    private let paint = #""file":"f","line":2,"text":"- paint @na @due(2026-12-24) @color(red)""#

    func testAnItem() {
        let outline = Outline(text)
        let item = WebItem(outline.items[2], in: outline, file: "f", now: now)
        XCTAssertEqual([item.title, item.project, item.note, item.state, item.due?.label], ["paint", "Home", "by the door", "open", "Tomorrow"])
        XCTAssertEqual(item.tags, [.init(name: "color", value: "red")])
        XCTAssertTrue(item.isNext)
        XCTAssertEqual(WebItem(outline.items[4], in: outline, file: "f", now: now).depth, 1)
        let dig = WebItem(outline.items[6], in: outline, file: "f", now: now)
        XCTAssertEqual(dig.project, "Home:Garden")
        XCTAssertTrue(dig.isWaiting)
    }

    func testChanges() throws {
        XCTAssertTrue(try change("{\(paint),\"state\":\"done\"}").contains("@color(red) @done(2026-12-23 15:00)"))
        XCTAssertTrue(try change("{\(paint),\"title\":\"paint wall\"}").contains("- paint wall @na"))
        XCTAssertTrue(try change("{\(paint),\"due\":\"tomorrow +1 day\"}").contains("@due(2026-12-25)"))
        XCTAssertFalse(try change("{\(paint),\"due\":\"\"}").contains("@due"))
        XCTAssertTrue(try change("{\(paint),\"isToday\":true}").contains("@color(red) @today\n"))
        XCTAssertFalse(try change("{\(paint),\"isNext\":false}").contains("@na"))
        XCTAssertEqual(try change("{\(paint),\"isNext\":true}"), text)
        XCTAssertTrue(try change("{\(paint),\"project\":\"Inbox\"}").hasPrefix("Inbox:\n\t- paint"))
        XCTAssertTrue(try change("{\(paint),\"note\":\"one\\ntwo\"}").contains("\t\tone\n\t\ttwo\n"))
        // Line breaks can't smuggle in lines of their own.
        XCTAssertTrue(try change("{\(paint),\"title\":\"a\\nEvil:\"}").contains("- a Evil: @na"))
        XCTAssertThrowsError(try change("{\(paint),\"note\":\"Evil:\"}"))
        XCTAssertThrowsError(try change("{\(paint),\"due\":\"whenever\"}"))
        XCTAssertThrowsError(try change("{\(paint),\"state\":\"gone\"}"))
        XCTAssertThrowsError(try change("{\(paint)}"))
        XCTAssertThrowsError(try change("{\(paint),\"isToday\":true,\"isFlagged\":true}"))
        XCTAssertThrowsError(try change("{\(paint),\"project\":\"Project Reviews\"}"))
    }

    func testRepeatsAndTags() throws {
        XCTAssertTrue(try change("{\(paint),\"repeat\":\" every  2 weeks\"}").contains("@color(red) @repeat(every 2 weeks)\n"))
        XCTAssertThrowsError(try change("{\(paint),\"repeat\":\"now and then\"}"))
        let repeating = "- a @repeat(every week)\n", a = #""file":"f","line":0,"text":"- a @repeat(every week)""#
        XCTAssertEqual(try change("{\(a),\"repeat\":\"\"}", in: repeating), "- a\n")
        let item = WebItem(Outline(repeating).items[0], in: Outline(repeating), file: "f", now: now)
        XCTAssertEqual(item.repeat, "every week")
        XCTAssertEqual(item.tags, [])
        XCTAssertTrue(try change("{\(paint),\"addTag\":\"@cost(20)\"}").contains("@color(red) @cost(20)\n"))
        XCTAssertTrue(try change("{\(paint),\"addTag\":\"due(tomorrow +1 day)\"}").contains("@due(2026-12-25)"))
        // Naming a tag that is there leaves its value.
        XCTAssertEqual(try change("{\(paint),\"addTag\":\"color\"}"), text)
        XCTAssertFalse(try change("{\(paint),\"removeTag\":\"color\"}").contains("@color"))
        XCTAssertThrowsError(try change("{\(paint),\"addTag\":\"two words\"}"))
    }

    func testProjects() throws {
        func project(_ json: String) throws -> String {
            try JSONDecoder().decode(WebProjectChange.self, from: Data("{\"file\":\"f\",\"project\":\"Home:Garden\",\(json)}".utf8)).edit(in: Outline(text), now: now).apply(to: text, now: now)
        }
        XCTAssertTrue(try project(#""isReviewed":true"#).contains(#/Home:Garden .*@reviewed\(2026-12-23\)/#))
        XCTAssertTrue(try project(#""every":"every 2 weeks""#).contains(#/Home:Garden .*@review\(every 2 weeks\)/#))
        XCTAssertFalse(try project(#""isOnHold":false"#).contains("@onhold"))
        XCTAssertTrue(try project(#""until":"2027-03-01""#).contains("Home:Garden @onhold @deferuntil(2027-03-01)"))
        XCTAssertThrowsError(try project(#""every":"sometimes""#))
        XCTAssertThrowsError(try project(#""until":"whenever""#))
        XCTAssertThrowsError(try project(#""isOnHold":true,"until":"""#))
        XCTAssertThrowsError(try project(#""other":1"#))
    }

    func testFindsTheItemOrRefuses() throws {
        // Moved down by a line.
        XCTAssertTrue(try change("{\(paint),\"isFlagged\":true}", in: "New:\n" + text).contains("@color(red) @flagged"))
        func status(_ json: String) -> Int? { do { _ = try change(json); return nil } catch { return (error as? HTTPResponse)?.status } }
        XCTAssertEqual(status(#"{"file":"f","line":2,"text":"- paint","state":"done"}"#), 409)
        // The same words twice: only when the line is right too.
        XCTAssertNil(status(#"{"file":"f","line":7,"text":"- dig","state":"done"}"#))
        XCTAssertEqual(status(#"{"file":"f","line":2,"text":"- dig","state":"done"}"#), 409)
        XCTAssertEqual(status(#"{"file":"f","line":-1,"text":"- gone","state":"done"}"#), 409)
    }

    func testAShortcutCanOnlyAdd() throws {
        func request(_ line: String) throws -> HTTPRequest { try XCTUnwrap(HTTPRequest.read(Data("\(line) HTTP/1.1\r\n\r\n".utf8))) }
        let phone = Device.new("iPhone").0, (shortcut, key) = Device.new("Shortcut", onlyAddsFor: phone.id)
        XCTAssertTrue(shortcut.has(key))
        XCTAssertTrue(shortcut.may(try request("POST /api/capture")))
        for line in ["GET /api/home", "GET /api/capture", "POST /api/add", "POST /api/change", "POST /api/shortcut", "POST /api/capture/"] {
            XCTAssertFalse(shortcut.may(try request(line)), line)
            XCTAssertTrue(phone.may(try request(line)), line)
        }
        // Devices paired before there were Shortcuts can still do everything.
        let old = #"[{"id":"\(UUID().uuidString)","name":"iPhone","added":0,"hash":"x"}]"#.replacingOccurrences(of: #"\(UUID().uuidString)"#, with: UUID().uuidString)
        XCTAssertEqual(try JSONDecoder().decode([Device].self, from: Data(old.utf8)).map(\.onlyAdds), [false])
        XCTAssertEqual(HTTPResponse.problem(403, "No").inWords, .text("No", status: 403))
    }

    func testAReaderCannotChangeAnything() throws {
        func request(_ line: String) throws -> HTTPRequest { try XCTUnwrap(HTTPRequest.read(Data("\(line) HTTP/1.1\r\n\r\n".utf8))) }
        let (made, key) = Device.new("Laptop", onlyReads: true)
        let reader = try JSONDecoder().decode(Device.self, from: JSONEncoder().encode(made))
        XCTAssertTrue(reader.has(key))
        for line in ["GET /api/markdown", "GET /api/list"] { XCTAssertTrue(reader.may(try request(line)), line) }
        for line in ["POST /api/add", "POST /api/capture", "POST /api/change", "POST /api/undo", "POST /api/shortcut", "PUT /api/list"] { XCTAssertFalse(reader.may(try request(line)), line) }
    }

    func testMarkdown() throws {
        let work = Outline("""
        work:
        \tInbox:
        Inbox:
        \t- GD-7: call *Sam* about snake_case and _this_ @na
        JIRA Tasks:
        \t- GD-1 Fix <b> [x](y) @na @office @flagged @jira(In Progress)
        \t\thttps://jira.test/browse/GD-1
        \t- See https://a.test/x_y_z @waiting @due(2026-12-30)
        \tSub:
        \t\t- parent @office
        \t\t\t- child XX-1 @home @due(2026-12-01)
        """)
        let list = MarkdownList([.init(name: "work", outline: work, found: work.items.filter { $0.type == .task }.map(\.id)), .init(name: "none", outline: Outline("Inbox:"), found: [])],
                                now: DateParser().parse("2026-12-24 09:00")!)
        XCTAssertEqual(list.text(title: "Available", empty: "-", by: .project), """
        # Available

        ## work

        - [ ] [GD-7](https://jira.test/browse/GD-7): call \\*Sam\\* about snake_case and \\_this\\_

        ### JIRA Tasks

        - [/] [GD-1](https://jira.test/browse/GD-1) Fix \\<b> [x\\](y)
        - [?] See <https://a.test/x_y_z> (due 2026-12-30)

        ### JIRA Tasks › Sub

        - [ ] parent
            - [ ] child XX-1 **(due 2026-12-01)**

        """)
        XCTAssertEqual(list.text(title: "Available", empty: "-", by: .tag), """
        - Office
            - [/] [GD-1](https://jira.test/browse/GD-1) Fix \\<b> [x\\](y)
            - [ ] parent

        - Home
            - [ ] child XX-1 due:2026-12-01

        - Other
            - [?] See <https://a.test/x_y_z> due:2026-12-30
            - [ ] [GD-7](https://jira.test/browse/GD-7): call \\*Sam\\* about snake_case and \\_this\\_

        """)
        XCTAssertEqual(MarkdownList([]).text(title: "Work", empty: "Nothing.", by: .tag), "Nothing.\n")
        // Due first, whichever file or line it is on, then by name.
        let files = ["- b10 @x\n- late @x @due(2027-01-07 17:00)", "- b9 @x\n- soon @na @x @due(2026-12-24)"].map(Outline.init)
        XCTAssertEqual(MarkdownList(files.map { .init(name: "f", outline: $0, found: [0, 1]) }).text(title: "", empty: "", by: .tag),
                       "- X\n    - [ ] soon due:2026-12-24\n    - [ ] late due:2027-01-07\n    - [ ] b9\n    - [ ] b10\n")
        XCTAssertEqual(MarkdownList([]).text(title: "Work", empty: "Nothing.", by: .project), "# Work\n\nNothing.\n")
    }

    func testAdditionsAreRemembered() throws {
        var additions = Additions()
        for n in 0..<600 { additions.add("\(n)") }
        additions = try JSONDecoder().decode(Additions.self, from: JSONEncoder().encode(additions))
        XCTAssertTrue(additions.has("599"))
        XCTAssertTrue(additions.has("100"))
        XCTAssertFalse(additions.has("99"))
    }

    func testNothingIsCachedOnTheWay() throws {
        for answer in [try WebPage.file("/app.js", icon: { _ in nil }), .problem(401, "No"), .json(["a": 1])] {
            let head = String(decoding: answer.data, as: UTF8.self)
            XCTAssertTrue(head.contains("\r\nCache-Control: private, no-store, no-transform\r\n"))
            XCTAssertTrue(head.contains("\r\nCDN-Cache-Control: no-store\r\n"))
        }
    }

    func testTheWorkerNamesItsVersion() throws {
        let worker = String(decoding: try WebPage.file("/worker.js", icon: { _ in nil }).body, as: UTF8.self)
        XCTAssertNotNil(worker.range(of: "^const version = '[0-9a-f]{16}'\n", options: .regularExpression))
        let version = worker.dropFirst("const version = '".count).prefix(16)
        let page = String(decoding: try WebPage.file("/", icon: { _ in nil }).body, as: UTF8.self)
        XCTAssertTrue(page.contains("src=\"app.js?v=\(version)\""))
        XCTAssertTrue(page.contains("href=\"app.css?v=\(version)\""))
        XCTAssertThrowsError(try WebPage.file("/worker", icon: { _ in nil }))
    }

    func testAdding() throws {
        XCTAssertTrue(try add(#"{"file":"f","text":"call Sam"}"#).hasPrefix("Inbox:\n\t- call Sam @na\n"))
        XCTAssertTrue(try add(#"{"file":"f","text":"weed","project":"Home:Garden","due":"tomorrow","isToday":true}"#).contains("\t\t- dig\n\t\t- weed @due(2026-12-24) @today @na\n"))
        XCTAssertTrue(try add(#"{"file":"f","text":"a\nEvil:"}"#).hasPrefix("Inbox:\n\t- a Evil: @na\n"))
        XCTAssertThrowsError(try add(#"{"file":"f","text":" "}"#))
        XCTAssertThrowsError(try add(#"{"file":"f","text":"x","project":"Nowhere"}"#))
    }
}
