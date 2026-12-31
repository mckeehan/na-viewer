import XCTest
@testable import TaskPaperKit

final class EditTests: XCTestCase {
    let source = "Inbox:\n\t- one (author) @na\n\t\tnote for one\n\t- two @rotate @na @started(2026-12-23 09:00)\nWork: @hot\n\tBugs:\n\t\t- deep @na\n\tprose\n\nArchive:\n- old @na @done(2026-12-01)\nSearch Definitions:\n\tNext @search(@na and not @done)"
    let now = DateParser().parse("2026-12-23 10:40")!

    /// Applies an edit and returns only the lines that changed, as (line, new text).
    func changes(_ edit: (Outline) -> Edit, _ text: String? = nil) throws -> [String] {
        let before = text ?? source
        let after = try edit(Outline(before)).apply(to: before, now: now).components(separatedBy: "\n")
        return after.difference(from: before.components(separatedBy: "\n")).insertions.map {
            guard case .insert(let n, let line, _) = $0 else { return "" }
            return "\(n)|\(line)"
        }
    }

    func testStartFinishPauseMatchNa() throws {
        XCTAssertEqual(try changes { .start($0.items[1]) }, ["1|\t- one (author) @na @started(2026-12-23 10:40)"])
        XCTAssertEqual(try changes { .finish($0.items[3]) }, ["3|\t- two @rotate @na @started(2026-12-23 09:00) @done(2026-12-23 10:40)"])
        XCTAssertEqual(try changes { .pause($0.items[3]) }, ["3|\t- two @rotate @na"])
        XCTAssertEqual(try changes({ .pause($0.items[0]) }, "- a @started(2026-12-23 09:00) @na"), ["0|- a @na"])
    }

    func testAddKeepsOutlineStructure() throws {
        XCTAssertEqual(try changes { _ in .add("new (paren)", project: nil, at: .start) }, ["1|\t- new (paren) @na"])
        XCTAssertEqual(try changes { _ in .add("- a\n b @na", project: nil, at: .end) }, ["4|\t- a b @na"])
        XCTAssertEqual(try changes { .add("x", project: $0.items[5], at: .start) }, ["6|\t\t- x @na"])
        XCTAssertEqual(try changes { .add("x", project: $0.items[5], at: .end) }, ["7|\t\t- x @na"])
        XCTAssertEqual(try changes { .add("x", project: $0.items[4], at: .end) }, ["5|\t- x @na"])
        XCTAssertEqual(try changes { .add("x", project: $0.items[9], at: .end) }, ["11|- x @na"])
        XCTAssertEqual(try changes({ _ in .add("x", project: nil, at: .end) }, "Work:\n"), ["0|Inbox:", "1|\t- x @na"])
    }

    func testRefusesUnsafeEdits() {
        let o = Outline(source)
        XCTAssertThrowsError(try Edit.start(o.items[3]).apply(to: source))
        XCTAssertThrowsError(try Edit.finish(o.items[10]).apply(to: source))
        XCTAssertThrowsError(try Edit.pause(o.items[1]).apply(to: source))
        XCTAssertThrowsError(try Edit.add("  ", project: nil, at: .start).apply(to: source))
        XCTAssertThrowsError(try Edit.finish(o.items[1]).apply(to: "- inserted above\n" + source))
        XCTAssertThrowsError(try Edit.finish(o.items[10]).apply(to: "short"))
    }

    func testKeepsWindowsLineEndings() throws {
        let s = "Inbox:\r\n\t- a @na\r\n\t- b\r\n"
        XCTAssertEqual(try Edit.finish(Outline(s).items[1]).apply(to: s, now: now), "Inbox:\r\n\t- a @na @done(2026-12-23 10:40)\r\n\t- b\r\n")
    }

    func testTimeSpent() {
        let o = Outline("- a @started(2026-12-23 09:00) @done(2026-12-23 10:20)\n- b @started(2026-12-23 09:00) @done(2026-12-23)\n- c @started(2026-12-23 09:00)")
        XCTAssertEqual(o.items.map(\.timeSpent), [4800, nil, nil])
        XCTAssertEqual(o.items.map(\.isInProgress), [false, false, true])
    }

    func testDoingLink() throws {
        XCTAssertEqual(try changes { .start($0.items[1], doingID: "ab12cd34") }, ["1|\t- one (author) @na @started(2026-12-23 10:40) @doing(ab12cd34)"])
        XCTAssertEqual(try changes({ .pause($0.items[0]) }, "\t- a @na @started(2026-12-23 09:00) @doing(ab12cd34) @x"), ["0|\t- a @na @x"])
        XCTAssertEqual(try changes({ .pause($0.items[0]) }, "- a @doing(ab12cd34)"), ["0|- a"])

        let item = Outline("- fix a|b @rotate @na @priority(5) @doing(ab12cd34) now").items[0]
        XCTAssertEqual(item.doingID, "ab12cd34")
        XCTAssertEqual(DoingLink.title(item, file: URL(filePath: "/x/My-App.taskpaper")), "fix a/b @rotate now @my_app")
        XCTAssertEqual(DoingLink.title(item, file: URL(filePath: "/x/proj/todo.taskpaper")), "fix a/b @rotate now @proj")
        XCTAssertEqual(DoingLink.newID().count, 8)
    }

    func testReopen() throws {
        XCTAssertEqual(try changes({ .reopen($0.items[0]) }, "\t- a @na @started(2026-12-23 09:00) @doing(ab12cd34) @done(2026-12-23 10:00)"), ["0|\t- a @na"])
        XCTAssertThrowsError(try Edit.reopen(Outline(source).items[1]).apply(to: source))
    }

    func testStates() {
        let o = Outline("- a\n- b @started(2026-12-23 09:00)\n- c @waiting\n- d @maybe\n- e @canceled @started(x)\n- f @done @cancelled\n- g @waiting @doing(x)")
        XCTAssertEqual(o.items.map(\.state), [.open, .inProgress, .waiting, .maybe, .cancelled, .done, .inProgress])
    }

    func apply(_ text: String, _ edit: (Outline) throws -> Edit?) throws -> String {
        try XCTUnwrap(edit(Outline(text))).apply(to: text, now: now)
    }

    func testStatusChanges() throws {
        func to(_ s: TaskState, _ t: String) throws -> String { try apply(t) { $0.items[0].edit(to: s) } }
        XCTAssertEqual(try to(.waiting, "- a @started(x) @doing(id) @na"), "- a @na @waiting")
        XCTAssertEqual(try to(.cancelled, "- a @started(x)"), "- a @started(x) @cancelled(2026-12-23 10:40)")
        XCTAssertEqual(try to(.inProgress, "- a @hold"), "- a @started(2026-12-23 10:40)")
        XCTAssertEqual(try to(.inProgress, "- a @started(old) @done(old)"), "- a @started(2026-12-23 10:40)")
        XCTAssertEqual(try to(.done, "- a @canceled"), "- a @done(2026-12-23 10:40)")
        XCTAssertEqual(try to(.open, "- a @maybe @na"), "- a @na")
        XCTAssertNil(Outline("- a").items[0].edit(to: .open))
        for old in ["- a", "- a @started(x)", "- a @waiting", "- a @maybe", "- a @cancelled", "- a @done"] {
            for new in TaskState.allCases where Outline(old).items[0].state != new {
                XCTAssertEqual(Outline(try to(new, old)).items[0].state, new, "\(old) to \(new)")
            }
        }
    }

    func testRename() throws {
        XCTAssertEqual(try apply("\t- a @x(1) b @na") { .rename($0.items[0], " new\n words ") }, "\t- new words @x(1) @na")
        XCTAssertEqual(try apply("- a @na @x(1)") { .rename($0.items[0], "b @x(2)") }, "- b @x(2) @na")
        XCTAssertEqual(try apply("Work: @hot") { .rename($0.items[0], "Home") }, "Home: @hot")
        XCTAssertThrowsError(try apply("- a") { .rename($0.items[0], " ") })
        XCTAssertEqual(Outline("- see @name then @na x").items[0].words, "see then x")
        XCTAssertEqual(Outline("Work: @hot").items[0].words, "Work")
    }

    func testTags() throws {
        XCTAssertEqual(try apply("- a @p(1) @na") { .tag($0.items[0], "p", value: "2") }, "- a @p(2) @na")
        XCTAssertEqual(try apply("- a @p(1) @na") { .tag($0.items[0], "p", value: nil) }, "- a @p @na")
        XCTAssertEqual(try apply("- a") { .tag($0.items[0], "w", value: "Bob (NY)") }, "- a @w(Bob \\(NY\\))")
        XCTAssertEqual(Outline("- a @w(Bob \\(NY\\))").items[0].tag("w")?.value, "Bob (NY)")
        XCTAssertEqual(try apply("- a @p(1) @na") { .untag($0.items[0], "p") }, "- a @na")
        XCTAssertThrowsError(try apply("- a") { .tag($0.items[0], "two words", value: nil) })
    }

    func testNotes() throws {
        let text = "P:\n\t- a\n\t\tone\n\n\t\t\ttwo\n\t\t- sub\n\t\tlate\n\t- b"
        XCTAssertEqual(Outline(text).note(of: 1), "one\n\n\ttwo")
        XCTAssertEqual(try apply(text) { .note($0.items[1], "x\n\n\ty\n") }, "P:\n\t- a\n\t\tx\n\n\t\t\ty\n\t\t- sub\n\t\tlate\n\t- b")
        XCTAssertEqual(try apply(text) { .note($0.items[1], "") }, "P:\n\t- a\n\t\t- sub\n\t\tlate\n\t- b")
        XCTAssertEqual(try apply(text) { .note($0.items[7], "https://x.y/z") }, text + "\n\t\thttps://x.y/z")
        XCTAssertThrowsError(try apply(text) { .note($0.items[1], "fine\n- task") })
        XCTAssertThrowsError(try apply(text) { .note($0.items[1], "See:") })
        XCTAssertEqual(try apply("- a\r\n- b\r\n") { .note($0.items[0], "n") }, "- a\r\n\tn\r\n- b\r\n")
    }

    func testMove() throws {
        let text = "A:\n\t- one\n\t\tnote\n\t- two\nB:\n\t- three\n\tC:\n\t\t- four"
        XCTAssertEqual(try apply(text) { .move($0.items[1], to: $0.items[4]) }, "A:\n\t- two\nB:\n\t- three\n\t- one\n\t\tnote\n\tC:\n\t\t- four")
        XCTAssertEqual(try apply(text) { .move($0.items[1], to: $0.items[6]) }, "A:\n\t- two\nB:\n\t- three\n\tC:\n\t\t- four\n\t\t- one\n\t\t\tnote")
        XCTAssertEqual(try apply(text) { .move($0.items[7], to: $0.items[0]) }, "A:\n\t- one\n\t\tnote\n\t- two\n\t- four\nB:\n\t- three\n\tC:")
        XCTAssertEqual(try apply(text) { .move($0.items[1], to: $0.items[0]) }, text)
        XCTAssertThrowsError(try apply(text) { .move($0.items[4], to: $0.items[6]) })
    }

    func testTagInput() {
        let known: [String: (count: Int, values: [String: Int])] = [
            "na": (9, [:]), "rotate": (5, [:]), "errand": (2, [:]), "priority": (3, ["3": 2, "1": 1]), "done": (30, [:])]
        func s(_ t: String) -> [String] { TagInput.suggestions(t, known: known, excluding: ["na", "done"]) }
        XCTAssertEqual(s("r"), ["rotate", "priority", "errand"].sorted { a, b in (a.hasPrefix("r") ? 0 : 1, -known[a]!.count) < (b.hasPrefix("r") ? 0 : 1, -known[b]!.count) })
        XCTAssertEqual(s("@PRI"), ["priority"])
        XCTAssertEqual(s("priority("), ["priority(3)", "priority(1)"])
        XCTAssertEqual(s("priority(1)"), [])
        XCTAssertEqual(s("n"), ["errand"])
        XCTAssertEqual(TagInput.parse("@due(2026-12-30")?.value, "2026-12-30")
        XCTAssertNil(TagInput.parse("two words"))
    }

    func testItemRefFollowsEdits() {
        let before = Outline("- a\n- b\n- c")
        let ref = ItemRef(before.items[1], in: before)
        XCTAssertEqual(ref.find(in: Outline("- x\n- a\n- b\n- c"))?.id, 2)
        XCTAssertEqual(ref.find(in: Outline("- a\n- b @done\n- c"))?.id, 1)
        XCTAssertNil(ref.find(in: Outline("- a\n- c")))
    }

    func testDoingEntries() throws {
        let json = #"{"items":[{"date":"2026-12-23 11:00:00 -0500","end_date":"","title":"B @x","section":"Currently","note":"more\nna:ab12"},{"date":"2026-12-23 09:00:00 -0500","end_date":"2026-12-23 09:30:00 -0500","title":"A @done(2026-12-23 09:30)","section":"Archive","note":"na:ab12"},{"date":"2026-12-23 09:00:00 -0500","end_date":"","title":"C","section":"Currently","note":"na:ab129"}]}"#
        let entries = try DoingEntry.parse(Data(json.utf8), linkedTo: "ab12")
        XCTAssertEqual(entries.map(\.title), ["A", "B @x"])
        XCTAssertEqual(entries.map(\.note), ["", "more"])
        XCTAssertEqual(entries[0].end?.timeIntervalSince(entries[0].start), 1800)
        XCTAssertNil(entries[1].end)
        XCTAssertEqual(try DoingEntry.parse(Data(#"{"section":"","items":[],"timers":""}"#.utf8), linkedTo: "x"), [])
    }

    func testReadingTheDoingLog() {
        let id = String(repeating: "a", count: 32)
        let text = """
        Currently:
        \t- 2026-12-20 10:30 | Paint the fence @home @done(2026-12-20 11:15) <\(id)>
        \t\tna:0123abcd
        \t\tTwo coats
        \t\t# left out
        \t- 2026-12-19 09:00 | Yesterday's <\(id)>
        \t\tIts note
        Travel Calendar: @away

        \t- 2026-12-20 00:00 | Lake
        \t- 2026-12-20 23:59 | Late @done
        \t- 2026-12-20 10:30 | buy paint <\(id)>
        """
        let found = DoingFile.entries(text, on: "2026-12-20")
        XCTAssertEqual(found.map(\.title), ["Lake", "buy paint", "Paint the fence @home", "Late"])
        XCTAssertEqual(found.map(\.section), ["Travel Calendar", "Travel Calendar", "Currently", "Travel Calendar"])
        XCTAssertEqual(found.map(\.note), ["", "", "Two coats", ""])
        XCTAssertEqual(found.map { $0.end?.timeIntervalSince($0.start) }, [nil, nil, 45 * 60, nil])
        XCTAssertEqual(DoingFile.entries(text.replacingOccurrences(of: "\n", with: "\r\n"), on: "2026-12-20"), found)
        XCTAssertEqual(DoingFile.entries(text, on: "2026-12-21"), [])
        XCTAssertEqual(DoingFile.entries("- 2026-12-20 08:00 | Alone", on: "2026-12-20").map(\.section), ["Uncategorized"])
    }

    func testRotatedLogs() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for (name, text) in [
            "log.md": "Currently:\n\t- 2026-12-14 09:00 | Now\n\t\tna:ab12",
            "log_2026-12-20.md": "Work:\n\t- 2026-12-14 09:00 | B\n\t\tna:ab12",
            "log_2026-12-13.md": "Work:\n\t- 2026-12-12 09:00 | A, not 2026-12-14\n\t\tna:ab12",
            "log_2026-12-06.md": "Work:\n\t- 2026-12-05 09:00 | Other\n\t\tna:cd34",
            "log_old.md": "- 2026-12-14 09:00 | C\nna:ab12", "log_2026-12-20.md~": "- 2026-12-14 09:00 | C\nna:ab12", "other_2026-12-20.md": "- 2026-12-14 09:00 | C\nna:ab12",
        ] { try Data(text.utf8).write(to: folder.appending(path: name)) }
        let log = folder.appending(path: "log.md")
        XCTAssertEqual(RotatedLog.files(of: log, linkedTo: "ab12").map(\.lastPathComponent), ["log_2026-12-13.md", "log_2026-12-20.md"])
        XCTAssertEqual(RotatedLog.files(of: log, on: "2026-12-14").map(\.lastPathComponent), ["log_2026-12-20.md"])
        XCTAssertEqual(RotatedLog.files(of: log, on: "2026-12-21"), [])
        XCTAssertEqual(RotatedLog.files(of: folder.appending(path: "gone/log.md"), linkedTo: "ab12"), [])
    }

    func testDoingEntriesOfADay() throws {
        let json = #"{"items":[{"date":"2026-12-24 12:16:00 -0500","end_date":"","title":"Shop @x","section":"Travel","note":"Big store\n[details](<https://e.com/a%2Fb.md>)"},{"date":"2026-12-24 08:11:00 -0500","end_date":"","title":"Fix it","section":"Currently","note":"na:0123abcd\nna: see below"},{"date":"2026-12-24 09:00:00 -0500","end_date":"","title":"Plain","section":"Currently"}]}"#
        let entries = try DoingEntry.parse(Data(json.utf8))
        XCTAssertEqual(entries.map(\.title), ["Fix it", "Plain", "Shop @x"])
        XCTAssertEqual(entries.map(\.noteLines), [["na: see below"], [], ["Big store", "[details](https://e.com/a%2Fb.md)"]])
    }

    func testHidingArchive() {
        let outline = Outline("Home:\n\t- Paint @done @paint\nArchive:\n\t- Old @done @old\n\tShed:\n\t\t- Roof\nArchives:\n\t- Keep")
        XCTAssertEqual(outline.archived, [2, 3, 4, 5])
        XCTAssertEqual(outline.hiddenArchive(from: ["@done"]), [2, 3, 4, 5])
        XCTAssertEqual(outline.hiddenArchive(from: ["@done"], in: 0), [2, 3, 4, 5])
        XCTAssertEqual(outline.hiddenArchive(from: [], in: 4), [])
        XCTAssertEqual(outline.hiddenArchive(from: ["@done", "project = \"Archive\""]), [])
        XCTAssertEqual(outline.tagCounts(without: outline.archived).map(\.name), ["done", "paint"])
        for search in ["not project = \"Archive\"", "project = archive", "project contains \"Archive\"", "project =[i] Archive", "project Archive", "/Archive//*"] { XCTAssertTrue(Outline.namesArchive(search), search) }
        for search in ["archive", "@done and archive the photos", "project = \"Archives\"", "project = \"Home\" and archive"] { XCTAssertFalse(Outline.namesArchive(search), search) }
    }

    func testMarksOfDoingEntries() throws {
        func entry(_ title: String, _ section: String = "Work", isOver: Bool = false) throws -> DoingEntry {
            let json = ["items": [["date": "2026-12-24 09:00:00 -0500", "end_date": isOver ? "2026-12-24 10:00:00 -0500" : "", "title": title, "section": section]]]
            return try XCTUnwrap(DoingEntry.parse(JSONSerialization.data(withJSONObject: json)).first)
        }
        let running = try [entry("A"), entry("A @flagged"), entry("A @meeting"), entry("A", "Workplaces")]
        XCTAssertEqual(running.map(\.mark), [.running, .flagged, .meeting, .running])
        XCTAssertTrue(running.allSatisfy(\.isRunning))
        let over = try [entry("A", isOver: true), entry("A @flagged", isOver: true), entry("A @meeting @x", isOver: true), entry("A @meeting", "Travel Calendar"), entry("A", "City visits", isOver: true), entry("A", "Later")]
        XCTAssertEqual(over.map(\.mark), [.done, .done, .meeting, .place, .place, .later])
        XCTAssertFalse(over.contains(where: \.isRunning))
    }

    func testConventions() throws {
        func item(_ t: String) -> Item { Outline(t).items[0] }
        let a = item("- a @priority(3) @due(2026-12-24) @defer(2026-12-23 14:00) @flagged @today")
        XCTAssertEqual(a.priority, "3")
        XCTAssertTrue(a.isFlagged && a.isToday)
        XCTAssertEqual(a.due?.hasTime, false)
        XCTAssertEqual(a.due?.text, "2026-12-24")
        XCTAssertEqual(a.deferred?.text, "2026-12-23 14:00")
        XCTAssertNil(item("- a @due @priority").due)
        XCTAssertNil(item("- a @due(someday)").due)

        func d(_ t: String) throws -> TagDate { try XCTUnwrap(TagDate(t, now: now)) }
        XCTAssertFalse(try d("2026-12-23").isPast(now)) // due today isn't overdue yet
        XCTAssertTrue(try d("2026-12-22").isPast(now))
        XCTAssertTrue(try d("2026-12-23 09:00").isPast(now))
        XCTAssertFalse(try d("2026-12-23").isAhead(now))
        XCTAssertTrue(try d("2026-12-23 14:00").isAhead(now))
        XCTAssertEqual(try ["2026-12-22", "2026-12-23", "2026-12-24", "2026-12-26"].map { try d($0).relative(to: now) }, ["Yesterday", "Today", "Tomorrow", "Saturday"])
        XCTAssertEqual(try d("tomorrow").text, "2026-12-24")
        XCTAssertEqual(try d("2026-12-31").adding(.month, 1).text, "2027-01-31")
        XCTAssertEqual(try d("2026-12-23 14:00").adding(.day, 1).text, "2026-12-24 14:00")
    }

    func testTodaySearchFindsDueAndOverdue() throws {
        let o = Outline("- a @today\n- b @due(2026-12-20)\n- c @due(2026-12-23 18:00)\n- d @due(2026-12-24)\n- e @due(2026-12-23)\n- f")
        XCTAssertEqual(try Query("@today or @due < tomorrow").evaluate(o, now: now).sorted(), [0, 1, 2, 4])
    }

    func testAddingWithANote() throws {
        // Lines TaskPaper would take for a task or a project are changed a little, so that all of it stays a note.
        let note = "\nCall first:\r\n- milk\n  - eggs\n\nSee https://example.com/a: ok\nTotal: @x\n- Shop:\n\n"
        let added = try Edit.add("Shop", project: nil, at: .start, note: note).apply(to: "Inbox:\n\t- old\n")
        XCTAssertEqual(added, "Inbox:\n\t- Shop @na\n\t\tCall first\n\t\t• milk\n\t\t• eggs\n\n\t\tSee https://example.com/a: ok\n\t\tTotal @x\n\t\t• Shop\n\t- old\n")
        let outline = Outline(added)
        XCTAssertEqual(outline.projects.count, 1)
        XCTAssertEqual(outline.items.filter { $0.type == .task }.count, 2)
        XCTAssertEqual(outline.note(of: 1).components(separatedBy: "\n").count, 7)
        XCTAssertEqual(try Edit.add("x", project: nil, at: .end, note: "a\nb").apply(to: ""), "Inbox:\n\t- x @na\n\t\ta\n\t\tb\n")
        XCTAssertEqual(try Edit.add("x", project: nil, at: .end, note: " \n").apply(to: "Inbox:\r\n\t- y\r\n"), "Inbox:\r\n\t- y\r\n\t- x @na\r\n")
    }

    func testADayWithATime() {
        // A Wednesday.
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 15))!
        XCTAssertEqual(["tomorrow 5pm", "monday 17:00", "fri at 9:30 am", "Today 12am", "next week 12 pm", "2026-12-30 8:15"].map { TagDate.upcoming($0, now: now)?.text },
                       ["2026-12-24 17:00", "2026-12-28 17:00", "2026-12-25 09:30", "2026-12-23 00:00", "2026-12-28 12:00", "2026-12-30 08:15"])
        XCTAssertEqual(["friday 25:00", "friday 13pm", "friday 5", "someday 5pm", "tomorrow 9:75", "5pm"].map { TagDate.upcoming($0, now: now)?.text }, [nil, nil, nil, nil, nil, nil])
    }

    func testTypedDatesLookAhead() {
        // now is a Wednesday
        XCTAssertEqual(["monday", "tue", "wednesday", "friday", "yesterday", "2026-12-21", "tomorrow", "december"].map { TagDate.upcoming($0, now: now)?.text },
                       ["2026-12-28", "2026-12-29", "2026-12-23", "2026-12-25", "2026-12-22", "2026-12-21", "2026-12-24", "2026-12-01"])
    }

    func testRowsFoldAndSkipRepeatedName() {
        let o = Outline("Inbox:\n\t- a\nMy App:\n\tNew:\n\t\t- b\n\t\t- c @done\n\tBugs:\n\t\t- d")
        let all = Array(o.items.indices)
        func show(_ rows: [OutlineRow]) -> [String] { rows.map { "\($0.id):\($0.indent)" + ($0.isCollapsed ? "+\($0.hidden)" : "") } }
        XCTAssertEqual(show(o.rows(in: all, found: nil) { _ in false }), ["0:0", "1:1", "2:0", "3:1", "4:2", "5:2", "6:1", "7:2"])
        XCTAssertEqual(show(o.rows(in: all, found: nil, heading: "my-app") { _ in false }), ["0:0", "1:1", "3:0", "4:1", "5:1", "6:0", "7:1"])
        XCTAssertEqual(show(o.rows(in: all, found: nil) { $0 == 2 }), ["0:0", "1:1", "2:0+2"])
        // Collapsing the project that is left out must not lose its contents.
        XCTAssertEqual(show(o.rows(in: all, found: [4, 7], heading: "my-app") { $0 == 2 || $0 == 3 }), ["3:0+1", "6:0", "7:1"])
        let rows = o.rows(in: all, found: [4]) { _ in false }
        XCTAssertEqual(rows.map(\.isContext), [true, true, false])
        XCTAssertEqual(rows.map(\.isFoldable), [true, true, false])
    }

    func testPlacing() throws {
        let text = "A:\n\tabout\n\t- one\n\t\tnote\n\n\t\t- sub\n\t- two\nB:\n\tC:\n\t\t- three\nD:\n- flat"
        func place(_ i: Int, _ p: Edit.Place, _ t: Int) throws -> String { try apply(text) { .place($0.items[i], p, $0.items[t]) } }
        let one = "\t- one\n\t\tnote\n\n\t\t- sub\n"
        XCTAssertEqual(try place(2, .after, 6), "A:\n\tabout\n\t- two\n\(one)B:\n\tC:\n\t\t- three\nD:\n- flat")
        XCTAssertEqual(try place(6, .before, 2), try place(2, .after, 6))
        XCTAssertEqual(try place(6, .inside, 0), try place(2, .after, 6)) // below the project's note
        XCTAssertEqual(try place(6, .inside, 2), "A:\n\tabout\n\t- one\n\t\tnote\n\n\t\t- two\n\t\t- sub\nB:\n\tC:\n\t\t- three\nD:\n- flat")
        XCTAssertEqual(try place(5, .after, 2), "A:\n\tabout\n\t- one\n\t\tnote\n\n\t- sub\n\t- two\nB:\n\tC:\n\t\t- three\nD:\n- flat")
        XCTAssertEqual(try place(2, .before, 9), "A:\n\tabout\n\t- two\nB:\n\tC:\n\t\t- one\n\t\t\tnote\n\n\t\t\t- sub\n\t\t- three\nD:\n- flat")
        XCTAssertEqual(try place(6, .inside, 7), "A:\n\tabout\n\(one)B:\n\t- two\n\tC:\n\t\t- three\nD:\n- flat")
        XCTAssertEqual(try place(6, .inside, 10), "A:\n\tabout\n\(one)B:\n\tC:\n\t\t- three\nD:\n- two\n- flat")
        XCTAssertEqual(try place(6, .after, 11), "A:\n\tabout\n\(one)B:\n\tC:\n\t\t- three\nD:\n- flat\n- two")
        // Places it already has.
        for (i, p, t) in [(2, Edit.Place.before, 6), (6, .after, 2), (2, .inside, 0), (5, .inside, 2)] { XCTAssertEqual(try place(i, p, t), text) }
        for (i, p, t) in [(2, Edit.Place.after, 5), (2, .inside, 2), (0, .after, 6), (2, .after, 7), (2, .after, 1)] { XCTAssertThrowsError(try place(i, p, t)) }
        // Whatever moves, every line is still there and in one piece.
        let outline = Outline(text)
        for i in outline.items where i.type == .task {
            for t in outline.items where t.type == .task && t.id != i.id && !outline.descendants(of: i.id).contains(t.id) {
                for p in [Edit.Place.before, .after, .inside] {
                    let new = Outline(try place(i.id, p, t.id))
                    XCTAssertEqual(new.items.map(\.text).sorted(), outline.items.map(\.text).sorted())
                    let moved = new.items.first { $0.text == i.text }!, target = new.items.first { $0.text == t.text }!
                    XCTAssertEqual(moved.parent, p == .inside ? target.id : target.parent, "\(i.text) \(p) \(t.text)")
                }
            }
        }
    }

    func testNotesAreListedAsTheirItem() {
        let o = Outline("Loose text\nApp:\n\tAbout the app\n\t- a\n\t\tfirst\n\n\t\tsecond\n\t\t- sub\n\t\tafter sub\n\t- b")
        XCTAssertEqual(o.noteOwners, [2: 1, 4: 3, 5: 3, 6: 3])
        XCTAssertEqual(o.listed([0, 4, 6, 8, 9]), [0, 3, 8, 9])
        // Whatever is left out of the list is what the details panel shows.
        for (line, owner) in o.noteOwners { XCTAssertTrue(o.noteLines(of: owner).contains(line)) }
        let visible = o.items.indices.filter { o.noteOwners[$0] == nil }
        XCTAssertEqual(o.rows(in: visible, found: nil, heading: "app") { _ in false }.map(\.id), [0, 1, 3, 7, 8, 9])
        XCTAssertEqual(o.rows(in: visible, found: o.listed([6]), heading: "app") { _ in false }.map(\.id), [3])
    }

    func testProjectWithOnlyANoteDoesNotFold() {
        let o = Outline("Ideas:\n\tjust text")
        XCTAssertEqual(o.rows(in: [0], found: nil) { _ in true }.map(\.isFoldable), [false])
    }

    func testRepeatedNameStaysWhenItSaysMore() {
        func ids(_ text: String, _ found: Set<Int>? = nil) -> [Int] {
            let o = Outline(text)
            return o.rows(in: Array(o.items.indices), found: found, heading: "app") { _ in false }.map(\.id)
        }
        XCTAssertEqual(ids("app:\n\t- x"), [1])
        XCTAssertEqual(ids("app: @work\n\t- x"), [0, 1])
        XCTAssertEqual(ids("Inbox:\n- a\napp:\n\t- x"), [0, 1, 2, 3]) // x would look like an Inbox item
        XCTAssertEqual(ids("Other:\n\tapp:\n\t\t- x"), [0, 1, 2])
        XCTAssertEqual(ids("app:\n\t- x", [0]), [0])
    }
}
