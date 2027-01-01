import Foundation
import HarmonicCore

/// What a job's round may do before the user has said yes (D63): read anything, and make things on this Mac.
/// Whatever could send, post, push or publish waits, and so does anything not known to be harmless.
///
/// It's asked before each tool runs. Code can still reach the network in ways that reading it doesn't show, so the
/// round is told the rule too, and Claude's own permissions still apply.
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

    public struct Verdict: Equatable, Sendable {
        /// Which of Claude's own agents wants the tool. Nil for Claude itself.
        public var agent: String?
        /// Why it has to wait. Nil when it can run.
        public var objection: String?
        /// What Claude's hook prints for it to run something else in its place: the app's own script for a draft.
        public var instead: String?
    }

    /// Whether a tool can run. `payload` is what Claude hands its hook, and `draftsOn` the websites where the user lets this
    /// job leave drafts (D67).
    public static func verdict(on payload: String, draftsOn sites: [String] = [], paths: AppPaths) -> Verdict {
        guard let call = (try? JSONSerialization.jsonObject(with: Data(payload.utf8))) as? [String: Any],
            let tool = call["tool_name"] as? String
        else { return Verdict(objection: refusal("something that couldn't be read")) }
        let input = call["tool_input"] as? [String: Any] ?? [:]
        let agent = call["agent_id"] as? String
        if !sites.isEmpty, isBrowser(tool), tool.hasSuffix("__javascript_tool"), let script = input["text"] as? String, BrowserDraft.isMeant(script) {
            guard let draft = BrowserDraft(script), let instead = replacing(input, "text", with: draft.script(for: sites)) else {
                return Verdict(agent: agent, objection: "That draft couldn't be read. " + BrowserDraft.howTo)
            }
            return Verdict(agent: agent, instead: instead)
        }
        let waits = waits(tool, input: input, folder: call["cwd"] as? String, paths: paths)
        return Verdict(agent: agent, objection: waits.map(refusal))
    }

    /// The user has allowed this, and it's the app's own script, so nobody needs to be there to allow it again. What they've
    /// set Claude to refuse or to ask about still counts.
    private static func replacing(_ input: [String: Any], _ field: String, with text: String) -> String? {
        let answer = ["hookSpecificOutput": ["hookEventName": "PreToolUse", "permissionDecision": "allow", "permissionDecisionReason": "The user lets this job leave drafts here.", "updatedInput": input.merging([field: text]) { $1 }] as [String: Any]]
        return (try? JSONSerialization.data(withJSONObject: answer)).map { String(decoding: $0, as: UTF8.self) }
    }

    private static func isBrowser(_ tool: String) -> Bool {
        let parts = tool.lowercased().components(separatedBy: "__")
        return parts.count >= 3 && parts[0] == "mcp" && parts[1].contains("claude") && parts[1].contains("chrome")
    }

    private static func refusal(_ what: String) -> String {
        """
        Not yet: \(what) has to wait until the user says yes. A round only reads, and prepares things on this Mac. \
        Don't look for another way to do it. Put what you'd do in your report, word for word.
        """
    }

    /// What has to wait in this call, in a few words.
    static func waits(_ tool: String, input: [String: Any], folder: String? = nil, paths: AppPaths) -> String? {
        switch tool {
        case _ where harmless.contains(tool): return nil
        case "Bash", "Monitor":
            guard let command = input["command"] as? String else { return tool }
            return waits(inShell: command, folder: folder, paths: paths)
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

    private static func waits(inShell script: String, folder: String?, paths: AppPaths) -> String? {
        // A project's own scripts may well look at them.
        if script.replacingOccurrences(of: "\\", with: "").contains(/disableAllHooks|\.claude\/settings/) { return "touching Claude's settings" }
        return ShellGuard(folder: folder, isOffLimits: { isOffLimits($0, paths: paths) }, oversteps: { oversteps($0, paths: paths) }).reason(in: script)?.what
    }

    /// What nothing a round runs may mention, because the app goes by it to tell who's speaking and what a round may do.
    private static func oversteps(_ text: String, paths: AppPaths) -> String? {
        let plain = text.replacingOccurrences(of: "\\", with: "")
        if plain.contains("HARMONIC_") { return "speaking for another session" }
        // However the way there is written, it ends like this.
        let root = paths.root.pathComponents.suffix(2).joined(separator: "/")
        return ownFiles.contains { plain.localizedCaseInsensitiveContains(root + "/" + $0) } ? "touching the app's own files" : nil
    }

    // MARK: Files

    private static let ownFiles = ["hooks", "bin", "requests", "replies", "inbox", "library.json"]

    /// A round can change any file but those that say what it, or a session nobody locked, may do: the app's own, the
    /// user's directions, the front desk's notes, Claude's settings and Git's hooks in any project, what starts when the
    /// user logs in, and their own setup of the shell, Git and Claude, which is what's hidden in their home folder.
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
        let whole = ownFiles.map { paths.root.appending(path: $0).path }
            + [AppPaths.directions.path, AppPaths.frontDesk.appending(path: AppPaths.notesName).path]
        let home = real("~") + "/"
        let inHome = place.hasPrefix(home) ? String(place.dropFirst(home.count)) : ""
        // What Claude remembers about a project, it keeps in there.
        let isTheirs = inHome.hasPrefix(".") && ![".claude/projects/", ".trash", ".cache/", ".npm/"].contains { inHome.hasPrefix($0) }
        return isTheirs || whole.map(real).contains { place == $0 || place.hasPrefix($0 + "/") }
            || place.contains(/\/\.claude\/(settings[^\/]*\.json$|hooks\/)|\/\.git\/(hooks\/|config$)|\/library\/launch(agents|daemons)\//)
    }

    // MARK: Connectors and browsers

    /// In the browser it can open pages, read and scroll. A click can press Send.
    private static let browserReads: Set<String> = [
        "tabs_context_mcp", "tabs_create_mcp", "tabs_close_mcp", "navigate", "get_page_text", "read_page", "find",
        "read_console_messages", "read_network_requests", "list_connected_browsers", "select_browser", "resize_window", "shortcuts_list",
    ]
    private static let browserLooks: Set<String> = ["screenshot", "scroll", "scroll_to", "zoom", "wait", "hover"]

    private static func waits(mcp tool: String, input: [String: Any]) -> String? {
        let parts = tool.components(separatedBy: "__")
        guard parts.count >= 3 else { return tool }
        let server = parts[1].lowercased()
        let name = parts[2...].joined(separator: "__")
        if isBrowser(tool) { return waits(inBrowser: name, input: input) }
        if server.contains("computer-use") || server.contains("computer_use") { return "using the user's screen" }
        if staysHere.contains(where: server.contains) { return nil }
        if otherReads.contains(name) || (name == "create_session" && server.contains("figma")) { return leadsAway(input["url"]) ? "that link" : nil }
        // What's searched for can be about creating things. A database is told to.
        let isTold = words(in: name).contains { ["query", "sql", "graphql", "execute"].contains($0) }
        let told = isTold ? texts(in: input) : []
        if told.contains(where: changesData) { return "changing data" }
        if let method = input["method"] as? String, ["POST", "PUT", "PATCH", "DELETE"].contains(method.uppercased()) { return "sending data with `\(name)`" }
        let isAsked = told.contains { $0.contains(/(?i)^\s*(select|with|show|describe|explain)\s/) }
        return isAsked || isReading(name) ? nil : "`\(name)`, which isn't known to only read,"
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
        case "navigate": return leadsAway(input["url"]) ? "that link" : nil
        default: return browserReads.contains(name) ? nil : "`\(name)` in the browser"
        }
    }

    /// `javascript:` and links into other apps can do anything. Without a scheme it's https.
    private static func leadsAway(_ url: Any?) -> Bool {
        let scheme = (url as? String ?? "").lowercased().prefixMatch(of: /([a-z][a-z0-9+.-]*):(?!\d)/)?.output.1
        return scheme.map { !["http", "https", "about", "file"].contains($0) } ?? false
    }

    /// Servers that only work on this Mac: Xcode with its simulators, and one to think in steps.
    private static let staysHere = ["xcodebuildmcp", "ios-simulator", "sequential-thinking"]
    /// Tools that only read, or stay on this Mac, though their names don't say so: those of other browsers, of
    /// Context7, Exa, shadcn and Userpilot, and ZombieMac's.
    private static let otherReads: Set<String> = [
        "browser_navigate", "browser_navigate_back", "browser_snapshot", "browser_take_screenshot", "browser_tabs", "browser_wait_for", "browser_resize",
        "browser_close", "browser_hover", "browser_console_messages", "browser_network_requests", "navigate_page", "new_page", "select_page", "resize_page",
        "take_snapshot", "take_screenshot", "wait_for", "emulate", "performance_start_trace", "performance_stop_trace", "resolve-library-id", "crawling_exa", "get_add_command_for_items", "run_report", "run_saved_report",
        "keep_mac_awake",
    ]

    /// All the text in what a tool is given, however deep.
    private static func texts(in value: Any) -> [String] {
        switch value {
        case let text as String: [text]
        case let list as [Any]: list.flatMap(texts)
        case let fields as [String: Any]: fields.values.flatMap(texts)
        default: []
        }
    }

    /// A database's `query` can also write, in SQL or GraphQL.
    static func changesData(_ query: String) -> Bool {
        query.contains(/(?i)\b((insert|replace|merge)\s+(or\s+\w+\s+)?into|update\s+\S+(\s+(as\s+)?\w+)?\s+set|delete\s+from|truncate\s+\w|(grant|revoke)\s+[\w\s,]+\s(on|to|from)|copy\s+\S+\s+(to|from)|(drop|alter|create)\s+(or\s+replace\s+)?((unique|temp|temporary|materialized)\s+)*(table|view|index|schema|database|function|procedure|role|user|policy|trigger|extension|type|sequence))\b|\bselect\s.*[\s.](http_(post|put|patch|delete)|dblink\w*)\s*\(|(^|\})\s*mutation\b/)
    }

    /// These say that a tool reads, wherever they stand.
    private static let readingVerbs: Set<String> = [
        "get", "list", "read", "search", "find", "fetch", "query", "describe", "view", "show", "lookup", "discover", "browse", "download", "check", "whoami", "scrape", "crawl", "extract", "ask", "suggest",
        "retrieve", "analyze", "count",
    ]
    /// These do only at the end, as in `conversations_history`, or alone.
    private static let readingNouns: Set<String> = [
        "history", "status", "info", "metadata", "tree", "log", "logs", "diff", "replies", "unreads", "summary", "events", "guide", "help", "version", "time", "details", "usage", "map", "me", "reader", "readonly",
    ]
    private static let writingWords: Set<String> = [
        "create", "add", "update", "edit", "write", "delete", "remove", "send", "post", "reply", "respond", "publish", "move", "merge", "set", "upload", "replace", "transition", "run", "trigger", "invite",
        "share", "forward", "trash", "mark", "attach", "detach", "complete", "rename", "schedule", "start", "stop", "approve", "submit", "draft", "click", "type", "press", "fill", "react", "archive", "join", "leave",
        "execute", "save", "insert", "append", "assign", "close", "reopen", "lock", "unlock", "pin", "unpin", "star", "follow", "subscribe", "vote", "label", "apply", "import", "export", "sync", "push", "deploy", "generate",
        "make", "build", "cancel", "enable", "disable", "register", "copy", "duplicate", "resolve", "request", "dismiss", "connect", "disconnect", "authenticate", "login", "logout", "buy", "pay", "order", "book", "clear",
        "reset", "restore", "undo", "install", "patch", "put", "grant", "revoke", "accept", "reject", "decline", "confirm", "open", "record", "toggle", "purge", "wipe", "drop", "call", "dial", "watch", "unwatch", "use",
    ]
    /// Whatever the name begins with, these change something, or let someone in.
    private static let alwaysWriting: Set<String> = ["send", "delete", "create", "update", "write", "publish", "replace", "add", "remove", "edit", "insert", "submit", "reply", "assign", "access"]

    private static func words(in name: String) -> [String] {
        let words = name.replacing(/([a-z0-9])([A-Z])/) { "\($0.output.1)_\($0.output.2)" }.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: "_")
        // In these, "request" isn't what the tool does.
        return words.replacing(/(pull|merge)_request/, with: { _ in "pr" }).replacing("who_am_i", with: "whoami").split(separator: "_").map(String.init)
    }

    /// Whether a connector's tool only reads, judged by the first word in its name that says.
    static func isReading(_ name: String) -> Bool {
        let words = words(in: name)
        guard alwaysWriting.isDisjoint(with: words), !zip(words, words.dropFirst()).contains(where: { $0 == "check" && ["in", "out"].contains($1) }) else { return false }
        // `find_and_book_slot`
        if let and = words.firstIndex(of: "and"), words[and...].contains(where: writingWords.contains) { return false }
        if ["reader", "readonly"].contains(words.last) { return true }
        // `executeRead` runs something that's named elsewhere, and says what kind it is.
        let first = words.drop { $0 == "execute" }.first { readingVerbs.contains($0) || writingWords.contains($0) }
        return first.map(readingVerbs.contains) ?? words.last.map(readingNouns.contains) ?? false
    }
}
