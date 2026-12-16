import Foundation

/// Whether Claude Code will ask "Do you trust the files in this folder?" before starting somewhere.
/// Claude remembers the answer per folder in `~/.claude.json`, and a trusted folder covers every
/// folder inside it (checked 10 Dec 2026). Harmonic only reads that file, never writes it (D28).
public enum ClaudeTrust {
    public static let configFile = URL.homeDirectory.appending(path: ".claude.json")

    /// True when `path` or a folder above it is trusted. False when the file can't be read: Claude
    /// may be rewriting it, so ask again shortly rather than assume.
    public static func isTrusted(_ path: String, config: URL = configFile) -> Bool {
        guard let data = try? Data(contentsOf: config),
            let projects = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["projects"]
                as? [String: Any]
        else { return false }
        var folder = URL(filePath: path).standardizedFileURL
        while true {
            let entry = projects[folder.path(percentEncoded: false).trimmingSuffix("/")] as? [String: Any]
            if entry?["hasTrustDialogAccepted"] as? Bool == true { return true }
            let parent = folder.deletingLastPathComponent()
            guard parent.path != folder.path else { return false }
            folder = parent
        }
    }
}

extension String {
    fileprivate func trimmingSuffix(_ suffix: String) -> String {
        count > suffix.count && hasSuffix(suffix) ? String(dropLast(suffix.count)) : self
    }
}
