import XCTest
@testable import TaskPaperKit

final class ProjectStatusTests: XCTestCase {
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 15))!
    private let text = "Home:\n\t- a @na\n\tGarden:\n\t\t- b @due(2026-12-01)\n\tShed:\n\t\t- c @due(2026-12-24)\nWork:\n\t- d @na\nProject Reviews:\n\tHome:Garden @reviewed(2026-12-20) @onhold\n\tHome:Shed @deferuntil(2027-01-05)\n"
    private func apply(_ source: String, _ edit: (Outline) -> Edit) throws -> String { try edit(Outline(source)).apply(to: source, now: now) }
    private func words(_ query: String, _ text: String) throws -> [String] {
        let outline = Outline(text)
        return try Query(query).evaluate(outline, now: now).sorted().map { outline.items[$0].words }
    }

    func testWhatIsSetAside() throws {
        // On hold wins over a deadline; a deferral does not, once it is past.
        XCTAssertEqual(try words("@type = task and @deferred", text), ["b", "c"])
        XCTAssertEqual(try words("@onhold", text), ["Garden", "b"])
        XCTAssertEqual(try words("@type = task and @deferred", text.replacingOccurrences(of: "2027-01-05", with: "2026-12-20")), ["b"])
        // One set aside takes those inside along.
        XCTAssertEqual(try words("@type = task and @deferred", text.replacingOccurrences(of: "Home:Garden", with: "Home")), ["a", "b", "c"])
        // Tags on the project's own line.
        XCTAssertEqual(try words("@type = task and @deferred", "A: @hold\n\t- x\nB: @someday\n\t- y\nC: @defer(2027-01-01)\n\t- z\nD:\n\t- w"), ["x", "y", "z"])
        XCTAssertFalse(Outline(text).tagCounts.contains { ["onhold", "deferuntil"].contains($0.name) })
    }

    func testReviewsAgendaAndReminders() {
        let outline = Outline(text)
        XCTAssertEqual(outline.reviews(every: "every week", now: now).map(\.step), [.ready(1), .onHold, .later(DateParser().parse("2027-01-05")!), .ready(1)])
        let days = (0..<20).map { AgendaEntry.entries([outline], on: Calendar.current.date(byAdding: .day, value: $0, to: now)!, now: now).map { "\($0.reason) \(outline.items[$0.item].words)" } }
        XCTAssertEqual(days.filter { !$0.isEmpty }, [["due c"], ["available Shed"]])
        XCTAssertEqual(Reminder.all([(URL(filePath: "/a"), outline)], dayTime: 0).flatMap(\.entries).map(\.words), ["c"])
    }

    func testChangingIt() throws {
        XCTAssertEqual(try apply(text) { .setStatus($0.items[2], ProjectStatus()) }, text.replacingOccurrences(of: " @onhold", with: ""))
        XCTAssertEqual(try apply(text) { .setStatus($0.items[4], ProjectStatus()) }, text.replacingOccurrences(of: "\tHome:Shed @deferuntil(2027-01-05)\n", with: ""))
        XCTAssertEqual(try apply(text) { .setStatus($0.items[6], ProjectStatus(isOnHold: true, until: TagDate("2027-02-01"))) },
                       text.replacingOccurrences(of: "01-05)\n", with: "01-05)\n\tWork @onhold @deferuntil(2027-02-01)\n"))
        XCTAssertEqual(try apply(text) { .setStatus($0.items[6], ProjectStatus()) }, text)
        // Reviewing leaves the status alone.
        XCTAssertEqual(try apply(text) { .review($0.items[2], reviewed: now) }, text.replacingOccurrences(of: "2026-12-20", with: "2026-12-23"))
        XCTAssertThrowsError(try apply(text) { .setStatus($0.items[1], ProjectStatus(isOnHold: true)) })
    }

    func testTagsOnItsOwnLineMoveAway() throws {
        XCTAssertEqual(try apply("A: @hold @home\n\t- x\n") { .setStatus($0.items[0], ProjectStatus()) }, "A: @home\n\t- x\n")
        XCTAssertEqual(try apply("Project Reviews:\n\tB @review(never)\nA: @defer(2027-01-01)\n\t- x\n") { .setStatus($0.items[2], ProjectStatus(isOnHold: true, until: TagDate("2027-01-01"))) },
                       "Project Reviews:\n\tB @review(never)\n\tA @onhold @deferuntil(2027-01-01)\nA:\n\t- x\n")
    }

    func testItFollowsARenameAndGoesWithADeletion() throws {
        XCTAssertTrue(Outline(try apply(text) { .rename($0.items[0], "House") }).status(of: 2).isOnHold)
        XCTAssertFalse(try apply(text) { .delete($0.items[2]) }.contains("@onhold"))
    }
}
