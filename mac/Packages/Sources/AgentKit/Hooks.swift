import Foundation
import HarmonicCore

/// Something an idea's agent told us through a hook (D16). Status never comes from parsing output.
public struct HookEvent: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case working
        /// Claude wants something, like a permission. `atPrompt` is its reminder that it has waited at
        /// its prompt for a minute (`idle_prompt`): between turns, where the app may type a command.
        case needsYou(message: String?, atPrompt: Bool = false)
        case done
        /// Claude started a new conversation, at launch or after /clear. It has nothing to resume
        /// until the user sends something, so its ID comes with the first prompt instead.
        case started
        /// A conversation that can be resumed by this ID.
        case session(id: String)
        case show(target: String)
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
    /// Claude's transcript for the session, which every Claude hook names. Read for `/rename`.
    public let transcriptPath: String?
    /// What the agent said to end its turn, when the event carries it. Read only for the files it says
    /// it made (D45). It's the hook's own field, never terminal text (D16).
    public let message: String?

    public init(
        ideaID: UUID, kind: Kind, prompt: String? = nil, sessionID: String? = nil, transcriptPath: String? = nil,
        message: String? = nil
    ) {
        self.ideaID = ideaID
        self.kind = kind
        self.prompt = prompt
        self.sessionID = sessionID
        self.transcriptPath = transcriptPath
        self.message = message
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
            case "prompt", "tool": .working
            case "notification":
                .needsYou(
                    message: payload["message"] as? String,
                    atPrompt: payload["notification_type"] as? String == "idle_prompt")
            case "stop": .done
            case "session":
                switch payload["source"] as? String {
                case "startup", "clear": .started
                default: (payload["session_id"] as? String).map { .session(id: $0) }
                }
            case "show": String(data: data, encoding: .utf8).map { .show(target: $0) }
            case "codex": payload["type"] as? String == "agent-turn-complete" ? .done : nil
            default: nil
            }
        let prompt: String? =
            switch fields[1] {
            // A skill or custom command (`/review`) runs a turn like any prompt, but isn't a name.
            case "prompt": (payload["prompt"] as? String).flatMap { slashCommand($0) == nil ? $0 : nil }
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
        let message: String? =
            switch fields[1] {
            case "stop": payload["last_assistant_message"] as? String
            case "codex" where kind == .done: payload["last-assistant-message"] as? String
            default: nil
            }
        return kind.map {
            HookEvent(
                ideaID: ideaID, kind: $0, prompt: prompt?.isEmpty == false ? prompt : nil,
                sessionID: sessionID?.isEmpty == false ? sessionID : nil,
                transcriptPath: transcript?.isEmpty == false ? transcript : nil,
                message: message?.isEmpty == false ? message : nil)
        }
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
        try claudeSettings(helper: paths.helper.path).write(to: paths.claudeSettings, options: .atomic)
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
    /// sessions and projects only reads, so Claude may run those without asking (D31).
    static func claudeSettings(helper: String) throws -> Data {
        let events = [
            "SessionStart": "session", "UserPromptSubmit": "prompt", "PostToolUse": "tool",
            "Notification": "notification", "Stop": "stop",
        ]
        let hooks = events.mapValues { event in
            [["hooks": [["type": "command", "command": "\(helper.shellQuoted) hook \(event)"]]]]
        }
        let reading = [
            "Bash(crew sessions)", "Bash(crew projects)", "Bash(crew help)",
            "Bash(harmonic sessions)", "Bash(harmonic projects)", "Bash(harmonic help)",
        ]
        return try JSONSerialization.data(
            withJSONObject: ["hooks": hooks, "permissions": ["allow": reading]], options: [.prettyPrinted, .sortedKeys])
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
          if [ "$(wc -c < "$HARMONIC_REQUESTS/.$id")" -gt \#(ControlRequest.maxBytes) ]; then
            rm -f "$HARMONIC_REQUESTS/.$id"
            echo "crew: that's too long; keep it under \#(ControlRequest.maxBytes / 1024) KB" >&2; exit 2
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

        case "$1" in
          show)
            [ -n "$2" ] || { echo "usage: crew show <file or url>" >&2; exit 2; }
            case "$2" in http://*|https://*|/*) target="$2" ;; *) target="$PWD/$2" ;; esac
            printf '%s' "$target" | post show ;;
          hook)
            post "$2" ;;
          codex-notify)
            json="${@: -1}"
            printf '%s' "$json" | post codex
            [ $# -gt 2 ] && "${@:2:$#-2}" "$json" >/dev/null 2>&1 & ;;
          sessions|projects|new|pin|unpin|remote-control|add-project)
            control "$@" ;;
          help|-h|--help)
            usage ;;
          *)
            usage >&2; exit 2 ;;
        esac
        exit 0
        """#
}
