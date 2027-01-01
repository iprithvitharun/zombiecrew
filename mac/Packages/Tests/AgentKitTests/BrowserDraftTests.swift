import Foundation
import Testing
import HarmonicCore

@testable import AgentKit

@Suite("A draft left in the browser (D67)")
struct BrowserDraftTests {
    private let paths = AppPaths(root: URL(filePath: "/tmp/zc app"))
    private let tool = "mcp__claude-in-chrome__javascript_tool"

    private func verdict(_ script: String, tool: String? = nil, sites: [String] = ["app.slack.com"]) throws -> RoundGuard.Verdict {
        let payload = try JSONSerialization.data(withJSONObject: ["tool_name": tool ?? self.tool, "tool_input": ["action": "javascript_exec", "text": script, "tabId": 7]])
        return RoundGuard.verdict(on: String(decoding: payload, as: UTF8.self), draftsOn: sites, paths: paths)
    }

    @Test("It's read from one plain call, with the text as JSON")
    func reading() {
        #expect(BrowserDraft(#"draft("Hi Ana,\nyes, \"Tuesday\" works")"#)?.text == "Hi Ana,\nyes, \"Tuesday\" works")
        #expect(BrowserDraft(" draft( \"Hi\" , \"Message to Ana\" ) ;\n").map { [$0.text, $0.box] } == ["Hi", "Message to Ana"])
        #expect(BrowserDraft(#"draft("ठीक है 👍🏽 \u2713")"#)?.text == "ठीक है 👍🏽 ✓")
    }

    @Test("Anything more than that one call isn't one", arguments: [
        #"draft("a"); send()"#, #"draft("a" + document.cookie)"#, #"draft(`a`)"#, "draft('a')", #"draft("a", "b", "c")"#, #"draft("a", box)"#, "draft()", #"draft("")"#, #"draft("  ")"#,
        #"draft("a")("b")"#, #"x = draft("a")"#, #"draft("a\")"#, "draft(\"a\nb\")", #"draft("a") // send"#, #"draft("\x41")"#,
    ])
    func more(_ script: String) throws {
        #expect(BrowserDraft(script) == nil)
        let verdict = try verdict(script)
        #expect(verdict.objection != nil && verdict.instead == nil)
    }

    @Test("The app's own script runs in its place, and only where the user allows it")
    func instead() throws {
        let answer = try #require(try verdict(#"draft("Hi \"Ana\"</script>\u2028 ${x}")"#).instead)
        let output = try #require((try JSONSerialization.jsonObject(with: Data(answer.utf8)) as? [String: Any])?["hookSpecificOutput"] as? [String: Any])
        #expect(output["hookEventName"] as? String == "PreToolUse" && output["permissionDecision"] as? String == "allow", "nobody is there to allow it")
        let input = try #require(output["updatedInput"] as? [String: Any])
        #expect(input["tabId"] as? Int == 7 && input["action"] as? String == "javascript_exec")
        let script = try #require(input["text"] as? String)
        #expect(script.contains(#"const sites = ["app.slack.com"], text = "Hi \"Ana\"</script>\u2028 ${x}", wanted = null;"#))
        #expect(!script.contains("click") && !script.contains("KeyboardEvent") && !script.contains("fetch") && !script.contains("submit"))
        // Not a job that may, not the browser, or not a draft.
        #expect(try verdict(#"draft("Hi")"#, sites: []).objection != nil)
        #expect(try verdict(#"draft("Hi")"#, tool: "mcp__other__javascript_tool").instead == nil)
        #expect(try verdict("document.title").objection != nil)
        #expect(try verdict("document.querySelector('button').click()").objection != nil)
    }
}
