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
    /// Finishes it as of an earlier time.
    static func finish(_ id: String, at time: Date, for file: URL) async -> Bool {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH:mm"
        return await run(file, "finish", "--unfinished", "--at", format.string(from: time), "--search", DoingLink.note(id))
    }
    static func resume(_ id: String, for file: URL) async -> Bool { await run(file, "finish", "--remove", "--search", DoingLink.note(id)) }
    /// Ends the entry without recording any time.
    static func cancel(_ id: String, for file: URL) async -> Bool { await run(file, "cancel", "--unfinished", "--search", DoingLink.note(id)) }

    /// The log entries linked to an id, from every section and from rotated files. Nil when `doing` can't be run or its answer can't be read.
    static func entries(_ id: String, for file: URL) async -> [DoingEntry]? {
        await entries(file, ["search", "--exact", "--output", "json", DoingLink.note(id)], linkedTo: id) { RotatedLog.files(of: $0, linkedTo: id) }
    }

    /// Everything logged on a day, from every section and from rotated files. The files are read here, because `doing` takes most of a second to start;
    /// it is asked only when that fails. The home folder's settings say where the log is, so no todo file's own settings apply.
    static func entries(on day: Date) async -> [DoingEntry]? {
        let date = Calendar.current.dateComponents([.year, .month, .day], from: day)
        let text = String(format: "%04d-%02d-%02d", date.year ?? 0, date.month ?? 0, date.day ?? 0)
        let home = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".doingrc")
        if let log = await logs.log(for: home), let found = read(log, on: text) { return found }
        return await entries(home, ["on", "--output", "json", text]) { RotatedLog.files(of: $0, on: text) }
    }

    /// Nil when a file can't be read.
    private static func read(_ log: URL, on day: String) -> [DoingEntry]? {
        var all: [DoingEntry] = []
        // No rotated file is dated today or later as a rule, so for today this is the current log alone.
        for file in [log] + RotatedLog.files(of: log, on: day) {
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
            all += DoingFile.entries(text, on: day).filter { !all.contains($0) }
        }
        return all.sorted { $0.start < $1.start }
    }

    /// Asks the current log and the rotated files that `rotated` picks.
    private static func entries(_ file: URL, _ arguments: [String], linkedTo id: String? = nil, rotated: (URL) -> [URL]) async -> [DoingEntry]? {
        async let current = output(file, arguments)
        let log = await logs.log(for: file)
        guard let first = await current, var all = try? DoingEntry.parse(first, linkedTo: id) else { return nil }
        for old in log.map(rotated) ?? [] {
            guard let more = await output(file, ["--doing_file", old.path] + arguments), let found = try? DoingEntry.parse(more, linkedTo: id) else { return nil }
            all += found.filter { !all.contains($0) }
        }
        return all.sorted { $0.start < $1.start }
    }

    /// Where the log is for each folder. Asking takes `doing` most of a second, so the last answer is used, also from before the app was opened,
    /// and asked for again in the background once it is ten minutes old.
    private actor Logs {
        private static let setting = "doingLogs"
        private var known = UserDefaults.standard.dictionary(forKey: setting) as? [String: String] ?? [:]
        private var asked: [String: Date] = [:]

        func log(for file: URL) async -> URL? {
            let folder = file.deletingLastPathComponent()
            if let path = known[folder.path], FileManager.default.fileExists(atPath: path) {
                if asked[folder.path].map({ Date().timeIntervalSince($0) > 600 }) ?? true {
                    asked[folder.path] = Date()
                    Task { await ask(file, folder) }
                }
                return URL(filePath: path)
            }
            return await ask(file, folder)
        }

        @discardableResult private func ask(_ file: URL, _ folder: URL) async -> URL? {
            guard let data = await output(file, ["config", "get", "--output", "raw", "doing_file"]) else { return nil }
            let path = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !path.isEmpty else { return nil }
            let log = URL(filePath: (path as NSString).expandingTildeInPath, relativeTo: folder).absoluteURL
            asked[folder.path] = Date()
            if known[folder.path] != log.path {
                known[folder.path] = log.path
                UserDefaults.standard.set(known, forKey: Self.setting)
            }
            return log
        }
    }
    private static let logs = Logs()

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
