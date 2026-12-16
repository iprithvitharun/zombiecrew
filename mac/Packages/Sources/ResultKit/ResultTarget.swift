import Foundation
import UniformTypeIdentifiers

/// Which viewer a result needs.
public enum ResultKind: String, Sendable, CaseIterable {
    /// SwiftUI `WebView`.
    case web
    /// AVKit's player view, with the standard controls (D11).
    case video
    /// SceneKit, orbiting a model Model I/O can read (`Model3D` isn't on macOS).
    case model
    /// Quick Look: images, PDFs, decks and other 3D files.
    case preview
}

/// What an idea produced: a web address or a file, and how to show it.
public struct ResultTarget: Hashable, Sendable {
    public let url: URL
    public let kind: ResultKind

    /// Reads a saved result or a `harmonic show` argument: a URL, or an absolute file path.
    public init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = text.hasPrefix("/") ? URL(filePath: text) : URL(string: text)
        guard let url, let kind = Self.kind(of: url) else { return nil }
        self.url = url
        self.kind = kind
    }

    /// The address of a server on this Mac.
    public init(localPort port: Int) {
        var address = URLComponents()
        address.scheme = "http"
        address.host = "localhost"
        address.port = port
        url = address.url ?? URL(filePath: "/")
        kind = .web
    }

    /// What to save, to restore the result after a relaunch.
    public var storedValue: String { url.isFileURL ? url.path : url.absoluteString }

    /// "localhost:5173" or "intro-v2.mp4".
    public var label: String {
        url.isFileURL
            ? url.lastPathComponent : [url.host(), url.port.map(String.init)].compactMap(\.self).joined(separator: ":")
    }

    public var isLocalServer: Bool {
        !url.isFileURL && ["localhost", "127.0.0.1", "0.0.0.0"].contains(url.host() ?? "")
    }

    /// A file that changed in an idea's folder, if it's worth showing: a known type, and not inside
    /// hidden folders, dependencies or build caches.
    public static func changedFile(_ url: URL, in root: URL) -> ResultTarget? {
        let relative = url.path.dropFirst(root.path.count).split(separator: "/")
        let ignored: Set<Substring> = ["node_modules", "DerivedData", "Pods", "__pycache__", "venv"]
        guard !relative.contains(where: { $0.hasPrefix(".") || ignored.contains($0) }),
            FileManager.default.fileExists(atPath: url.path)
        else { return nil }
        // A stylesheet or script on its own isn't a result; the page that uses it is.
        if ["css", "js", "mjs"].contains(url.pathExtension.lowercased()) { return staticSite(in: root) }
        return ResultTarget(url.path)
    }

    /// The page of a plain HTML site, to show before the agent has changed anything. Sites with a
    /// package.json need their dev server, so they wait for one.
    public static func staticSite(in root: URL) -> ResultTarget? {
        let page = root.appending(path: "index.html")
        let files = FileManager.default
        guard files.fileExists(atPath: page.path), !files.fileExists(atPath: root.appending(path: "package.json").path)
        else { return nil }
        return ResultTarget(page.path)
    }

    static func kind(of url: URL) -> ResultKind? {
        if url.scheme == "http" || url.scheme == "https" { return .web }
        guard url.isFileURL, let type = UTType(filenameExtension: url.pathExtension) else { return nil }
        if type.conforms(to: .html) { return .web }
        if type.conforms(to: .movie) { return .video }
        if ["stl", "obj", "ply", "usdz", "usd", "usda", "usdc"].contains(url.pathExtension.lowercased()) {
            return .model
        }
        let previewable: [UTType] = [.image, .pdf, .presentation, .threeDContent]
        return previewable.contains(where: type.conforms) ? .preview : nil
    }
}
