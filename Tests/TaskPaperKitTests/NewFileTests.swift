import XCTest
@testable import TaskPaperKit

final class NewFileTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func read(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }

    func testFirstFile() throws {
        let file = folder.appending(path: "Todo.taskpaper"), list = folder.appending(path: "na/tdlist.txt")
        try NewFile.create(at: file, registry: list)
        XCTAssertEqual(try read(list), file.path + "\n")
        XCTAssertNotNil(Outline(try read(file)).inbox)
    }

    func testKeepsTheList() throws {
        let file = folder.appending(path: "Todo.taskpaper"), list = folder.appending(path: "tdlist.txt")
        try "/gone/Old.taskpaper".write(to: list, atomically: true, encoding: .utf8)
        try NewFile.create(at: file, registry: list)
        XCTAssertEqual(try read(list), "/gone/Old.taskpaper\n\(file.path)\n")
    }

    func testNeverReplaces() throws {
        let file = folder.appending(path: "Todo.taskpaper"), list = folder.appending(path: "tdlist.txt")
        try "mine".write(to: file, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try NewFile.create(at: file, registry: list))
        XCTAssertEqual(try read(file), "mine")
        XCTAssertFalse(FileManager.default.fileExists(atPath: list.path))
    }

    func testUnreadableListIsLeftAlone() throws {
        let file = folder.appending(path: "Todo.taskpaper"), list = folder.appending(path: "tdlist.txt"), bytes = Data([0xff, 0xfe, 0xff])
        try bytes.write(to: list)
        XCTAssertThrowsError(try NewFile.create(at: file, registry: list))
        XCTAssertEqual(try Data(contentsOf: list), bytes)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testNames() {
        XCTAssertEqual(NewFile.fileExtension(config: nil), "taskpaper")
        XCTAssertEqual(NewFile.fileExtension(config: "---\nnext_ext: no\next: 'na-taskpaper' # mine\n"), "na-taskpaper")
        XCTAssertEqual(NewFile.named("Home", "taskpaper"), "Home.taskpaper")
        XCTAssertEqual(NewFile.named("Home.taskpaper", "taskpaper"), "Home.taskpaper")
    }
}
