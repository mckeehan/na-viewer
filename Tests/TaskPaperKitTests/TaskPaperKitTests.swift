import XCTest
@testable import TaskPaperKit

final class OutlineTests: XCTestCase {
    func testTypesTagsAndTitles() {
        let o = Outline("Work: @hot\n\t- fix it @na @done(2026-12-18 14:02)\n\t\ta note\n\t- ask @types/node: ok\n")
        XCTAssertEqual(o.items.map(\.type), [.project, .task, .note, .task])
        XCTAssertEqual(o.items[0].title, "Work")
        XCTAssertEqual(o.items[1].tag("done")?.value, "2026-12-18 14:02")
        XCTAssertTrue(o.items[3].tags.isEmpty)
        XCTAssertEqual(o.items[2].parent, 1)
    }

    /// `na add` and `na archive` write items with no indentation; na still counts them as in the project.
    func testUnindentedItemsBelongToTheRootProjectAbove() {
        let o = Outline("Inbox:\n- a\n\tnote\n- b\nWork:\n\tBugs:\n\t\t- deep\n\t- after\nArchive:\n- c\n\tOld:\n\t\t- d\n")
        let parent = { (i: Int) in o.items[i].parent.map { o.items[$0].title } }
        XCTAssertEqual((0..<12).map(parent), [nil, "Inbox", "a", "Inbox", nil, "Work", "Bugs", "Work", nil, "Archive", "Archive", "Old"])
    }

    func testSavedSearchesKeepNestedParentheses() {
        let o = Outline("Search Definitions:\n\tTop @search(@na and (@priority > 3 or @hot))\n\tNext @search(@na and not project = \"Archive\")\n")
        XCTAssertEqual(o.savedSearches.map(\.title), ["Top", "Next"])
        XCTAssertEqual(o.savedSearches[0].query, "@na and (@priority > 3 or @hot)")
        XCTAssertTrue(o.tagCounts.isEmpty)
    }
}

final class QueryTests: XCTestCase {
    let outline = Outline("""
    Inbox:
    \t- call bob @na
    \t- pay Bill @na @due(2026-12-01) @priority(5)
    \t\ta note about bill
    \t- done thing @na @done(2026-12-18 14:02) @priority(10)
    Work: @hot
    \tBugs:
    \t\t- fix crash @priority(3)
    \t\t- fix Leak @tag(a, b)
    \t\t\t- sub step @na
    \t- foo and bar
    Archive:
    - flat @na

    """)
    let now = DateParser().parse("2026-12-23 10:30")!

    func check(_ query: String, _ expected: [Int], line: UInt = #line) {
        XCTAssertEqual(try Query(query).evaluate(outline, now: now), expected, query, line: line)
    }

    func testMatchesTaskPaper() {
        check("@na", [1, 2, 4, 9, 12])
        check("bill", [2, 3])
        check("fix crash or bob", [1, 7])
        check("(@na or @hot) and not @done", [1, 2, 5, 9, 12])
        check("project Inbox", [0])
        check("project not @hot", [0, 6, 11])
        check("project Work/*", [6, 10])
        check("project Work//*", [6, 7, 8, 9, 10])
        check("project Work///*", [5, 6, 7, 8, 9, 10])
        check("project Inbox/task *[-1]", [4])
        check("//task[1:3]", [2, 4])
        check("(@na union @done)[0]", [1])
        check("@na except @done", [1, 2, 9, 12])
        check("@na intersect @priority", [2, 4])
        check("@na/ancestor::project", [0, 5, 6, 11])
        check("@tag contains[l] \"a,b\"", [8])
        check("\"foo and bar\"", [10])
        check("@text contains[s] leak", [])
    }

    func testNaProjectMembership() {
        check("project = \"Archive\"", [11, 12])
        check("@na and not @done and not project = \"Archive\"", [1, 2, 9])
        check("task * and project = Work", [7, 8, 9, 10])
        check("@na and project = Work", [9])
    }

    func testNumbersAndDatesCompareByValue() {
        check("@priority > 3", [2, 4])
        check("@due < today", [2])
        check("@done = 2026-12-18", [4])
        check("@done >[d] today -1 week", [4])
        check("@done > last friday", [4])
    }

    func testErrors() {
        for q in ["", "@na and", "(@na", "@na \"x", "@due <", "@due <[d] whenever", "@text matches \"(\"", "bogus::x", "bill @na", "a]"] {
            XCTAssertThrowsError(try Query(q), q) { XCTAssertFalse($0.localizedDescription.isEmpty) }
        }
    }

    func testReadingDatesAndTimes() {
        let p = DateParser(now: now)
        for (text, same) in [("2027", "2027-01-01 00:00:00"), ("2027-3", "2027-03-01"), ("2027-03-01T14:05", "2027-03-01 14:05"), ("2027-03-01  2pm", "2027-03-01 14:00"),
                             ("2027-03-01 12am", "2027-03-01"), ("2027-03-01 12:30 pm", "2027-03-01 12:30:00")] {
            XCTAssertNotNil(p.parse(text), text)
            XCTAssertEqual(p.parse(text), p.parse(same), text)
        }
        XCTAssertEqual(p.parse("2027-03-01 14:00:30")?.timeIntervalSince(p.parse("2027-03-01 14:00")!), 30)
        for text in ["202", "20270", "2027-", "2027-13-01", "2027-02-30", "2027-03-01 14:0", "2027-03-01 24:00", "2027-03-01 2p", "2027-03-01 2pmx", "Home Projects"] {
            XCTAssertNil(p.parse(text), text)
        }
    }

    func testDatePhrases() {
        let p = DateParser(now: now)
        for (phrase, iso) in [("monday", "2026-12-21"), ("next week", "2026-12-28"), ("last month", "2026-11-01"),
                              ("next friday", "2027-01-01"), ("today +3 days", "2026-12-26"), ("-2h", "2026-12-23 08:30"),
                              ("2026-12-18 2pm", "2026-12-18 14:00"), ("december", "2026-12-01")] {
            XCTAssertEqual(p.parse(phrase), p.parse(iso), phrase)
        }
        XCTAssertNil(p.parse("whenever"))
    }
}
