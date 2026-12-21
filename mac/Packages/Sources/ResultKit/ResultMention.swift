import Foundation

/// Finds the files an agent names, in its closing message or in a link you ⌘-click (D45). Agents save
/// finished work wherever you ask, often outside the session's folder, where nothing watches for it.
extension ResultTarget {
    /// The result a turn's closing message announces: a file it names that exists, that the app can show,
    /// and that changed after `since`, so talk about older files opens nothing. A video beats a model, a
    /// page and an image, in that order; then the first one named.
    public static func announced(
        in message: String, folder: URL, since: Date, home: URL = .homeDirectory
    ) -> ResultTarget? {
        // A closing message is short. The end of a long one is where it says what it made.
        let message = String(message.suffix(20_000))
        let folders = [folder] + namedFolders(in: message, home: home)
        var best: ResultTarget?
        for name in names(in: message) {
            guard let target = existing(name, in: folders, home: home), let changed = target.changedAt, changed >= since,
                best.map({ target.rank < $0.rank }) ?? true
            else { continue }
            best = target
        }
        return best
    }

    /// What a ⌘-clicked link in the terminal opens beside it: a server on this Mac, or a file the app can show.
    public static func linked(_ link: String, folder: URL, home: URL = .homeDirectory) -> ResultTarget? {
        let link = link.trimmingCharacters(in: .whitespacesAndNewlines)
        if let web = ResultTarget(link), web.isLocalServer { return web }
        guard !link.contains("://") || link.hasPrefix("file://") else { return nil }
        // As written first: a name can really end in ")" or hold a "%20".
        return existing(link, in: [folder], home: home)
            ?? existing(link.trimmingCharacters(in: wrapping), in: [folder], home: home)
    }

    /// When the file last changed or was moved into place. Nil for a web address or a missing file.
    public var changedAt: Date? {
        guard url.isFileURL else { return nil }
        // A URL remembers what it read before, so ask through a fresh one.
        let values = try? URL(filePath: url.path).resourceValues(
            forKeys: [.contentModificationDateKey, .attributeModificationDateKey])
        return [values?.contentModificationDate, values?.attributeModificationDate].compactMap(\.self).max()
    }

    private var rank: Int {
        switch kind {
        case .video: 0
        case .model: 1
        case .web: 2
        case .preview: 3
        }
    }

    private static let wrapping = CharacterSet(charactersIn: "\"'`“”‘’()[]<>*,;:.")

    private static let extensions =
        "mp4|mov|m4v|webm|stl|obj|ply|usdz|usda|usdc|usd|3mf|html|htm|pdf|pptx|ppt|key|png|jpg|jpeg|gif|webp|heic|svg|tiff"

    private static let spans = [
        #"`([^`]+)`"#, #"\*\*([^*]+)\*\*"#, #""([^"]+)""#, #"“([^”]+)”"#, #"\]\(<?([^)>]+(?:\([^)]*\)[^)>]*)*)>?\)"#,
    ].map(regex)
    private static let fileEnd = regex(#"\.(?:\#(extensions))(?![A-Za-z0-9])"#)
    private static let pathStart = regex(#"(?<![^\s(\["'`*:])(?:file://|~/|/)"#)
    private static let wordStart = regex(#"(?<!\S)\S"#)
    private static let folderInCode = regex(#"`((?:~|/)[^`]*)`"#)
    private static let folderInText = regex(#"(?<![^\s(\["'`*:])((?:~/|/)[^\s`"'*)]+)"#)

    private static func regex(_ pattern: String) -> NSRegularExpression {
        do { return try NSRegularExpression(pattern: pattern, options: .caseInsensitive) } catch {
            preconditionFailure("Bad pattern: \(pattern)")
        }
    }

    /// The message's lines, cut to a length no sentence reaches, so an odd message can't cost much.
    private static func lines(of message: String) -> [String] {
        message.split(whereSeparator: \.isNewline).map { String($0.prefix(1_000)) }
    }

    /// Everything in the message that could be a file's name, in the order it's written, at most 400.
    /// Most aren't files at all; `existing` decides.
    static func names(in message: String) -> [String] {
        var seen: Set<String> = []
        var names: [String] = []
        for line in lines(of: message) {
            var found: [(at: String.Index, name: String)] = []
            // Quoted, in code, bold, or a Markdown link: the whole span is the name, spaces and all.
            for span in spans {
                for range in ranges(of: span, in: line, group: 1)
                where ranges(of: fileEnd, in: line).contains(where: { $0.upperBound == range.upperBound }) {
                    found.append((range.lowerBound, String(line[range])))
                }
            }
            let pathStarts = ranges(of: pathStart, in: line).map(\.lowerBound)
            let wordStarts = ranges(of: wordStart, in: line).map(\.lowerBound)
            for end in ranges(of: fileEnd, in: line).prefix(20).map(\.upperBound) {
                // A path starts at a slash or tilde that begins a word. It, and a bare name, can have
                // spaces, so try each start: the nearest few, longest first.
                for start in pathStarts.filter({ $0 < end }).suffix(8) + wordStarts.filter({ $0 < end }).suffix(8) {
                    let name = line[start..<end].drop { "\"'`“‘(*[".contains($0) }
                    if name.count > 4 { found.append((name.startIndex, String(name))) }
                }
            }
            for name in found.sorted(by: { $0.at < $1.at }).map(\.name) where seen.insert(name).inserted {
                names.append(name)
                if names.count == 400 { return names }
            }
        }
        return names
    }

    /// Folders the message talks about, where a bare file name may live: the usual ones in your home
    /// folder when it says their name, and any folder written as a path.
    private static func namedFolders(in message: String, home: URL) -> [URL] {
        var folders = ["Desktop", "Downloads", "Documents", "Movies", "Pictures"]
            .filter { message.localizedCaseInsensitiveContains($0) }
            .map { home.appending(path: $0) }
        var written: [String] = []
        for line in lines(of: message) where written.count < 40 {
            for pattern in [folderInCode, folderInText] {
                written += ranges(of: pattern, in: line, group: 1).map { String(line[$0]) }
            }
        }
        for path in written.prefix(40) {
            guard let folder = file(path, in: home, home: home) else { continue }
            var isFolder: ObjCBool = false
            if FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder), isFolder.boolValue,
                !folders.contains(folder), folders.count < 10
            {
                folders.append(folder)
            }
        }
        return folders
    }

    private static func existing(_ name: String, in folders: [URL], home: URL) -> ResultTarget? {
        for folder in folders {
            // As written, then without percent escapes, which links use for spaces.
            for name in [name, name.removingPercentEncoding].compactMap(\.self) {
                guard let file = file(name, in: folder, home: home) else { continue }
                var isFolder: ObjCBool = false
                guard FileManager.default.fileExists(atPath: file.path, isDirectory: &isFolder), !isFolder.boolValue,
                    let target = ResultTarget(file.path)
                else { continue }
                return target
            }
        }
        return nil
    }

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

    private static func ranges(
        of pattern: NSRegularExpression, in line: String, group: Int = 0
    ) -> [Range<String.Index>] {
        pattern.matches(in: line, range: NSRange(line.startIndex..., in: line))
            .compactMap { Range($0.range(at: group), in: line) }
    }
}
