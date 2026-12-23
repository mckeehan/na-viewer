import XCTest
@testable import TaskPaperKit

final class ReviewTests: XCTestCase {
    /// A Wednesday.
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 15))!
    private let text = """
    Home:
    \t- a @na
    \tGarden:
    \t\t- b
    \tEmpty:
    \tShed:
    \t\t- c @na @defer(2027-01-05)
    \t\t- d @defer(2027-01-03)
    Someday:
    \t- e @maybe
    Old: @done
    \t- f
    Quarterly:
    Archive:
    \t- g
    Project Reviews:
    \tHome @reviewed(2026-12-16)
    \tHome:Garden @review(every 2 weeks) @reviewed(2026-12-16)
    \tHome:Shed @review(never)
    \tQuarterly @review(every 3 months)
    Search Definitions:
    \tX @search(@x)

    """

    private func apply(_ source: String, _ edit: (Outline) -> Edit) throws -> String { try edit(Outline(source)).apply(to: source, now: now) }

    func testReviews() {
        let all = Outline(text).reviews(every: "every week", now: now)
        XCTAssertEqual(all.map(\.path), ["Home", "Home:Garden", "Home:Shed", "Someday", "Quarterly"])
        XCTAssertEqual(all.map(\.isDue), [true, false, false, true, true])
        XCTAssertEqual(all.map { $0.next?.text }, ["2026-12-23", "2026-12-30", nil, nil, nil])
        XCTAssertEqual(all.map(\.every), ["every week", "every 2 weeks", nil, "every week", "every 3 months"])
        XCTAssertEqual(all.map(\.step), [.ready(1), .missing, .later(DateParser().parse("2027-01-03")!), .onHold, .empty])
        XCTAssertEqual(Outline(text).reviews(every: nil, now: now).map(\.isDue), [false, false, false, false, true])
        // Without @na anywhere, whatever can be done now is next.
        XCTAssertEqual(Outline("P:\n\t- x\n\t- y @waiting").reviews(every: nil, now: now).map(\.step), [.ready(1)])
        XCTAssertFalse(Outline(text).tagCounts.contains { $0.name.hasPrefix("review") })
    }

    func testRecordingReviews() throws {
        XCTAssertEqual(try apply(text) { .review($0.items[0], reviewed: now) }, text.replacingOccurrences(of: "Home @reviewed(2026-12-16)", with: "Home @reviewed(2026-12-23)"))
        XCTAssertEqual(try apply(text) { .review($0.items[2], every: "every month") },
                       text.replacingOccurrences(of: "every 2 weeks", with: "every month"))
        XCTAssertEqual(try apply(text) { .review($0.items[2], every: "") }, text.replacingOccurrences(of: " @review(every 2 weeks)", with: ""))
        XCTAssertEqual(try apply(text) { .review($0.items[5], every: "") }, text.replacingOccurrences(of: "\tHome:Shed @review(never)\n", with: ""))
        XCTAssertEqual(try apply(text) { .review($0.items[8], reviewed: now) },
                       text.replacingOccurrences(of: "3 months)\n", with: "3 months)\n\tSomeday @reviewed(2026-12-23)\n"))
        XCTAssertEqual(try apply("A:\n\t- x\n") { .review($0.items[0], reviewed: now) }, "A:\n\t- x\nProject Reviews:\n\tA @reviewed(2026-12-23)\n")
        XCTAssertEqual(try apply("A:\n\t- x") { .review($0.items[0], every: "never") }, "A:\n\t- x\nProject Reviews:\n\tA @review(never)")
        XCTAssertEqual(try apply("A:\nSearch Definitions:\n\ts") { .review($0.items[0], reviewed: now) },
                       "A:\nProject Reviews:\n\tA @reviewed(2026-12-23)\nSearch Definitions:\n\ts")
        XCTAssertThrowsError(try apply(text) { .review($0.items[1], reviewed: now) })
    }

    func testReviewsFollowARenamedProject() throws {
        let new = Outline(try apply(text) { .rename($0.items[0], "House") })
        XCTAssertEqual(new.reviews(every: "every week", now: now).map { $0.last?.text }, ["2026-12-16", "2026-12-16", nil, nil, nil])
        XCTAssertEqual(new.reviews(every: nil, now: now)[1].own, "every 2 weeks")
    }
}
