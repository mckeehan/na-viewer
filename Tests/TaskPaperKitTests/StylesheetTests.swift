import XCTest
@testable import TaskPaperKit

final class StylesheetTests: XCTestCase {
    private let environment: [String: StyleValue] = [
        "APPEARANCE": .text("dark"), "USER_FONT_SIZE": .number(14, unit: ""),
        "CONTROL_ACCENT_COLOR": .color(StyleColor(0, 0, 1)), "SELECTED_CONTENT_BACKGROUND_COLOR": .color(StyleColor(0, 0, 1)),
    ]
    private func sheet(_ sources: String...) throws -> Stylesheet { try Stylesheet(sources, environment: environment) }
    private func hex(_ value: StyleValue?) -> String? {
        value?.color.map { c in [c.red, c.green, c.blue].map { String(format: "%02x", Int(($0 * 255).rounded())) }.joined() + (c.alpha < 1 ? String(format: "@%.2f", c.alpha) : "") }
    }
    private func value(_ expression: String) throws -> StyleValue? { try sheet("editor { x: \(expression); }").values(for: StyleNode("editor"))["x"] }

    func testColors() throws {
        for (text, expected) in [("#fff", "ffffff"), ("#1a2B3c", "1a2b3c"), ("#00000080", "000000@0.50"), ("rgb(20%, 20%, 20%)", "333333"),
                                 ("rgb(173,255,40)", "adff28"), ("rgba(0,0,0,0.5)", "000000@0.50"), ("dimgrey", "696969"), ("hsl(120, 100%, 25%)", "008000"),
                                 ("mix(white, black, 25%)", "404040"), ("mix(red, blue)", "800080"), ("lighten(#000, 20%)", "333333"),
                                 ("darken(#fff, 20%)", "cccccc"), ("fade(#123456, 40%)", "123456@0.40"), ("spin(red, 120)", "00ff00")] {
            XCTAssertEqual(hex(try value(text)), expected, text)
        }
    }

    func testArithmetic() throws {
        for (text, expected) in [("2 + 3 * 4", 14.0), ("(2 + 3) * 4", 20), ("floor(7 * 1.3)", 9), ("$USER_FONT_SIZE / 14", 1), ("14px+2", 16), ("10 - 4", 6), ("-2 * 3", -6)] {
            XCTAssertEqual(try value(text)?.number ?? .nan, expected, accuracy: 0.0001, text)
        }
        XCTAssertEqual(try value("\"Menlo\", monospace")?.text, "Menlo")
        XCTAssertEqual(try value("-apple-user")?.text, "-apple-user")
    }

    func testVariablesResolveLateAndIndirectly() throws {
        let base = """
        @appearance: $APPEARANCE; // dark or light
        @dark-text-color: rgb(86%, 86%, 86%);
        @current: "@{appearance}-text-color";
        @text-color: @@current;
        @background-color: black;
        editor { color: @text-color; caret-color: mix(@text-color, @background-color, 50%); }
        """
        XCTAssertEqual(hex(try sheet(base).values(for: StyleNode("editor"))["color"]), "dbdbdb")
        // A theme that only changes variables changes the base sheet's rules.
        let themed = try sheet(base, "@text-color: #ffffff;").values(for: StyleNode("editor"))
        XCTAssertEqual(hex(themed["color"]), "ffffff")
        XCTAssertEqual(hex(themed["caret-color"]), "808080")
    }

    func testSelectors() throws {
        let s = try sheet("""
        item { color: black; }
        item[data-type="project"] { color: red; font-weight: bold }
        item[depth="1"].item[data-type="project"] { color: green; }
        item[data-done] { > run[content] { color: gray; } &[data-type="note"] { color: blue; } }
        run[tag="data-due"], run[tag^="data-pri"] { color: orange; }
        """)
        func color(_ path: StyleNode...) -> String? { hex((path.count == 1 ? s.values(for: path[0]) : s.values(for: path[0], path[1]))["color"]) }
        XCTAssertEqual(color(StyleNode("item", ["data-type": "task"])), "000000")
        XCTAssertEqual(color(StyleNode("item", ["data-type": "project", "depth": "2"])), "ff0000")
        XCTAssertEqual(color(StyleNode("item", ["data-type": "project", "depth": "1"])), "008000")
        XCTAssertEqual(color(StyleNode("item", ["data-type": "note", "data-done": ""])), "0000ff")
        XCTAssertEqual(color(StyleNode("item", ["data-done": ""]), StyleNode("run", ["content": ""])), "808080")
        XCTAssertNil(color(StyleNode("item"), StyleNode("run", ["content": ""])))
        XCTAssertEqual(color(StyleNode("item"), StyleNode("run", ["tag": "data-due"])), "ffa500")
        XCTAssertEqual(color(StyleNode("item"), StyleNode("run", ["tag": "data-priority"])), "ffa500")
    }

    func testUnsupportedPartsAreSkippedNotFatal() throws {
        let s = try sheet("""
        /* a note
           on two lines */
        @media print { editor { color: red } }
        .fancy(@a) { color: @a }
        editor { .fancy(red); color: white; width: nonsense(1); height: @missing; loop: @a; }
        @a: @b; @b: @a;
        """)
        XCTAssertEqual(hex(s.values(for: StyleNode("editor"))["color"]), "ffffff")
        XCTAssertEqual(s.warnings.count, 6, s.warnings.joined(separator: "\n"))
        XCTAssertEqual(s.warnings.first, "Line 3: “@media print” isn’t supported.")
    }

    func testMistakesNameTheirLine() {
        for (text, line) in [("editor {\n color: red;", 1), ("\n}", 2), ("\n\ncolor: red;", 3), ("editor {\n color: rgb(1,2;\n}", 2)] {
            XCTAssertThrowsError(try sheet(text), text) { XCTAssertEqual(($0 as? StyleError)?.line, line, text) }
        }
        XCTAssertEqual(try sheet("// only\n//\n/* comments */").isEmpty, true)
        XCTAssertEqual(try sheet("@a: 1;").isEmpty, false)
    }

    /// TaskPaper's own sheet, when TaskPaper is installed.
    func testReadsTaskPapersBaseSheet() throws {
        let path = "/Applications/TaskPaper.app/Contents/Resources/base-stylesheet.less"
        guard let source = try? String(contentsOfFile: path, encoding: .utf8) else { throw XCTSkip("TaskPaper isn’t installed") }
        let s = try sheet(source)
        XCTAssertEqual(s.warnings, [])
        let editor = s.values(for: StyleNode("editor"))
        XCTAssertEqual(hex(editor["color"]), "dbdbdb")
        XCTAssertEqual(hex(editor["background-color"]), "2e2e2e")
        XCTAssertEqual(editor["font-size"]?.number, 14)
        XCTAssertEqual(s.values(for: StyleNode("item", ["data-type": "project"]))["font-weight"]?.text, "bold")
        XCTAssertNotNil(s.values(for: StyleNode("item", ["data-done": ""]), StyleNode("run", ["content": ""]))["text-strikethrough"])
    }
}
