import Foundation
import TaskPaperKit

/// Runs the `doing` command in the todo file's folder, because `doing` reads per-folder `.doingrc` settings.
/// Items are only linked when it is installed and turned on in Settings.
enum Doing {
    /// `DOING_BIN` overrides the location, as in the na plugins.
    static let binary: String? = {
        if let path = ProcessInfo.processInfo.environment["DOING_BIN"] { return path }
        return ["/usr/local/bin/doing", "/opt/homebrew/bin/doing"].first(where: FileManager.default.isExecutableFile)
    }()

    /// The name of the setting that turns the link off.
    static let setting = "usesDoing"
    static var isOn: Bool { binary != nil && UserDefaults.standard.object(forKey: setting) as? Bool ?? true }

    static func start(_ title: String, id: String, for file: URL) async -> Bool { await run(file, "now", "--note", DoingLink.note(id), title) }
    /// Fails when there is no running entry for the id.
    static func finish(_ id: String, for file: URL) async -> Bool { await run(file, "finish", "--unfinished", "--search", DoingLink.note(id)) }
    static func resume(_ id: String, for file: URL) async -> Bool { await run(file, "finish", "--remove", "--search", DoingLink.note(id)) }
    /// Ends the entry without recording any time.
    static func cancel(_ id: String, for file: URL) async -> Bool { await run(file, "cancel", "--unfinished", "--search", DoingLink.note(id)) }

    /// The log entries linked to an id, from every section. Nil when `doing` can't be run or its answer can't be read.
    static func entries(_ id: String, for file: URL) async -> [DoingEntry]? {
        guard let output = await output(file, ["search", "--exact", "--output", "json", DoingLink.note(id)]) else { return nil }
        return try? DoingEntry.parse(output, linkedTo: id)
    }

    /// Everything logged on a day, from every section. Read in the home folder, so no todo file's own settings apply.
    static func entries(on day: Date) async -> [DoingEntry]? {
        let date = Calendar.current.dateComponents([.year, .month, .day], from: day)
        let text = String(format: "%04d-%02d-%02d", date.year ?? 0, date.month ?? 0, date.day ?? 0)
        guard let output = await output(FileManager.default.homeDirectoryForCurrentUser.appending(path: ".doingrc"), ["on", "--output", "json", text]) else { return nil }
        return try? DoingEntry.parse(output)
    }

    private static func run(_ file: URL, _ arguments: String...) async -> Bool { await output(file, arguments) != nil }

    /// What the command printed, or nil if it failed or took too long.
    private static func output(_ file: URL, _ arguments: [String]) async -> Data? {
        guard let binary else { return nil }
        let process = Process()
        process.executableURL = URL(filePath: binary)
        process.arguments = arguments
        let folder = file.deletingLastPathComponent()
        process.currentDirectoryURL = folder
        // Apps opened from Finder get a bare PATH; use the same Ruby as the shell.
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (environment["PATH"] ?? "/usr/bin:/bin")
        environment["LANG"] = environment["LANG"] ?? "en_US.UTF-8"
        environment["PWD"] = folder.path
        process.environment = environment
        let pipe = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        return await withCheckedContinuation { done in
            DispatchQueue.global().async {
                do { try process.run() } catch { return done.resume(returning: nil) }
                DispatchQueue.global().asyncAfter(deadline: .now() + 15) { if process.isRunning { process.terminate() } }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                done.resume(returning: process.terminationReason == .exit && process.terminationStatus == 0 ? data : nil)
            }
        }
    }
}
