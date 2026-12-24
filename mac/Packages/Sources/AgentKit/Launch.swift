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
    /// How many helpers sessions may have at once; 0 when they may have none (D57).
    public var helpers: Int
    /// Claude only: what the conversation is called from the start, as with `/rename` (D58).
    public var name: String?

    public init(
        remoteControl: Bool = true, skipPermissions: Bool = false, appName: String = AppPaths.appName, helpers: Int = 0
    ) {
        self.remoteControl = remoteControl
        self.skipPermissions = skipPermissions
        self.appName = appName
        self.helpers = helpers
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
            parts += ["--append-system-prompt", controlPrompt(for: idea, options: options).shellQuoted]
            if options.skipPermissions { parts.append("--dangerously-skip-permissions") }
            if let name = options.name { parts += ["--name", name.shellQuoted] }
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
    static func controlPrompt(for idea: Idea, options: LaunchOptions) -> String {
        """
        You are running in one session of \(options.appName), a Mac app that runs coding-agent sessions side by \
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
        `crew help` for details. It can't type into sessions, or close any but your own helpers: the \
        user does that in the app. Don't use it unless the user asks for something it does. \
        \(idea.helperOf == nil && options.helpers > 0 ? helperPrompt(limit: options.helpers) : "")\
        The user can stop a server you left running from the app. If one ends with exit code 143, that's \
        why: don't ask about it, and don't start it again unless you need it. \
        When you finish a video, image, PDF, 3D model or page for the user to look at, end your reply with \
        its full path in backticks: they open it by Command-clicking the path in this terminal.
        """
    }

    /// The one thing Claude may do with `crew` without being asked (D57).
    private static func helperPrompt(limit: Int) -> String {
        """
        One exception: you may start a helper by yourself. `crew helper "TASK"` opens a session the user can \
        watch, waits until it's done and prints its answer; `crew helper - <<'END'` reads TASK from \
        standard input. Always run it in the background (run_in_background) and carry on with your own \
        work: you're told when it ends. Start one only for work that would take you more than about ten \
        minutes and doesn't depend on what you do meanwhile, such as long research, a full test pass or a \
        separate part of a build. For anything shorter do it yourself or use your own subagents. A helper \
        knows nothing of this conversation, so put everything it needs in TASK. In a project it works in \
        its own copy, from your last commit if it's a git repo: commit first if it needs your changes, or \
        add --here if it will only read. If it changed files, its answer says where they are: check them, \
        bring over what you want, then run `crew close SESSION` with its ID. At most \(limit) can work at once. \

        """
    }

    /// Where a helper works, which decides what it may change.
    public enum HelperPlace: Sendable {
        /// Its own copy of the project: a branch in a git repo, or a plain copy.
        case branch, copy
        /// The folder of the session that asked.
        case shared
        /// The folder all sessions with no project share.
        case workspace
    }

    /// Added to a helper's task. It has no way to ask, and only its last message goes back.
    public static func helperTask(_ task: String, from caller: String, in place: HelperPlace) -> String {
        var rules = [
            "You are a helper: another session, “\(caller)”, gave you this task and gets only your last message.",
            "Work on your own: don't ask questions, choose what's sensible and say what you assumed.",
        ]
        let folder =
            switch place {
            case .branch: "This folder is your own copy. Commit what you change on its branch; don't merge or push it."
            case .copy: "This folder is your own copy, so change what you need in it and nothing outside it."
            case .shared: "You share this folder with that session, so don't change files in it."
            case .workspace: "Other sessions use this folder too, so put anything you make in a new folder in it."
            }
        rules.append(folder)
        rules.append("Before you finish, stop anything you started that's still running.")
        rules.append(
            "End with one complete answer: what you did or found, the files you changed, and anything unfinished.")
        return task + "\n\n(" + rules.joined(separator: " ") + ")"
    }

    /// A helper's task as the other session put it, without the rules.
    public static func withoutHelperRules(_ prompt: String) -> String {
        prompt.range(of: "\n\n(You are a helper: ").map { String(prompt[..<$0.lowerBound]) } ?? prompt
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
