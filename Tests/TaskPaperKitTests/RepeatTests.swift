import XCTest
@testable import TaskPaperKit

final class RepeatTests: XCTestCase {
    /// A Wednesday.
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 15))!

    private func finish(_ source: String, _ line: Int = 0) throws -> String { try Edit.finish(Outline(source).items[line]).apply(to: source, now: now) }

    /// The dates of the next occurrence.
    private func next(_ tags: String) throws -> String {
        let lines = try finish("- x \(tags)").components(separatedBy: "\n")
        XCTAssertEqual(lines.count, 2, tags)
        XCTAssertFalse(lines[0].contains("@repeat"))
        XCTAssertTrue(lines[0].hasSuffix("@done(2026-12-23 15:00)"))
        let item = Outline(lines[1]).items[0]
        return [item.tag("defer")?.value.map { "defer " + $0 }, item.tag("due")?.value.map { "due " + $0 }].compactMap { $0 }.joined(separator: ", ")
    }

    func testRulesFromOmniFocus() throws {
        let cases = [
            ("@defer(2026-12-25 16:00) @due(2026-12-28 22:00) @repeat(every month)", "defer 2027-01-25 16:00, due 2027-01-28 22:00"),
            ("@defer(2026-12-27 00:00) @due(2027-01-02 18:00) @repeat(every month after completion)", "defer 2027-01-17 00:00, due 2027-01-23 18:00"),
            ("@defer(2027-04-13 23:00) @repeat(every 6 months)", "defer 2027-10-13 23:00"),
            ("@defer(2027-04-16 00:00) @repeat(every 6 months after completion)", "defer 2027-06-23 00:00"),
            ("@defer(2027-01-23 00:00) @due(2027-02-05 19:00) @repeat(every 8 weeks after completion)", "defer 2027-02-04 00:00, due 2027-02-17 19:00"),
            ("@defer(2034-09-01 00:00) @due(2034-09-27 17:00) @repeat(every 10 years)", "defer 2044-09-01 00:00, due 2044-09-27 17:00"),
            ("@defer(2027-01-25 00:00) @due(2027-02-01 17:00) @repeat(every month on day 1)", "defer 2027-02-22 00:00, due 2027-03-01 17:00"),
            ("@defer(2027-01-13 00:00) @due(2027-01-16 17:00) @repeat(every month on day 16)", "defer 2027-02-13 00:00, due 2027-02-16 17:00"),
            ("@defer(2026-12-25 01:00) @due(2026-12-27 17:00) @repeat(every week)", "defer 2027-01-01 01:00, due 2027-01-03 17:00"),
        ]
        for (tags, expected) in cases { XCTAssertEqual(try next(tags), expected, tags) }
    }

    func testOtherRules() throws {
        let cases = [
            ("@due(2026-12-23) @repeat(daily)", "due 2026-12-24"),
            ("@due(2026-12-01) @repeat(every month)", "due 2027-01-01"),
            ("@due(2026-09-30) @repeat(monthly)", "due 2026-12-30"), // missed ones are passed over
            ("@due(2026-12-20) @repeat(every day)", "due 2026-12-23"), // today's is still to do
            ("@due(2026-12-22 09:00) @repeat(every day)", "due 2026-12-24 09:00"), // today's has gone by
            ("@due(2026-12-25) @repeat(every weekday)", "due 2026-12-28"),
            ("@due(2026-12-23) @repeat(every monday and thursday)", "due 2026-12-24"),
            ("@due(2026-12-24) @repeat(every 2 weeks on mon, thu)", "due 2027-01-04"),
            ("@due(2027-01-31) @repeat(every month)", "due 2027-02-28"),
            ("@due(2027-02-28) @repeat(every month on the last day)", "due 2027-03-31"),
            ("@due(2027-01-31) @repeat(every month on the 31st)", "due 2027-02-28"),
            ("@due(2028-02-29) @repeat(1y)", "due 2029-02-28"),
            ("@due(2026-12-10) @repeat(every other week)", "due 2026-12-24"),
            ("@repeat(every 3 days)", "defer 2026-12-26"),
            ("@repeat(2w after completion)", "defer 2027-01-06"),
            ("@due(2026-12-01) @repeat(every friday after completion)", "due 2026-12-25"),
        ]
        for (tags, expected) in cases { XCTAssertEqual(try next(tags), expected, tags) }
    }

    func testUnreadableRuleChangesNothing() {
        for rule in ["", "every", "every blue moon", "every 0 days", "every month on day 32", "every day on monday", "every 4 hours", "every month on", "FREQ=MONTHLY"] {
            XCTAssertNil(RepeatRule(rule), rule)
            XCTAssertThrowsError(try finish("- x @repeat(\(rule))"), rule)
        }
    }

    func testNextKeepsPlaceNoteAndSubtasks() throws {
        let source = "P:\n\t- pay @na @flagged @today @due(2027-01-01) @started(2026-12-23 14:00) @repeat(every month) @home\n\t\tnote\n\n\t\t- log in @done(2026-12-22)\n\t\t- check @due(2026-12-31)\n\t- after"
        XCTAssertEqual(try finish(source, 1), """
        P:
        \t- pay @na @flagged @today @due(2027-01-01) @started(2026-12-23 14:00) @home @done(2026-12-23 15:00)
        \t\tnote

        \t\t- log in @done(2026-12-22)
        \t\t- check @due(2026-12-31)
        \t- pay @na @flagged @due(2027-02-01) @repeat(every month) @home
        \t\tnote

        \t\t- log in
        \t\t- check @due(2027-01-31)
        \t- after
        """)
    }

    func testSequentialStepsBeginAgainAtTheFirst() throws {
        func next(_ steps: String, type: String = "sequential") throws -> [String] {
            let source = "P:\n\t- g @na @repeat(every month) @projecttype(\(type))\n" + steps
            return try finish(source, 1).components(separatedBy: "\n").suffix(steps.components(separatedBy: "\n").count)
        }
        // Whether the finished ones kept @na, or never had it moved to them.
        XCTAssertEqual(try next("\t\t- a @na @done\n\t\t- b @na @done"), ["\t\t- a @na", "\t\t- b"])
        XCTAssertEqual(try next("\t\t- a @done\n\t\t- b @na @done"), ["\t\t- a @na", "\t\t- b"])
        XCTAssertEqual(try next("\t\t- a\n\t\t\t- a1\n\t\t- b @na\n\t\t\t- b1 @na"), ["\t\t- a", "\t\t\t- a1 @na", "\t\t- b", "\t\t\t- b1"])
        XCTAssertEqual(try next("\t\t- a\n\t\t- b"), ["\t\t- a", "\t\t- b"])
        XCTAssertEqual(try next("\t\t- a @na\n\t\t- b @na", type: "parallel"), ["\t\t- a @na", "\t\t- b @na"])
    }

    func testSelectionStaysOnTheFinishedItem() throws {
        let source = "- a\n- x @repeat(daily)\n\tnote"
        let o = Outline(source)
        XCTAssertEqual(ItemRef(o.items[1], in: o).find(in: Outline(try finish(source, 1)))?.id, 1)
    }

    func testRepeatingSubtaskIsNotDoubled() throws {
        let inner = try finish("- a @due(2027-01-01) @repeat(yearly)\n\t- b @repeat(daily)", 1)
        XCTAssertEqual(try finish(inner).components(separatedBy: "\n").suffix(2), ["- a @due(2028-01-01) @repeat(yearly)", "\t- b @repeat(daily) @defer(2027-12-24)"])
    }

    func testChoosingDoneInTheDetailsRepeatsButCancellingDoesNot() throws {
        let source = "- x @waiting @due(2027-01-01) @repeat(every month)"
        let item = Outline(source).items[0]
        XCTAssertEqual(try Edit.status(item, .done).apply(to: source, now: now), "- x @due(2027-01-01) @done(2026-12-23 15:00)\n- x @due(2027-02-01) @repeat(every month)")
        XCTAssertFalse(try Edit.status(item, .cancelled).apply(to: source, now: now).contains("\n"))
    }

    func testMakesTheNextOfAnItemFinishedElsewhere() throws {
        let source = "Inbox:\nHome:\n\t- x @repeat(every week after completion) @done(2026-12-20 10:00)\nArchive:\n\t- y @repeat(every week after completion) @done(2026-12-20 10:00)\n\t\tnote"
        let items = Outline(source).items
        XCTAssertTrue(items[2].isMissingNext)
        XCTAssertEqual(try Edit.makeNext(items[2]).apply(to: source, now: now).components(separatedBy: "\n")[2...3],
                       ["\t- x @done(2026-12-20 10:00)", "\t- x @repeat(every week after completion) @defer(2026-12-27)"])
        // What na has archived comes back to the Inbox.
        XCTAssertEqual(try Edit.makeNext(items[4]).apply(to: source, now: now), """
        Inbox:
        \t- y @repeat(every week after completion) @defer(2026-12-27)
        \t\tnote
        Home:
        \t- x @repeat(every week after completion) @done(2026-12-20 10:00)
        Archive:
        \t- y @done(2026-12-20 10:00)
        \t\tnote
        """)
    }

    func testDeferred() throws {
        let o = Outline("""
        - later @defer(2026-12-24)
        - this evening @defer(2026-12-23 18:00)
        - this morning @defer(2026-12-23 09:00)
        - overdue @defer(2027-01-01) @due(2026-12-22)
        - due today, deferred past it @defer(2026-12-24) @due(2026-12-23)
        - due tonight, from this evening @defer(2026-12-23 18:00) @due(2026-12-23 23:00)
        - plain
        P: @defer(2027-01-01)
        \t- inside
        \t\t- deeper
        \t- inside, overdue @due(2026-12-01)
        """)
        XCTAssertEqual(try Query("@deferred").evaluate(o, now: now), [0, 1, 5, 7, 8, 9])
        XCTAssertEqual(try Query("(@type = task) except @deferred").evaluate(o, now: now), [2, 3, 4, 6, 10])
        XCTAssertEqual(try Query("@type = task and not @deferred").evaluate(o, now: now), [2, 3, 4, 6, 10])
        XCTAssertEqual(try Query("@deferred").evaluate(o, now: Calendar.current.date(byAdding: .hour, value: 4, to: now)!), [0, 7, 8, 9])
        XCTAssertEqual(try Query("(//@type = project/* union @na) except @deferred").evaluate(o, now: now), [10])
    }
}
