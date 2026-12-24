import Foundation
import TaskPaperKit

public struct ImportError: Error, Equatable, LocalizedError {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

/// What to fetch and where to write it. The file is JSON5, so it can have comments and single-quoted text.
public struct Config: Decodable, Equatable {
    /// The todo file to write. `~` is the home folder.
    public var file: String
    /// The project new items go to, created if it is missing.
    public var project = "JIRA Tasks"
    /// The address of the Jira site, for links.
    public var site: String
    public var jql: String
    /// Given to new items.
    public var tags = ["na"]
    /// Added while an item has a Jira status, and removed when it leaves it.
    public var statusTags: [String: [String]] = [:]
    /// Where Atlassian's command line tool is, when it isn't in a usual place.
    public var acli: String?

    private enum Key: String, CodingKey, CaseIterable { case file, project, site, jql, tags, statusTags, acli }
    private struct AnyKey: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    public init(from decoder: Decoder) throws {
        let unknown = try decoder.container(keyedBy: AnyKey.self).allKeys.map(\.stringValue).filter { Key(rawValue: $0) == nil }
        guard unknown.isEmpty else { throw ImportError("unknown setting “\(unknown.sorted().joined(separator: "”, “"))”") }
        let c = try decoder.container(keyedBy: Key.self)
        func required(_ key: Key) throws -> String {
            guard let value = try c.decodeIfPresent(String.self, forKey: key), !value.isEmpty else { throw ImportError("“\(key.rawValue)” is missing") }
            return value
        }
        file = try required(.file)
        site = try required(.site)
        jql = try required(.jql)
        project = try c.decodeIfPresent(String.self, forKey: .project) ?? project
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? tags
        statusTags = try c.decodeIfPresent([String: [String]].self, forKey: .statusTags) ?? statusTags
        acli = try c.decodeIfPresent(String.self, forKey: .acli)
        while site.hasSuffix("/") { site.removeLast() }
        for tag in tags + statusTags.values.joined() {
            guard let name = TagInput.parse(tag)?.name else { throw ImportError("“\(tag)” isn’t a tag") }
            // The import keeps track of its items with these.
            guard !["jira", "done"].contains(name) else { throw ImportError("@\(name) can’t be used in “tags” or “statusTags”") }
        }
    }

    public init(data: Data) throws {
        let decoder = JSONDecoder()
        decoder.allowsJSON5 = true
        do { self = try decoder.decode(Config.self, from: data) }
        catch DecodingError.typeMismatch(_, let context), DecodingError.valueNotFound(_, let context) {
            throw ImportError("“\(context.codingPath.map(\.stringValue).joined(separator: "."))” has the wrong kind of value")
        } catch DecodingError.dataCorrupted(let context) {
            throw ImportError("it isn’t valid JSON5: \((context.underlyingError as NSError?)?.userInfo[NSDebugDescriptionErrorKey] as? String ?? context.debugDescription)")
        }
    }

    public var fileURL: URL { URL(filePath: (file as NSString).expandingTildeInPath) }
}
