import XCTest
@testable import TaskPaperKit

final class AgendaTests: XCTestCase {
    /// A Thursday afternoon.
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 15))!

    private func entries(_ day: Int, _ texts: String...) -> [String] {
        let outlines = texts.map(Outline.init)
        let date = Calendar.current.date(byAdding: .day, value: day, to: now)!
        return AgendaEntry.entries(outlines, on: date, now: now).map { entry in
            let time = entry.time.map { Calendar.current.dateComponents([.hour, .minute], from: $0) }
            return "\(entry.reason) \(outlines[entry.file].items[entry.item].words)" + (time.map { " \($0.hour!):\($0.minute!)" } ?? "")
        }
    }

    func testToday() {
        XCTAssertEqual(entries(0, "- back @defer(2026-12-24)\n- picked @today\n- all day @due(2026-12-24)\n- late @due(2026-12-23)\n- plain\n- tomorrow @due(2026-12-25)",
                               "- later @due(2026-12-20 09:00)\n- evening @due(2026-12-24 20:00)\n- morning @due(2026-12-24 09:30)\n- noon @defer(2026-12-24 12:00)"),
                       ["overdue later", "overdue late", "due all day", "today picked", "available back", "due morning 9:30", "available noon 12:0", "due evening 20:0"])
    }

    func testOtherDays() {
        let text = "- late @due(2026-12-23 10:00)\n- picked @today\n- next @due(2026-12-25)\n- back @defer(2026-12-25 08:00)"
        XCTAssertEqual(entries(1, text), ["due next", "available back 8:0"])
        // What was due on an earlier day and still isn't done.
        XCTAssertEqual(entries(-1, text), ["due late 10:0"])
        XCTAssertEqual(entries(30, text), [])
    }

    func testMidnightMeansTheWholeDay() {
        XCTAssertEqual(entries(0, "- a @defer(2026-12-24 00:00)\n- b @due(2026-12-24 00:00)"), ["due b", "available a"])
    }

    func testPlacingWhatIsDue() {
        func place(_ due: String, _ day: Int) -> String? {
            AgendaEntry.place(due: TagDate(due, now: now)!, on: Calendar.current.date(byAdding: .day, value: day, to: now)!, now: now).map { "\($0.reason) \($0.time != nil)" }
        }
        XCTAssertEqual(place("2026-12-24", 0), "due false")
        XCTAssertEqual(place("2026-12-24 09:00", 0), "due true")
        XCTAssertEqual(place("2026-12-23 09:00", 0), "overdue false")
        XCTAssertEqual(place("2026-12-23 09:00", -1), "due true")
        XCTAssertNil(place("2026-12-23", 1))
        XCTAssertNil(place("2026-12-25", 0))
    }

    func testEachItemOnce() {
        XCTAssertEqual(entries(0, "- a @today @due(2026-12-24 17:00) @defer(2026-12-24)\n- b @today @due(2026-12-01)"), ["overdue b", "due a 17:0"])
        XCTAssertEqual(entries(1, "- a @today @due(2026-12-25)"), ["due a"])
    }

    func testClosedAndHeldItemsAreLeftOut() {
        XCTAssertEqual(entries(0, "- a @due(2026-12-24) @done\n- b @today @cancelled\nArchive:\n\t- c @due(2026-12-24)\nHeld: @hold\n\t- d @due(2026-12-24)\nQ: @due(2026-12-24)\n\t- e"), ["due Q"])
    }
}
