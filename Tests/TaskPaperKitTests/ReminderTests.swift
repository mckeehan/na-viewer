import XCTest
@testable import TaskPaperKit

final class ReminderTests: XCTestCase {
    private func all(_ texts: String..., dayTime: Int = 9 * 60 + 30) -> [Reminder] {
        Reminder.all(texts.enumerated().map { (URL(filePath: "/\($0.offset)"), Outline($0.element)) }, dayTime: dayTime)
    }
    private func date(_ text: String) -> Date { DateParser().parse(text)! }

    func testWhenItemsAreDue() {
        let found = all("P: @due(2027-01-04)\n\t- a @due(2027-01-02 17:00)\n\t- b @due(2027-01-02) @na\n\t- c\n\t- d @due(someday)\n\t- e @defer(2027-01-01)")
        XCTAssertEqual(found.map(\.date), [date("2027-01-02 09:30"), date("2027-01-02 17:00"), date("2027-01-04 09:30")])
        XCTAssertEqual(found.map(\.hasTime), [false, true, false])
        XCTAssertEqual(found.map { $0.entries.map(\.words) }, [["b"], ["a"], ["P"]])
        XCTAssertEqual(all("- a @due(2027-01-02)", dayTime: 0).map(\.date), [date("2027-01-02")])
    }

    func testClosedItemsAreLeftOut() {
        XCTAssertEqual(all("- a @due(2027-01-02) @done\n- b @due(2027-01-02) @cancelled\nArchive:\n\t- c @due(2027-01-02)\nOld: @done\n\t- d @due(2027-01-02)"), [])
    }

    func testOneReminderPerMoment() {
        let found = all("- a @due(2027-01-02 17:00)\n- b @due(2027-01-02 17:00)", "- c @due(2027-01-02 17:00)")
        XCTAssertEqual(found.map { $0.entries.map(\.words) }, [["a", "b", "c"]])
        XCTAssertNotEqual(found[0].id, all("- a @due(2027-01-02 17:00)")[0].id)
        XCTAssertEqual(all("- a @due(2027-01-02 17:00)")[0].id, all("- z\n- a @due(2027-01-02 17:00)")[0].id)
    }
}
