import Foundation
import HarmonicCore

/// Everything needed to start a process in an idea's terminal.
public struct LaunchPlan: Sendable {
    public var executable: String
    public var arguments: [String]
    public var environment: [String]
    public var directory: String
    /// The agent starts on the idea's task now, rather than resuming a conversation.
    public var startsTask = false

    public init(
        executable: String, arguments: [String], environment: [String], directory: String, startsTask: Bool = false
    ) {
        self.executable = executable
        self.arguments = arguments
        self.environment = environment
        self.directory = directory
        self.startsTask = startsTask
    }
}

/// Settings that change how agents start.
public struct LaunchOptions: Sendable {
    /// Claude only: open each idea from the phone through Claude's Remote Control.
    public var remoteControl: Bool
    /// Start agents without permission prompts.
    public var skipPermissions: Bool
    /// What Claude is told the app is called, so "start a session in <app>" makes sense to it.
    public var appName: String

    public init(remoteControl: Bool = true, skipPermissions: Bool = false, appName: String = AppPaths.appName) {
        self.remoteControl = remoteControl
        self.skipPermissions = skipPermissions
        self.appName = appName
    }
}

public enum AgentLauncher {
    /// Starts (or resumes) an idea's agent in its copy, through the login shell so the user's PATH loads.
    public static func plan(
        for idea: Idea, in project: Project, resume: Bool, options: LaunchOptions, paths: AppPaths
    ) -> LaunchPlan {
        let extra = [
            "HARMONIC_IDEA_ID": idea.id.uuidString, "HARMONIC_INBOX": paths.inbox.path,
            "HARMONIC_REQUESTS": paths.requests.path, "HARMONIC_REPLIES": paths.replies.path,
        ]
        var plan = plan(
            command(for: idea, in: project, resume: resume, options: options, paths: paths),
            in: idea.copyPath, paths: paths, environment: extra)
        plan.startsTask = startsTask(idea, resume: resume)
        return plan
    }

    /// Runs any command, such as an install or sign-in, the same way.
    public static func plan(
        _ command: String, in directory: String, paths: AppPaths, environment extra: [String: String] = [:]
    ) -> LaunchPlan {
        let script =
            "export PATH=\(paths.bin.path.shellQuoted):\"$PATH:\(AgentDetector.fallbackPath)\"; exec \(command)"
        return LaunchPlan(
            executable: AgentDetector.loginShell, arguments: ["-l", "-i", "-c", script],
            environment: environment(adding: extra), directory: directory)
    }

    /// Claude can only resume a conversation it reported; one that never began starts its task again.
    /// A session started without a task (D28) never has one to send.
    static func startsTask(_ idea: Idea, resume: Bool) -> Bool {
        !idea.task.isEmpty && (!resume || (idea.agent == .claude && idea.sessionID == nil))
    }

    static func command(
        for idea: Idea, in project: Project, resume: Bool, options: LaunchOptions, paths: AppPaths
    ) -> String {
        var parts: [String]
        switch idea.agent {
        case .claude:
            // Remote Control goes unnamed: Claude saves a name given here as the session's /rename name,
            // which the tab follows (D30). On the phone it shows the /rename name or Claude's own. It
            // comes first so its optional name can never take the task.
            parts = ["claude"] + (options.remoteControl ? ["--remote-control"] : [])
            parts += ["--settings", paths.claudeSettings.path.shellQuoted]
            parts += ["--append-system-prompt", controlPrompt(appName: options.appName).shellQuoted]
            if options.skipPermissions { parts.append("--dangerously-skip-permissions") }
            if let session = idea.sessionID, resume, !startsTask(idea, resume: resume) {
                parts += ["--resume", session.shellQuoted]
            } else if startsTask(idea, resume: resume) {
                parts.append(idea.task.shellQuoted)
            }
        case .codex:
            parts = ["codex", "-c", codexNotify(paths: paths).shellQuoted]
            // Its hooks need the user's approval, but its notifications don't, and `notify` leaves out the
            // ones where it's stuck (D51).
            for setting in [
                #"tui.notifications=["approval-requested","plan-mode-prompt","async-question"]"#,
                #"tui.notification_method="osc9""#, #"tui.notification_condition="always""#,
            ] {
                parts += ["-c", setting.shellQuoted]
            }
            if options.skipPermissions { parts.append("--dangerously-bypass-approvals-and-sandbox") }
            parts += codexResume(idea, resume: resume) ?? (startsTask(idea, resume: resume) ? [idea.task.shellQuoted] : [])
        case .deepseek:
            parts =
                ["deepseek"]
                + (resume ? ["resume", "--last"] : startsTask(idea, resume: false) ? [idea.task.shellQuoted] : [])
        }
        return parts.joined(separator: " ")
    }

    /// Tells Claude about the `crew` command, so "start three sessions to try X, Y and Z" works
    /// from any Claude session, including one opened on the phone (D31). Claude keeps the prompt a
    /// conversation began with, so conversations from before this keep theirs.
    static func controlPrompt(appName: String) -> String {
        """
        You are running in one session of \(appName), a Mac app that runs coding-agent sessions side by \
        side. A session works in its project's own folder; one started while another works there gets \
        its own copy (a git worktree or a clone). The `crew` command on your PATH controls the app. \
        When the user asks you to start, list or organize sessions, use it: `crew sessions` lists \
        sessions and what each is doing; `crew projects` lists projects; `crew new [--project \
        NAME | --quick] [--copy] [--agent claude|codex|deepseek] [--no-remote-control] "TASK"` starts a \
        session with TASK as its first prompt, in this session's project unless told otherwise (--quick: \
        no project, in ~/ZombieCrew; --copy: in its own copy), and a new Claude session opens from \
        the phone through Remote Control unless --no-remote-control is given; \
        `crew pin SESSION` and `crew unpin SESSION`; `crew remote-control SESSION on|off`; \
        `crew add-project FOLDER`. SESSION is an ID from `crew sessions`, or `this`. Run \
        `crew help` for details. It can't close sessions or type into them: the user does that in \
        the app. Don't use it unless the user asks for something it does. \
        When you finish a video, image, PDF, 3D model or page for the user to look at, end your reply with \
        its full path in backticks: they open it by Command-clicking the path in this terminal.
        """
    }

    /// How Codex picks up where it left off. By its own thread ID once a turn has reported one. A
    /// session started without a task that never got that far has nothing to resume, so it opens
    /// fresh. Ideas from before IDs were kept fall back to the last conversation in their copy
    /// (Codex filters `--last` by folder, and each copy is its own folder). A session in a real
    /// folder never does: its last conversation there may be one from a terminal (D42).
    static func codexResume(_ idea: Idea, resume: Bool) -> [String]? {
        guard resume else { return nil }
        if let thread = idea.sessionID { return ["resume", thread.shellQuoted] }
        return idea.task.isEmpty || idea.isInPlace ? nil : ["resume", "--last"]
    }

    /// Codex's `notify` points at our helper, which then calls the user's own notify command, if any,
    /// so tools that already rely on it keep working.
    static func codexNotify(paths: AppPaths, config: URL = .homeDirectory.appending(path: ".codex/config.toml"))
        -> String
    {
        let chained = userNotifyCommand(in: (try? String(contentsOf: config, encoding: .utf8)) ?? "")
        let items = [paths.helper.path, "codex-notify"] + chained
        return "notify=[" + items.map(\.tomlQuoted).joined(separator: ",") + "]"
    }

    /// Reads `notify = ["a", "b"]` from a Codex config, which may span several lines.
    static func userNotifyCommand(in toml: String) -> [String] {
        guard let array = toml.firstMatch(of: /(?m)^\s*notify\s*=\s*\[(?<items>[^\]]*)\]/)?.items else { return [] }
        return array.matches(of: /"((?:[^"\\]|\\.)*)"/).map {
            String($0.output.1).replacingOccurrences(of: "\\\"", with: "\"")
        }
    }

    private static func environment(adding extra: [String: String]) -> [String] {
        var environment = ProcessInfo.processInfo.environment
        // Never let an agent think it's nested inside another agent session.
        for key in environment.keys where key.hasPrefix("CLAUDE") || key.hasPrefix("CODEX") { environment[key] = nil }
        environment["TERM"] = "xterm-256color"
        environment["COLORTERM"] = "truecolor"
        environment["LANG"] = environment["LANG"] ?? "en_US.UTF-8"
        environment.merge(extra) { $1 }
        return environment.map { "\($0.key)=\($0.value)" }
    }
}

extension String {
    fileprivate var tomlQuoted: String {
        "\"" + replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}
