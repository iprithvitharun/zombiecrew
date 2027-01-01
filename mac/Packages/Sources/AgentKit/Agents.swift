import Foundation
import HarmonicCore

/// One agent CLI as onboarding sees it.
public struct AgentInstall: Hashable, Sendable, Identifiable {
    public var agent: AgentKind
    /// The resolved binary, or nil when it isn't installed.
    public var path: String?
    public var version: String?
    public var isSignedIn: Bool

    public var id: AgentKind { agent }
    public var isInstalled: Bool { path != nil }
    public var isReady: Bool { isInstalled && isSignedIn }

    public init(agent: AgentKind, path: String? = nil, version: String? = nil, isSignedIn: Bool = false) {
        self.agent = agent
        self.path = path
        self.version = version
        self.isSignedIn = isSignedIn
    }
}

extension AgentKind {
    /// Runs in a terminal sheet from onboarding. DeepSeek has no single official installer.
    public var installCommand: String? {
        switch self {
        case .claude: "npm install -g @anthropic-ai/claude-code"
        case .codex: "npm install -g @openai/codex"
        case .deepseek: nil
        }
    }

    public var signInCommand: String {
        switch self {
        case .claude: "claude /login"
        case .codex: "codex login"
        case .deepseek: "deepseek login"
        }
    }
}

/// Finds agent CLIs the way the user's own terminal would, through their login shell, so nvm,
/// Homebrew and custom PATHs all count. Ported from the Tauri app's `claude_bin()` and `detect()`.
public enum AgentDetector {
    public static func detect() async -> [AgentInstall] {
        let found = await resolve()
        var installs: [AgentInstall] = []
        for agent in AgentKind.allCases {
            let hit = found[agent]
            let signedIn = hit == nil ? false : await isSignedIn(agent, home: .homeDirectory)
            installs.append(AgentInstall(agent: agent, path: hit?.path, version: hit?.version, isSignedIn: signedIn))
        }
        return installs
    }

    /// Extra places to look, for shells whose rc files don't set PATH up.
    public static let fallbackPath =
        "/opt/homebrew/bin:/usr/local/bin:$HOME/.local/bin:$HOME/.npm-global/bin:$HOME/.codex/bin:$HOME/.deepseek/bin"

    private static func resolve() async -> [AgentKind: (path: String, version: String)] {
        // `/usr/bin/which` ignores shell aliases (people alias `claude` to add flags).
        let names = AgentKind.allCases.map(\.rawValue).joined(separator: " ")
        let script = """
            export PATH="$PATH:\(fallbackPath)"
            echo __harmonic__
            for a in \(names); do
              p=$(/usr/bin/which "$a" 2>/dev/null) || continue
              printf '%s\\t%s\\t%s\\n' "$a" "$p" "$("$p" --version 2>/dev/null | head -n 1)"
            done
            true
            """
        guard let output = try? await Shell.run(loginShell, ["-l", "-i", "-c", script], timeout: .seconds(20)),
            let marker = output.range(of: "__harmonic__")
        else { return [:] }

        var found: [AgentKind: (String, String)] = [:]
        for line in output[marker.upperBound...].split(separator: "\n") {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 3, let agent = AgentKind(rawValue: fields[0]) else { continue }
            found[agent] = (fields[1], fields[2])
        }
        return found
    }

    /// Cheap sign-in checks that never spend quota: stored credentials, or an API key.
    private static func isSignedIn(_ agent: AgentKind, home: URL) async -> Bool {
        let exists = { (path: String) in FileManager.default.fileExists(atPath: home.appending(path: path).path) }
        switch agent {
        case .claude:
            if exists(".claude/.credentials.json") || ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"] != nil {
                return true
            }
            return
                (try? await Shell.run(
                    "/usr/bin/security", ["find-generic-password", "-s", "Claude Code-credentials"])) != nil
        case .codex:
            return exists(".codex/auth.json")
        case .deepseek:
            return exists(".deepseek/auth.json") || exists(".config/deepseek/auth.json")
        }
    }

    /// The user's login shell from the user database, not `$SHELL`, which Finder-launched apps may lack.
    public static var loginShell: String {
        guard let entry = getpwuid(getuid()), let shell = entry.pointee.pw_shell else { return "/bin/zsh" }
        return String(cString: shell)
    }
}
