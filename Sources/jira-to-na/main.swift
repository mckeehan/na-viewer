import Foundation
import JiraImport

let usual = "~/.config/jira-to-na/config.json5"
let usage = """
Usage: jira-to-na [--preview] [--config <file>]
  -n, --preview        show what would change, and write nothing
  -c, --config <file>  settings to use instead of \(usual)
"""

func run() throws {
    var configPath = usual, preview = false
    var arguments = CommandLine.arguments.dropFirst()
    while let argument = arguments.popFirst() {
        switch argument {
        case "-n", "--preview": preview = true
        case "-c", "--config":
            guard let path = arguments.popFirst() else { throw ImportError(usage) }
            configPath = path
        case "-h", "--help": return print(usage)
        default: throw ImportError(usage)
        }
    }

    guard let data = FileManager.default.contents(atPath: (configPath as NSString).expandingTildeInPath) else { throw ImportError("There are no settings at \(configPath)") }
    let config: Config
    do { config = try Config(data: data) } catch { throw ImportError("\(configPath): \(error.localizedDescription)") }
    // A link is followed, so that it isn't replaced by the file.
    let url = config.fileURL.resolvingSymlinksInPath()
    guard FileManager.default.fileExists(atPath: url.deletingLastPathComponent().path) else { throw ImportError("The folder for \(config.file) doesn’t exist") }

    let issues = try Jira.search(config)
    // Read after Jira has answered, to leave as little time as possible for the file to change in between.
    let source = FileManager.default.fileExists(atPath: url.path) ? try String(contentsOf: url, encoding: .utf8) : ""
    let (text, changes) = try Importer(config).apply(issues, to: source)

    for change in changes {
        switch change {
        case .added(let title): print("  added     \(title)")
        case .reopened(let title): print("  reopened  \(title)")
        case .updated(let title): print("  updated   \(title)")
        case .finished(let title): print("  finished  \(title)")
        case .stillTimed: print("            (doing may still be timing it)")
        }
    }
    let count = issues.count == 1 ? "1 item" : "\(issues.count) items"
    if text == source { return print("\(count) in Jira, nothing to change") }
    if preview { return print("\(count) in Jira (preview, nothing written)") }
    try Data(text.utf8).write(to: url, options: .atomic)
    print("\(count) in Jira, \(config.file) updated")
}

do { try run() } catch {
    FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
    exit(1)
}
