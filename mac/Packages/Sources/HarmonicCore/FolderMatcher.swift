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
    public static func candidates(home: URL, projectPaths: [String]) -> [URL] {
        let roots =
            ["Documents/GitHub", "Developer", "Projects", "Code", "code", "src", "Documents", "Desktop"]
            .map { home.appending(path: $0) }
            + projectPaths.map { URL(filePath: $0).deletingLastPathComponent() }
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
