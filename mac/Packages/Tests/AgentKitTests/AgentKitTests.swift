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
        for (payload, kind) in [
            (#"{"message":"Claude needs your permission","notification_type":"permission_prompt"}"#,
                HookEvent.Kind.asks(AgentRequest(.message("Claude needs your permission")))),
            (#"{"message":"Claude is waiting for your input","notification_type":"idle_prompt"}"#, .atPrompt),
        ] {
            let script = "echo \(payload.shellQuoted) | \(paths.helper.path.shellQuoted) hook notification"
            _ = try await Shell.run(
                "/usr/bin/env",
                ["HARMONIC_INBOX=\(paths.inbox.path)", "HARMONIC_IDEA_ID=\(idea.uuidString)", "/bin/sh", "-c", script])

            let files = try FileManager.default.contentsOfDirectory(at: paths.inbox, includingPropertiesForKeys: nil)
            #expect(files.count == 1)
            let event = try #require(files.first.flatMap(HookEvent.take))
            #expect(event == HookEvent(ideaID: idea, kind: kind))
            #expect(try FileManager.default.contentsOfDirectory(atPath: paths.inbox.path).isEmpty)
        }
    }

    @Test("Old conversations can still call `crew show`, which now says what to do instead")
    func show() async throws {
        let paths = try temporaryPaths()
        let answer = try await Shell.run(
            "/usr/bin/env",
            [
                "HARMONIC_INBOX=\(paths.inbox.path)", "HARMONIC_IDEA_ID=\(UUID().uuidString)", paths.helper.path, "show",
                "out/final.mp4",
            ])
        #expect(answer.contains("full path"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: paths.inbox.path).isEmpty)
    }

    /// The kind of event one hook payload becomes.
    private func kind(_ event: String, _ payload: String) throws -> HookEvent.Kind? {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "\(UUID().uuidString).\(event).1.json")
        try Data(payload.utf8).write(to: file)
        return HookEvent.take(file)?.kind
    }

    @Test("Only a question turns a session orange; Claude's reminders and news don't (D48)")
    func notifications() throws {
        func notified(_ type: String) throws -> HookEvent.Kind? {
            try kind("notification", #"{"message":"m","notification_type":"\#(type)"}"#)
        }
        for type in ["permission_prompt", "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input", "quota_auto_resume_stale"] {
            #expect(try notified(type) == .asks(AgentRequest(.message("m"))), "\(type)")
        }
        for type in ["auth_success", "elicitation_complete", "agent_completed", "plugin_notification", "something_new"] {
            #expect(try notified(type) == nil, "\(type)")
        }
        #expect(try notified("idle_prompt") == .atPrompt)
        #expect(try notified("quota_auto_resume_fired") == .working(byUser: false))
        // Claude Code from before notifications had types.
        #expect(try kind("notification", #"{"message":"Claude is waiting for your input"}"#) == .atPrompt)
        #expect(try kind("notification", #"{"message":"Claude needs your permission"}"#)
            == .asks(AgentRequest(.message("Claude needs your permission"))))
    }

    @Test("Every way a turn can end")
    func endings() throws {
        #expect(try kind("stop", #"{"background_tasks":[]}"#) == .done(asking: nil))
        #expect(try kind("stop", "{}") == .done(asking: nil))
        // A dev server isn't work in progress; an agent Claude is waiting for is.
        #expect(try kind("stop", #"{"background_tasks":[{"type":"shell","status":"running"}]}"#) == .done(asking: nil))
        // Only a helper's command counts: it ends with the helper's answer (D57).
        let helper = #"{"background_tasks":[{"type":"shell","status":"running","command":"cd /x && crew helper \"Read it\""}]}"#
        #expect(try kind("stop", helper) == .waitingForAgents(1, asking: nil))
        #expect(
            try kind("stop", #"{"background_tasks":[{"type":"shell","status":"running","command":"npm run crew"}]}"#)
                == .done(asking: nil))
        // Teammates stay on with nothing to do.
        #expect(try kind("stop", #"{"background_tasks":[{"type":"teammate","status":"running"}]}"#) == .done(asking: nil))
        #expect(
            try kind("stop", #"{"last_assistant_message":"Both are built. Which one should I ship?"}"#)
                == .done(asking: ClosingQuestion(in: "Which one should I ship?")))
        // Stopping a turn also ends its tool, which isn't Claude going on.
        #expect(try kind("tool", #"{"tool_name":"Bash","is_interrupt":true}"#) == nil)
        #expect(
            try kind(
                "stop",
                #"{"background_tasks":[{"type":"subagent","status":"running"},{"type":"workflow","status":"running"},{"type":"subagent","status":"completed"}]}"#
            ) == .waitingForAgents(2, asking: nil))
        #expect(try kind("interrupt", #"{"source":"user","reason":"stop"}"#) == .interrupted)
        #expect(
            try kind(
                "stop-failure",
                #"{"error":"rate_limit","last_assistant_message":"You've hit your 5-hour limit · resets 7pm (Asia/Calcutta) · out of usage credits"}"#
            ) == .limited(message: "5-hour limit, resets 7pm"))
        #expect(
            try kind("stop-failure", #"{"error":"authentication_failed","last_assistant_message":"Please run /login"}"#)
                == .errored(message: "Please run /login"))
    }

    @Test(
        "A limit message is cut to what fits",
        arguments: [
            ("You've hit your weekly limit · resets Dec 27 at 9am (Asia/Calcutta)", "weekly limit, resets Dec 27 at 9am"),
            ("You've hit your session limit", "session limit"),
            ("API Error: Rate limit reached", "API Error: Rate limit reached"),
        ])
    func limits(message: String, expected: String) {
        #expect(HookEvent.shortLimit(message) == expected)
    }

    @Test("The helper does nothing outside an idea's terminal")
    func outsideIdea() async throws {
        let paths = try temporaryPaths()
        _ = try await Shell.run(paths.helper.path, ["show", "x.png"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: paths.inbox.path).isEmpty)
    }

    @Test("Codex's turn-complete notification means done; other files are ignored")
    func codex() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let idea = UUID()
        let file = folder.appending(path: "\(idea.uuidString).codex.1.json")
        try Data(#"{"type":"agent-turn-complete"}"#.utf8).write(to: file)
        #expect(HookEvent.take(file) == HookEvent(ideaID: idea, kind: .done(asking: nil)))

        let named = folder.appending(path: "\(idea.uuidString).codex.2.json")
        try Data(#"{"type":"agent-turn-complete","input-messages":["Make a packing list"]}"#.utf8).write(to: named)
        #expect(HookEvent.take(named) == HookEvent(ideaID: idea, kind: .done(asking: nil), prompt: "Make a packing list"))

        let threaded = folder.appending(path: "\(idea.uuidString).codex.3.json")
        try Data(#"{"type":"agent-turn-complete","thread-id":"019a-thread"}"#.utf8).write(to: threaded)
        #expect(HookEvent.take(threaded) == HookEvent(ideaID: idea, kind: .done(asking: nil), sessionID: "019a-thread"))

        // The turn Codex names a task in ends while the real one is still working.
        let naming = folder.appending(path: "\(idea.uuidString).codex.4.json")
        try Data(
            #"{"type":"agent-turn-complete","thread-id":"other","input-messages":["Generate a concise, single-line task title"],"last-assistant-message":"{\"title\":\"Pack for the trip\"}"}"#
                .utf8
        ).write(to: naming)
        #expect(HookEvent.take(naming) == HookEvent(ideaID: idea, kind: .named("Pack for the trip")), "a name, and nothing else")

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
            HookEvent.take(file) == HookEvent(ideaID: idea, kind: .working(byUser: true), prompt: "Fix the header", sessionID: "s"))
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
        #expect(HookEvent.take(new) == HookEvent(ideaID: idea, kind: .started(cleared: false), transcriptPath: "/t/a.jsonl"))
        let cleared = folder.appending(path: "\(idea.uuidString).session.2.json")
        try Data(#"{"session_id":"b","source":"clear"}"#.utf8).write(to: cleared)
        #expect(HookEvent.take(cleared)?.kind == .started(cleared: true))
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
        #expect(HookEvent.take(file) == HookEvent(ideaID: idea, kind: .working(byUser: true), transcriptPath: "/t/s.jsonl"))
        #expect(HookEvent.slashCommand("/model") == "model")
        #expect(HookEvent.slashCommand("  /plugin:review-pr 12") == "plugin:review-pr")
        #expect(HookEvent.slashCommand("/Users/me/notes.md what's in here?") == nil)
        #expect(HookEvent.slashCommand("Fix /etc/hosts") == nil)
        #expect(HookEvent.slashCommand("/") == nil)
    }

    @Test("A /rename is read from the end of Claude's transcript, ignoring look-alikes in messages")
    func rename() throws {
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
        let whole = ClaudeTranscript.name(in: file)
        #expect(whole.name == SessionName("threejs", isUsers: true))

        // Only what Claude adds after the last look is read, and a half-written line waits.
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(#"{"type":"assistant","message":{"content":"more"}}"#.utf8 + [10]))
        #expect(ClaudeTranscript.name(in: file, from: whole.end).name == nil)
        let half = #"{"type":"custom-title","customTitle":"later""#
        try handle.write(contentsOf: Data(half.utf8))
        let waiting = ClaudeTranscript.name(in: file, from: whole.end)
        #expect(waiting.name == nil)
        try handle.write(contentsOf: Data("}\n".utf8))
        #expect(ClaudeTranscript.name(in: file, from: waiting.end).name?.text == "later")
        try handle.close()

        try Data(lines[0].utf8).write(to: file)
        #expect(ClaudeTranscript.name(in: file).name == nil)
        #expect(ClaudeTranscript.name(in: file.appending(path: "missing")).name == nil)
    }

    @Test("Claude's own title names a session, until the user does")
    func aiTitle() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).jsonl")
        try Data((#"{"type":"ai-title","aiTitle":"Meal planner footer","sessionId":"s"}"# + "\n").utf8).write(to: file)
        #expect(ClaudeTranscript.name(in: file).name == SessionName("Meal planner footer"))
        // Claude writes both again and again, in either order.
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data((#"{"type":"custom-title","customTitle":"footer"}"# + "\n").utf8))
        try handle.write(contentsOf: Data((#"{"type":"ai-title","aiTitle":"Meal planner footer"}"# + "\n").utf8))
        try handle.close()
        #expect(ClaudeTranscript.changes(in: file).name == SessionName("footer", isUsers: true))
        #expect(ClaudeTranscript.changes(in: file).compactions == 0)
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
        #expect(both.name?.text == "phone" && both.remoteControl == false)
        let none = ClaudeTranscript.changes(in: file, from: both.end)
        #expect(none.name == nil && none.remoteControl == nil && none.compactions == 0 && none.end == both.end)
        try handle.close()
        #expect(ClaudeTranscript.remoteControl(in: file.appending(path: "missing")).isOn == nil)
    }

    @Test("Claude's hooks file covers every status event")
    func claudeSettings() throws {
        let data = try Helper.claudeSettings(helper: "/x/crew")
        let hooks = try #require(
            (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["hooks"] as? [String: Any])
        let everyVersion: Set = ["SessionStart", "UserPromptSubmit", "PostToolUse", "Notification", "Stop"]
        #expect(Set(hooks.keys) == everyVersion.union(["StopFailure", "Interrupt", "PermissionRequest", "PostToolUseFailure"]))
        let older = try JSONSerialization.jsonObject(
            with: Helper.claudeSettings(helper: "/x/crew", reportsEveryEnding: false, holdSpaceToTalk: false))
        #expect(Set(((older as? [String: Any])?["hooks"] as? [String: Any] ?? [:]).keys) == everyVersion)
        #expect((older as? [String: Any])?["voice"] == nil)
        let allowed = (try JSONSerialization.jsonObject(with: data) as? [String: Any])
            .flatMap { $0["permissions"] as? [String: Any] }?["allow"] as? [String]
        #expect(allowed == [
                "Bash(crew sessions)", "Bash(crew projects)", "Bash(crew help)", "Bash(crew waiting)", "Bash(crew closed)", "Bash(crew jobs)",
                "Bash(harmonic sessions)", "Bash(harmonic projects)", "Bash(harmonic help)",
            ], "only reading")
    }
}

@Suite("Claude Code versions")
struct ClaudeVersionTests {
    @Test(
        "Hooks an older Claude would warn about wait for one that knows them",
        arguments: [
            ("2.1.358 (Claude Code)", true), ("2.1.335", true), ("2.2.0", true), ("3.0.1", true),
            ("2.1.334 (Claude Code)", false), ("1.9.999", false), ("", false), (nil, false),
        ] as [(String?, Bool)])
    func endings(version: String?, knows: Bool) {
        #expect(Helper.reportsEveryEnding(version) == knows)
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

    @Test("Claude may start helpers by itself only when they're allowed, and a helper never (D57)")
    func helpers() {
        var idea = idea
        func command(_ helpers: Int) -> String {
            AgentLauncher.command(
                for: idea, in: project, resume: false, options: LaunchOptions(helpers: helpers), paths: paths)
        }
        #expect(command(3).contains("crew helper \"TASK\"") && command(3).contains("At most 3 can work at once"))
        #expect(!command(0).contains("crew helper"))
        idea.helperOf = UUID()
        #expect(!command(3).contains("crew helper"))
        let task = AgentLauncher.helperTask("Read the logs", from: "Fix the build", in: .shared)
        #expect(task.hasPrefix("Read the logs\n\n(You are a helper: another session, “Fix the build”"))
        #expect(task.contains("don't change files in it"))
        #expect(AgentLauncher.withoutHelperRules(task) == "Read the logs")
        #expect(AgentLauncher.withoutHelperRules("Fix it\n\n(soon)") == "Fix it\n\n(soon)")
        #expect(!AgentLauncher.helperTask("x", from: "y", in: .branch).contains("don't change files"))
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
            fresh.hasSuffix(AgentLauncher.controlPrompt(for: idea, options: LaunchOptions()).shellQuoted),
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
