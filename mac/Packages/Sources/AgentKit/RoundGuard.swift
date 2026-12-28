import Foundation
import HarmonicCore

/// What a job's round may do before the user has said yes (D63): read anything, and make things on this Mac.
/// Whatever could send, post, push or publish waits, and so does anything not known to be harmless.
///
/// It's asked before each tool runs. A script can still reach the network in ways nobody can see from its
/// command, so the round is told the rule too, and Claude's own permissions still apply.
public enum RoundGuard {
    /// Claude's own tools that only read, or that stay in its session. The app isn't asked.
    static let harmless = [
        "Read", "Glob", "Grep", "LSP", "WebFetch", "WebSearch", "ToolSearch", "Skill", "TodoWrite", "TaskCreate", "TaskGet",
        "TaskList", "TaskUpdate", "TaskOutput", "TaskStop", "BashOutput", "KillShell", "ListMcpResourcesTool",
        "ReadMcpResourceTool", "ReadMcpResourceDirTool", "WaitForMcpServers", "ListAgents", "EnterWorktree",
        "ExitWorktree", "SubagentHandback", "ReportFindings", "SendUserFile", "ReadNotifications",
    ]

    /// The tools the app is asked about: every other one, also those that don't exist yet.
    static var matcher: String { "^(?!(\(harmless.joined(separator: "|")))$).+" }

    /// Why a tool has to wait, or nil when it can run. `payload` is what Claude hands its hook.
    public static func objection(to payload: String, paths: AppPaths) -> String? {
        guard let call = (try? JSONSerialization.jsonObject(with: Data(payload.utf8))) as? [String: Any],
            let tool = call["tool_name"] as? String
        else { return refusal("something that couldn't be read") }
        return waits(tool, input: call["tool_input"] as? [String: Any] ?? [:], paths: paths).map(refusal)
    }

    private static func refusal(_ what: String) -> String {
        """
        Not yet: \(what) has to wait until the user says yes. A round only reads, and prepares things on this Mac. \
        Don't look for another way to do it. Put what you'd do in your report, word for word.
        """
    }

    /// What has to wait in this call, in a few words.
    static func waits(_ tool: String, input: [String: Any], paths: AppPaths) -> String? {
        switch tool {
        case _ where harmless.contains(tool): return nil
        case "Bash", "Monitor":
            guard let command = input["command"] as? String else { return tool }
            return waits(inShell: command, paths: paths)
        case "Write", "Edit", "MultiEdit", "NotebookEdit":
            guard let path = (input["file_path"] ?? input["notebook_path"]) as? String else { return tool }
            return isOffLimits(path, paths: paths) ? "changing `\((path as NSString).lastPathComponent)`" : nil
        // One in the cloud is out of reach of all this.
        case "Agent", "Task": return input["isolation"] as? String == "remote" ? "a cloud session" : nil
        case "AskUserQuestion": return "asking the user here, where they aren't looking (your report asks them),"
        case "PushNotification": return "a notification (the front desk sends one),"
        case _ where tool.hasPrefix("mcp__"): return waits(mcp: tool, input: input)
        default: return tool
        }
    }

    // MARK: Files

    /// A round can change any file but those that say what a round may do: the app's own, the user's directions
    /// and Claude's settings, wherever they are.
    static func isOffLimits(_ path: String, paths: AppPaths) -> Bool {
        // Macs don't tell capitals apart in paths, and a link can lead anywhere.
        func real(_ path: String) -> String {
            var there = URL(filePath: (path as NSString).expandingTildeInPath).standardizedFileURL
            var missing: [String] = []
            while there.path != "/" {
                if let found = realpath(there.path, nil) {
                    defer { free(found) }
                    return ([String(cString: found)] + missing).joined(separator: "/").lowercased()
                }
                missing.insert(there.lastPathComponent, at: 0)
                there.deleteLastPathComponent()
            }
            return "/" + missing.joined(separator: "/").lowercased()
        }
        let place = real(path)
        let own = ["hooks", "bin", "requests", "replies", "inbox", "library.json"].map { real(paths.root.appending(path: $0).path) }
        return own.contains { place == $0 || place.hasPrefix($0 + "/") } || place == real(AppPaths.directions.path)
            || place.contains(/\/\.claude\/(settings[^\/]*\.json$|hooks\/)/)
    }

    // MARK: Connectors and browsers

    /// In the browser it can open pages, read and scroll. A click can press Send.
    private static let browserReads: Set<String> = [
        "tabs_context_mcp", "tabs_create_mcp", "tabs_close_mcp", "navigate", "get_page_text", "read_page", "find",
        "read_console_messages", "read_network_requests", "list_connected_browsers", "select_browser", "resize_window",
    ]
    private static let browserLooks: Set<String> = ["screenshot", "scroll", "scroll_to", "zoom", "wait", "hover"]

    private static func waits(mcp tool: String, input: [String: Any]) -> String? {
        let parts = tool.components(separatedBy: "__")
        guard parts.count >= 3 else { return tool }
        let server = parts[1].lowercased()
        let name = parts[2...].joined(separator: "__")
        if server.contains("claude"), server.contains("chrome") { return waits(inBrowser: name, input: input) }
        if server.contains("computer-use") || server.contains("computer_use") { return "using the user's screen" }
        return isReading(name) ? nil : "`\(name)`, which isn't known to only read,"
    }

    private static func waits(inBrowser name: String, input: [String: Any]) -> String? {
        switch name {
        case "browser_batch":
            for action in input["actions"] as? [[String: Any]] ?? [] {
                let what = waits(
                    inBrowser: action["name"] as? String ?? "", input: action["input"] as? [String: Any] ?? [:])
                if let what { return what }
            }
            return nil
        case "computer":
            let action = input["action"] as? String ?? ""
            return browserLooks.contains(action) ? nil : "`\(action)` in the browser"
        case "navigate":
            let address = (input["url"] as? String ?? "").lowercased()
            // Without one it's https. `javascript:` and links into other apps can do anything.
            let scheme = address.prefixMatch(of: /([a-z][a-z0-9+.-]*):(?!\d)/)?.output.1
            return scheme.map { ["http", "https", "about", "file"].contains($0) } ?? true ? nil : "that link"
        default: return browserReads.contains(name) ? nil : "`\(name)` in the browser"
        }
    }

    private static let readingWords: Set<String> = [
        "get", "list", "read", "search", "find", "fetch", "query", "describe", "view", "show", "lookup", "discover",
        "history", "status", "info", "whoami", "download", "snapshot", "screenshot", "metadata", "schema", "check", "count",
        "browse", "guide", "help", "version", "date", "time",
    ]
    private static let writingWords: Set<String> = [
        "create", "add", "update", "edit", "write", "delete", "remove", "send", "post", "reply", "respond", "publish",
        "move", "merge", "set", "upload", "replace", "transition", "run", "trigger", "invite", "share", "forward",
        "trash", "mark", "attach", "complete", "rename", "schedule", "start", "stop", "approve", "submit", "draft",
        "click", "type", "press", "fill", "react", "archive", "join", "leave", "execute",
    ]
    /// Whatever the name begins with, these change something.
    private static let alwaysWriting: Set<String> = ["send", "delete", "create", "update", "write", "publish", "replace"]

    /// Whether a connector's tool only reads, judged by the first word in its name that says.
    static func isReading(_ name: String) -> Bool {
        let words = name.replacing(/([a-z0-9])([A-Z])/) { "\($0.output.1)_\($0.output.2)" }.lowercased()
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
        guard alwaysWriting.isDisjoint(with: words) else { return false }
        // `executeRead` runs something that's named elsewhere, and says what kind it is.
        return words.drop { $0 == "execute" }.first { readingWords.contains($0) || writingWords.contains($0) }
            .map(readingWords.contains) ?? false
    }

    // MARK: The shell

    static func waits(inShell script: String, paths: AppPaths) -> String? {
        let plain = script.replacingOccurrences(of: "\\", with: "")
        if plain.contains("HARMONIC_") { return "speaking for another session" }
        let own = paths.root.path + "/"
        for part in ["hooks", "requests", "replies", "inbox", "bin", "library.json"] where plain.localizedCaseInsensitiveContains(own + part) {
            return "touching the app's own files"
        }
        if plain.contains(/disableAllHooks|\.claude\/settings/) { return "touching Claude's settings" }
        for command in ShellCommands(script).found {
            if let what = waits(command) { return what }
        }
        return nil
    }

    /// Words that come before the command they run, with those of their options that take a value.
    private static let wrappers: [String: Set<String>] = [
        "then": [], "do": [], "else": [], "elif": [], "if": [], "while": [], "until": [], "!": [], "{": [], "time": [],
        "nohup": [], "command": [], "builtin": [], "exec": ["-a"], "noglob": [], "env": ["-u", "-C", "-P"], "nice": ["-n"],
        "timeout": ["-s", "-k"], "gtimeout": ["-s", "-k"], "npx": ["-p", "--package"], "bunx": [], "pnpx": [],
        "xargs": ["-I", "-J", "-n", "-P", "-L", "-R", "-S", "-s", "-d", "-a", "-E"],
    ]

    private static func waits(_ command: [String]) -> String? {
        var words = command[...]
        let isAside = { (word: String) in word.contains(/^([A-Za-z_]\w*=|-|\d+(\.\d+)?[smhd]?$|\{\}$)/) }
        while let first = words.first {
            if first.prefixMatch(of: /[A-Za-z_]\w*=/) != nil {
                words = words.dropFirst()
            } else if let valued = wrappers[first] {
                words = words.dropFirst()
                while let option = words.first, isAside(option) { words = words.dropFirst(valued.contains(option) ? 2 : 1) }
            } else { break }
        }
        guard let first = words.first else { return nil }
        let rest = Array(words.dropFirst())
        if first == "find", let run = rest.firstIndex(where: { ["-exec", "-execdir", "-ok"].contains($0) }) {
            return waits(Array(rest[(run + 1)...]))
        }
        if ["npm", "pnpm", "yarn", "bun"].contains(first), ["dlx", "x", "exec"].contains(rest.first ?? "") {
            return waits(["npx"] + rest.dropFirst())
        }
        return waits(program: first, rest)
    }

    private static func waits(program: String, _ arguments: [String]) -> String? {
        let name = (program as NSString).lastPathComponent
        let plain = arguments.filter { !$0.hasPrefix("-") }
        switch name {
        case "git":
            var rest = arguments[...]
            while let option = rest.first, option.hasPrefix("-") {
                rest = rest.dropFirst(["-C", "-c", "--git-dir", "--work-tree", "--namespace", "--exec-path"].contains(option) ? 2 : 1)
            }
            let what = rest.first ?? ""
            let sends = ["push", "send-email"].contains(what) || (["lfs", "subtree"].contains(what) && rest.dropFirst().first == "push")
            return sends ? "`git \(what)`" : nil
        case "gh", "glab": return waits(host: name, arguments)
        case "curl", "wget", "http", "https", "xh":
            return isUpload(name, arguments) ? "sending data with `\(name)`" : nil
        case "npm", "pnpm", "yarn", "bun", "cargo", "gem", "twine", "pod", "poetry", "uv", "docker", "podman", "helm":
            let sending: Set = ["publish", "unpublish", "deprecate", "dist-tag", "push", "upload", "trunk", "login", "yank", "deploy"]
            if plain.first.map(sending.contains) == true { return "`\(name) \(plain[0])`" }
            return isRelease(plain.first == "run" ? plain.dropFirst().first : plain.first) ? "`\(name) \(plain.prefix(2).joined(separator: " "))`" : nil
        case "make", "just", "task", "rake": return isRelease(plain.first) ? "`\(name) \(plain[0])`" : nil
        case "vercel", "netlify", "wrangler", "firebase", "fly", "flyctl", "heroku", "railway", "render", "surge", "eas",
            "gh-pages", "supabase", "gcloud", "aws", "az", "kubectl", "terraform", "pulumi", "doctl":
            let isLocal = plain.first == "dev" || (plain.isEmpty && ["--version", "-v", "--help"].contains(arguments.first ?? ""))
            return isLocal ? nil : "`\(name)`"
        case "rsync": return plain.contains { $0.contains(":") } ? "`rsync` to another computer" : nil
        case "ssh", "scp", "sftp", "ftp", "telnet", "nc", "ncat", "socat", "mail", "mailx", "sendmail", "mutt", "msmtp":
            return "`\(name)`"
        case "osascript", "automator", "shortcuts", "open", "cliclick", "pbcopy", "launchctl", "crontab", "at", "pkill",
            "killall", "shutdown", "reboot", "sudo", "su", "security":
            return "`\(name)`, which reaches past this session,"
        case "defaults": return plain.first == "read" ? nil : "`defaults \(plain.first ?? "")`"
        case "brew": return ["list", "info", "search", "config", "deps"].contains(plain.first ?? "list") ? nil : "`brew \(plain[0])`"
        case "claude", "claude-fw", "codex", "gemini", "cursor-agent", "aider", "opencode", "deepseek", "goose", "amp":
            return "another agent (`crew helper` starts one that keeps to the same rules), which"
        default: return nil
        }
    }

    /// A project's own script that puts something out, going by its name.
    private static func isRelease(_ script: String?) -> Bool {
        script?.contains(/^(deploy|release|publish)(?![A-Za-z0-9])/) == true
    }

    /// GitHub's and GitLab's commands. Anything but looking waits.
    private static func waits(host: String, _ arguments: [String]) -> String? {
        var rest = arguments[...]
        while let option = rest.first, option.hasPrefix("-") { rest = rest.dropFirst(["-R", "--repo"].contains(option) ? 2 : 1) }
        guard let area = rest.first else { return nil }
        let options = Array(rest.dropFirst())
        let verb = options.first { !$0.hasPrefix("-") }
        switch area {
        case "search", "status", "help", "version", "completion": return nil
        case "browse": return "`\(host) browse`"
        case "api":
            let isQuery = options.contains("graphql") && !options.contains { $0.contains("mutation") }
            for (index, option) in options.enumerated() {
                guard let match = option.wholeMatch(of: /(?:-X|--method)=?(\w*)/) else { continue }
                let method = match.output.1.isEmpty ? options.dropFirst(index + 1).first ?? "" : String(match.output.1)
                return method.uppercased() == "GET" || isQuery ? nil : "`\(host) api` with \(method.uppercased())"
            }
            let sends = options.contains { $0.prefixMatch(of: /-[fF]|--(raw-)?field|--input/) != nil }
            return sends && !isQuery ? "sending data with `\(host) api`" : nil
        default:
            let looks: Set = ["view", "list", "ls", "diff", "checks", "status", "clone", "download", "watch", "checkout", "develop", "get"]
            return verb.map(looks.contains) ?? true ? nil : "`\(host) \(area) \(verb ?? "")`"
        }
    }

    private static func isUpload(_ program: String, _ arguments: [String]) -> Bool {
        // A server on this Mac is the round's own.
        let addresses = arguments.filter { $0.contains("://") || $0.prefixMatch(of: /localhost|127\.0\.0\.1/) != nil }
        if !addresses.isEmpty, addresses.allSatisfy({ $0.contains(/^(https?:\/\/)?(localhost|127\.0\.0\.1|\[::1\])([:\/]|$)/) }) { return false }
        for (index, argument) in arguments.enumerated() {
            if program == "curl", argument.contains(/^-[a-zA-Z]*[dFT]/) { return true }
            if argument.contains(/^--(data|form|upload-file|json|post-data|post-file|body-data|body-file)([-=]|$)/) { return true }
            if let match = argument.wholeMatch(of: /(?:-[a-zA-Z]*X|--request|--method)=?(\w*)/) {
                let method = match.output.1.isEmpty ? arguments.dropFirst(index + 1).first ?? "" : String(match.output.1)
                if !["GET", "HEAD", "OPTIONS"].contains(method.uppercased()) { return true }
            }
        }
        // HTTPie takes the method, or the data, as plain words.
        return ["http", "https", "xh"].contains(program) && arguments.contains { ["POST", "PUT", "PATCH", "DELETE"].contains($0) || $0.contains(/^\w+:?=/) }
    }
}
