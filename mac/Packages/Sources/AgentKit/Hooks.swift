import Foundation
import HarmonicCore

/// Something an idea's agent told us through a hook (D16). Status never comes from parsing output.
public struct HookEvent: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// Going on, because of a prompt, or `byUser: false`, because something Claude started has ended.
        case working(byUser: Bool)
        /// Going on with what a usage limit had stopped.
        case goesOn
        /// A tool is over, so it was allowed to run. `byItself` is false for one of Claude's own agents.
        case usedTool(id: Int, byItself: Bool)
        /// Claude ended its turn, but agents it started are still going. It carries on when they finish.
        case waitingForAgents(Int, asking: ClosingQuestion?)
        /// Claude can't go on without an answer: a permission, or a question of its own.
        case asks(AgentRequest)
        /// Claude's reminder, a minute after it finished, that it's at its prompt (`idle_prompt`). It
        /// wants nothing, and comes even when the conversation was just cleared (D48).
        case atPrompt
        /// The turn is over, with the question the agent ended it with, if any (D51).
        case done(asking: ClosingQuestion?)
        /// The user stopped the turn, or it was stopped for them.
        case interrupted
        /// A usage limit ended the turn. Claude carries on by itself at the reset, unless told not to.
        case limited(message: String?)
        /// Another error from Claude's servers ended the turn, such as being signed out.
        case errored(message: String?)
        /// Claude started a new conversation, at launch or, when `cleared`, after /clear. It has nothing
        /// to resume until the user sends something, so its ID comes with the first prompt instead.
        case started(cleared: Bool)
        /// A conversation that can be resumed by this ID.
        case session(id: String)
        /// Codex's own title for the session (D52).
        case named(String)
    }

    public let ideaID: UUID
    public let kind: Kind
    /// What the user asked, when the event carries it: Claude's prompt hook and Codex's turn-complete
    /// notification do. Used only to name a session started without a task (D28). This is the user's
    /// own message from the hook, never terminal text (D16).
    public let prompt: String?
    /// The agent's own ID for the conversation, when the event carries it alongside another kind:
    /// Codex's turn-complete notification does, so a restart resumes that conversation by ID.
    public let sessionID: String?
    /// Claude's transcript for the session, which every Claude hook names. Read for its name.
    public let transcriptPath: String?
    /// How many things Claude leaves running or scheduled as its turn ends, such as a dev server. They'd
    /// stop with it. Nil when the event doesn't say.
    public let leftRunning: Int?
    /// What it has scheduled to wake it, when the event says.
    public let schedule: Schedule?
    /// The last thing the agent said, when its turn ends: a helper's answer (D57).
    public let reply: String?
    /// A file the agent changed, or the folder its command went to (D55).
    public let work: Work?
    /// The folder the agent is in as it says this.
    public let folder: String?
    /// Claude's ID for the turn it's in. What's typed meanwhile comes with the same one, and so does what its own
    /// agents do, also those from an earlier turn.
    public let turn: String?
    /// Which of Claude's own agents this is from. Nil for Claude itself.
    public let agent: String?
    /// What goes on by itself, such as a server or an agent: what a tool has just started, what's still running as the
    /// turn ends, or what has ended, when that's the news.
    public let running: [Running]

    public struct Work: Equatable, Sendable {
        public let path: String
        public let isEdit: Bool

        public init(path: String, isEdit: Bool) {
            self.path = path
            self.isEdit = isEdit
        }
    }

    public struct Running: Equatable, Sendable {
        public let id: String
        /// It's one of Claude's own agents, not a command.
        public let isAgent: Bool

        public init(id: String, isAgent: Bool) {
            self.id = id
            self.isAgent = isAgent
        }
    }

    /// Wake-ups, by when the last of them comes.
    public enum Schedule: Equatable, Sendable {
        /// It set another one.
        case adds(until: Date)
        /// All it has as its turn ends. Nil when that's none.
        case all(until: Date?)
    }

    public init(
        ideaID: UUID, kind: Kind, prompt: String? = nil, sessionID: String? = nil, transcriptPath: String? = nil,
        leftRunning: Int? = nil, schedule: Schedule? = nil, reply: String? = nil, work: Work? = nil, folder: String? = nil,
        turn: String? = nil, agent: String? = nil, running: [Running] = []
    ) {
        self.ideaID = ideaID
        self.kind = kind
        self.prompt = prompt
        self.sessionID = sessionID
        self.transcriptPath = transcriptPath
        self.leftRunning = leftRunning
        self.schedule = schedule
        self.reply = reply
        self.work = work
        self.folder = folder
        self.turn = turn
        self.agent = agent
        self.running = running
    }

    /// Reads one event file from the inbox (`<idea>.<event>.<unique>.json`) and deletes it.
    /// Returns nil for anything else, such as the helper's half-written temp files.
    public static func take(_ file: URL) -> HookEvent? {
        let name = file.lastPathComponent
        guard !name.hasPrefix("."), name.hasSuffix(".json") else { return nil }
        // The helper renames finished files into place, so anything else here is junk: remove it too.
        defer { try? FileManager.default.removeItem(at: file) }
        let fields = name.split(separator: ".")
        guard fields.count >= 3, let ideaID = UUID(uuidString: String(fields[0])),
            // A tool's hook carries its output, which can be large; nothing real comes near this.
            case .data(let data) = SmallFile.read(file, limit: 16 * 1024 * 1024)
        else { return nil }

        let payload = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let kind: Kind? =
            switch fields[1] {
            case "prompt": isAfterLimit(payload) ? .goesOn : .working(byUser: !isOwnNews(payload))
            case "permission": .asks(AgentRequest(permission: payload))
            // Stopping a turn ends its tool too, after the news that it was stopped.
            case "tool":
                payload["is_interrupt"] as? Bool == true
                    ? nil : .usedTool(id: AgentRequest.id(of: payload), byItself: payload["agent_id"] == nil)
            case "notification": notification(payload)
            case "stop": stopped(payload)
            case "stop-failure":
                payload["error"] as? String == "rate_limit"
                    ? .limited(message: shortLimit(payload["last_assistant_message"] as? String))
                    : .errored(message: payload["last_assistant_message"] as? String)
            case "interrupt": .interrupted
            case "session":
                switch payload["source"] as? String {
                case "startup": .started(cleared: false)
                case "clear": .started(cleared: true)
                default: (payload["session_id"] as? String).map { .session(id: $0) }
                }
            case "codex": codexTurn(payload)
            default: nil
            }
        // Codex's naming turn has a prompt and a conversation of its own, and neither is the session's.
        if case .named = kind { return kind.map { HookEvent(ideaID: ideaID, kind: $0) } }
        let prompt: String? =
            switch fields[1] {
            // A skill or custom command (`/review`) runs a turn like any prompt, but isn't a name.
            case "prompt": isOwnNews(payload) ? nil
                : (payload["prompt"] as? String).map(withoutPasteTags).flatMap { slashCommand($0) == nil ? $0 : nil }
            case "codex": (payload["input-messages"] as? [String])?.first
            default: nil
            }
        let sessionID: String? =
            switch fields[1] {
            case "codex": payload["thread-id"] as? String
            // Claude's conversation exists once something is sent, so `--resume` will find it.
            case "prompt": payload["session_id"] as? String
            default: nil
            }
        let transcript = payload["transcript_path"] as? String
        let reply: String? =
            switch fields[1] {
            case "stop": payload["last_assistant_message"] as? String
            case "codex": payload["last-assistant-message"] as? String
            default: nil
            }
        return kind.map {
            HookEvent(
                ideaID: ideaID, kind: $0, prompt: prompt?.isEmpty == false ? prompt : nil,
                sessionID: sessionID?.isEmpty == false ? sessionID : nil,
                transcriptPath: transcript?.isEmpty == false ? transcript : nil,
                leftRunning: fields[1] == "stop" ? leftRunning(payload) : nil,
                schedule: schedule(fields[1], payload), reply: reply,
                work: fields[1] == "tool" && payload["error"] == nil
                    ? work(tool: payload["tool_name"] as? String, input: payload["tool_input"] as? [String: Any]) : nil,
                folder: payload["cwd"] as? String, turn: payload["prompt_id"] as? String, agent: payload["agent_id"] as? String,
                running: running(fields[1], payload))
        }
    }

    /// Where a tool Claude used did its work, if it says so.
    static func work(tool: String?, input: [String: Any]?) -> Work? {
        switch tool {
        case "Edit", "MultiEdit", "Write", "NotebookEdit":
            guard let path = (input?["file_path"] ?? input?["notebook_path"]) as? String, path.hasPrefix("/") else { return nil }
            return Work(path: path, isEdit: true)
        case "Bash":
            return (input?["command"] as? String).flatMap { WorkFolder.destination(of: $0) }
                .map { Work(path: $0, isEdit: false) }
        default: return nil
        }
    }

    /// Claude notifies for many reasons, and only some mean it's stuck without you (D48). News, such as
    /// signing in or a background agent finishing, is no reason to turn a session orange.
    private static func notification(_ payload: [String: Any]) -> Kind? {
        let message = payload["message"] as? String
        return switch payload["notification_type"] as? String {
        case "idle_prompt": .atPrompt
        case "quota_auto_resume_fired": .goesOn
        case "quota_auto_resume_disabled": .limited(message: message)
        case "permission_prompt", "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input",
            // The limit reset while the Mac slept: Claude waits for Return.
            "quota_auto_resume_stale":
            .asks(AgentRequest(.message(message ?? "")))
        // Claude Code from before notifications had types.
        case nil: message?.localizedCaseInsensitiveContains("waiting for your input") == true
            ? .atPrompt : .asks(AgentRequest(.message(message ?? "")))
        default: nil
        }
    }

    private static func stopped(_ payload: [String: Any]) -> Kind {
        let question = (payload["last_assistant_message"] as? String).flatMap(ClosingQuestion.init(in:))
        return runningAgents(payload).map { .waitingForAgents($0, asking: question) } ?? .done(asking: question)
    }

    /// Claude puts a longer paste between tags. What was pasted is still what was said.
    static func withoutPasteTags(_ prompt: String) -> String {
        guard prompt.contains("<pasted_content ") else { return prompt }
        return prompt.replacing(/\s*<\/?pasted_content id="\w+">\s*/, with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Claude is also prompted by its own news: a background command ended, one of its agents or another
    /// session writes to it, or it goes on after a usage limit. Nobody typed that.
    private static func isOwnNews(_ payload: [String: Any]) -> Bool {
        guard let prompt = payload["prompt"] as? String else { return false }
        return isAfterLimit(payload)
            || ["<task-notification>", "<agent-message", "<teammate-message", "<cross-session-message", "<channel source="].contains { prompt.hasPrefix($0) }
    }

    private static func isAfterLimit(_ payload: [String: Any]) -> Bool {
        (payload["prompt"] as? String)?.hasPrefix("Your claude.ai usage limit has reset.") == true
    }

    /// Codex names each task in a turn of its own, which it reports like any other: it's over while the
    /// real one still works, and its conversation isn't the one to resume (24 Dec, Codex 0.175).
    private static func codexTurn(_ payload: [String: Any]) -> Kind? {
        guard payload["type"] as? String == "agent-turn-complete" else { return nil }
        let reply = payload["last-assistant-message"] as? String
        let fields = reply.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
        if let fields, Array(fields.keys) == ["title"] {
            let title = (fields["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return title.isEmpty ? nil : .named(title)
        }
        return .done(asking: reply.flatMap(ClosingQuestion.init(in:)))
    }

    /// How many agents Claude is still waiting for as its turn ends. Commands don't count: a dev server
    /// runs for as long as the session does. Only `crew helper` does, which ends with the helper's answer
    /// (D57). Nor do teammates, who stay on when they have nothing to do.
    private static func runningAgents(_ payload: [String: Any]) -> Int? {
        let tasks = payload["background_tasks"] as? [[String: Any]] ?? []
        let agents = tasks.filter { task in
            guard task["status"] as? String == "running" else { return false }
            return ["subagent", "workflow", "cloud session"].contains(task["type"] as? String)
                || (task["command"] as? String)?.contains(#/\b(crew|harmonic) helper\b/#) == true
        }
        return agents.isEmpty ? nil : agents.count
    }

    private static func running(_ event: Substring, _ payload: [String: Any]) -> [Running] {
        switch event {
        case "stop":
            return (payload["background_tasks"] as? [[String: Any]] ?? []).filter { $0["status"] as? String == "running" }.compactMap { task in
                (task["id"] as? String).map { Running(id: $0, isAgent: task["type"] as? String == "subagent") }
            }
        case "tool":
            let response = payload["tool_response"] as? [String: Any]
            if let id = response?["agentId"] as? String { return [Running(id: id, isAgent: true)] }
            return (response?["backgroundTaskId"] as? String).map { [Running(id: $0, isAgent: false)] } ?? []
        case "prompt":
            // Only the first words are Claude's. After them comes what the command or the agent said.
            guard let prompt = payload["prompt"] as? String else { return [] }
            if let news = prompt.prefixMatch(of: /<task-notification>\s*<task-id>([^<\s]+)<\/task-id>/) {
                return [Running(id: String(news.output.1), isAgent: false)]
            }
            return prompt.prefixMatch(of: /<agent-message from="([^"]+)"/).map { [Running(id: String($0.output.1), isAgent: true)] } ?? []
        default: return []
        }
    }

    private static func leftRunning(_ payload: [String: Any]) -> Int {
        let tasks = payload["background_tasks"] as? [[String: Any]] ?? []
        let wakeups = payload["session_crons"] as? [Any] ?? []
        return tasks.count { $0["status"] as? String == "running" } + wakeups.count
    }

    /// Claude ends a repeating wake-up 30 days after it was set.
    private static let longestSchedule: TimeInterval = 30 * 24 * 3600

    private static func schedule(_ event: Substring, _ payload: [String: Any]) -> HookEvent.Schedule? {
        func end(_ wakeup: [String: Any], at key: String) -> Date {
            guard wakeup["recurring"] as? Bool != true, let time = wakeup[key] as? Double else {
                return .now.addingTimeInterval(longestSchedule)
            }
            return Date(timeIntervalSince1970: time / 1000)
        }
        switch (event, payload["tool_name"] as? String) {
        case ("stop", _):
            // Claude doesn't bring a self-paced loop back with its conversation.
            let wakeups = (payload["session_crons"] as? [[String: Any]] ?? []).filter { $0["loop"] as? Bool != true }
            return .all(until: wakeups.map { end($0, at: "next_fire_at") }.max())
        // Remembered at once: the turn that set it can go on for hours.
        case ("tool", "CronCreate"):
            return (payload["tool_response"] as? [String: Any]).map { .adds(until: end($0, at: "nextFireAt")) }
        default: return nil
        }
    }

    /// "You've hit your 5-hour limit · resets 7pm (Asia/Calcutta) · out of usage credits" → "5-hour
    /// limit, resets 7pm": what a tile's header has room for. Anything else comes through as it is.
    static func shortLimit(_ message: String?) -> String? {
        guard let message,
            let match = message.firstMatch(of: /hit your (.+? limit)(?:.*?resets ([^(·]+))?/)
        else { return message }
        let reset = match.output.2.map { $0.trimmingCharacters(in: .whitespaces) }
        return [String(match.output.1), reset.map { "resets \($0)" }].compactMap(\.self).joined(separator: ", ")
    }

    /// The command's name when a prompt is a slash command (`/review 12` → `review`). A message that
    /// starts with a path (`/Users/me/notes.md …`) is a prompt. Claude's own commands, like `/rename`
    /// or `/model`, never reach hooks at all.
    static func slashCommand(_ prompt: String) -> String? {
        let text = prompt.drop { $0.isWhitespace }
        guard let match = text.prefixMatch(of: /\/([A-Za-z0-9_:-]+)(?:\s|$)/) else { return nil }
        return String(match.output.1).lowercased()
    }
}

/// Writes the `crew` helper that agents' hooks call, and the hooks file Claude loads with `--settings`.
public enum Helper {
    public static func install(paths: AppPaths) throws {
        let files = FileManager.default
        for folder in [paths.bin, paths.inbox, paths.requests, paths.replies, paths.claudeSettings.deletingLastPathComponent()] {
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try script.write(to: paths.helper, atomically: true, encoding: .utf8)
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: paths.helper.path)
        try linkLegacyName(paths: paths)
        try installClaudeSettings(paths: paths, claudeVersion: nil)
    }

    /// Written again once Claude's version is known, and when a setting that's part of it changes.
    public static func installClaudeSettings(
        paths: AppPaths, claudeVersion: String?, holdSpaceToTalk: Bool = true
    ) throws {
        for (file, role) in [(paths.claudeSettings, Role.usual), (paths.deskSettings, .frontDesk), (paths.roundSettings, .round)] {
            try claudeSettings(
                helper: paths.helper.path, reportsEveryEnding: reportsEveryEnding(claudeVersion),
                blocksOnFailure: blocksOnFailure(claudeVersion), holdSpaceToTalk: holdSpaceToTalk, for: role
            ).write(to: file, options: .atomic)
        }
    }

    /// Whose settings they are.
    enum Role {
        case usual
        case frontDesk
        /// A job's round, or one of its helpers.
        case round
    }

    /// Whether this Claude Code knows the `Interrupt` hook, new in 2.1.335. An older one opens every
    /// session with a warning about a hook it doesn't know, so it isn't told about it.
    static func reportsEveryEnding(_ version: String?) -> Bool { isAtLeast([2, 1, 335], version) }

    /// Whether a hook that fails or takes too long can count as a no. Before 2.1.295 it was always a yes.
    static func blocksOnFailure(_ version: String?) -> Bool { isAtLeast([2, 1, 295], version) }

    private static func isAtLeast(_ wanted: [Int], _ version: String?) -> Bool {
        guard let numbers = version?.firstMatch(of: /(\d+)\.(\d+)\.(\d+)/)?.output,
            let major = Int(numbers.1), let minor = Int(numbers.2), let patch = Int(numbers.3)
        else { return false }
        return ![major, minor, patch].lexicographicallyPrecedes(wanted)
    }

    /// The command was `harmonic` before D43. Conversations that began then were told that name, so
    /// it stays as a link to `crew`, made beside it and renamed over the old script in one step.
    static func linkLegacyName(paths: AppPaths) throws {
        let link = paths.legacyHelper
        let pending = paths.bin.appending(path: ".harmonic-\(UUID().uuidString)")
        try FileManager.default.createSymbolicLink(atPath: pending.path, withDestinationPath: paths.helper.lastPathComponent)
        guard rename(pending.path, link.path) == 0 else {
            try? FileManager.default.removeItem(at: pending)
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    /// Hooks add to the user's own Claude hooks; `--settings` merges rather than replaces. Listing
    /// sessions and projects only reads, so Claude may run those without asking (D31). `voice` is
    /// Claude's own dictation: hold Space in its prompt and talk (D50). A job's rounds ask the app before each
    /// tool that isn't known to be harmless, and no answer is a no (D63).
    static func claudeSettings(
        helper: String, reportsEveryEnding: Bool = true, blocksOnFailure: Bool = true, holdSpaceToTalk: Bool = true,
        for role: Role = .usual
    ) throws -> Data {
        var events = [
            "SessionStart": "session", "UserPromptSubmit": "prompt", "PostToolUse": "tool",
            "Notification": "notification", "Stop": "stop",
        ]
        if reportsEveryEnding {
            events["StopFailure"] = "stop-failure"
            events["Interrupt"] = "interrupt"
            events["PermissionRequest"] = "permission"
            events["PostToolUseFailure"] = "tool"
        }
        var hooks: [String: [[String: Any]]] = events.mapValues { event in
            [["hooks": [["type": "command", "command": "\(helper.shellQuoted) hook \(event)"]]]]
        }
        for event in ComputerUse.events where hooks[event] != nil {
            // Longer than the helper waits for the session that has the computer.
            let hook: [String: Any] = [
                "type": "command", "command": "\(helper.shellQuoted) computer \(event)", "timeout": 720,
            ]
            hooks[event]?.append(["matcher": "mcp__computer-use__.*", "hooks": [hook]])
        }
        var allowed = [
            "Bash(crew sessions)", "Bash(crew projects)", "Bash(crew help)", "Bash(crew waiting)", "Bash(crew closed)", "Bash(crew jobs)",
            "Bash(harmonic sessions)", "Bash(harmonic projects)", "Bash(harmonic help)",
        ]
        var permissions: [String: Any] = [:]
        let desk = "/\(AppPaths.frontDesk.path)/**"
        switch role {
        case .usual: break
        case .frontDesk:
            allowed += ["Bash(crew *)", "PushNotification", "Read(\(desk))", "Edit(/\(AppPaths.frontDesk.path)/\(AppPaths.notesName))"]
            // The app keeps its times. What Claude would hold is lost when the conversation starts again, and
            // would come back sounding like the user.
            permissions["deny"] = ["CronCreate", "ScheduleWakeup", "Edit(/\(AppPaths.directions.path))"]
        case .round:
            var guarding: [String: Any] = ["type": "command", "command": "\(helper.shellQuoted) guard || exit 2", "timeout": 120]
            // The Mac may sleep while it waits for the app's answer. Running out of time is a no too.
            if blocksOnFailure { guarding["onFailure"] = "block" }
            hooks["PreToolUse"] = [["matcher": RoundGuard.matcher, "hooks": [guarding]]]
            // Nobody is there to allow these: its notes, its helpers, which are locked too, and how a round ends.
            allowed += [
                "Bash(crew ready)", "Bash(crew finished *)", "Bash(crew helper *)", "Bash(crew close *)", "Bash(crew pr *)", "Read(\(desk))", "Edit(\(desk))",
            ]
            // A yes is for now. A timer would bring it back later, with nobody there.
            permissions["deny"] = ["CronCreate", "ScheduleWakeup"]
        }
        permissions["allow"] = allowed
        var settings: [String: Any] = ["hooks": hooks, "permissions": permissions]
        // What's given here comes before a project's own settings, so none of those can switch the lock off.
        if case .round = role { settings["disableAllHooks"] = false }
        // Left out when it's off here, so a `/voice` the user turned on themselves still counts.
        if holdSpaceToTalk { settings["voice"] = ["enabled": true, "mode": "hold"] as [String: Any] }
        return try JSONSerialization.data(withJSONObject: settings, options: [.prettyPrinted, .sortedKeys])
    }

    /// Hook events go to the inbox as one file each, written to a hidden name and renamed, so the app
    /// never reads half a file. Commands that control the app leave a request and wait for its reply.
    static let script = #"""
        #!/bin/bash
        # Lets an idea's agent talk to the app. Written by the app at launch; edits are overwritten.
        # Run `crew help` for the commands.

        usage() {
          cat <<'USAGE'
        \#(ControlCommand.usage)
        USAGE
        }

        post() {
          [ -n "$HARMONIC_INBOX" ] && [ -n "$HARMONIC_IDEA_ID" ] || exit 0
          tmp="$HARMONIC_INBOX/.$$.$RANDOM"
          cat > "$tmp" && mv "$tmp" "$HARMONIC_INBOX/$HARMONIC_IDEA_ID.$1.$(date +%s).$$.$RANDOM.json"
        }

        control() {
          if [ -z "$HARMONIC_REQUESTS" ] || [ -z "$HARMONIC_REPLIES" ] || [ -z "$HARMONIC_IDEA_ID" ]; then
            echo "crew: run this in one of the app's sessions" >&2; exit 2
          fi
          if [ $# -gt \#(ControlRequest.maxArguments) ]; then
            echo "crew: more than \#(ControlRequest.maxArguments) words; put the task in quotes" >&2; exit 2
          fi
          id="$(date +%s)-$$-$RANDOM$RANDOM"
          request="$HARMONIC_REQUESTS/$HARMONIC_IDEA_ID.$id.request"
          printf '%s\0' "$PWD" "$@" > "$HARMONIC_REQUESTS/.$id" || exit 1
          [ "$1" = guard ] && limit=\#(ControlRequest.maxPayload) || limit=\#(ControlRequest.maxBytes)
          if [ "$(wc -c < "$HARMONIC_REQUESTS/.$id")" -gt $limit ]; then
            rm -f "$HARMONIC_REQUESTS/.$id"
            echo "crew: that's too long; keep it under $((limit / 1024)) KB" >&2; exit 2
          fi
          mv "$HARMONIC_REQUESTS/.$id" "$request" || exit 1
          reply="$HARMONIC_REPLIES/$id"
          for _ in $(seq 300); do
            if [ -f "$reply" ]; then
              { read -r code; cat; } < "$reply"
              rm -f "$reply"
              exit "${code:-1}"
            fi
            sleep 0.05
          done
          rm -f "$request"
          echo "crew: the app didn't answer. Is it open?" >&2; exit 1
        }

        # Runs after each use of the computer. Silent, unless another session has it: then the app frees it,
        # or this waits, up to 10 minutes, for that session to finish.
        computer() {
          since="$(date +%s)"
          # Only a result that starts with these words: a screen or a typed text can hold them too.
          said='("tool_response": *\[\{"type": *"text", *"text"|"error"): *"Computer use is in use by another Claude session \([0-9a-f]+'
          holder="$(LC_ALL=C grep -a -o -E "$said" | head -n 1)"
          holder="${holder##*(}"
          [ -n "$holder" ] || exit 0
          for _ in $(seq 120); do
            answer="$(control computer "$1" "$holder" "$since" 2>/dev/null)" || exit 0
            [ "${answer%%$'\n'*}" = wait ] || break
            sleep 5
          done
          printf '%s\n' "${answer#*$'\n'}"
        }

        # Starts a helper, listens to a session, or works on a pull request (`$1`), then waits for it and prints its answer. An agent
        # runs this in the background, and hears when it ends. Without an answer three times in a row, the app
        # has gone.
        await() {
          kind="$1"
          answer="$(control "$@")"; code=$?
          if [ $code -ne 0 ]; then printf '%s\n' "$answer"; exit $code; fi
          id="${answer%%$'\n'*}"
          printf '%s\n' "${answer#*$'\n'}"
          silent=0
          while sleep 3; do
            answer="$(control "$kind-result" "$id" 2>/dev/null)"; code=$?
            if [ "$answer" = wait ]; then silent=0; continue; fi
            if [ -n "$answer" ]; then printf '\n%s\n' "$answer"; exit $code; fi
            silent=$((silent + 1))
            if [ $silent -ge 3 ]; then echo "crew: the app stopped answering, so the answer is only in that session." >&2; exit 1; fi
          done
        }

        # A task given as `-` is read from standard input, so it needs no quoting.
        case "$1" in new|helper|tell|approve|finished|job|remind|pr)
          words=()
          for word in "$@"; do
            [ "$word" = - ] && word="$(cat)"
            words+=("$word")
          done
          set -- "${words[@]}" ;;
        esac

        case "$1" in
          show)
            # The result pane went in D49. Conversations from before then still call this.
            echo "The app no longer shows results. End your reply with the file's full path in backticks: the user can open it from there." ;;
          hook)
            post "$2" ;;
          computer)
            computer "$2" ;;
          guard)
            # Runs before a job's round uses a tool. Whatever goes wrong here counts as a no.
            if answer="$(control guard "$(cat)" 2>&1)"; then
              # Empty, or what Claude should run in its place.
              [ -z "$answer" ] || printf '%s\n' "$answer"
              exit 0
            fi
            printf '%s\n' "${answer:-The app did not answer, so this has to wait.}" >&2; exit 2 ;;
          codex-notify)
            json="${@: -1}"
            printf '%s' "$json" | post codex
            [ $# -gt 2 ] && "${@:2:$#-2}" "$json" >/dev/null 2>&1 & ;;
          sessions|projects|waiting|closed|jobs|read|wake|sleep|reopen|tell|approve|new|job|remind|ready|finished|close|pin|unpin|remote-control|add-project)
            control "$@" ;;
          helper|hear|notify|pr)
            await "$@" ;;
          help|-h|--help)
            usage ;;
          *)
            usage >&2; exit 2 ;;
        esac
        exit 0
        """#
}
