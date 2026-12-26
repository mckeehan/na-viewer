import SwiftUI
import TaskPaperKit

/// The colors and fonts of the window. The standard themes have no sheet and use the Mac's own.
struct Theme: Identifiable {
    enum Source: Equatable { case builtin, taskPaper, own }

    let id: String
    let name: String
    var source = Source.builtin
    /// Nil follows the Mac.
    var isDark: Bool?
    var warnings: [String] = []
    private var sheet: Stylesheet?
    private var editor: [String: StyleValue] = [:]
    private var sidebarStyle: [String: StyleValue] = [:]

    static let system = Theme(id: "system", name: "System")

    init(id: String, name: String, isDark: Bool? = nil) { self.id = id; self.name = name; self.isDark = isDark }

    init(id: String, name: String, source: Source, less: String) throws {
        self.id = id
        self.name = name
        self.source = source
        let sheet = try Stylesheet([Self.base, less], environment: Self.environment)
        self.sheet = sheet
        editor = sheet.values(for: StyleNode("editor"))
        sidebarStyle = sheet.values(for: StyleNode("sidebar"))
        isDark = editor["background-color"]?.color?.isDark ?? Self.macIsDark
        warnings = sheet.warnings
    }

    /// Defines the variables TaskPaper's base sheet does, so themes that only change those work.
    private static let base = """
    @appearance: $APPEARANCE;
    @base-font-size: 14;
    @user-font-size: $USER_FONT_SIZE;
    @ui-scale: @user-font-size / @base-font-size;
    @light-text-color: rgb(20%, 20%, 20%);
    @light-background-color: white;
    @dark-text-color: rgb(86%, 86%, 86%);
    @dark-background-color: rgb(18%, 18%, 18%);
    @current-text-color: "@{appearance}-text-color";
    @current-background-color: "@{appearance}-background-color";
    @tint-color: $CONTROL_ACCENT_COLOR;
    @text-color: @@current-text-color;
    @background-color: @@current-background-color;
    @selection-color: mix(@tint-color, @background-color, 30%);
    @invisibles-color: mix(@tint-color, @background-color, 70%);
    @font-family: -apple-user;
    @line-height-multiple: 1.3;
    @handle-size: floor(7 * @ui-scale);
    @handle-color: @tint-color;
    @handle-secondary-color: mix(@tint-color, @background-color, 40%);
    editor {
      color: @text-color; background-color: @background-color; caret-color: @tint-color;
      font-family: @font-family; font-size: @user-font-size; selection-background-color: @selection-color;
    }
    run[link] { color: @tint-color; }
    """

    static var macIsDark: Bool { UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark" }

    private static var environment: [String: StyleValue] {
        ["APPEARANCE": .text(macIsDark ? "dark" : "light"), "USER_FONT_SIZE": .number(baseSize, unit: ""),
         "CONTROL_ACCENT_COLOR": .color(StyleColor(.controlAccentColor)),
         "SELECTED_CONTENT_BACKGROUND_COLOR": .color(StyleColor(.selectedContentBackgroundColor))]
    }

    private static let baseSize = 14.0

    // MARK: Window

    var text: Color { editor["color"]?.color.map(Color.init) ?? .primary }
    var secondary: Color { blend("color", 0.62) ?? .secondary }
    var background: Color { editor["background-color"]?.color.map(Color.init) ?? Color(nsColor: .textBackgroundColor) }
    /// Nil uses the Mac's translucent sidebar.
    var sidebar: Color? { sidebarStyle["background-color"]?.color.map(Color.init) ?? blend("color", 0.06) }
    var tint: Color { (editor["caret-color"] ?? link["color"])?.color.map(Color.init) ?? .accentColor }
    /// Readable on `tint`.
    var onTint: Color { editor["caret-color"]?.color.map { $0.isDark ? .white : .black } ?? .white }
    var selection: Color { editor["selection-background-color"]?.color.map(Color.init) ?? .accentColor.opacity(0.25) }
    private var link: [String: StyleValue] { sheet?.values(for: StyleNode("run", ["link": ""])) ?? [:] }
    var linkColor: Color { link["color"]?.color.map(Color.init) ?? tint }

    /// A color of the editor laid over its background.
    private func blend(_ name: String, _ share: Double) -> Color? {
        guard let color = editor[name]?.color, let background = editor["background-color"]?.color else { return nil }
        return Color(color.mixed(with: background, weight: share))
    }

    /// A theme's own text size, as a multiple, so Bigger and Smaller Text still work.
    var scale: Double { min(max((editor["font-size"]?.number ?? Self.baseSize) / Self.baseSize, 0.5), 3) }

    func font(_ size: Double, weight: Font.Weight = .regular) -> Font { Self.font(editor, size, weight) }

    private static func font(_ style: [String: StyleValue], _ size: Double, _ weight: Font.Weight) -> Font {
        // System font names such as -apple-user and SFNS-Text aren't fonts that can be asked for by name.
        guard let family = style["font-family"]?.text, !family.hasPrefix("-"), !family.hasPrefix("."),
              NSFont(name: family, size: 12) != nil || NSFontManager.shared.availableFontFamilies.contains(family) else {
            return .system(size: size, weight: weight)
        }
        return .custom(family, fixedSize: size).weight(weight)
    }

    // MARK: Items

    /// What the theme says about one item. Nil leaves the app's own look.
    struct Look {
        var color: Color?
        var font: Font
        var background: Color?
        var strikethrough: Bool?
        var strikethroughColor: Color?
    }

    func look(_ item: Item, size: Double) -> Look {
        let isProject = item.type == .project
        guard let sheet else { return Look(font: .system(size: isProject ? size + 1 : size, weight: isProject ? .semibold : .regular)) }
        let node = Self.node(item)
        let row = sheet.values(for: node)
        let words = row.merging(sheet.values(for: node, StyleNode("run", ["content": "", "display": ""]))) { $1 }
        let style = editor.merging(words) { $1 }
        let weight: Font.Weight = switch words["font-weight"] {
        case .text(let s)?: ["bold": .bold, "semibold": .semibold, "medium": .medium, "light": .light, "thin": .thin][s.lowercased()] ?? .regular
        case .number(let n, _)?: n >= 700 ? .bold : n >= 600 ? .semibold : n >= 500 ? .medium : n < 400 ? .light : .regular
        default: isProject ? .semibold : .regular
        }
        // The list's size already includes the editor's scale.
        let own = words["font-size"]?.number.map { $0 / Self.baseSize / scale } ?? (isProject ? (size + 1) / size : 1)
        var font = Self.font(style, size * min(max(own, 0.5), 3), weight)
        if let slant = words["font-style"]?.text, slant != "normal" { font = font.italic() }
        return Look(color: words["color"]?.color.map(Color.init), font: font,
                    background: row["background-color"]?.color.map(Color.init),
                    strikethrough: words["text-strikethrough"]?.text.map { !["none", "NSUnderlineStyleNone"].contains($0) },
                    strikethroughColor: words["text-strikethrough-color"]?.color.map(Color.init))
    }

    func color(of tag: TaskPaperKit.Tag, on item: Item) -> (text: Color?, background: Color?) {
        guard let sheet else { return (nil, nil) }
        let run = StyleNode("run", ["tag": "data-\(tag.name)", "tagname": "data-\(tag.name)", "data-\(tag.name)": tag.value ?? ""])
        let style = sheet.values(for: Self.node(item), run)
        return (style["color"]?.color.map(Color.init), style["background-color"]?.color.map(Color.init))
    }

    private static func node(_ item: Item) -> StyleNode {
        let type = switch item.type { case .project: "project"; case .task: "task"; default: "note" }
        var attributes = ["data-type": type, "depth": "\(item.indent + 1)"]
        for tag in item.tags { attributes["data-\(tag.name)"] = tag.value ?? "" }
        return StyleNode("item", attributes)
    }
}

extension Color {
    /// Yellow, darkened on light backgrounds where it could hardly be read.
    static let gold = Color(nsColor: NSColor(name: nil) {
        $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .systemYellow : NSColor(srgbRed: 0.65, green: 0.45, blue: 0, alpha: 1)
    })

    /// Black or white, thinned, so that it suits light and dark themes alike.
    static let headingBand = Color.primary.opacity(0.08)

    init(_ c: StyleColor) { self.init(.sRGB, red: c.red, green: c.green, blue: c.blue, opacity: c.alpha) }
}

extension StyleColor {
    init(_ color: NSColor) {
        let c = color.usingColorSpace(.sRGB) ?? .systemBlue
        self.init(c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent)
    }
}

/// The themes to choose from: the app's, TaskPaper's stylesheets, and files added to the app's Themes folder.
@Observable @MainActor
final class ThemeStore {
    private(set) var themes: [Theme] = []
    /// Files that couldn't be read, with the reason.
    private(set) var problems: [(name: String, message: String)] = []
    var selected: String = UserDefaults.standard.string(forKey: "theme") ?? Theme.system.id {
        didSet { UserDefaults.standard.set(selected, forKey: "theme"); applyAppearance() }
    }

    var current: Theme { themes.first { $0.id == selected } ?? .system }

    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var state = ""

    private static let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    static let folder = support.appending(path: "NA Viewer/Themes")
    static let taskPaperFolder = support.appending(path: "TaskPaper/StyleSheets")

    init() {
        reload()
        let refresh: @Sendable (Notification) -> Void = { [weak self] _ in Task { @MainActor in self?.reload() } }
        for name in ["AppleInterfaceThemeChangedNotification", "AppleColorPreferencesChangedNotification"] {
            observers.append(DistributedNotificationCenter.default().addObserver(forName: .init(name), object: nil, queue: .main, using: refresh))
        }
        // Picks up a theme edited in another app.
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main, using: refresh))
    }

    func reload() {
        let files = Self.sheets(in: Self.folder).map { ($0, Theme.Source.own) } + Self.sheets(in: Self.taskPaperFolder).map { ($0, Theme.Source.taskPaper) }
        let read = files.map { ($0.0, $0.1, try? String(contentsOf: $0.0, encoding: .utf8)) }
        let now = "\(Theme.macIsDark) \(NSColor.controlAccentColor.usingColorSpace(.sRGB)?.description ?? "") " + read.map { "\($0.0.path)\n\($0.2 ?? "?")" }.joined(separator: "\n")
        guard now != state else { return }
        state = now

        var found = [Theme.system, Theme(id: "light", name: "Light", isDark: false), Theme(id: "dark", name: "Dark", isDark: true)]
        found += Self.builtin.compactMap { try? Theme(id: $0.name, name: $0.name, source: .builtin, less: $0.less) }
        var failed: [(String, String)] = []
        for (url, source, text) in read {
            let name = url.deletingPathExtension().lastPathComponent
            guard let text else { failed.append((name, "The file couldn’t be read.")); continue }
            // TaskPaper creates a sheet with only comments, which would look like System.
            if source == .taskPaper, (try? Stylesheet([text]))?.isEmpty == true { continue }
            do { found.append(try Theme(id: url.path, name: name, source: source, less: text)) } catch { failed.append((name, error.localizedDescription)) }
        }
        themes = found
        problems = failed.map { (name: $0.0, message: $0.1) }
        applyAppearance()
    }

    /// Copies a stylesheet into the Themes folder and switches to it.
    func add(_ url: URL) throws {
        let name = url.deletingPathExtension().lastPathComponent
        let text = try String(contentsOf: url, encoding: .utf8)
        _ = try Theme(id: "", name: name, source: .own, less: text)
        let files = FileManager.default
        try files.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        var target = Self.folder.appending(path: "\(name).less"), n = 2
        while files.fileExists(atPath: target.path), (try? String(contentsOf: target, encoding: .utf8)) != text {
            target = Self.folder.appending(path: "\(name) \(n).less")
            n += 1
        }
        try Data(text.utf8).write(to: target)
        reload()
        selected = target.path
    }

    /// Set for the whole app, so menus, sheets and pop-ups match too.
    private func applyAppearance() {
        let name: NSAppearance.Name? = current.isDark.map { $0 ? .darkAqua : .aqua }
        // NSApp doesn't exist yet when the app is being created.
        DispatchQueue.main.async { NSApp.appearance = name.flatMap(NSAppearance.init(named:)) }
    }

    private static func sheets(in folder: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { ["less", "css"].contains($0.pathExtension.lowercased()) }
            // The listing can spell the folder differently, and a theme is remembered by its path.
            .map { folder.appending(path: $0.lastPathComponent) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    private static let builtin: [(name: String, less: String)] = [
        ("Paper", "@text-color: #43352b; @background-color: #f8f1e3; @tint-color: #a0522d; sidebar { background-color: #efe5d0; }"),
        ("Solarized Light", "@text-color: #586e75; @background-color: #fdf6e3; @tint-color: #268bd2; sidebar { background-color: #eee8d5; }"),
        ("Solarized Dark", "@text-color: #93a1a1; @background-color: #002b36; @tint-color: #268bd2; sidebar { background-color: #073642; }"),
        ("Nord", "@text-color: #d8dee9; @background-color: #2e3440; @tint-color: #88c0d0; sidebar { background-color: #292e39; } item[data-type=\"project\"] { color: #81a1c1; }"),
        ("Dracula", "@text-color: #f8f8f2; @background-color: #282a36; @tint-color: #bd93f9; sidebar { background-color: #21222c; } item[data-type=\"project\"] { color: #8be9fd; }"),
        ("Gruvbox", "@text-color: #ebdbb2; @background-color: #282828; @tint-color: #83a598; sidebar { background-color: #1d2021; } item[data-type=\"project\"] { color: #fabd2f; }"),
    ]
}

extension EnvironmentValues {
    @Entry var theme = Theme.system
}

extension View {
    /// Sets a heading apart from the items under it, over the whole width.
    func headingBand() -> some View { background(Color.headingBand, in: RoundedRectangle(cornerRadius: 6)) }

    func themed(_ theme: Theme) -> some View {
        foregroundStyle(theme.text, theme.secondary, theme.secondary.opacity(0.6))
            .background(theme.sidebar ?? .clear)
            .toolbarBackground(theme.sidebar ?? .clear, for: .windowToolbar)
            .toolbarBackground(theme.sidebar == nil ? .automatic : .visible, for: .windowToolbar)
            .environment(\.theme, theme)
            .tint(theme.tint)
    }
}

/// The background of the rail, lists and details panel.
struct SidebarBackground: View {
    @Environment(\.theme) private var theme
    var body: some View {
        if let color = theme.sidebar { color } else { SidebarMaterial() }
    }
}
