import XCTest
import TaskPaperKit
@testable import JiraImport

final class ImporterTests: XCTestCase {
    let now = DateParser().parse("2026-12-24 09:00")!
    let json = #"""
    {
      // comments are fine
      file: '~/x/jira.na-taskpaper', site: 'https://jira.test/', jql: 'status not in ("Done")',
      tags: ['na', '@office'],
      statusTags: { 'In Progress': ['flagged'], 'Peer Review': ['flagged'], 'Blocked/On Hold': ['waiting'] },
    }
    """#

    func run(_ issues: [Issue], _ source: String, _ config: String? = nil) throws -> (text: String, changes: [Importer.Change]) {
        let importer = Importer(try Config(data: Data((config ?? json).utf8)))
        let result = try importer.apply(issues, to: source, now: now)
        // Running it again must never change anything more.
        let again = try importer.apply(issues, to: result.text, now: now)
        XCTAssertEqual(again.text, result.text)
        XCTAssertEqual(again.changes, [])
        return result
    }

    let one = Issue(key: "GD-1", summary: "First", status: "In Progress")
    let two = Issue(key: "GD-12", summary: "Second", status: "New")
    let file = "JIRA Tasks:\n\t- GD-1 First @na @office @flagged @jira(In Progress)\n\t\thttps://jira.test/browse/GD-1\n\t- GD-12 Second @na @office @jira(New)\n\t\thttps://jira.test/browse/GD-12\n"

    func testNewFile() throws {
        let result = try run([one, two], "")
        XCTAssertEqual(result.text, file)
        XCTAssertEqual(result.changes, [.added("GD-1 First"), .added("GD-12 Second")])
        XCTAssertEqual(try run([], "").text, "")
    }

    func testAddsAboveArchiveAndLeavesTheRestAlone() throws {
        let mine = "Inbox:\n\t- GD-1: my own reminder @na\n\nArchive:\n\t- GD-12 Second @jira(New) @done(2026-12-01)\n"
        let result = try run([two], mine).text
        XCTAssertEqual(result, "Inbox:\n\t- GD-1: my own reminder @na\n\nJIRA Tasks:\n\t- GD-12 Second @na @office @jira(New)\n\t\thttps://jira.test/browse/GD-12\nArchive:\n\t- GD-12 Second @jira(New) @done(2026-12-01)\n")
        XCTAssertEqual(try run([], mine).text, mine)
    }

    func testStatusChangeSwapsTagsAndKeepsMine() throws {
        let mine = file.replacingOccurrences(of: "@flagged", with: "@flagged @due(2026-12-30)").replacingOccurrences(of: "browse/GD-1\n", with: "browse/GD-1\n\t\tmy note\n")
        let blocked = try run([Issue(key: "GD-1", summary: "First", status: "blocked/on hold"), two], mine)
        XCTAssertTrue(blocked.text.contains("\t- GD-1 First @na @office @due(2026-12-30) @jira(blocked/on hold) @waiting\n\t\thttps://jira.test/browse/GD-1\n\t\tmy note\n"), blocked.text)
        XCTAssertEqual(blocked.changes, [.updated("GD-1 First")])
        // Both statuses use the tag.
        XCTAssertTrue(try run([Issue(key: "GD-1", summary: "First", status: "Peer Review"), two], file).text.contains("@flagged @jira(Peer Review)"))
        // A tag taken off by hand isn't put back while the status is the same.
        let unflagged = file.replacingOccurrences(of: " @flagged", with: "")
        XCTAssertEqual(try run([one, two], unflagged).text, unflagged)
    }

    func testRenamed() throws {
        let result = try run([Issue(key: "GD-1", summary: "Better words", status: "In Progress"), two], file)
        XCTAssertTrue(result.text.contains("\t- GD-1 Better words @na @office @flagged @jira(In Progress)\n"))
        XCTAssertEqual(result.changes, [.updated("GD-1 Better words")])
    }

    func testGoneIsFinishedAndComesBack() throws {
        let gone = try run([two], file)
        XCTAssertTrue(gone.text.contains("GD-1 First @na @office @flagged @jira(In Progress) @done(2026-12-24 09:00)"))
        XCTAssertEqual(gone.changes, [.finished("GD-1 First")])
        let back = try run([one, two], gone.text)
        XCTAssertEqual(back.text, file)
        XCTAssertEqual(back.changes, [.reopened("GD-1 First")])
        XCTAssertEqual(try run([two], file.replacingOccurrences(of: "@flagged", with: "@doing(ab12)")).changes, [.finished("GD-1 First"), .stillTimed("GD-1 First")])
    }

    func testCancelledStaysAway() throws {
        let mine = file.replacingOccurrences(of: "@jira(New)", with: "@jira(New) @cancelled(2026-12-24)")
        XCTAssertEqual(try run([one, two], mine).text, mine)
        XCTAssertEqual(try run([one], mine).text, mine)
    }

    func testMovedToAnotherProject() throws {
        let mine = "Work:\n\t- GD-12 Second @jira(New)\nJIRA Tasks:\n"
        XCTAssertEqual(try run([two], mine).text, mine)
    }

    func testAwkwardSummaries() throws {
        for (summary, title) in [("Ask @bob  about\n(@types) x@y", "GD-1 Ask bob about (types) x@y"), ("Fix this:", "GD-1 Fix this:"), ("[AEM] a (b) – ü", "GD-1 [AEM] a (b) – ü"), ("@done(now) it", "GD-1 done(now) it"), ("", "GD-1"), ("- dash", "GD-1 - dash")] {
            let result = try run([Issue(key: "GD-1", summary: summary, status: "On (hold)")], "")
            XCTAssertEqual(Outline(result.text).items[1].words, title)
            XCTAssertEqual(Outline(result.text).items[1].tag("jira")?.value, "On (hold)")
        }
    }

    func testDefaultsAndNoNa() throws {
        let base = "file: 'a', site: 's', jql: 'j'"
        let defaults = try Config(data: Data("{\(base)}".utf8))
        XCTAssertEqual([defaults.project] + defaults.tags, ["JIRA Tasks", "na"])
        XCTAssertTrue(try run([two], "", "{\(base), project: 'Golf', tags: []}").text.hasPrefix("Golf:\n\t- GD-12 Second @jira(New)\n"))
    }

    func testConfigProblems() {
        func problem(_ text: String) -> String { do { _ = try Config(data: Data(text.utf8)); return "" } catch { return error.localizedDescription } }
        XCTAssertEqual(problem("{file: 'a', site: 's'}"), "“jql” is missing")
        XCTAssertEqual(problem("{file: 'a', site: 's', jql: 'j', statustags: {}}"), "unknown setting “statustags”")
        XCTAssertEqual(problem("{file: 'a', site: 's', jql: 'j', tags: ['a b']}"), "“a b” isn’t a tag")
        XCTAssertEqual(problem("{file: 'a', site: 's', jql: 'j', tags: ['done']}"), "@done can’t be used in “tags” or “statusTags”")
        XCTAssertEqual(problem("{file: 'a', site: 's', jql: 'j', tags: 'na'}"), "“tags” has the wrong kind of value")
        XCTAssertTrue(problem("{file: ").hasPrefix("it isn’t valid JSON5"))
    }

    func testParse() throws {
        XCTAssertEqual(try Issue.parse(Data(#"[{"key":"GD-1","changelog":null,"fields":{"summary":"First","status":{"name":"In Progress","id":"3"}}}]"#.utf8)), [one])
        XCTAssertEqual(try Issue.parse(Data("[]".utf8)), [])
        XCTAssertThrowsError(try Issue.parse(Data("No results".utf8)))
    }
}
