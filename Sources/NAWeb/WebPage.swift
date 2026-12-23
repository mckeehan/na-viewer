import Foundation

/// The files of the page for phones.
public enum WebPage {
    /// - Parameter icon: Draws the app's icon as a PNG this many pixels wide.
    public static func file(_ path: String, icon: (Int) -> Data?) throws -> HTTPResponse {
        switch path {
        case "/", "/index.html": return HTTPResponse(type: "text/html", body: Data(PackageResources.index_html))
        case "/app.js": return HTTPResponse(type: "text/javascript", body: Data(PackageResources.app_js))
        case "/app.css": return HTTPResponse(type: "text/css", body: Data(PackageResources.app_css))
        case "/app.webmanifest": return HTTPResponse(type: "application/manifest+json", body: Data(PackageResources.app_webmanifest))
        case "/icon-180.png", "/icon-512.png":
            if let png = icon(path == "/icon-180.png" ? 180 : 512) { return HTTPResponse(type: "image/png", body: png) }
        default: break
        }
        throw HTTPResponse(status: 404, type: "text/plain", body: Data("Not found".utf8))
    }
}
