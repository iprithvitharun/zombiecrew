import Foundation
import HarmonicCore
import Testing

@testable import AgentKit

@Suite("Whether a session needs you (D48, D51)")
struct TurnStateTests {
    private func permission(_ command: String, agent: String? = nil) -> [String: Any] {
        var payload: [String: Any] = ["tool_name": "Bash", "tool_input": ["command": command]]
        payload["agent_id"] = agent
        return payload
    }
    private func asks(_ command: String, agent: String? = nil) -> HookEvent.Kind {
        .asks(AgentRequest(permission: permission(command, agent: agent)))
    }
    private func ran(_ command: String, agent: String? = nil) -> HookEvent.Kind {
        .usedTool(id: AgentRequest.id(of: permission(command, agent: agent)), byItself: agent == nil)
    }
    private func ended(_ message: String) -> HookEvent.Kind { .done(asking: ClosingQuestion(in: message)) }

    @Test("A permission says what it's for, and a key answers it")
    func permission() {
        var turn = TurnState(.working)
        turn.handle(asks("npm test"))
        #expect(turn.status == .needsYou)
        #expect(turn.detail == .asks(AgentRequest(.run("npm test"), id: AgentRequest.id(of: permission("npm test")))))
        // Claude's own message, six seconds later, says less.
        turn.handle(.asks(AgentRequest(.message("Claude needs your permission"))))
        turn.typed(.type, into: .claude)
        #expect(turn.status == .needsYou, "half a reply answers nothing")
        turn.typed(.choose, into: .claude)
        #expect(turn.status == .working)
    }

    @Test("One question's end never hides another")
    func severalAtOnce() {
        var turn = TurnState(.working)
        turn.handle(asks("make"))
        turn.typed(.submit, into: .claude)
        turn.handle(asks("make install"))
        turn.handle(ran("make"))
        #expect(turn.status == .needsYou)
        turn.handle(asks("ls", agent: "a1"))
        turn.handle(ran("cat notes", agent: "a1"))
        turn.handle(ran("make install"))
        #expect(turn.status == .needsYou, "its agent's question is still open")
        turn.handle(ran("ls", agent: "a1"))
        #expect(turn.status == .working)
    }

    @Test("A question with choices ends when Claude says it's answered, not at the first key")
    func choices() {
        let payload: [String: Any] = [
            "tool_name": "AskUserQuestion", "tool_input": ["questions": [["question": "Tea or coffee?"], ["question": "Milk?"]]],
        ]
        var answered = payload
        answered["tool_input"] = [
            "questions": [["question": "Tea or coffee?"], ["question": "Milk?"]], "answers": ["Milk?": "Yes"],
        ]
        var turn = TurnState(.working)
        turn.handle(.asks(AgentRequest(permission: payload)))
        #expect(turn.detail == .asks(AgentRequest(.answer("Tea or coffee?"), id: AgentRequest.id(of: payload))))
        turn.typed(.choose, into: .claude)
        #expect(turn.status == .needsYou)
        turn.handle(.usedTool(id: AgentRequest.id(of: answered), byItself: true))
        #expect(turn.status == .working)
    }

    @Test("A question in plain text stays until it's answered")
    func plainText() {
        var turn = TurnState(.working)
        turn.handle(ended("Both are ready. Which one should I ship?"))
        #expect(turn.status == .needsYou)
        #expect(turn.question == "Which one should I ship?")
        turn.typed(.choose, into: .claude)
        turn.typed(.submit, into: .claude)
        turn.seen()
        turn.handle(.atPrompt)
        #expect(turn.status == .needsYou, "typing, looking, and Claude's reminder aren't answers")
        turn.handle(.working(byUser: true))
        #expect(turn.status == .working)
        turn.handle(ended("Shipped."))
        #expect(turn.status == .done)
        #expect(turn.detail == nil)
    }

    @Test("Claude's own news doesn't lose an open question")
    func ownNews() {
        var turn = TurnState(.working)
        turn.handle(ended("Which one should I ship?"))
        turn.handle(.working(byUser: false))
        #expect(turn.status == .working)
        turn.handle(ended("The background build finished."))
        #expect(turn.question == "Which one should I ship?")
        turn.handle(.working(byUser: true))
        turn.handle(ended("Shipped."))
        #expect(turn.status == .done)
    }

    @Test("Claude's own agents still going: a question shows, an offer waits")
    func agentsStillGoing() {
        var turn = TurnState(.working)
        turn.handle(.waitingForAgents(2, asking: ClosingQuestion(in: "Want me to commit it?")))
        #expect(turn.status == .working)
        #expect(turn.detail == .waitsForAgents(2))
        turn.handle(.waitingForAgents(2, asking: ClosingQuestion(in: "Which one should I ship?")))
        #expect(turn.status == .needsYou)
        turn.handle(.working(byUser: false))
        turn.handle(.waitingForAgents(1, asking: nil))
        turn.handle(.working(byUser: false))
        turn.handle(ended("Both agents are back."))
        #expect(turn.question == "Which one should I ship?")
    }

    @Test("What Claude's agents ask stays, whatever Claude does")
    func agentsAsk() {
        var turn = TurnState(.working)
        turn.handle(asks("ls", agent: "a1"))
        turn.handle(.waitingForAgents(2, asking: ClosingQuestion(in: "Which one should I ship?")))
        turn.handle(.working(byUser: false))
        #expect(turn.detail == .asks(AgentRequest(.run("ls"), id: AgentRequest.id(of: permission("ls", agent: "a1")))))
        turn.handle(.waitingForAgents(2, asking: ClosingQuestion(in: "Which one should I ship?")))
        turn.handle(ran("ls", agent: "a1"))
        #expect(turn.question == "Which one should I ship?")
        turn.handle(asks("make", agent: "a2"))
        #expect(turn.question == nil)
        turn.typed(.submit, into: .claude)
        #expect(turn.question == "Which one should I ship?", "back once the permission is answered")
        turn.handle(asks("make", agent: "a2"))
        turn.typed(.cancel, into: .claude)
        #expect(turn.question == "Which one should I ship?", "Esc says no")
    }

    @Test("A sentence typed into Codex's question doesn't answer it until Return")
    func codexQuestion() {
        var turn = TurnState(.working)
        turn.handle(.asks(AgentRequest(codex: "Question: Which colour?")))
        turn.typed(.type, into: .codex)
        #expect(turn.status == .needsYou)
        turn.typed(.submit, into: .codex)
        #expect(turn.status == .working)
    }

    @Test("An offer leaves it done, and says what it is")
    func offer() {
        var turn = TurnState(.working)
        turn.handle(ended("Fixed. Want me to commit it?"))
        #expect(turn.status == .done)
        #expect(turn.detail == .offers("Want me to commit it?"))
        turn.seen()
        #expect(turn.status == .idle)
        #expect(turn.detail == .offers("Want me to commit it?"), "it still stands")
    }

    @Test("A question can be put aside, and /clear or stopping drops everything")
    func dropped() {
        for event in [HookEvent.Kind.started(cleared: true), .interrupted] {
            var turn = TurnState(.working)
            turn.handle(ended("Which one?"))
            turn.handle(event)
            #expect(turn == TurnState())
        }
        var turn = TurnState(.working)
        turn.handle(ended("Which one?"))
        turn.dismissQuestion()
        #expect(turn == TurnState())
    }

    @Test("Codex: any key answers, Esc stops, and silence means it stopped")
    func codex() {
        var turn = TurnState(.working)
        turn.handle(.asks(AgentRequest(codex: "Approval requested: touch hello.txt")))
        #expect(turn.detail == .asks(AgentRequest(.run("touch hello.txt"))))
        turn.wentQuiet(.codex, beforeItsFirstTurn: false)
        #expect(turn.status == .needsYou, "it's quiet because it's waiting")
        turn.typed(.type, into: .codex)
        #expect(turn.status == .working)
        turn.wentQuiet(.codex, beforeItsFirstTurn: false)
        #expect(turn.status == .idle)
        turn.become(.working)
        turn.wentQuiet(.codex, beforeItsFirstTurn: true)
        #expect(turn.status == .needsYou, "a screen of its own before it starts")
        turn.handle(.asks(AgentRequest(codex: "Codex wants to edit notes.md")))
        turn.typed(.cancel, into: .codex)
        #expect(turn.status == .idle)
        turn.become(.working)
        turn.wentQuiet(.claude, beforeItsFirstTurn: false)
        #expect(turn.status == .working, "Claude says when it stops")
    }

    @Test(
        "What a permission is for",
        arguments: [
            (#"{"tool_name":"Bash","tool_input":{"command":"npm run  build"}}"#, AgentRequest.Want.run("npm run build")),
            (#"{"tool_name":"Bash","tool_input":{"command":"cd ~/site && npm test"}}"#, .run("npm test")),
            (
                #"{"tool_name":"Bash","tool_input":{"command":"cd ~/site; python3 - <<'P'\nprint(1)\nP","description":"Write the\n guide"}}"#,
                .perform("Write the guide")
            ),
            (#"{"tool_name":"Bash","tool_input":{"command":"cd ~/site; python3 - <<'P'\nprint(1)\nP"}}"#, .runLong(folder: "site")),
            (#"{"tool_name":"Bash","tool_input":{"command":"make && make install","description":" "}}"#, .runLong(folder: nil)),
            (#"{"tool_name":"Bash","tool_input":{}}"#, .use("Bash")),
            (#"{"tool_name":"Edit","tool_input":{"file_path":"/a/b/Table.tsx"}}"#, .edit("Table.tsx")),
            (#"{"tool_name":"WebFetch","tool_input":{"url":"https://example.com/a?b=c"}}"#, .visit("example.com")),
            (#"{"tool_name":"ExitPlanMode","tool_input":{"plan":"1. …"}}"#, .approvePlan),
            (#"{"tool_name":"mcp__claude-in-chrome__navigate","tool_input":{}}"#, .use("claude-in-chrome")),
            (#"{"tool_name":"Task"}"#, .use("Task")),
        ])
    func wants(payload: String, want: AgentRequest.Want) throws {
        let payload = try #require(JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any])
        #expect(AgentRequest(permission: payload).want == want)
    }
}
