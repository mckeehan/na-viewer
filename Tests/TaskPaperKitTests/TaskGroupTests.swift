import XCTest
@testable import TaskPaperKit

final class TaskGroupTests: XCTestCase {
    private func groups(_ kind: TaskGroup.Kind) -> [String] {
        let texts = ["a": "House:\n\t- paint @na @home\n\t- call @today @phone @due(2027-01-02)\n\tGarden:\n\t\t- dig @cost(20)\n", "b": "b:\n\t- ask @phone\n\t- buy @phone @due(2026-12-30)\nHouse:\n\t- sweep @home\n"]
        let files = texts.sorted { $0.key < $1.key }.map { name, text in
            let outline = Outline(text)
            return (path: "/" + name, name: name, outline: outline, found: outline.items.filter { $0.type == .task })
        }
        return TaskGroup.groups(files, by: kind).map { group in "\(group.title)\(group.detail.map { "/" + $0 } ?? ""): " + group.entries.map(\.item.words).joined(separator: ", ") }
    }

    func testByContext() { XCTAssertEqual(groups(.context), ["Home: paint, sweep", "Phone: buy, call, ask", "Other: dig"]) }
    func testFlaggedFirstInAContext() {
        let outline = Outline("- ask @phone @due(2026-12-30)\n- old @phone @flagged @done(2026-12-29)\n- call @phone @flagged\n- buy @phone @flagged @due(2027-01-02)\n- dig @home\n")
        let found = TaskGroup.groups([(path: "/a", name: "a", outline: outline, found: outline.items.filter { $0.type == .task })], by: .context)
        XCTAssertEqual(found.map { $0.entries.map(\.item.words) }, [["buy", "call", "ask", "old"], ["dig"]])
    }
    func testByProject() { XCTAssertEqual(groups(.project), ["House/a: paint, call", "House › Garden/a: dig", "b: ask, buy", "House/b: sweep"]) }
    func testByFile() { XCTAssertEqual(groups(.file), ["a: paint, call, dig", "b: ask, buy, sweep"]) }
}
