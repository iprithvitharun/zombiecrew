import Foundation
import UniformTypeIdentifiers

/// What a ⌘-clicked link in a terminal points at on this Mac (D49). Agents end their replies with the
/// path of what they made, written any way a path can be, and it opens in its own app.
public struct LinkedFile: Equatable, Sendable {
    public let url: URL
    /// Safe to open with a click. Anything that could run something is only shown in Finder: what's in a
    /// terminal can come from anywhere, so a link must never start a program.
    public let opens: Bool

    /// Nil when the link isn't a file or folder that exists. Relative paths start at the session's folder.
    public init?(_ link: String, folder: URL, home: URL = .homeDirectory) {
        let link = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !link.contains("://") || link.hasPrefix("file://") else { return nil }
        // As written first: a name can really end in ")" or hold a "%20".
        let bare = link.trimmingCharacters(in: Self.wrapping)
        let spellings = [link, link.removingPercentEncoding, bare, bare.removingPercentEncoding].compactMap(\.self)
        for spelling in spellings {
            guard let url = Self.file(spelling, in: folder, home: home) else { continue }
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) else { continue }
            self.url = url
            opens = Self.isViewable(url, isFolder: isFolder.boolValue)
            return
        }
        return nil
    }

    /// Pictures, films, sound, documents and pages open. So does a plain folder, but not an app or
    /// another package, which is a folder too.
    private static func isViewable(_ url: URL, isFolder: Bool) -> Bool {
        // A link to something else is judged by what it leads to.
        let url = url.resolvingSymlinksInPath()
        // macOS says what's an app: a folder can be one by a flag, whatever it's called.
        if isFolder { return (try? url.resourceValues(forKeys: [.isPackageKey]))?.isPackage == false }
        guard !FileManager.default.isExecutableFile(atPath: url.path),
            // Office documents that carry programs.
            url.pathExtension.wholeMatch(of: /(xl|pp|po|do).(m|b)/.ignoresCase()) == nil
        else { return false }
        if ["stl", "obj", "ply", "3mf", "usdz", "usd", "usda", "usdc", "md", "markdown", "key"]
            .contains(url.pathExtension.lowercased())
        {
            return true
        }
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        let viewable: [UTType] = [
            .image, .audiovisualContent, .pdf, .presentation, .spreadsheet, .threeDContent, .html, .json, .rtf,
            .commaSeparatedText,
        ]
        return type == .plainText || viewable.contains(where: type.conforms)
    }

    private static let wrapping = CharacterSet(charactersIn: "\"'`“”‘’()[]<>*,;:.")

    private static func file(_ name: String, in folder: URL, home: URL) -> URL? {
        var name = name
        if name.hasPrefix("file://") {
            // file:///path, or file://host/path as terminals write it.
            guard let slash = name.dropFirst(7).firstIndex(of: "/") else { return nil }
            name = String(name[slash...])
        }
        guard !name.isEmpty, name.utf8.count < 1024 else { return nil }
        if name.hasPrefix("/") { return URL(filePath: name).standardized }
        if name == "~" { return home }
        if name.hasPrefix("~/") { return home.appending(path: String(name.dropFirst(2))).standardized }
        return folder.appending(path: name).standardized
    }
}
