import Foundation
import TaskPaperKit

/// Runs the `doing` command in the todo file's folder, because `doing` reads per-folder `.doingrc` settings.
/// Items are only linked when it is installed.
enum Doing {
    /// `DOING_BIN` overrides the location, as in the na plugins.
    static let binary: String? = {
        if let path = ProcessInfo.processInfo.environment["DOING_BIN"] { return path }
        return ["/usr/local/bin/doing", "/opt/homebrew/bin/doing"].first(where: FileManager.default.isExecutableFile)
    }()

    static func start(_ title: String, id: String, for file: URL) async -> Bool { await run(file, "now", "--note", DoingLink.note(id), title) }
    /// Fails when there is no running entry for the id.
    static func finish(_ id: String, for file: URL) async -> Bool { await run(file, "finish", "--unfinished", "--search", DoingLink.note(id)) }
    static func resume(_ id: String, for file: URL) async -> Bool { await run(file, "finish", "--remove", "--search", DoingLink.note(id)) }
    /// Ends the entry without recording any time.
    static func cancel(_ id: String, for file: URL) async -> Bool { await run(file, "cancel", "--unfinished", "--search", DoingLink.note(id)) }

    private static func run(_ file: URL, _ arguments: String...) async -> Bool {
        guard let binary else { return false }
        return await withCheckedContinuation { done in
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
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            process.terminationHandler = { done.resume(returning: $0.terminationReason == .exit && $0.terminationStatus == 0) }
            do { try process.run() } catch {
                process.terminationHandler = nil
                done.resume(returning: false)
                return
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 15) { if process.isRunning { process.terminate() } }
        }
    }
}
