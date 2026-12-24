import Foundation

/// Finds the folder a spoken or typed request names, like "Open AB-garden proto repository" (D37).
/// It only matches names: a request it can't pin to one folder goes to the user's agent instead.
public enum FolderMatcher {
    /// The one folder the request names, or nil when it names none or several equally well.
    /// Spacing, case and punctuation don't count, so "AB garden proto" finds AB-garden-proto.
    public static func folder(for request: String, among folders: [URL]) -> URL? {
        let wanted = key(spokenName(in: request))
        guard wanted.count >= 3 else { return nil }
        let keyed = folders.map { (url: $0, key: key($0.lastPathComponent)) }
        let exact = keyed.filter { $0.key == wanted }
        if exact.count == 1 { return exact[0].url }
        if exact.count > 1 { return nil }
        // "garden proto" for AB-garden-proto: one folder containing the name, and only one.
        let partial = keyed.filter { $0.key.count >= 4 && $0.key.contains(wanted) }
        return partial.count == 1 ? partial[0].url : nil
    }

    /// Folders a search could mean, the closest names first: the one `folder(for:among:)` would pick, then
    /// any whose name contains it.
    public static func matches(for request: String, among folders: [URL], limit: Int = 5) -> [URL] {
        let wanted = key(spokenName(in: request))
        guard wanted.count >= 3 else { return [] }
        return folders.map { (url: $0, key: key($0.lastPathComponent)) }
            .filter { $0.key.contains(wanted) }
            .sorted { ($0.key == wanted ? 0 : 1, $0.key.count, $0.key) < ($1.key == wanted ? 0 : 1, $1.key.count, $1.key) }
            .prefix(limit).map(\.url)
    }

    /// The request without the words people say around a folder's name: "open the meal planner repo"
    /// → "meal planner".
    public static func spokenName(in request: String) -> String {
        ProjectMatcher.normalized(request).split(separator: " ")
            .filter { !filler.contains(String($0)) }
            .joined(separator: " ")
    }

    private static let filler: Set<String> = [
        "open", "add", "show", "load", "the", "a", "an", "my", "our", "this", "that", "please", "can", "you",
        "repo", "repository", "project", "folder", "directory", "codebase", "called", "named", "in", "harmonic",
    ]

    /// Letters and digits only, lowercased: "AB-garden_proto" → "abgardenproto".
    static func key(_ text: String) -> String {
        ProjectMatcher.normalized(text).replacing(" ", with: "")
    }

    /// Folders to look in, one level down: where code usually lives, and wherever the user's
    /// projects already are.
    ///
    /// Search looks as you type, so it must never make macOS ask for permission (on 24 Dec that prompt
    /// took the keyboard mid-word). The folders macOS guards are read only when a project already lives
    /// in them: that project was opened, so the answer is known.
    public static func candidates(home: URL, projectPaths: [String]) -> [URL] {
        let projects = projectPaths.map { URL(filePath: $0).standardizedFileURL.path }
        let guarded = ["Documents", "Desktop", "Downloads"].map { home.appending(path: $0).standardizedFileURL.path }
        func isAllowed(_ root: URL) -> Bool {
            let path = root.standardizedFileURL.path + "/"
            guard let folder = guarded.first(where: { path.hasPrefix($0 + "/") }) else { return true }
            return projects.contains { $0.hasPrefix(folder + "/") }
        }
        let roots =
            (["Documents/GitHub", "Developer", "Projects", "Code", "code", "src", "Documents"]
            .map { home.appending(path: $0) }
            + projects.map { URL(filePath: $0).deletingLastPathComponent() })
            .filter(isAllowed)
        var seen = Set<String>()
        var found: [URL] = []
        for root in roots where seen.insert(root.standardizedFileURL.path).inserted {
            let children =
                (try? FileManager.default.contentsOfDirectory(
                    at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
            for child in children
            where (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                && !child.lastPathComponent.hasSuffix(".ideas")
            {
                if seen.insert(child.standardizedFileURL.path).inserted { found.append(child) }
            }
        }
        return found
    }
}
