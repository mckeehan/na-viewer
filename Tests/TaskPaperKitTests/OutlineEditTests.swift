import XCTest
@testable import TaskPaperKit

final class OutlineEditTests: XCTestCase {
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 15))!
    private func apply(_ source: String, _ edit: (Outline) -> Edit) throws -> String { try edit(Outline(source)).apply(to: source, now: now) }

    private let text = "A:\n\t- one\n\t\tnote\n\t\t- sub\n\n\t- two\n\tB:\n\t\t- three\nArchive:\n\t- old\n"

    func testDeleting() throws {
        XCTAssertEqual(try apply(text) { .delete($0.items[1]) }, "A:\n\n\t- two\n\tB:\n\t\t- three\nArchive:\n\t- old\n")
        XCTAssertEqual(try apply(text) { .delete($0.items[6]) }, "A:\n\t- one\n\t\tnote\n\t\t- sub\n\n\t- two\nArchive:\n\t- old\n")
        XCTAssertEqual(try apply(text) { .delete($0.items[0]) }, "Archive:\n\t- old\n")
        XCTAssertEqual(try apply("P:\n- a\n- b\nQ:\n") { .delete($0.items[0]) }, "Q:\n")
        XCTAssertEqual(try apply("P:\r\n\t- a\r\n\t- b\r\n") { .delete($0.items[1]) }, "P:\r\n\t- b\r\n")
        XCTAssertThrowsError(try apply(text) { .delete($0.items[2]) })
        XCTAssertThrowsError(try Edit.delete(Outline("- gone").items[0]).apply(to: text))
        let reviewed = "A:\n\tB:\n\tC:\nProject Reviews:\n\tA @reviewed(2026-12-01)\n\tA:B @reviewed(2026-12-01)\n\tAB @review(never)\n"
        XCTAssertEqual(try apply(reviewed) { .delete($0.items[1]) }, "A:\n\tC:\nProject Reviews:\n\tA @reviewed(2026-12-01)\n\tAB @review(never)\n")
        XCTAssertEqual(try apply(reviewed) { .delete($0.items[0]) }, "Project Reviews:\n\tAB @review(never)\n")
    }

    func testAddingProjects() throws {
        XCTAssertEqual(try apply(text) { _ in .addProject("New one:", in: nil) }, text.replacingOccurrences(of: "Archive:", with: "New one:\nArchive:"))
        XCTAssertEqual(try apply(text) { .addProject("C", in: $0.items[0]) }, text.replacingOccurrences(of: "\t\t- three\n", with: "\t\t- three\n\tC:\n"))
        XCTAssertEqual(try apply("A:\n- flat") { .addProject("C", in: $0.items[0]) }, "A:\n- flat\n\tC:")
        XCTAssertEqual(Outline("A:\n- flat\n\tC:").items[2].parent, 0)
        XCTAssertEqual(try apply("") { _ in .addProject("C", in: nil) }, "C:\n".trimmingCharacters(in: .newlines) + "\n")
        for name in ["", " : ", "A", "x: y", "- x", "x @home"] { XCTAssertThrowsError(try apply(text) { _ in .addProject(name, in: nil) }, name) }
        XCTAssertThrowsError(try apply(text) { .addProject("C", in: $0.items[1]) })
    }

    func testAddingSubtasks() throws {
        XCTAssertEqual(try apply(text) { .addSubtask("- new @na", to: $0.items[1]) }, text.replacingOccurrences(of: "\t\t- sub\n", with: "\t\t- sub\n\t\t- new @na\n"))
        XCTAssertEqual(try apply(text) { .addSubtask("new", to: $0.items[5]) }, text.replacingOccurrences(of: "\t- two\n", with: "\t- two\n\t\t- new\n"))
        XCTAssertThrowsError(try apply(text) { .addSubtask("  ", to: $0.items[1]) })
        XCTAssertThrowsError(try apply(text) { .addSubtask("x", to: $0.items[0]) })
    }

    func testAddingBelow() throws {
        // Past the note and subtasks, at the same level, and with no tags but those typed.
        XCTAssertEqual(try apply(text) { .addBelow("- new @home", $0.items[1]) }, text.replacingOccurrences(of: "\t\t- sub\n", with: "\t\t- sub\n\t- new @home\n"))
        XCTAssertEqual(try apply(text) { .addBelow("new @na", $0.items[5]) }, text.replacingOccurrences(of: "\t- two\n", with: "\t- two\n\t- new @na\n"))
        XCTAssertEqual(try apply(text) { .addBelow("new", $0.items[3]) }, text.replacingOccurrences(of: "\t\t- sub\n", with: "\t\t- sub\n\t\t- new\n"))
        // The way na indents, at the end of a file, and with Windows line endings.
        XCTAssertEqual(try apply("P:\n- a") { .addBelow("b", $0.items[1]) }, "P:\n- a\n- b")
        XCTAssertEqual(try apply("P:\r\n\t- a\r\n\t- c\r\n") { .addBelow("b", $0.items[1]) }, "P:\r\n\t- a\r\n\t- b\r\n\t- c\r\n")
        XCTAssertEqual(Outline(text).lineBelow(1), 4)
        XCTAssertThrowsError(try apply(text) { .addBelow("  ", $0.items[1]) })
        XCTAssertThrowsError(try apply(text) { .addBelow("x", $0.items[2]) })
        XCTAssertThrowsError(try Edit.addBelow("x", Outline("- gone").items[0]).apply(to: text))
    }

    func testAddingAtTheBottomOfAProject() throws {
        // Above the projects inside it.
        XCTAssertEqual(try apply(text) { .addBelow("new", $0.items[0]) }, text.replacingOccurrences(of: "\t- two\n", with: "\t- two\n\t- new\n"))
        XCTAssertEqual(try apply(text) { .addBelow("new", $0.items[6]) }, text.replacingOccurrences(of: "\t\t- three\n", with: "\t\t- three\n\t\t- new\n"))
        XCTAssertEqual(Outline(text).lineBelow(0), 6)
        // An empty one, one with only a note, and the way na indents.
        XCTAssertEqual(try apply("P:\nQ:\n") { .addBelow("a", $0.items[0]) }, "P:\n\t- a\nQ:\n")
        XCTAssertEqual(try apply("P:\n\tnote\nQ:\n") { .addBelow("a", $0.items[0]) }, "P:\n\tnote\n\t- a\nQ:\n")
        XCTAssertEqual(try apply("P:\n- a\nQ:\n") { .addBelow("b", $0.items[0]) }, "P:\n- a\n- b\nQ:\n")
    }

    func testMovingSeveral() throws {
        // A subtask that goes along with its task isn't moved again, and what is already there stays put.
        XCTAssertEqual(try apply(text) { o in .moveAll([5, 3, 1, 7].map { o.items[$0] }, to: o.items[6]) },
                       "A:\n\n\tB:\n\t\t- three\n\t\t- one\n\t\t\tnote\n\t\t\t- sub\n\t\t- two\nArchive:\n\t- old\n")
        XCTAssertEqual(try apply(text) { o in .moveAll([7, 9].map { o.items[$0] }, to: o.items[0]) },
                       "A:\n\t- one\n\t\tnote\n\t\t- sub\n\n\t- two\n\t- three\n\t- old\n\tB:\nArchive:\n")
        XCTAssertEqual(try apply(text) { o in .moveAll([1, 5].map { o.items[$0] }, to: o.items[0]) }, text)
    }

    func testChangingSeveral() throws {
        XCTAssertEqual(try apply(text) { o in .several([1, 5, 7].map { .tag(o.items[$0], "flagged", value: nil) }) },
                       "A:\n\t- one @flagged\n\t\tnote\n\t\t- sub\n\n\t- two @flagged\n\tB:\n\t\t- three @flagged\nArchive:\n\t- old\n")
        // Nested ones, in any order.
        XCTAssertEqual(try apply(text) { o in .several([1, 3, 7].map { .delete(o.items[$0]) }) }, "A:\n\n\t- two\n\tB:\nArchive:\n\t- old\n")
        // One that repeats adds lines, without disturbing the others.
        XCTAssertEqual(try apply("- a @due(2026-12-23) @repeat(every day)\n- b\n") { o in .several(o.items.map(Edit.finish)) },
                       "- a @due(2026-12-23) @done(2026-12-23 15:00)\n- a @due(2026-12-24) @repeat(every day)\n- b @done(2026-12-23 15:00)\n")
        // All or nothing.
        XCTAssertThrowsError(try apply("- a\n- b @done\n") { o in .several(o.items.map(Edit.finish)) })
    }
}
