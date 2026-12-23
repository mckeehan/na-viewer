import XCTest
@testable import TaskPaperKit

final class ForecastTests: XCTestCase {
    /// A Wednesday afternoon.
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 15))!

    private func days(_ texts: String..., count: Int = 7) -> (days: [[String]], later: Int) {
        let outlines = texts.map(Outline.init)
        let found = ForecastDay.days(outlines, count: count, now: now)
        XCTAssertEqual(found.days.count, count + 1)
        return (found.days.map { $0.entries.map { "\($0.reason) \(outlines[$0.file].items[$0.item].words)" } }, found.later)
    }

    func testWhereItemsFall() {
        let found = days("P:\n\t- late @due(2026-12-22)\n\t- sooner @due(2026-12-23 09:00)\n\t- all day @due(2026-12-23)\n\t- picked @today\n\t- back @defer(2026-12-23 08:00)",
                         "Q: @due(2026-12-24)\n\t- both @defer(2026-12-25) @due(2026-12-29)\n\t- far @due(2026-12-30)\n\t- plain")
        XCTAssertEqual(found.days, [["due late"], ["due all day", "due sooner", "today picked", "available back"], ["due Q"], ["available both"], [], [], [], ["due both"]])
        XCTAssertEqual(found.later, 1)
    }

    func testOneMentionPerDay() {
        XCTAssertEqual(days("- a @due(2026-12-24) @defer(2026-12-24 10:00)\n- b @today @due(2026-12-23)\n- c @today @due(2026-12-01)", count: 2).days, [["due c"], ["due b"], ["due a"]])
        // Picked for today and due later: both.
        XCTAssertEqual(days("- a @today @due(2026-12-24)", count: 2).days, [[], ["today a"], ["due a"]])
    }

    func testClosedItemsAreLeftOut() {
        XCTAssertEqual(days("- a @due(2026-12-24) @done\n- b @today @cancelled\nArchive:\n\t- c @due(2026-12-24)\nOld: @done\n\t- d @due(2026-12-24)", count: 2).days, [[], [], []])
    }

    func testDaysFollowTheCalendar() {
        let found = ForecastDay.days([], count: 400, now: now).days.compactMap(\.date)
        XCTAssertTrue(found.allSatisfy { Calendar.current.startOfDay(for: $0) == $0 })
        XCTAssertEqual(Set(found).count, 400)
    }
}
