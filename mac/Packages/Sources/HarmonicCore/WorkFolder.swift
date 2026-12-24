import Foundation

/// The folder a session with no project is really working in, from the files its agent changes and the
/// folders its commands go to (D55).
public struct WorkTally: Equatable, Sendable {
    private var times: [String: Int] = [:]
    private var edits: [String: Int] = [:]

    public init() {}

    public mutating func add(_ folder: String, isEdit: Bool) {
        times[folder, default: 0] += 1
        if isEdit { edits[folder, default: 0] += 1 }
    }

    /// The folder most of the work is in, once that's clear: 70% of at least 3 things, one of them a
    /// changed file. Reading around never changes a file, so without one it takes 8.
    public var home: String? {
        // Named in the comparison too, so a tie always goes the same way.
        guard let top = times.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }) else { return nil }
        let total = times.values.reduce(0, +)
        guard top.value * 10 >= total * 7, top.value >= (edits[top.key] == nil ? 8 : 3) else { return nil }
        return top.key
    }
}

/// Finds the project a file belongs to on a Mac where nothing says so.
public enum WorkFolder {
    /// The project folder that holds `path`: one the user has opened, else the git repo around it, else
    /// the folder under Documents, Desktop, Downloads or wherever else projects are kept. Nil for loose
    /// files, hidden folders, and anything outside the home folder.
    public static func root(
        of path: String, isFolder: Bool = false, projects: [String], home: String = NSHomeDirectory(),
        excluding excluded: [String] = [], isRepository: (String) -> Bool = isRepository
    ) -> String? {
        let url = URL(filePath: path).standardizedFileURL
        let folder = isFolder ? url.path : url.deletingLastPathComponent().path
        if let known = projects.filter({ contains($0, folder) }).max(by: { $0.count < $1.count }) { return known }
        guard folder != home, contains(home, folder), !excluded.contains(where: { contains($0, folder) }) else { return nil }
        // Up to the first hidden folder: a worktree in `site/.claude/worktrees` is work on `site`.
        let parts = folder.dropFirst(home.count).split(separator: "/").map(String.init)
            .prefix { !$0.hasPrefix(".") }
        guard let first = parts.first, first != "Library" else { return nil }
        let shelves = Set(
            standardShelves.map { home + "/" + $0 } + projects.map { URL(filePath: $0).deletingLastPathComponent().path })
        let folders = parts.indices.map { home + "/" + parts[...$0].joined(separator: "/") }
        // Nothing on the way is a shelf: then it's the home folder's own.
        let shelf = folders.lastIndex(where: shelves.contains) ?? -1
        guard shelf + 1 < folders.count else { return nil }
        let inside = folders[(shelf + 1)...]
        return inside.last(where: isRepository) ?? inside.first
    }

    /// The folder a shell command goes to first, as in `cd ~/site && npm test`. Only a full path says where.
    public static func destination(of command: String, home: String = NSHomeDirectory()) -> String? {
        let text = command.drop { $0.isWhitespace }
        guard text.hasPrefix("cd ") else { return nil }
        var path = ""
        var quote: Character?
        var isEscaped = false
        for character in text.dropFirst(3).drop(while: { $0 == " " }) {
            if isEscaped {
                path.append(character)
                isEscaped = false
            } else if character == "\\", quote != "'" {
                isEscaped = true
            } else if character == quote {
                quote = nil
            } else if quote == nil, character == "\"" || character == "'" {
                quote = character
            } else if quote == nil, character.isWhitespace || ";&|)".contains(character) {
                break
            } else {
                path.append(character)
            }
        }
        if path == "~" || path.hasPrefix("~/") { path = home + path.dropFirst() }
        if path.hasPrefix("$HOME") { path = home + path.dropFirst(5) }
        // A variable or a pattern could be anywhere.
        return path.hasPrefix("/") && !path.contains(where: "$*`".contains) ? path : nil
    }

    public static func contains(_ folder: String, _ path: String) -> Bool {
        path == folder || path.hasPrefix(folder.hasSuffix("/") ? folder : folder + "/")
    }

    public static func isRepository(_ folder: String) -> Bool {
        FileManager.default.fileExists(atPath: folder + "/.git")
    }

    /// Where people keep projects: each folder in one of these is a project of its own.
    private static let standardShelves = [
        "Documents", "Documents/GitHub", "Desktop", "Downloads", "Developer", "Projects", "Code", "code", "src",
        "Movies", "Music", "Pictures", "Public", "Applications",
    ]
}
