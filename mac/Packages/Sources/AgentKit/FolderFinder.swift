import Foundation
import HarmonicCore

/// Asks the user's own agent which folder a request means, for requests a name match can't settle,
/// like "the repo where I did the lamp post" (D37). The agent runs once, headless, from the home
/// folder, and is told not to change anything. Only the path it prints is used.
public enum FolderFinder {
    /// The agents that can answer: Claude Code (`claude -p`) and Codex (`codex exec`, read-only).
    public static func canAsk(_ agent: AgentKind) -> Bool { agent == .claude || agent == .codex }

    /// The folder the agent names, or nil when it can't tell, fails, or takes over two minutes.
    public static func find(_ request: String, agent: AgentKind, executable: String) async -> URL? {
        let home = URL.homeDirectory
        let prompt = """
            Find a folder on this Mac. The user said: "\(request)"
            They want to open a folder in \(AppPaths.appName), usually a code repository. Look where code usually \
            lives (~/Documents/GitHub, ~/Developer, ~/Projects, ~/Documents, ~/Desktop) and use what you \
            know about this user. Don't create, change or delete anything. Reply with only the folder's \
            absolute path on one line, or NONE if you can't tell which folder they mean.
            """
        let answer = FileManager.default.temporaryDirectory.appending(path: "harmonic-folder-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: answer) }
        let arguments: [String] =
            switch agent {
            case .codex:
                [
                    "exec", "--skip-git-repo-check", "--ephemeral", "-s", "read-only", "--output-last-message",
                    answer.path, prompt,
                ]
            // Not saved, so a lookup never shows up in the user's /resume list.
            default: ["-p", "--no-session-persistence", prompt]
            }
        // Through the login shell, as sessions start, so the agent finds node and the user's settings.
        let script = "export PATH=\"$PATH:\(AgentDetector.fallbackPath)\"; exec \"$0\" \"$@\""
        guard
            let output = try? await Shell.run(
                AgentDetector.loginShell, ["-l", "-c", script, executable] + arguments, in: home,
                timeout: .seconds(120))
        else { return nil }
        let reply = (try? String(contentsOf: answer, encoding: .utf8)) ?? output
        return folder(in: reply)
    }

    /// The last line of a reply that's an existing folder: agents sometimes wrap it in backticks or
    /// add a sentence before it.
    static func folder(in reply: String) -> URL? {
        for line in reply.split(whereSeparator: \.isNewline).reversed() {
            var path = line.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "`'\"*.")))
            if path.hasPrefix("~/") { path = URL.homeDirectory.path + path.dropFirst(1) }
            var isDirectory: ObjCBool = false
            if path.hasPrefix("/"), FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
                isDirectory.boolValue
            {
                return URL(filePath: path)
            }
        }
        return nil
    }
}
