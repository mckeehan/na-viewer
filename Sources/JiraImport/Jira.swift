import Foundation

public struct Issue: Equatable {
    public let key: String
    public let summary: String
    public let status: String
    public init(key: String, summary: String, status: String) { (self.key, self.summary, self.status) = (key, summary, status) }

    /// Reads what `acli jira workitem search --json` prints.
    public static func parse(_ json: Data) throws -> [Issue] {
        struct Row: Decodable {
            struct Fields: Decodable {
                struct Status: Decodable { let name: String }
                let summary: String
                let status: Status
            }
            let key: String
            let fields: Fields
        }
        do { return try JSONDecoder().decode([Row].self, from: json).map { Issue(key: $0.key, summary: $0.fields.summary, status: $0.fields.status.name) } }
        catch { throw ImportError("acli’s answer wasn’t the list of items expected") }
    }
}

/// Jira through Atlassian's own command line tool, which keeps the sign-in, so no token is needed here.
public enum Jira {
    public static func search(_ config: Config) throws -> [Issue] {
        let process = Process()
        process.executableURL = try acli(config)
        process.arguments = ["jira", "workitem", "search", "--jql", config.jql, "--fields", "key,summary,status", "--paginate", "--json"]
        let out = Pipe(), err = Pipe()
        (process.standardInput, process.standardOutput, process.standardError) = (FileHandle.nullDevice, out, err)
        try process.run()
        let answer = out.fileHandleForReading.readDataToEndOfFile()
        let problem = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let said = problem.isEmpty ? String(decoding: answer, as: UTF8.self) : problem
            throw ImportError("Jira couldn’t be read. acli said: \(said.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        return try Issue.parse(answer)
    }

    private static func acli(_ config: Config) throws -> URL {
        // launchd's PATH leaves Homebrew out.
        let path = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map { "\($0)/acli" }
        let places = config.acli.map { [($0 as NSString).expandingTildeInPath] } ?? path + ["/opt/homebrew/bin/acli", "/usr/local/bin/acli"]
        guard let found = places.first(where: FileManager.default.isExecutableFile) else {
            throw ImportError("acli wasn’t found\(config.acli.map { " at \($0)" } ?? ""). Install it with “brew install acli”, then run “acli jira auth login”.")
        }
        return URL(filePath: found)
    }
}
