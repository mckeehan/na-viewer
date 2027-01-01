import Foundation

/// A first todo file, for someone who has none.
public enum NewFile {
    public static let text = "Inbox:\nArchive:\n"

    /// The extension of todo files: `ext` in the text of na's `na.rc`, or na's usual one.
    public static func fileExtension(config: String?) -> String {
        for line in (config ?? "").split(whereSeparator: \.isNewline) where line.hasPrefix("ext:") {
            let value = line.dropFirst(4).prefix { $0 != "#" }.trimmingCharacters(in: CharacterSet(charactersIn: " \t\"'."))
            if !value.isEmpty { return value }
        }
        return "taskpaper"
    }

    /// The name with the extension, without which na wouldn't find the file.
    public static func named(_ name: String, _ ext: String) -> String {
        name.lowercased().hasSuffix("." + ext.lowercased()) ? name : name + "." + ext
    }

    /// Creates the file and adds it to na's list, or does neither. Never replaces a file.
    public static func create(at url: URL, registry: URL) throws {
        let files = FileManager.default, list = registry.resolvingSymlinksInPath()
        // A list that is there but can't be read must not be taken for an empty one.
        var known = files.fileExists(atPath: list.path) ? try String(contentsOf: list, encoding: .utf8) : ""
        guard !files.fileExists(atPath: url.path) else {
            throw EditError("There is already a file named \(url.lastPathComponent) in that folder. Choose another name, or run “na next” in the folder to show that file here.")
        }
        try Data(text.utf8).write(to: url, options: .withoutOverwriting)
        do {
            try files.createDirectory(at: list.deletingLastPathComponent(), withIntermediateDirectories: true)
            if !known.split(whereSeparator: \.isNewline).contains(Substring(url.path)) {
                if !known.isEmpty, !known.hasSuffix("\n") { known += "\n" }
                try Data((known + url.path + "\n").utf8).write(to: list, options: .atomic)
            }
        } catch {
            try? files.removeItem(at: url)
            throw error
        }
    }
}
