import XCTest
@testable import TaskPaperKit

final class HistoryTests: XCTestCase {
    func testSteppingBackAndForward() {
        var history = History<Int>()
        for n in 1...3 { history.add(n) }
        history.stepBack()
        history.stepBack()
        XCTAssertEqual(history.done, [1])
        XCTAssertEqual(history.undone, [3, 2])
        history.stepForward()
        XCTAssertEqual(history.done, [1, 2])
        XCTAssertEqual(history.undone, [3])
        history.add(4)
        XCTAssertEqual(history.done, [1, 2, 4])
        XCTAssertEqual(history.undone, [], "a new change ends redoing")
    }

    func testLimits() {
        var history = History<Int>(most: 3)
        history.stepBack()
        history.stepForward()
        XCTAssertEqual(history.done, [])
        for n in 1...5 { history.add(n) }
        XCTAssertEqual(history.done, [3, 4, 5])
        history.stepBack()
        history.forget { $0 != 4 }
        XCTAssertEqual(history.done, [4])
        XCTAssertEqual(history.undone, [])
    }
}
