import Foundation

/// The dated files `doing rotate` moves old entries to: `log_2026-12-20.md` beside `log.md`.
public enum RotatedLog {
    /// The files that may hold an entry linked to the id, oldest first.
    public static func files(of log: URL, linkedTo id: String) -> [URL] {
        files(of: log).filter { holds(DoingLink.note(id), $0.url) }.map(\.url)
    }

    /// The files that hold an entry from a day, given as `2026-12-20`. A file has nothing from after the date in its name.
    public static func files(of log: URL, on day: String) -> [URL] {
        files(of: log).filter { $0.day >= day && holds("- \(day) ", $0.url) }.map(\.url)
    }

    private static func files(of log: URL) -> [(day: String, url: URL)] {
        let start = log.deletingPathExtension().lastPathComponent + "_", end = "." + log.pathExtension
        let folder = log.deletingLastPathComponent()
        return ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).compactMap { name in
            guard name.hasPrefix(start), name.hasSuffix(end), name.count > start.count + end.count else { return nil }
            let day = String(name.dropFirst(start.count).dropLast(end.count))
            return day.wholeMatch(of: #/\d{4}-\d{2}-\d{2}/#) == nil ? nil : (day, folder.appending(path: name))
        }
        .sorted { $0.day < $1.day }
    }

    private static func holds(_ text: String, _ file: URL) -> Bool {
        (try? Data(contentsOf: file))?.range(of: Data(text.utf8)) != nil
    }
}
