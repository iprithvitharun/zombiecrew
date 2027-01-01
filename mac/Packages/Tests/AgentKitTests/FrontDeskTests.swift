import Foundation
import HarmonicCore
import Testing

@testable import AgentKit

@Suite("The front desk (D60)")
struct FrontDeskTests {
    private func parsed(_ words: String...) throws -> ControlCommand { try ControlCommand.parse(words) }

    @Test("Its commands are read as typed")
    func commands() throws {
        #expect(try parsed("waiting") == .waiting)
        #expect(try parsed("closed") == .closed)
        #expect(try parsed("read", "1a2b3c4d") == .read(session: "1a2b3c4d"))
        #expect(try parsed("wake", "Invoice check") == .wake(session: "Invoice check"))
        #expect(try parsed("sleep", "1a2b") == .sleep(session: "1a2b"))
        #expect(try parsed("close", "--unasked", "1a2b") == .close(session: "1a2b", unasked: true), "it chose that one itself")
        #expect(try parsed("reopen", "1a2b") == .reopen(session: "1a2b"))
        #expect(try parsed("tell", "1a2b", "yes, but", "wait") == .tell(session: "1a2b", message: "yes, but wait"))
        #expect(try parsed("hear", "1a2b") == .hear(session: "1a2b"))
        #expect(try parsed("hear-result", "x1") == .hearResult(id: "x1"))
        for wrong in [["waiting", "x"], ["read"], ["wake", ""], ["wake", "a", "b"], ["sleep"], ["close", "--unasked"], ["close", "a", "b"], ["tell"], ["tell", "1a2b"], ["tell", "1a2b", " \n"], ["hear"]] {
            #expect(throws: ControlError.self) { try ControlCommand.parse(wrong) }
        }
        #expect(throws: ControlError.self) { try parsed("tell", "1a2b", String(repeating: "x", count: 8001)) }
    }

    @Test("A message can't press keys, or be a command")
    func typeable() throws {
        // Ends the paste it's typed as, presses Return, then Control-C.
        let sly = "go on\u{1B}[201~\r/exit\r\u{03}\u{9B}A"
        #expect(try parsed("tell", "1a2b", sly) == .tell(session: "1a2b", message: "go on[201~/exitA"))
        #expect(try parsed("tell", "1a2b", "one\n\ttwo – ठीक है 👍🏽") == .tell(session: "1a2b", message: "one\n\ttwo – ठीक है 👍🏽"))
        for command in ["/clear", "!rm -rf x", "#note", "--resume"] {
            #expect(AgentLauncher.passedOn(command).hasPrefix("(From the user, through the front desk) "))
        }
    }

    private let project = Project(name: "Site", path: "/tmp/site", kind: .folder, hue: "blue")
    private let paths = AppPaths(root: URL(filePath: "/tmp/zc"))

    private func command(_ idea: Idea, resume: Bool = true, prompt: String? = nil) -> String {
        var options = LaunchOptions(helpers: 3)
        options.prompt = prompt
        return AgentLauncher.command(for: idea, in: project, resume: resume, options: options, paths: paths)
    }

    @Test("A sleeping session wakes with what it's told, in its own conversation")
    func wakesWithPrompt() {
        var idea = Idea(title: "a", task: "first task", agent: .claude, slug: "a", copyPath: "/tmp/site", sessionID: "abc")
        #expect(command(idea, prompt: "it's yes").hasSuffix(#"--resume 'abc' 'it'\''s yes'"#))
        #expect(command(idea).hasSuffix("--resume 'abc'"))
        // Its task was never sent, so that goes first. The app keeps the message.
        idea.sessionID = nil
        #expect(AgentLauncher.startsTask(idea, resume: true))
        #expect(command(idea, prompt: "yes").hasSuffix("'first task'"))
        // Nothing was ever said in it.
        idea.task = ""
        #expect(command(idea, prompt: "yes").hasSuffix("'yes'"))

        let codex = Idea(title: "a", task: "t", agent: .codex, slug: "a", copyPath: "/tmp/site", sessionID: "th")
        #expect(command(codex, prompt: "yes").hasSuffix("resume 'th' 'yes'"))
    }

    @Test("Only the front desk is told it can pass things on")
    func prompts() {
        var idea = Idea(title: "a", task: "", agent: .claude, slug: "a", copyPath: "/tmp/site")
        #expect(!command(idea).contains("crew tell"))
        #expect(command(idea).contains("crew wake SESSION"))
        idea.isFrontDesk = true
        let desk = command(idea)
        #expect(desk.contains("crew tell") && desk.contains("crew waiting"))
        #expect(!desk.contains("crew helper"), "it hands work out, but doesn't wait for it")
        #expect(desk.contains("crew approve") && desk.contains("crew job set") && desk.contains("crew remind"))
    }

    @Test("The end of a conversation is the user's last words and Claude's, not its agents' or its own news")
    func lastExchange() throws {
        let lines = [
            #"{"type":"user","message":{"role":"user","content":"Make the intro shorter"}}"#,
            #"{"type":"assistant","message":{"role":"assistant","content":[{"type":"tool_use","name":"Bash","input":{"command":"echo \"user\""}}]}}"#,
            #"{"type":"user","message":{"role":"user","content":[{"type":"tool_result","content":"ok"}]}}"#,
            #"{"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"Cut it to 8 seconds. Keep the logo?"}]}}"#,
            #"{"type":"assistant","isSidechain":true,"message":{"role":"assistant","content":[{"type":"text","text":"An agent's answer"}]}}"#,
            #"{"type":"user","isMeta":true,"message":{"role":"user","content":"Caveat"}}"#,
            #"{"type":"user","message":{"role":"user","content":"<task-notification>done</task-notification>"}}"#,
            #"{"type":"user","isCompactSummary":true,"message":{"role":"user","content":"This session is being continued"}}"#,
        ]
        let file = FileManager.default.temporaryDirectory.appending(path: "exchange-\(UUID()).jsonl")
        try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: file)
        let end = ClaudeTranscript.lastExchange(in: file)
        #expect(end.asked == "Make the intro shorter")
        #expect(end.said == "Cut it to 8 seconds. Keep the logo?")
        #expect(ClaudeTranscript.lastExchange(in: URL(filePath: "/nowhere")).said == nil)
    }

    @Test("Sessions saved before the front desk still open, and what waits for one is kept")
    func saved() throws {
        var idea = Idea(title: "a", task: "", agent: .claude, slug: "a", copyPath: "/tmp/site")
        var old = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(idea)) as? [String: Any])
        #expect(old["isFrontDesk"] == nil && old["messages"] == nil)
        old["somethingNewer"] = 1
        #expect(try JSONDecoder().decode(Idea.self, from: JSONSerialization.data(withJSONObject: old)).id == idea.id)
        idea.messages = ["yes"]
        idea.isFrontDesk = true
        let back = try JSONDecoder().decode(Idea.self, from: JSONEncoder().encode(idea))
        #expect(back.messages == ["yes"] && back.isFrontDesk == true)
    }
}
