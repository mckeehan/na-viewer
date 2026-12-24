import CryptoKit
import Foundation

/// A phone or other device allowed to use the web API. Only a hash of its key is kept.
public struct Device: Codable, Identifiable, Equatable {
    public let id: UUID
    public let name: String
    public let added: Date
    public var seen: Date?
    let hash: String
    /// Set for the key of a Shortcut, which can only add. It is the device that asked for it, and goes when that does.
    public let owner: UUID?
    public var onlyAdds: Bool { owner != nil }

    /// A new device, and the key to give it. The key can't be found again.
    public static func new(_ name: String, onlyAddsFor owner: UUID? = nil, now: Date = Date()) -> (Device, key: String) {
        let key = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        let name = String(name.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(40))
        return (Device(id: UUID(), name: name.isEmpty ? "Device" : name, added: now, seen: nil, hash: hash(key), owner: owner), key)
    }

    static func hash(_ key: String) -> String { SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined() }

    /// Whether it may make this request.
    public func may(_ request: HTTPRequest) -> Bool { !onlyAdds || (request.method == "POST" && request.path == "/api/capture") }

    public func has(_ key: String) -> Bool { hash == Self.hash(key) }
}

/// A code shown on the Mac that lets one device in. It lasts a few minutes and a few wrong guesses.
public struct PairingCode {
    public let code: String
    public let expires: Date
    private var guesses = 10

    public init(now: Date = Date()) {
        // Without the letters and digits that look alike.
        code = String((0..<8).map { _ in "ABCDEFGHJKMNPQRSTUVWXYZ23456789".randomElement()! })
        expires = now.addingTimeInterval(5 * 60)
    }

    public var isSpent: Bool { guesses <= 0 }
    public func isOver(_ now: Date = Date()) -> Bool { isSpent || now >= expires }
    public var spaced: String { code.prefix(4) + " " + code.suffix(4) }

    public mutating func accepts(_ typed: String, now: Date = Date()) -> Bool {
        guard !isOver(now) else { return false }
        if typed.uppercased().filter({ $0.isLetter || $0.isNumber }) == code { return true }
        guesses -= 1
        return false
    }
}
