import XCTest
@testable import TaskPaperKit

final class NaSearchTests: XCTestCase {
    private let outline = Outline("""
    Inbox:
    \t- n01 alpha @na
    \t- n02 beta alphabet @na @priority(5)
    \t- n03 alpha beta notna @priority(2)
    \t- n04 alpha @na @done(2026-12-01)
    \t- n05 Alpha caps beta @na @errand @priority(3)
    \t- n06 plain @na
    \t\tnote alpha here
    \t- n07 waiting @na @waiting(Ann Lee)
    \t- n08 cancelled @na @cancelled
    Work:
    \t- n09 al-pha @na @due(2026-12-20)
    \tSub Project:
    \t\t- n10 beta alpha @na @due(2027-02-01) @priority(1)
    \t\t- n11 gamma @na @errands
    Archive:
    \t- n12 alpha archived @na
    Extra:
    \t- n13 alpha cancelled word @cancelled
    \t- n14 (b.c) don't @na @due(2026-12-23)
    \t- n15 alpha @na @waiting(ann lee)
    \t\t- n16 child alpha @na
    \tn17 alpha is a note @na
    """)

    private func found(_ arguments: String) throws -> String {
        let search = NaSearch(name: "x", command: "na next " + arguments)
        guard let query = search.query else { return "problem: \(search.problem ?? "")" }
        return try Query(query).evaluate(outline).map { String(outline.items[$0].text.drop { $0 != "n" }.prefix(3)) }.joined(separator: " ")
    }

    /// The right-hand sides are what na 1.0.5 prints for this file, less cancelled items.
    func testFindsWhatNaFinds() throws {
        for (arguments, expected) in [
            ("", "n01 n02 n05 n06 n07 n09 n10 n11 n12 n14 n15 n16"),
            ("alpha", "n01 n02 n03 n05 n10 n12 n15 n16"),
            ("'alpha beta' --depth 3", "n02 n03 n05 n10"),
            ("alpha\\ beta", "n02 n03 n05 n10"),
            ("'alpha and beta'", "n05"),
            ("'not alpha'", "n03"),
            ("@errand", "n05"),
            ("@Errand", "n05"),
            ("errand", "n05 n11"),
            ("'@na alpha' --all", "n01 n02 n05 n10 n12 n15 n16"),
            ("'al.*a' --regex", ""),
            ("\"don't\"", "n14"),
            ("'(b.c)'", "n14"),
            ("here", ""),
            ("'@search(@priority > 2)'", "n02 n05"),
            ("'@search(alpha or gamma)'", "n01 n02 n03 n05 n10 n11 n12 n15 n16"),
            ("'@search(project = \"Work\")'", "n09 n10 n11"),
            ("alpha --done", "n01 n02 n03 n04 n05 n10 n12 n13 n15 n16"),
            ("alpha --project Work --tagged priority", "n01 n02 n03 n05 n10 n12 n15 n16"),
            ("alpha --search beta", "n02 n03 n05 n10"),
            ("--done", "n01 n02 n04 n05 n06 n07 n08 n09 n10 n11 n14 n15 n16"),
            ("--search alpha", "n01 n02 n05 n06 n10 n12 n15 n16"),
            ("--search alpha beta", "n02 n05 n10"),
            ("--search alpha --search beta", "n02 n05 n10"),
            ("--search 'beta alpha' --exact", "n02 n10"),
            ("--search 'al.*a' --regex", "n01 n02 n05 n06 n09 n10 n12 n15 n16"),
            ("--search alpha --no-search-notes", "n01 n02 n05 n10 n12 n15 n16"),
            ("--search @errand", "n05 n11"),
            ("--search alpha --done", "n01 n02 n04 n05 n06 n10 n15 n16"),
            ("--search alpha --tagged priority", "n02 n05 n10"),
            ("--tagged errand priority", "n05"),
            ("--tagged @errand --tagged priority", "n05"),
            ("--tagged 'priority>2'", "n02 n05"),
            ("--tagged 'priority > 2'", "n02 n05"),
            ("--tagged 'priority<3'", "n10"),
            ("--tagged 'priority!=5'", "n01 n05 n06 n07 n09 n10 n11 n14 n15 n16"),
            ("--tagged='waiting=Ann Lee'", "n07 n15"),
            ("--tagged 'waiting(Ann Lee)'", "n07 n15"),
            ("--tagged 'waiting=ann'", ""),
            ("--tagged 'due<2027-01-01'", "n09 n14"),
            ("--tagged 'due<=2026-12-23'", "n09 n14"),
            ("--tagged done --done", "n04"),
            ("--priority 3", "n05"),
            ("-p '<=3'", "n05 n10"),
            ("-p 1 5", ""),
            ("--project work", "n09 n10 n11"),
            ("--project 'Sub Project'", "n10 n11"),
            ("--project Archive", ""),
            ("-t errand", "n05"),
            ("--tag errand alpha", "n01 n02 n03 n05 n10 n12 n15 n16"),
        ] { XCTAssertEqual(try found(arguments), expected, arguments) }
    }

    func testExplainsWhatItCannotShow() {
        for command in ["na find alpha", "ls", "", "na next a; rm b", "na next $(date)", "na next 'a", "na next -a", "na next --in work", "na next a b",
                        "na next '@priority>2'", "na next '@search(bad (('", "na next --tagged '!errand'"] {
            let search = NaSearch(name: "x", command: command)
            XCTAssertNil(search.query, command)
            XCTAssertNotNil(search.problem, command)
        }
    }

    func testReadsADayWorkedOutByTheShell() throws {
        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 15))!
        func due(_ command: String) throws -> [String] {
            let search = NaSearch(name: "x", command: command)
            return try Query(XCTUnwrap(search.query, search.problem ?? "")).evaluate(outline, now: now).map { String(outline.items[$0].text.dropFirst(2).prefix(3)) }
        }
        XCTAssertEqual(try due("na next \"@search((@today or @due < $(date -v+1d +%F)) and not @cancelled)\" --all"), ["n09"])
        XCTAssertEqual(try due("na next \"@search(@due < $(date -v+2d +%Y-%m-%d))\""), ["n09", "n14"])
        XCTAssertEqual(try due("na next --tagged \"due>=$(date +%F)\""), ["n10", "n14"])
        XCTAssertEqual(try due("na next --tagged \"due<$(date -v-2d +%F)\""), [])
        for command in ["na next \"$(date)\"", "na next \"$(date -v+1d +%F; ls)\"", "na next \"$HOME\""] { XCTAssertNil(NaSearch(name: "x", command: command).query, command) }
    }

    func testTitle() {
        XCTAssertEqual(NaSearch(name: "it_s_due", command: "").title, "It s due")
        XCTAssertEqual(NaSearch(name: "myreport", command: "").title, "Myreport")
    }
}
