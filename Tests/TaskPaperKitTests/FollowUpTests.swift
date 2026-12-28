import XCTest
@testable import TaskPaperKit

final class FollowUpTests: XCTestCase {
    private let now = DateParser().parse("2026-12-28 10:00")!

    private func finished(_ before: String, _ after: String) -> [String] { Outline(after).finished(since: Outline(before)).map(\.words) }

    func testWhatWasFinished() {
        let before = "A:\n\t- One @na\n\t- Two @doing(abc) @started(2026-12-28 09:00)\n\t- Old @done\nArchive:"
        XCTAssertEqual(finished(before, before), [])
        XCTAssertEqual(finished(before, before.replacingOccurrences(of: "One @na", with: "One @na @done(2026-12-28 10:00)")), ["One"])
        // Renamed as well, but known by its link to doing.
        XCTAssertEqual(finished(before, before.replacingOccurrences(of: "Two @doing(abc)", with: "Two more @done @doing(abc)")), ["Two more"])
        // Finished and archived, with other lines moving.
        XCTAssertEqual(finished(before, "A:\n\t- New\n\t- Two @doing(abc)\nArchive:\n- One @na @done\n- Old @done"), ["One"])
        // Archiving, reopening, deleting, cancelling, and arriving finished are no finishing.
        XCTAssertEqual(finished(before, "A:\n\t- One @na\n\t- Two @doing(abc)\nArchive:\n- Old @done @project(A)"), [])
        XCTAssertEqual(finished(before, "A:\n\t- Two @cancelled @doing(abc)\n\t- Old\n\t- Came along @done"), [])
        // One of two alike, whose next occurrence was already made for the other.
        XCTAssertEqual(finished("- X\n- X", "- X @done\n- X"), ["X"])
        XCTAssertEqual(finished("- X", "- X @done\n- X @due(2027-01-01)"), [])
    }

    func testNextOccurrenceAndNextStep() throws {
        let source = "A: @projecttype(sequential)\n\t- One @na @done\n\t- Two\n\t- Three\nB:\n\t- Water @na @due(2026-12-28) @repeat(every 3 days) @done(2026-12-28 09:00)\n\t\tNote\n\t- Odd @repeat(now and then) @done\nC:\n\t- Loose @na @done\n\t- Other"
        let result = try FollowUp(source, finished: [1, 5, 9], missing: [5, 7], now: now)
        XCTAssertEqual(result.text, "A: @projecttype(sequential)\n\t- One @na @done\n\t- Two @na\n\t- Three\nB:\n\t- Water @na @due(2026-12-28) @done(2026-12-28 09:00)\n\t\tNote\n\t- Water @na @due(2026-12-31) @repeat(every 3 days)\n\t\tNote\n\t- Odd @repeat(now and then) @done\nC:\n\t- Loose @na @done\n\t- Other")
        XCTAssertEqual(result.repeated.map(\.words), ["Water"])
        XCTAssertEqual(result.steps.map(\.words), ["Two"])
        // Doing it again changes nothing.
        XCTAssertEqual(try FollowUp(result.text, finished: [1, 5], missing: [], now: now).text, result.text)
    }

    func testStepsBelowRepeatsStillFound() throws {
        let source = "Inbox:\nB:\n\t- Water @repeat(weekly) @done\nA: @projecttype(sequential)\n\t- One @done\n\t- Two @done\n\t- Three\nArchive:\n- Bins @repeat(weekly) @done(2026-12-27)\n- Post @repeat(daily) @done(2026-12-27)"
        let result = try FollowUp(source, finished: [2, 4, 5], missing: [2, 8, 9], now: now)
        XCTAssertEqual(Set(result.repeated.map(\.words)), ["Water", "Bins", "Post"])
        XCTAssertEqual(result.steps.map(\.words), ["Three"])
        let after = Outline(result.text)
        XCTAssertFalse(after.items.contains(where: \.isMissingNext))
        XCTAssertEqual(after.items.filter { $0.type == .task && !$0.isDone }.map(\.words).sorted(), ["Bins", "Post", "Three", "Water"])
        XCTAssertEqual(after.project(containing: after.items.first { $0.words == "Bins" && !$0.isDone }!.id)?.title, "Inbox")
    }
}
