import Foundation
import HarmonicCore
import Testing

@testable import AgentKit

@Suite("The crew command")
struct ControlTests {
    private func paths() throws -> AppPaths {
        let paths = AppPaths(root: FileManager.default.temporaryDirectory.appending(path: "harmonic-tests-\(UUID())"))
        try Helper.install(paths: paths)
        return paths
    }

    private func environment(_ paths: AppPaths, idea: UUID) -> [String] {
        [
            "HARMONIC_IDEA_ID=\(idea.uuidString)", "HARMONIC_REQUESTS=\(paths.requests.path)",
            "HARMONIC_REPLIES=\(paths.replies.path)",
        ]
    }

    /// Waits for the helper's request to land, the way the app's folder watcher would.
    private func nextRequest(in paths: AppPaths) async throws -> ControlRequest {
        for _ in 0..<200 {
            let files = try FileManager.default.contentsOfDirectory(at: paths.requests, includingPropertiesForKeys: nil)
            if let file = files.first(where: { !$0.lastPathComponent.hasPrefix(".") }),
                let request = ControlRequest.take(file)
            {
                return request
            }
            try await Task.sleep(for: .milliseconds(25))
        }
        throw ControlError("no request")
    }

    @Test("`crew new` leaves a request with every argument intact, then prints the app's reply")
    func roundTrip() async throws {
        let paths = try paths()
        let idea = UUID()
        async let output = Shell.run(
            "/usr/bin/env",
            environment(paths, idea: idea) + [
                paths.helper.path, "new", "--agent", "codex", "Fix the header's link", "", "and \"quotes\"\nnewline",
            ],
            in: URL(filePath: "/tmp"))
        let request = try await nextRequest(in: paths)
        #expect(request.callerID == idea)
        #expect(request.directory.hasSuffix("/tmp"))
        #expect(request.arguments == ["new", "--agent", "codex", "Fix the header's link", "", "and \"quotes\"\nnewline"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: paths.requests.path).isEmpty, "taken")

        request.reply("Started 1a2b3c4d “Fix it”.", in: paths.replies)
        #expect(try await output == "Started 1a2b3c4d “Fix it”.")
        #expect(try FileManager.default.contentsOfDirectory(atPath: paths.replies.path).isEmpty, "the helper cleans up")
    }

    @Test("A failed command prints the app's message and exits with an error")
    func failure() async throws {
        let paths = try paths()
        let output = Task {
            try await Shell.run("/usr/bin/env", environment(paths, idea: UUID()) + [paths.helper.path, "pin", "nope"])
        }
        let request = try await nextRequest(in: paths)
        request.reply("No session matches “nope”.", failed: true, in: paths.replies)
        let failure = await output.result
        guard case .failure(let error as Shell.Failure) = failure else {
            Issue.record("expected the command to fail")
            return
        }
        #expect(error.status == 1)
        #expect(error.output == "No session matches “nope”.")
    }

    @Test("Outside a session, the command says so instead of waiting")
    func outsideSession() async throws {
        let paths = try paths()
        await #expect(throws: Shell.Failure.self) { try await Shell.run(paths.helper.path, ["sessions"]) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: paths.requests.path).isEmpty)
        #expect(try await Shell.run(paths.helper.path, ["help"]).contains("crew new [options] [TASK]"))
    }

    @Test("Anything in the requests folder that isn't a whole request is removed and ignored")
    func junk() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "harmonic-tests-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let idea = UUID().uuidString
        let names = [
            "\(idea).short.request",  // reply ID too short
            "\(idea).12345678-9.json",  // wrong kind
            "not-a-uuid.12345678-9.request",
            "\(idea).1234_5678!.request",  // unsafe reply ID
            "\(idea).12345678-9.request",  // no closing NUL
        ]
        for name in names { try Data("/tmp\0sessions".utf8).write(to: folder.appending(path: name)) }
        let hidden = folder.appending(path: ".12345678-11")
        try Data("/tmp\0".utf8).write(to: hidden)

        for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            #expect(ControlRequest.take(file) == nil, "\(file.lastPathComponent)")
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == [".12345678-11"], "half-written stays")
    }

    @Test("A pipe or a link in the folder is skipped at once, never waited on")
    func pipesAndLinks() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "harmonic-tests-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let pipe = folder.appending(path: "\(UUID().uuidString).12345678-1.request")
        #expect(mkfifo(pipe.path, 0o600) == 0)
        let target = folder.appending(path: "target")
        try Data("/tmp\0sessions\0".utf8).write(to: target)
        let link = folder.appending(path: "\(UUID().uuidString).12345678-2.request")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)

        let started = Date.now
        #expect(ControlRequest.take(pipe) == nil)
        #expect(ControlRequest.take(link) == nil)
        #expect(Date.now.timeIntervalSince(started) < 1)
    }

    @Test("A request that's too long or has too many words gets a reply saying so")
    func tooLong() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "harmonic-tests-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let idea = UUID()
        let big = folder.appending(path: "\(idea.uuidString).12345678-1.request")
        try Data(repeating: 65, count: ControlRequest.maxBytes + 1).write(to: big)
        let wordy = folder.appending(path: "\(idea.uuidString).12345678-2.request")
        let words = ["/tmp", "new"] + Array(repeating: "word", count: ControlRequest.maxArguments)
        try Data(words.map { $0 + "\0" }.joined().utf8).write(to: wordy)

        let tooBig = try #require(ControlRequest.take(big))
        #expect(tooBig.callerID == idea && tooBig.problem?.contains("too long") == true)
        // What a tool is about to do comes with the whole file it writes.
        let payload = String(repeating: "x", count: ControlRequest.maxBytes * 2)
        try Data("/tmp\0guard\0\(payload)\0".utf8).write(to: big)
        #expect(ControlRequest.take(big)?.arguments == ["guard", payload])
        let tooMany = try #require(ControlRequest.take(wordy))
        #expect(tooMany.problem?.contains("words") == true && tooMany.arguments.isEmpty)
    }

    @Test("The helper refuses an over-long command itself, without waiting for the app")
    func helperLimits() async throws {
        let paths = try paths()
        let many = Array(repeating: "word", count: ControlRequest.maxArguments)
        let environment = environment(paths, idea: UUID())
        for arguments in [["new"] + many, ["new", String(repeating: "x", count: ControlRequest.maxBytes)]] {
            let started = Date.now
            let result = await Task { try await Shell.run("/usr/bin/env", environment + [paths.helper.path] + arguments) }
                .result
            guard case .failure(let error as Shell.Failure) = result else {
                Issue.record("expected a refusal")
                continue
            }
            #expect(error.status == 2)
            #expect(Date.now.timeIntervalSince(started) < 2)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: paths.requests.path).isEmpty)
    }

    @Test("new: options, a task in several words, and the defaults")
    func parseNew() throws {
        #expect(try ControlCommand.parse(["new"]) == .new(.init()))
        #expect(
            try ControlCommand.parse(["new", "Try", "a", "dark", "header"]) == .new(.init(task: "Try a dark header")))
        #expect(
            try ControlCommand.parse([
                "new", "--project", "meal planner", "-a", "Codex", "--no-remote-control", "Fix", "it",
            ]) == .new(.init(task: "Fix it", project: .named("meal planner"), agent: .codex, remoteControl: false)))
        #expect(
            try ControlCommand.parse(["new", "--quick", "--remote-control", "--", "--not-an-option"])
                == .new(.init(task: "--not-an-option", project: .none, remoteControl: true)))
        #expect(try ControlCommand.parse(["new", "--copy", "Try it"]) == .new(.init(task: "Try it", copy: true)))
        #expect(throws: ControlError.self) { try ControlCommand.parse(["new", "--project"]) }
        #expect(throws: ControlError.self) { try ControlCommand.parse(["new", "--agent", "gpt"]) }
        #expect(throws: ControlError.self) { try ControlCommand.parse(["new", "--force", "x"]) }
        #expect(throws: ControlError.self) {
            try ControlCommand.parse(["new", String(repeating: "x", count: ControlCommand.maxTask + 1)])
        }
    }

    @Test("helper: a task and where it works, without the options that are for the user's sessions (D57)")
    func parseHelper() throws {
        #expect(try ControlCommand.parse(["helper", "Read", "it"]) == .helper(.init(task: "Read it")))
        #expect(
            try ControlCommand.parse(["helper", "--here", "-a", "codex", "-p", "site", "Read it"])
                == .helper(.init(task: "Read it", project: .named("site"), agent: .codex, here: true)))
        #expect(try ControlCommand.parse(["helper-result", "1a2b"]) == .helperResult(session: "1a2b"))
        for arguments in [["helper"], ["helper", "--quick", "x"], ["helper", "--copy", "x"], ["helper", "--remote-control", "x"], ["new", "--here", "x"]] {
            #expect(throws: ControlError.self, "\(arguments)") { try ControlCommand.parse(arguments) }
        }
    }

    @Test("`crew helper` waits for the helper and prints its answer; its task can come from standard input")
    func helperWaits() async throws {
        let paths = try paths()
        let environment = environment(paths, idea: UUID()).map { $0.shellQuoted }.joined(separator: " ")
        async let output = Shell.run(
            "/bin/bash", ["-c", "printf 'Read \"it\"\\n$HOME' | env \(environment) \(paths.helper.path.shellQuoted) helper --here -"])
        let request = try await nextRequest(in: paths)
        #expect(request.arguments == ["helper", "--here", "Read \"it\"\n$HOME"])
        request.reply("1a2b3c4d\nStarted a helper.", in: paths.replies)
        let first = try await nextRequest(in: paths)
        #expect(first.arguments == ["helper-result", "1a2b3c4d"])
        first.reply("wait", in: paths.replies)
        try await nextRequest(in: paths).reply("It says 42.\n\nIt changed nothing.", in: paths.replies)
        #expect(try await output == "Started a helper.\n\nIt says 42.\n\nIt changed nothing.")
    }

    @Test("The other commands, and nothing that closes or types into a session")
    func parseOthers() throws {
        #expect(try ControlCommand.parse(["sessions"]) == .sessions)
        #expect(try ControlCommand.parse(["projects"]) == .projects)
        #expect(try ControlCommand.parse(["pin", "1a2b"]) == .pin(session: "1a2b", on: true))
        #expect(try ControlCommand.parse(["unpin", "this"]) == .pin(session: "this", on: false))
        #expect(try ControlCommand.parse(["remote-control", "1a2b", "OFF"]) == .remoteControl(session: "1a2b", on: false))
        #expect(try ControlCommand.parse(["remote-control", "on"]) == .remoteControl(session: "this", on: true))
        #expect(try ControlCommand.parse(["add-project", "~/code/site"]) == .addProject(path: "~/code/site"))
        #expect(try ControlCommand.parse(["close", "1a2b"]) == .close(session: "1a2b"), "its own helpers; the app checks")
        for arguments in [[], ["sessions", "x"], ["pin"], ["remote-control", "x", "maybe"], ["close"], ["send", "x"]] {
            #expect(throws: ControlError.self, "\(arguments)") { try ControlCommand.parse(arguments) }
        }
    }
}
