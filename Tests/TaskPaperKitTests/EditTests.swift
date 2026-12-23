import XCTest
@testable import TaskPaperKit

final class EditTests: XCTestCase {
    let source = "Inbox:\n\t- one (author) @na\n\t\tnote for one\n\t- two @rotate @na @started(2026-12-23 09:00)\nWork: @hot\n\tBugs:\n\t\t- deep @na\n\tprose\n\nArchive:\n- old @na @done(2026-12-01)\nSearch Definitions:\n\tNext @search(@na and not @done)"
    let now = DateParser().parse("2026-12-23 10:40")!

    /// Applies an edit and returns only the lines that changed, as (line, new text).
    func changes(_ edit: (Outline) -> Edit, _ text: String? = nil) throws -> [String] {
        let before = text ?? source
        let after = try edit(Outline(before)).apply(to: before, now: now).components(separatedBy: "\n")
        return after.difference(from: before.components(separatedBy: "\n")).insertions.map {
            guard case .insert(let n, let line, _) = $0 else { return "" }
            return "\(n)|\(line)"
        }
    }

    func testStartFinishPauseMatchNa() throws {
        XCTAssertEqual(try changes { .start($0.items[1]) }, ["1|\t- one (author) @na @started(2026-12-23 10:40)"])
        XCTAssertEqual(try changes { .finish($0.items[3]) }, ["3|\t- two @rotate @na @started(2026-12-23 09:00) @done(2026-12-23 10:40)"])
        XCTAssertEqual(try changes { .pause($0.items[3]) }, ["3|\t- two @rotate @na"])
        XCTAssertEqual(try changes({ .pause($0.items[0]) }, "- a @started(2026-12-23 09:00) @na"), ["0|- a @na"])
    }

    func testAddKeepsOutlineStructure() throws {
        XCTAssertEqual(try changes { _ in .add("new (paren)", project: nil, at: .start) }, ["1|\t- new (paren) @na"])
        XCTAssertEqual(try changes { _ in .add("- a\n b @na", project: nil, at: .end) }, ["4|\t- a b @na"])
        XCTAssertEqual(try changes { .add("x", project: $0.items[5], at: .start) }, ["6|\t\t- x @na"])
        XCTAssertEqual(try changes { .add("x", project: $0.items[5], at: .end) }, ["7|\t\t- x @na"])
        XCTAssertEqual(try changes { .add("x", project: $0.items[4], at: .end) }, ["5|\t- x @na"])
        XCTAssertEqual(try changes { .add("x", project: $0.items[9], at: .end) }, ["11|- x @na"])
        XCTAssertEqual(try changes({ _ in .add("x", project: nil, at: .end) }, "Work:\n"), ["0|Inbox:", "1|\t- x @na"])
    }

    func testRefusesUnsafeEdits() {
        let o = Outline(source)
        XCTAssertThrowsError(try Edit.start(o.items[3]).apply(to: source))
        XCTAssertThrowsError(try Edit.finish(o.items[10]).apply(to: source))
        XCTAssertThrowsError(try Edit.pause(o.items[1]).apply(to: source))
        XCTAssertThrowsError(try Edit.add("  ", project: nil, at: .start).apply(to: source))
        XCTAssertThrowsError(try Edit.finish(o.items[1]).apply(to: "- inserted above\n" + source))
        XCTAssertThrowsError(try Edit.finish(o.items[10]).apply(to: "short"))
    }

    func testKeepsWindowsLineEndings() throws {
        let s = "Inbox:\r\n\t- a @na\r\n\t- b\r\n"
        XCTAssertEqual(try Edit.finish(Outline(s).items[1]).apply(to: s, now: now), "Inbox:\r\n\t- a @na @done(2026-12-23 10:40)\r\n\t- b\r\n")
    }

    func testTimeSpent() {
        let o = Outline("- a @started(2026-12-23 09:00) @done(2026-12-23 10:20)\n- b @started(2026-12-23 09:00) @done(2026-12-23)\n- c @started(2026-12-23 09:00)")
        XCTAssertEqual(o.items.map(\.timeSpent), [4800, nil, nil])
        XCTAssertEqual(o.items.map(\.isInProgress), [false, false, true])
    }

    func testDoingLink() throws {
        XCTAssertEqual(try changes { .start($0.items[1], doingID: "ab12cd34") }, ["1|\t- one (author) @na @started(2026-12-23 10:40) @doing(ab12cd34)"])
        XCTAssertEqual(try changes({ .pause($0.items[0]) }, "\t- a @na @started(2026-12-23 09:00) @doing(ab12cd34) @x"), ["0|\t- a @na @x"])
        XCTAssertEqual(try changes({ .pause($0.items[0]) }, "- a @doing(ab12cd34)"), ["0|- a"])

        let item = Outline("- fix a|b @rotate @na @priority(5) @doing(ab12cd34) now").items[0]
        XCTAssertEqual(item.doingID, "ab12cd34")
        XCTAssertEqual(DoingLink.title(item, file: URL(filePath: "/x/My-App.taskpaper")), "fix a/b @rotate now @my_app")
        XCTAssertEqual(DoingLink.title(item, file: URL(filePath: "/x/proj/todo.taskpaper")), "fix a/b @rotate now @proj")
        XCTAssertEqual(DoingLink.newID().count, 8)
    }

    func testReopen() throws {
        XCTAssertEqual(try changes({ .reopen($0.items[0]) }, "\t- a @na @started(2026-12-23 09:00) @doing(ab12cd34) @done(2026-12-23 10:00)"), ["0|\t- a @na"])
        XCTAssertThrowsError(try Edit.reopen(Outline(source).items[1]).apply(to: source))
    }

    func testStates() {
        let o = Outline("- a\n- b @started(2026-12-23 09:00)\n- c @waiting\n- d @maybe\n- e @canceled @started(x)\n- f @done @cancelled\n- g @waiting @doing(x)")
        XCTAssertEqual(o.items.map(\.state), [.open, .inProgress, .waiting, .maybe, .cancelled, .done, .inProgress])
    }
}
