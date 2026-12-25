import Foundation
import HarmonicCore
import Testing

@testable import AgentKit

@Suite("Sharing the computer")
struct ComputerUseTests {
    private let refusal =
        #"{"hook_event_name":"PostToolUse","tool_name":"mcp__computer-use__request_access","tool_response":[{"type":"text","text":"Computer use is in use by another Claude session (1a2b3c4d…). Wait for that session to finish or run /exit there."}]}"#

    /// Runs the app's hook with a tool's result, answering its first request with `answer`.
    private func runHook(_ payload: String, answer: ComputerUse.Answer? = nil) async throws -> (
        output: String, request: ControlRequest?
    ) {
        let paths = AppPaths(root: FileManager.default.temporaryDirectory.appending(path: "harmonic-tests-\(UUID())"))
        try Helper.install(paths: paths)
        let input = paths.root.appending(path: "payload.json")
        try payload.write(to: input, atomically: true, encoding: .utf8)
        async let output = Shell.run(
            "/usr/bin/env",
            [
                "HARMONIC_IDEA_ID=\(UUID().uuidString)", "HARMONIC_REQUESTS=\(paths.requests.path)",
                "HARMONIC_REPLIES=\(paths.replies.path)", "/bin/bash", "-c",
                #""$1" computer PostToolUse < "$2""#, "hook", paths.helper.path, input.path,
            ])
        var request: ControlRequest?
        if let answer {
            for _ in 0..<200 where request == nil {
                let files = try FileManager.default.contentsOfDirectory(at: paths.requests, includingPropertiesForKeys: nil)
                request = files.first { !$0.lastPathComponent.hasPrefix(".") }.flatMap(ControlRequest.take)
                try await Task.sleep(for: .milliseconds(25))
            }
            request?.reply(answer.reply(to: "PostToolUse"), in: paths.replies)
        }
        let text = try await output
        if answer == nil {
            #expect(try FileManager.default.contentsOfDirectory(atPath: paths.requests.path).isEmpty, "asked nothing")
        }
        return (text, request)
    }

    @Test("A refused session asks the app for the computer, and Claude reads the answer")
    func refused() async throws {
        let before = Date.now
        let (output, request) = try await runHook(refusal, answer: .tell("“Fix the \"header\"” let go. Try again."))
        guard case .freeComputer(let asked) = try ControlCommand.parse(try #require(request).arguments) else {
            Issue.record("not a request for the computer")
            return
        }
        #expect(asked.holder == "1a2b3c4d" && asked.event == "PostToolUse")
        #expect(abs(asked.refusedAt.timeIntervalSince(before)) < 5)
        let json = try #require(JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: [String: String]])
        #expect(
            json["hookSpecificOutput"] == [
                "hookEventName": "PostToolUse", "additionalContext": "“Fix the \"header\"” let go. Try again.",
            ])
    }

    @Test("The refusal is found however the result is written, and when it comes as an error")
    func otherForms() async throws {
        for payload in [
            #"{"tool_response": [{"type": "text", "text": "Computer use is in use by another Claude session (1a2b3c4d…). Wait."}]}"#,
            #"{"tool_name":"x","error":"Computer use is in use by another Claude session (1a2b3c4d…). Wait."}"#,
        ] {
            #expect(try await runHook(payload, answer: .tell("ok")).request?.arguments[2] == "1a2b3c4d")
        }
    }

    @Test("Other results are left alone: a large screenshot, or a screen that shows the same words")
    func otherResults() async throws {
        let screenshot =
            #"{"tool_response":[{"type":"image","source":{"data":""# + String(repeating: "iVBORw0KGgo", count: 500_000) + #""}}]}"#
        let words =
            #"{"tool_response":[{"type":"text","text":"[{\"title\":\"Computer use is in use by another Claude session (1a2b3c4d…)\"}]"}]}"#
        let typed =
            #"{"tool_input":{"text":"Computer use is in use by another Claude session (1a2b3c4d…)"},"tool_response":[{"type":"text","text":"Typed."}]}"#
        for payload in [screenshot, words, typed, "{}", ""] {
            #expect(try await runHook(payload).output.isEmpty)
        }
    }

    @Test("Only the hook's own words make a request")
    func parsing() {
        for words in [
            [], ["PostToolUse"], ["Stop", "1a2b3c4d", "1"], ["PostToolUse", "1a2b", "1"], ["PostToolUse", "../../etc", "1"],
            ["PostToolUse", "1a2b3c4d", "soon"],
        ] {
            #expect(throws: ControlError.self) { try ControlCommand.parse(["computer"] + words) }
        }
    }

    @Test("The app knows until when a session can wake itself")
    func schedule() throws {
        func hear(_ event: String, _ payload: String) throws -> HookEvent.Schedule? {
            let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).\(event).1.json")
            try payload.write(to: file, atomically: true, encoding: .utf8)
            return try #require(HookEvent.take(file)).schedule
        }
        let once = #"{"id":"a","schedule":"5 9 25 12 *","recurring":false,"next_fire_at":1798169700000}"#
        let daily = #"{"id":"b","schedule":"17 23 * * *","recurring":true,"next_fire_at":1798222620000}"#
        let loop = #"{"id":"c","recurring":false,"loop":true,"next_fire_at":1798169820000}"#
        let time = Date(timeIntervalSince1970: 1_798_169_700)
        #expect(try hear("stop", "{\"session_crons\":[\(once)]}") == .all(until: time))
        #expect(try hear("stop", "{\"session_crons\":[]}") == .all(until: nil))
        #expect(try hear("stop", "{\"session_crons\":[\(loop)]}") == .all(until: nil), "a loop doesn't come back with its conversation")
        guard case .all(let until?) = try hear("stop", "{\"session_crons\":[\(once),\(daily)]}") else {
            Issue.record("a repeating wake-up has an end")
            return
        }
        #expect(abs(until.timeIntervalSinceNow - 30 * 24 * 3600) < 60, "Claude ends it after 30 days")
        #expect(
            try hear("tool", #"{"tool_name":"CronCreate","tool_response":{"id":"a","recurring":false,"nextFireAt":1798169700000}}"#)
                == .adds(until: time))
        #expect(try hear("tool", #"{"tool_name":"Bash","tool_response":{}}"#) == nil)
    }

    @Test("The app knows what a session leaves running, and when a limit has paused it")
    func leftRunning() throws {
        func stop(_ payload: String) throws -> HookEvent? {
            let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).stop.1.json")
            try payload.write(to: file, atomically: true, encoding: .utf8)
            return HookEvent.take(file)
        }
        let busy = try stop(
            #"{"background_tasks":[{"type":"shell","status":"running"},{"type":"shell","status":"completed"}],"session_crons":[{"id":"a"}]}"#)
        #expect(busy?.leftRunning == 2)
        #expect(try stop(#"{"background_tasks":[],"session_crons":[]}"#)?.leftRunning == 0)

        var turn = TurnState(.working)
        turn.handle(.limited(message: nil))
        #expect(turn.isPausedByLimit)
        turn.handle(.working(byUser: false))
        #expect(!turn.isPausedByLimit)
    }
}
