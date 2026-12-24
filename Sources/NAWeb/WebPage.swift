import CryptoKit
import Foundation

/// The files of the page for phones.
public enum WebPage {
    private static let version: String = {
        var hash = SHA256()
        for file in [PackageResources.index_html, PackageResources.app_js, PackageResources.app_css, PackageResources.app_webmanifest, PackageResources.worker_js] { hash.update(data: Data(file)) }
        return hash.finalize().prefix(8).map { String(format: "%02x", $0) }.joined()
    }()

    /// - Parameter icon: Draws the app's icon as a PNG this many pixels wide.
    public static func file(_ path: String, icon: (Int) -> Data?) throws -> HTTPResponse {
        switch path {
        case "/", "/index.html":
            // Each version has addresses of its own, so that no copy of an older one kept on the way is used.
            let page = String(decoding: PackageResources.index_html, as: UTF8.self)
                .replacingOccurrences(of: "\"app.js\"", with: "\"app.js?v=\(version)\"").replacingOccurrences(of: "\"app.css\"", with: "\"app.css?v=\(version)\"")
            return HTTPResponse(type: "text/html", body: Data(page.utf8))
        case "/app.js": return HTTPResponse(type: "text/javascript", body: Data(PackageResources.app_js))
        case "/app.css": return HTTPResponse(type: "text/css", body: Data(PackageResources.app_css))
        case "/worker.js":
            // A new version of any file changes this one, which tells phones to fetch them all again.
            return HTTPResponse(type: "text/javascript", body: Data("const version = '\(version)'\n".utf8) + Data(PackageResources.worker_js))
        case "/app.webmanifest": return HTTPResponse(type: "application/manifest+json", body: Data(PackageResources.app_webmanifest))
        case "/icon-180.png", "/icon-512.png":
            if let png = icon(path == "/icon-180.png" ? 180 : 512) { return HTTPResponse(type: "image/png", body: png) }
        default: break
        }
        throw HTTPResponse(status: 404, type: "text/plain", body: Data("Not found".utf8))
    }
}
