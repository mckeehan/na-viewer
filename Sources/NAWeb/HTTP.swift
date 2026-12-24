import Foundation

/// One HTTP/1.1 request, read from what has arrived so far.
public struct HTTPRequest: Equatable {
    public let method: String
    public let path: String
    public let query: [String: String]
    /// By lowercase name.
    public let headers: [String: String]
    public let body: Data

    static let headLimit = 16 * 1024, bodyLimit = 256 * 1024

    /// Nil while more has to arrive. Throws the answer to give when it can't be read.
    public static func read(_ data: Data) throws -> HTTPRequest? {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else {
            if data.count > headLimit { throw HTTPResponse.problem(431, "The request is too long.") }
            return nil
        }
        let bad = HTTPResponse.problem(400, "The request can’t be read.")
        guard end.lowerBound - data.startIndex <= headLimit, let head = String(data: data[..<end.lowerBound], encoding: .utf8) else { throw bad }
        var lines = head.components(separatedBy: "\r\n")
        let first = lines.removeFirst().split(separator: " ", omittingEmptySubsequences: false)
        guard first.count == 3, first[2].hasPrefix("HTTP/1."), first[1].hasPrefix("/"), let url = URLComponents(string: "http://mac" + first[1]) else { throw bad }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":"), colon != line.startIndex, !line[..<colon].contains(where: \.isWhitespace) else { throw bad }
            let name = line[..<colon].lowercased()
            // Two lengths could make a proxy and this server disagree about where a request ends.
            guard name != "content-length" || headers[name] == nil else { throw bad }
            headers[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        guard headers["transfer-encoding"] == nil else { throw HTTPResponse.problem(411, "Send the length of the request.") }
        var length = 0
        if let text = headers["content-length"] {
            guard !text.isEmpty, text.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(text) else { throw bad }
            length = n
        }
        guard length <= bodyLimit else { throw HTTPResponse.problem(413, "The request is too long.") }
        let body = data[end.upperBound...]
        guard body.count >= length else { return nil }
        let query = (url.queryItems ?? []).map { ($0.name, ($0.value ?? "").replacingOccurrences(of: "+", with: " ")) }
        return HTTPRequest(method: String(first[0]), path: url.path, query: Dictionary(query, uniquingKeysWith: { a, _ in a }), headers: headers, body: Data(body.prefix(length)))
    }

    /// The key sent as `Authorization: Bearer …`.
    public var key: String? {
        guard let value = headers["authorization"], value.lowercased().hasPrefix("bearer ") else { return nil }
        return value.dropFirst(7).trimmingCharacters(in: .whitespaces)
    }

    /// What was sent as JSON. Other pages can't send this type without permission, which they never get.
    public func json<T: Decodable>(_ type: T.Type) throws -> T {
        guard headers["content-type"]?.lowercased().hasPrefix("application/json") == true else { throw HTTPResponse.problem(415, "Send JSON.") }
        do { return try JSONDecoder().decode(type, from: body) } catch { throw HTTPResponse.problem(400, "The request is missing something, or has something it shouldn’t.") }
    }
}

public struct HTTPResponse: Error, Equatable {
    public let status: Int
    public let type: String
    public let body: Data

    public init(status: Int = 200, type: String, body: Data) { (self.status, self.type, self.body) = (status, type, body) }

    public static func json(_ value: some Encodable, status: Int = 200) -> HTTPResponse {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return HTTPResponse(status: status, type: "application/json", body: (try? encoder.encode(value)) ?? Data())
    }

    public static func text(_ words: String, status: Int = 200) -> HTTPResponse { HTTPResponse(status: status, type: "text/plain", body: Data(words.utf8)) }

    /// The same problem in plain words, for a Shortcut to show as they are.
    public var inWords: HTTPResponse { (try? JSONDecoder().decode([String: String].self, from: body)["error"]).map { .text($0, status: status) } ?? self }

    public static func problem(_ status: Int, _ message: String) -> HTTPResponse { json(["error": message], status: status) }

    private static let reasons = [200: "OK", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden", 404: "Not Found", 405: "Method Not Allowed", 409: "Conflict",
                                  411: "Length Required", 413: "Content Too Large", 415: "Unsupported Media Type", 429: "Too Many Requests", 431: "Request Header Fields Too Large", 503: "Service Unavailable"]

    public var data: Data {
        let head = [
            "HTTP/1.1 \(status) \(Self.reasons[status] ?? "Error")",
            "Content-Type: \(type)" + (type.hasPrefix("text/") || type.hasSuffix("json") ? "; charset=utf-8" : ""),
            "Content-Length: \(body.count)",
            // Nothing on the way may keep or rewrite any of it. The page keeps its own copy, in worker.js.
            "Cache-Control: private, no-store, no-transform",
            "CDN-Cache-Control: no-store",
            "Content-Security-Policy: default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self'; connect-src 'self'; manifest-src 'self'; worker-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
            "X-Content-Type-Options: nosniff",
            "Referrer-Policy: no-referrer",
            "Connection: close",
        ].joined(separator: "\r\n") + "\r\n\r\n"
        return Data(head.utf8) + body
    }
}
