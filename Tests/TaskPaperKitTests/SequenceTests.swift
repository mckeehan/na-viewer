import XCTest
@testable import TaskPaperKit

final class SequenceTests: XCTestCase {
    private func following(_ id: Int, _ text: String) -> String? { Outline(text).following(id)?.text }

    func testTheNextStep() {
        XCTAssertEqual(following(2, "P:\n\t- a @done\n\t- b @na @done\n\t- c\n\t- d"), "- c")
        // Last in line: the first one passed over.
        XCTAssertEqual(following(3, "P:\n\t- a\n\t- b\n\t- c @na @done"), "- a")
        XCTAssertEqual(following(1, "P:\n\t- a @na @cancelled\n\t- b @waiting\n\t\t- b1\n\t- c @maybe\n\t- d"), "- d")
        XCTAssertNil(following(1, "P:\n\t- a @na @done"))
        XCTAssertNil(following(1, "P:\n\t- a @na @done\n\tQ:\n\t\t- b"))
        XCTAssertEqual(following(1, "P:\n- a @na @done\n- b"), "- b") // the way na adds them
    }

    func testSubtasksComeBeforeTheirTask() {
        let text = "P:\n\t- a @na @done\n\t- b\n\t\tnote\n\t\t- b1\n\t\t- b2\n\t- c"
        XCTAssertEqual(following(1, text), "- b1")
        XCTAssertEqual(following(5, text.replacingOccurrences(of: "b2", with: "b2 @na @done").replacingOccurrences(of: "b1", with: "b1 @done")), "- b")
        // Closing a task closes what is in it.
        XCTAssertEqual(following(2, text.replacingOccurrences(of: "- b\n", with: "- b @na @done\n")), "- c")
    }

    func testNothingToOffer() {
        XCTAssertNil(following(1, "P:\n\t- a @na @done\n\t- b\n\t- c @na"))
        XCTAssertNil(following(1, "P:\n\t- a @na @done\n\t- b\n\t- c @started(2026-12-23)"))
        XCTAssertNil(following(1, "P:\n\t- a @done\n\t- b"))
        XCTAssertNil(following(1, "P:\n\t- a @na\n\t- b"))
        XCTAssertNil(following(0, "- a @na @done\n- b"))
    }

    func testDeferredActionsAreSkipped() {
        XCTAssertEqual(following(1, "P:\n\t- a @na @done\n\t- b @defer(2099-01-01)\n\t\t- b1\n\t- c"), "- c")
        // Back to one passed over, rather than one further on that has to wait.
        XCTAssertEqual(following(2, "P:\n\t- a\n\t- b @na @done\n\t- c @defer(2099-01-01)"), "- a")
        XCTAssertNil(following(1, "P:\n\t- a @na @done\n\t- b @defer(2099-01-01)"))
        XCTAssertNil(following(1, "P:\n\t- a @na @done\n\t- b\nProject Reviews:\n\tP @onhold"))
        XCTAssertNil(following(1, "P:\n\t- a @na @done\n\t- b\nProject Reviews:\n\tP @deferuntil(2099-01-01)"))
        XCTAssertEqual(following(1, "P:\n\t- a @na @done\n\t- b @defer(2020-01-01)"), "- b @defer(2020-01-01)")
        // A deadline that has passed can't wait.
        XCTAssertEqual(following(1, "P:\n\t- a @na @done\n\t- b @defer(2099-01-01) @due(2020-01-01)"), "- b @defer(2099-01-01) @due(2020-01-01)")
        // One that is already a next action still counts, though it has to wait.
        XCTAssertNil(following(1, "P:\n\t- a @na @done\n\t- b @na @defer(2099-01-01)\n\t- c"))
    }

    func testProjectTypes() {
        for type in ["parallel", "singleaction"] { XCTAssertNil(following(1, "P: @projecttype(\(type))\n\t- a @na @done\n\t- b")) }
        XCTAssertEqual(following(1, "P: @projecttype(sequential)\n\t- a @done\n\t- b"), "- b")
    }

    /// A task can have steps in order too, whatever the project is.
    func testATaskWithAProjectType() {
        let text = "P: @projecttype(singleaction)\n\t- g @na @projecttype(sequential)\n\t\t- a @na @done\n\t\t- b\n\t- z @na"
        XCTAssertEqual(following(2, text), "- b")
        XCTAssertNil(following(2, text.replacingOccurrences(of: "- b", with: "- b @na")))
        XCTAssertNil(following(3, text.replacingOccurrences(of: "- b", with: "- b @done"))) // only the task itself is left
        XCTAssertNil(following(2, text.replacingOccurrences(of: "- g", with: "- g @done")))
        XCTAssertNil(following(2, text.replacingOccurrences(of: "sequential", with: "parallel").replacingOccurrences(of: "singleaction", with: "sequential")))
    }

    func testStepsAreDone() {
        func done(_ text: String) -> Bool { Outline("- g\n" + text).stepsAreDone(of: 0) }
        XCTAssertTrue(done("\tnote\n\t- a @done\n\t\t- a1\n\t- b @cancelled"))
        XCTAssertFalse(done("\t- a @done\n\t- b @waiting"))
        XCTAssertFalse(done("\t- a\n\t\t- a1 @done"))
        XCTAssertFalse(done("\tnote"))
    }

    /// A repeating action's next occurrence keeps its place in line.
    func testRepeats() throws {
        let text = "P:\n\t- a @na @repeat(every week) @due(2026-12-23)\n\t- b"
        XCTAssertNil(Outline(try Edit.finish(Outline(text).items[1]).apply(to: text)).following(1))
    }
}
