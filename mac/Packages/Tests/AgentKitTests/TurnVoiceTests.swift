import Foundation
import HarmonicCore
import Testing

@testable import AgentKit

/// Each case is what Claude Code 2.1.358 really reports, in that order.
@Suite("Whose words a session acts on (D63)")
struct TurnVoiceTests {
    typealias Launcher = AgentLauncher
    private var turns = TurnVoice()
    private var now = Date(timeIntervalSince1970: 1_800_000_000)
    private let yes = Launcher.approved("Yes to 1", said: nil)
    private let task = Launcher.fromApp("Do a round")

    /// Hands it one hook event, read from a file as the app reads it, a second after the last.
    @discardableResult
    private mutating func hook(_ event: String, _ turn: String?, typed: Bool = false, _ fields: [String: Any] = [:]) throws -> TurnVoice.Change? {
        now += 1
        var payload = fields
        payload["prompt_id"] = turn
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).\(event).1.json")
        try JSONSerialization.data(withJSONObject: payload).write(to: file)
        return turns.hear(try #require(HookEvent.take(file)), isTyped: typed, at: now)
    }
    @discardableResult
    private mutating func says(_ text: String, _ turn: String?, typed: Bool = false) throws -> TurnVoice.Change? {
        try hook("prompt", turn, typed: typed, ["prompt": text])
    }
    @discardableResult
    private mutating func uses(_ turn: String?, agent: String? = nil, starts: [String: Any] = [:]) throws -> TurnVoice.Change? {
        var fields: [String: Any] = ["tool_name": "Bash", "tool_input": ["command": "ls"], "tool_response": starts]
        fields["agent_id"] = agent
        return try hook("tool", turn, fields)
    }
    @discardableResult
    private mutating func stops(_ turn: String?, running: [(id: String, type: String)] = []) throws -> TurnVoice.Change? {
        try hook("stop", turn, ["last_assistant_message": "Done.", "background_tasks": running.map { ["id": $0.id, "type": $0.type, "status": "running"] }])
    }
    /// Whether it goes on with something that was said as its turn ended.
    private mutating func readsOn() -> Bool { turns.readsOn(at: now) }
    private func news(_ id: String) -> String { "<task-notification>\n<task-id>\(id)</task-id>\n<summary><task-id>other</task-id></summary>\n</task-notification>" }

    @Test("A yes is over when its turn is")
    mutating func oneTurn() throws {
        #expect(try says(task, "A") == .asked && turns.voice == .app && turns.heardUserAt == .distantPast)
        #expect(try stops("A") == .ended(.app))
        #expect(try says(yes, "B") == .asked && turns.voice == .approval && turns.heardUserAt == now)
        #expect(try uses("B") == nil && turns.voice == .approval)
        #expect(try stops("B") == .ended(.approval) && turns.voice == .app && !turns.isInTurn)
        #expect(readsOn() == false)
        // Something it started before ends later. That's no new yes.
        #expect(try says(news("b1"), "C") == nil && turns.voice == .app && turns.isOnNews)
    }

    @Test("What's typed while it works counts once Claude has read it, after its next tool")
    mutating func typedMeanwhile() throws {
        try says(task, "A")
        #expect(try says("yes, post it", "A", typed: true) == nil && turns.voice == .app, "the tool that runs now was chosen before")
        #expect(turns.lastVoice == .user)
        let said = now
        #expect(try uses("A", agent: "a1") == nil && turns.voice == .app, "one of its agents, which hasn't read it")
        #expect(try uses("A") == .asked && turns.voice == .user && turns.askedAt == said && turns.heardUserAt == said)
        #expect(try stops("A") == .ended(.user) && turns.voice == .app)
    }

    @Test("Typed as it writes its last words, or stopped with Esc, it begins a turn that Claude doesn't mention")
    mutating func typedAtTheEnd() throws {
        for end in ["stop", "interrupt", "stop-failure"] {
            turns = TurnVoice()
            try says(yes, "A")
            #expect(try says("Wait, what's 2?", "A", typed: true) == nil && turns.voice == .approval)
            #expect(try hook(end, "A") == .ended(.approval) && turns.voice == .app, "\(end)")
            #expect(readsOn() == true && turns.voice == .user && turns.isInTurn)
            #expect(readsOn() == false, "once")
            #expect(try uses("B") == nil && turns.voice == .user)
            #expect(try stops("B") == .ended(.user))
        }
        // Typed in the same moment as it ended.
        try says("And this", "B", typed: true)
        #expect(turns.voice == .user && turns.isInTurn)
        try uses("C")
        #expect(try stops("C") == .ended(.user) && turns.voice == .app)
    }

    @Test("Read together, a yes doesn't count for what came with it")
    mutating func together() throws {
        try says(task, "A")
        try says(yes, "A")
        try says("from nowhere", "A")
        #expect(try uses("A") == .asked && turns.voice == .app)
    }

    @Test("News is about whoever's words it was working on when it started that")
    mutating func background() throws {
        try says(task, "A")
        try uses("A", starts: ["backgroundTaskId": "server"])
        try stops("A", running: [("server", "shell")])
        try says(yes, "B")
        try uses("B", starts: ["backgroundTaskId": "deploy"])
        try uses("B", starts: ["agentId": "a1"])
        #expect(try stops("B", running: [("server", "shell"), ("deploy", "shell"), ("a1", "subagent")]) == .ended(.approval))
        #expect(turns.voice(of: "a1") == .approval && turns.voice(of: nil) == .app, "what it started under the yes finishes that")
        try says(news("deploy"), "C")
        #expect(turns.voice == .approval && turns.isOnNews)
        #expect(try says(news("server"), "C") == nil && turns.voice == .approval, "in the middle of a turn it changes nothing")
        try stops("C")
        try says(news("server"), "D")
        #expect(turns.voice == .app)
        try stops("D")
        try says("<agent-message from=\"a1\">\n[Subagent hand-back]", "E")
        #expect(turns.voice == .approval)
        // It reports, or is finished: nothing is left of the yes.
        turns.lock()
        #expect(turns.voice == .app && turns.voice(of: "a1") == .app)
        try stops("E")
        try says(news("deploy"), "F")
        #expect(turns.voice == .app)
    }

    @Test("An agent from before the yes doesn't get to use it")
    mutating func agents() throws {
        try says(task, "A")
        try uses("A", starts: ["agentId": "old"])
        try stops("A", running: [("old", "subagent")])
        try says(yes, "B")
        // Its tools name the turn Claude is in now, not the one it's from.
        #expect(turns.voice(of: "old") == .app && turns.voice(of: nil) == .approval)
        #expect(turns.voice(of: "stranger") == .app, "this can be an agent of that one")
        try uses("B", agent: "old", starts: ["agentId": "old's own"])
        #expect(turns.voice(of: "old's own") == .app)
        try stops("B")
        try says(yes, "C")
        #expect(turns.voice(of: "one Claude waits for") == .approval)
    }

    @Test("After a usage limit it goes on with the same words")
    mutating func limits() throws {
        try says(yes, "A")
        #expect(try hook("stop-failure", "A", ["error": "rate_limit"]) == nil && turns.voice == .app)
        try hook("notification", "A", ["notification_type": "quota_auto_resume_fired"])
        #expect(turns.voice == .approval)
        try says("Your claude.ai usage limit has reset. Continue the task.", "B")
        #expect(turns.voice == .approval && !turns.isOnNews)
        try stops("B")
        try says("Your claude.ai usage limit has reset. Continue the task.", "C")
        #expect(turns.voice == .app, "with nothing stopped, that's nobody's word")
        try stops("C")
        // Asked again meanwhile, or told the user that it stopped: the old yes is gone.
        try says(yes, "D")
        try hook("stop-failure", "D", ["error": "rate_limit"])
        turns.lock()
        try says("Your claude.ai usage limit has reset. Continue the task.", "E")
        #expect(turns.voice == .app)
    }

    @Test("An older Claude, which names no turns, and one that's stopped without a word")
    mutating func older() throws {
        #expect(try says("Hi", nil, typed: true) == .asked && turns.voice == .user)
        #expect(try says(news("b1"), nil) == nil && turns.voice == .user)
        #expect(try hook("notification", nil, ["notification_type": "idle_prompt"]) == nil && turns.isInTurn, "that's about the turn before")
        now += 60
        #expect(try hook("notification", nil, ["notification_type": "idle_prompt"]) == .ended(.user) && turns.voice == .app)
        try says(news("b1"), nil)
        #expect(turns.voice == .app && turns.isInTurn)
        try hook("session", nil, ["source": "clear"])
        #expect(!turns.isInTurn)
    }
}
