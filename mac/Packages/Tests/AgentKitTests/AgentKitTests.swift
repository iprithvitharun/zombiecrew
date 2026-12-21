import Foundation
import HarmonicCore
import Testing

@testable import AgentKit

private func temporaryPaths() throws -> AppPaths {
    let root = FileManager.default.temporaryDirectory.appending(path: "harmonic-tests-\(UUID().uuidString)")
    let paths = AppPaths(root: root)
    try Helper.install(paths: paths)
    return paths
}

@Suite("Hooks")
struct HookTests {
    @Test("The helper script drops event files the app can read")
    func helperRoundTrip() async throws {
        let paths = try temporaryPaths()
        let idea = UUID()
        for (payload, atPrompt) in [
            (#"{"message":"Claude needs your permission","notification_type":"permission_prompt"}"#, false),
            (#"{"message":"Claude is waiting for your input","notification_type":"idle_prompt"}"#, true),
        ] {
            let script = "echo \(payload.shellQuoted) | \(paths.helper.path.shellQuoted) hook notification"
            _ = try await Shell.run(
                "/usr/bin/env",
                ["HARMONIC_INBOX=\(paths.inbox.path)", "HARMONIC_IDEA_ID=\(idea.uuidString)", "/bin/sh", "-c", script])

            let files = try FileManager.default.contentsOfDirectory(at: paths.inbox, includingPropertiesForKeys: nil)
            #expect(files.count == 1)
            let event = try #require(files.first.flatMap(HookEvent.take))
            let message = atPrompt ? "Claude is waiting for your input" : "Claude needs your permission"
            #expect(event == HookEvent(ideaID: idea, kind: .needsYou(message: message, atPrompt: atPrompt)))
            #expect(try FileManager.default.contentsOfDirectory(atPath: paths.inbox.path).isEmpty)
        }
    }

    @Test("`crew show` resolves relative paths against the agent's folder")
    func show() async throws {
        let paths = try temporaryPaths()
        let idea = UUID()
        _ = try await Shell.run(
            "/usr/bin/env",
            [
                "HARMONIC_INBOX=\(paths.inbox.path)", "HARMONIC_IDEA_ID=\(idea.uuidString)", paths.helper.path, "show",
                "out/final.mp4",
            ],
            in: URL(filePath: "/tmp"))
        let file = try #require(
            try FileManager.default.contentsOfDirectory(at: paths.inbox, includingPropertiesForKeys: nil).first)
        // /tmp is a symlink to /private/tmp, so compare the tail.
        guard case .show(let target) = HookEvent.take(file)?.kind else { Issue.record("not a show event"); return }
        #expect(target.hasSuffix("/tmp/out/final.mp4"))
    }

    @Test("The helper does nothing outside an idea's terminal")
    func outsideIdea() async throws {
        let paths = try temporaryPaths()
        _ = try await Shell.run(paths.helper.path, ["show", "x.png"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: paths.inbox.path).isEmpty)
    }

    @Test("The end of a turn carries what the agent said, from Claude and from Codex")
    func closingMessage() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let idea = UUID()
        for (event, payload, expected) in [
            ("stop", #"{"last_assistant_message":"Saved to `/tmp/a b.mp4`"}"#, "Saved to `/tmp/a b.mp4`"),
            ("stop", #"{"stop_hook_active":false}"#, nil),
            ("stop", #"{"last_assistant_message":""}"#, nil),
            ("codex", #"{"type":"agent-turn-complete","last-assistant-message":"Made a.png"}"#, "Made a.png"),
        ] as [(String, String, String?)] {
            let file = folder.appending(path: "\(idea.uuidString).\(event).1.json")
            try Data(payload.utf8).write(to: file)
            #expect(HookEvent.take(file) == HookEvent(ideaID: idea, kind: .done, message: expected))
        }
    }

    @Test("Codex's turn-complete notification means done; other files are ignored")
    func codex() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let idea = UUID()
        let file = folder.appending(path: "\(idea.uuidString).codex.1.json")
        try Data(#"{"type":"agent-turn-complete"}"#.utf8).write(to: file)
        #expect(HookEvent.take(file) == HookEvent(ideaID: idea, kind: .done))

        let named = folder.appending(path: "\(idea.uuidString).codex.2.json")
        try Data(#"{"type":"agent-turn-complete","input-messages":["Make a packing list"]}"#.utf8).write(to: named)
        #expect(HookEvent.take(named) == HookEvent(ideaID: idea, kind: .done, prompt: "Make a packing list"))

        let threaded = folder.appending(path: "\(idea.uuidString).codex.3.json")
        try Data(#"{"type":"agent-turn-complete","thread-id":"019a-thread"}"#.utf8).write(to: threaded)
        #expect(HookEvent.take(threaded) == HookEvent(ideaID: idea, kind: .done, sessionID: "019a-thread"))

        let temp = folder.appending(path: ".123.456")
        try Data("{}".utf8).write(to: temp)
        #expect(HookEvent.take(temp) == nil)
        #expect(FileManager.default.fileExists(atPath: temp.path), "half-written files are left for the helper")

        let junk = folder.appending(path: "not-an-idea.stop.1.json")
        try Data("{}".utf8).write(to: junk)
        #expect(HookEvent.take(junk) == nil)
        #expect(!FileManager.default.fileExists(atPath: junk.path), "finished files we can't use are removed")
    }

    @Test("Claude's prompt hook carries what the user asked")
    func claudePrompt() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let idea = UUID()
        let file = folder.appending(path: "\(idea.uuidString).prompt.1.json")
        try Data(#"{"session_id":"s","prompt":"Fix the header"}"#.utf8).write(to: file)
        #expect(
            HookEvent.take(file) == HookEvent(ideaID: idea, kind: .working, prompt: "Fix the header", sessionID: "s"))
        let tool = folder.appending(path: "\(idea.uuidString).tool.1.json")
        try Data(#"{"prompt":"not a prompt event"}"#.utf8).write(to: tool)
        #expect(HookEvent.take(tool)?.prompt == nil)
    }

    @Test("A new conversation's ID counts once something is sent; a resumed one's straight away")
    func sessionIDs() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let idea = UUID()
        let new = folder.appending(path: "\(idea.uuidString).session.1.json")
        try Data(#"{"session_id":"a","source":"startup","transcript_path":"/t/a.jsonl"}"#.utf8).write(to: new)
        #expect(HookEvent.take(new) == HookEvent(ideaID: idea, kind: .started, transcriptPath: "/t/a.jsonl"))
        let cleared = folder.appending(path: "\(idea.uuidString).session.2.json")
        try Data(#"{"session_id":"b","source":"clear"}"#.utf8).write(to: cleared)
        #expect(HookEvent.take(cleared)?.kind == .started)
        let resumed = folder.appending(path: "\(idea.uuidString).session.3.json")
        try Data(#"{"session_id":"c","source":"resume"}"#.utf8).write(to: resumed)
        #expect(HookEvent.take(resumed)?.kind == .session(id: "c"))
    }

    @Test("A skill run as a slash command is a turn, but not a name for the session")
    func slashCommands() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let idea = UUID()
        let file = folder.appending(path: "\(idea.uuidString).prompt.1.json")
        try Data(#"{"prompt":"/review 12","transcript_path":"/t/s.jsonl"}"#.utf8).write(to: file)
        #expect(HookEvent.take(file) == HookEvent(ideaID: idea, kind: .working, transcriptPath: "/t/s.jsonl"))
        #expect(HookEvent.slashCommand("/model") == "model")
        #expect(HookEvent.slashCommand("  /plugin:review-pr 12") == "plugin:review-pr")
        #expect(HookEvent.slashCommand("/Users/me/notes.md what's in here?") == nil)
        #expect(HookEvent.slashCommand("Fix /etc/hosts") == nil)
        #expect(HookEvent.slashCommand("/") == nil)
    }

    @Test("A /rename is read from the end of Claude's transcript, ignoring look-alikes in messages")
    func customTitle() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).jsonl")
        let lines = [
            #"{"type":"user","message":{"content":"say {\"type\":\"custom-title\"}"}}"#,
            #"{"type":"custom-title","customTitle":"first","sessionId":"s"}"#,
            #"{"type":"assistant","message":{"content":"ok"}}"#,
            #"{"sessionId":"s","customTitle":"second","type":"custom-title"}"#,
            #"{ "type": "custom-title", "customTitle": " threejs " }"#,
            #"{"type":"assistant","toolUseResult":{"type":"custom-title","note":"not a record"}}"#,
        ]
        try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: file)
        let whole = ClaudeTranscript.customTitle(in: file)
        #expect(whole.title == "threejs")

        // Only what Claude adds after the last look is read, and a half-written line waits.
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(#"{"type":"assistant","message":{"content":"more"}}"#.utf8 + [10]))
        #expect(ClaudeTranscript.customTitle(in: file, from: whole.end).title == nil)
        let half = #"{"type":"custom-title","customTitle":"later""#
        try handle.write(contentsOf: Data(half.utf8))
        let waiting = ClaudeTranscript.customTitle(in: file, from: whole.end)
        #expect(waiting.title == nil)
        try handle.write(contentsOf: Data("}\n".utf8))
        #expect(ClaudeTranscript.customTitle(in: file, from: waiting.end).title == "later")
        try handle.close()

        try Data(lines[0].utf8).write(to: file)
        #expect(ClaudeTranscript.customTitle(in: file).title == nil)
        #expect(ClaudeTranscript.customTitle(in: file.appending(path: "missing")).title == nil)
    }

    @Test("Remote Control turning on and off is read from Claude's transcript, after a given point")
    func remoteControl() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).jsonl")
        let on = #"{"type":"system","subtype":"bridge_status","content":"/remote-control is active","url":"u"}"#
        let off = #"{"type":"bridge-session","bridgeSessionId":"","lastSequenceNum":0}"#
        // A resumed run copies the last session even when it starts without Remote Control.
        let copied = #"{"type":"bridge-session","bridgeSessionId":"cse_1","lastSequenceNum":0}"#
        let said = #"{"type":"user","message":{"content":"\"bridge_status\" and \"bridgeSessionId\":\"\""}}"#
        try Data(([copied, on, said].joined(separator: "\n") + "\n").utf8).write(to: file)
        let first = ClaudeTranscript.remoteControl(in: file)
        #expect(first.isOn == true)

        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data((copied + "\n").utf8))
        #expect(ClaudeTranscript.remoteControl(in: file, from: first.end).isOn == nil, "a copied session isn't on")
        try handle.write(contentsOf: Data((off + "\n" + said + "\n").utf8))
        let second = ClaudeTranscript.remoteControl(in: file, from: first.end)
        #expect(second.isOn == false)
        try handle.write(contentsOf: Data((off + "\n" + on).utf8))
        #expect(ClaudeTranscript.remoteControl(in: file, from: second.end).isOn == false, "a half-written line waits")
        try handle.write(contentsOf: Data("\n".utf8))
        #expect(ClaudeTranscript.remoteControl(in: file, from: second.end).isOn == true, "the last change wins")
        try handle.write(contentsOf: Data((#"{"type":"custom-title","customTitle":"phone"}"# + "\n" + off + "\n").utf8))
        let both = ClaudeTranscript.changes(in: file, from: second.end)
        #expect(both.title == "phone" && both.remoteControl == false)
        #expect(ClaudeTranscript.changes(in: file, from: both.end) == (nil, nil, both.end))
        try handle.close()
        #expect(ClaudeTranscript.remoteControl(in: file.appending(path: "missing")).isOn == nil)
    }

    @Test("Claude's hooks file covers every status event")
    func claudeSettings() throws {
        let data = try Helper.claudeSettings(helper: "/x/crew")
        let hooks = try #require(
            (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["hooks"] as? [String: Any])
        #expect(Set(hooks.keys) == ["SessionStart", "UserPromptSubmit", "PostToolUse", "Notification", "Stop"])
        let allowed = (try JSONSerialization.jsonObject(with: data) as? [String: Any])
            .flatMap { $0["permissions"] as? [String: Any] }?["allow"] as? [String]
        #expect(allowed == [
                "Bash(crew sessions)", "Bash(crew projects)", "Bash(crew help)",
                "Bash(harmonic sessions)", "Bash(harmonic projects)", "Bash(harmonic help)",
            ], "only reading")
    }
}

@Suite("Launching agents")
struct LaunchTests {
    private let project = Samples.mealPlanner
    private var idea: Idea { project.ideas[0] }
    private let paths = AppPaths(root: URL(filePath: "/tmp/Harmonic Next"))

    @Test("Claude starts with our hooks, Remote Control and the task")
    func claude() {
        let command = AgentLauncher.command(
            for: idea, in: project, resume: false, options: LaunchOptions(), paths: paths)
        #expect(command.hasPrefix("claude --remote-control --settings '/tmp/Harmonic Next/hooks/claude-settings.json'"))
        #expect(!command.contains("·"), "an unnamed Remote Control session, so Claude doesn't save a name")
        let off = AgentLauncher.command(
            for: idea, in: project, resume: false, options: LaunchOptions(remoteControl: false), paths: paths)
        #expect(off.hasPrefix("claude --settings "))
        #expect(command.hasSuffix("'Make the hero say what the app does in one line.'"))
        #expect(!command.contains("dangerously"))
        #expect(command.contains("--append-system-prompt 'You are running in one session of ZombieCrew,"))
        #expect(command.contains("crew new"), "Claude learns the command that starts sessions")
    }

    @Test("Claude resumes its own session, or starts the task again if it never began")
    func claudeResume() {
        var idea = idea
        #expect(
            AgentLauncher.command(for: idea, in: project, resume: true, options: LaunchOptions(), paths: paths)
                .hasSuffix("'Make the hero say what the app does in one line.'"))
        idea.sessionID = "abc"
        #expect(
            AgentLauncher.command(for: idea, in: project, resume: true, options: LaunchOptions(), paths: paths)
                .hasSuffix("--resume 'abc'"))
    }

    @Test("DeepSeek starts with the task and resumes its last session")
    func deepseek() {
        var idea = idea
        idea.agent = .deepseek
        #expect(
            AgentLauncher.command(for: idea, in: project, resume: false, options: LaunchOptions(), paths: paths)
                == "deepseek 'Make the hero say what the app does in one line.'")
        #expect(
            AgentLauncher.command(for: idea, in: project, resume: true, options: LaunchOptions(), paths: paths)
                == "deepseek resume --last")
    }

    @Test("A session started without a task opens the agent with no prompt, and resumes like any other")
    func blank() {
        var idea = idea
        idea.task = ""
        let fresh = AgentLauncher.command(for: idea, in: project, resume: false, options: LaunchOptions(), paths: paths)
        #expect(
            fresh.hasSuffix(AgentLauncher.controlPrompt(appName: "ZombieCrew").shellQuoted),
            "nothing after the system prompt: no task")
        #expect(!AgentLauncher.startsTask(idea, resume: false))
        #expect(
            !AgentLauncher.command(for: idea, in: project, resume: true, options: LaunchOptions(), paths: paths)
                .contains("--resume"))
        idea.sessionID = "abc"
        #expect(
            AgentLauncher.command(for: idea, in: project, resume: true, options: LaunchOptions(), paths: paths)
                .hasSuffix("--resume 'abc'"))
        idea.agent = .codex
        #expect(
            AgentLauncher.command(for: idea, in: project, resume: false, options: LaunchOptions(), paths: paths)
                .hasSuffix("'"), "ends with the notify setting, not an empty task")
        idea.agent = .deepseek
        #expect(
            AgentLauncher.command(for: idea, in: project, resume: false, options: LaunchOptions(), paths: paths)
                == "deepseek")
    }

    @Test("Codex resumes its own thread; a blank session that never got a turn opens fresh")
    func codexResume() {
        var idea = idea
        idea.agent = .codex
        func command() -> String {
            AgentLauncher.command(for: idea, in: project, resume: true, options: LaunchOptions(), paths: paths)
        }
        #expect(command().hasSuffix("resume --last"), "ideas from before thread IDs were kept")
        idea.sessionID = "019a-thread"
        #expect(command().hasSuffix("resume '019a-thread'"))
        idea.sessionID = nil
        idea.task = ""
        #expect(!command().contains("resume"))
        // In a real folder, its last conversation there may be one from a terminal (D42).
        idea.task = "Try a dark header"
        idea.inPlace = true
        #expect(!command().contains("resume"))
    }

    @Test("Codex keeps the user's own notify command after ours")
    func codexNotify() {
        let toml = """
            model = "x"
            notify = [
                "/Applications/Some Tool.app/Contents/MacOS/tool",
                "turn-ended",
            ]
            """
        #expect(
            AgentLauncher.userNotifyCommand(in: toml) == [
                "/Applications/Some Tool.app/Contents/MacOS/tool", "turn-ended",
            ])
        #expect(AgentLauncher.userNotifyCommand(in: "model = \"x\"").isEmpty)
    }

    @Test("Agents run in the idea's folder with its id and the inbox in their environment")
    func environment() {
        let plan = AgentLauncher.plan(for: idea, in: project, resume: false, options: LaunchOptions(), paths: paths)
        #expect(plan.directory == idea.copyPath)
        #expect(plan.arguments.prefix(3) == ["-l", "-i", "-c"])
        #expect(plan.environment.contains("HARMONIC_IDEA_ID=\(idea.id.uuidString)"))
        #expect(plan.environment.contains("HARMONIC_INBOX=/tmp/Harmonic Next/inbox"))
        #expect(plan.environment.contains("HARMONIC_REQUESTS=/tmp/Harmonic Next/requests"))
        #expect(plan.environment.contains("HARMONIC_REPLIES=/tmp/Harmonic Next/replies"))
        #expect(!plan.environment.contains { $0.hasPrefix("CLAUDECODE=") })
    }
}
