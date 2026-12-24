import Foundation
import HarmonicCore
import Testing

@testable import AgentKit

@Suite("Fresh start (D58)")
struct HandoverTests {
    private func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "zc-handover-\(UUID())/my project")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    @Test("The note has a folder of its own that git leaves out, in a worktree too")
    func hidden() async throws {
        let folder = try folder()
        func git(_ arguments: String...) async throws -> String {
            try await Shell.git(["-c", "user.name=t", "-c", "user.email=t@t"] + arguments, in: folder)
        }
        _ = try await git("init", "-q")
        _ = try await git("commit", "-q", "--allow-empty", "-m", "start")
        let exclude = folder.appending(path: ".git/info/exclude")
        try FileManager.default.createDirectory(at: exclude.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "secret.txt".write(to: exclude, atomically: true, encoding: .utf8)
        for minute in 0..<2 {
            let note = try await Handover.prepare(
                in: folder, for: "Fix the header!", at: .now.addingTimeInterval(TimeInterval(minute) * 60))
            #expect(note.path.contains("/.zombiecrew/handover-fix-the-header-20") && note.pathExtension == "md")
            #expect(!Handover.isWritten(note))
            try "Note".write(to: note, atomically: true, encoding: .utf8)
            #expect(Handover.isWritten(note))
        }
        #expect(try String(contentsOf: exclude, encoding: .utf8) == "secret.txt\n.zombiecrew/\n", "kept, and added once")
        #expect(try await git("status", "--porcelain").isEmpty)

        let worktree = folder.deletingLastPathComponent().appending(path: "copy")
        _ = try await git("worktree", "add", "-q", "-b", "copy", worktree.path)
        let note = try await Handover.prepare(in: worktree, for: "x")
        try "Note".write(to: note, atomically: true, encoding: .utf8)
        #expect(try await Shell.git(["status", "--porcelain"], in: worktree).isEmpty)
    }

    @Test("A folder without git just gets the note")
    func plain() async throws {
        let folder = try folder()
        let note = try await Handover.prepare(in: folder, for: "x")
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == [".zombiecrew"])
        #expect(!Handover.isWritten(note))
    }

    @Test("Both prompts are one line, since they're typed or passed as one, and name the note")
    func prompts() {
        let note = URL(filePath: "/a b/.zombiecrew/handover-x.md")
        let transcript = URL(filePath: "/t/1.jsonl")
        for text in [Handover.request(note: note), Handover.opening(note: note, transcript: transcript)] {
            #expect(!text.contains("\n") && !text.contains("  ") && text.contains("/a b/.zombiecrew/handover-x.md"), "\(text)")
        }
        #expect(Handover.opening(note: note, transcript: transcript).contains("/t/1.jsonl"))
        #expect(!Handover.opening(note: note, transcript: nil).contains("whole conversation"))
    }

    @Test("Counts how often Claude shortened a conversation, and not mentions of it")
    func compactions() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).jsonl")
        let real = #"{"type":"system","subtype":"compact_boundary","content":"Conversation compacted"}"# + "\n"
        let talk = #"{"type":"user","message":{"content":"grep '\"compact_boundary\"' x"}}"# + "\n"
        try Data((real + talk + real).utf8).write(to: file)
        let first = ClaudeTranscript.changes(in: file)
        #expect(first.compactions == 2)
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data((talk + real).utf8))
        try handle.close()
        #expect(ClaudeTranscript.changes(in: file, from: first.end).compactions == 1)
    }

    @Test("What a session worked on: edits and folders from its hooks, and from its transcript (D55)")
    func work() throws {
        #expect(HookEvent.work(tool: "Edit", input: ["file_path": "/a/b.txt"]) == .init(path: "/a/b.txt", isEdit: true))
        #expect(HookEvent.work(tool: "NotebookEdit", input: ["notebook_path": "/a/n.ipynb"])?.path == "/a/n.ipynb")
        #expect(HookEvent.work(tool: "Bash", input: ["command": "cd /a/site && npm test"]) == .init(path: "/a/site", isEdit: false))
        #expect(HookEvent.work(tool: "Read", input: ["file_path": "/a/b.txt"]) == nil, "looking isn't working")
        #expect(HookEvent.work(tool: "Write", input: ["file_path": "b.txt"]) == nil, "nowhere certain")
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).jsonl")
        let lines = [
            #"{"type":"assistant","message":{"content":[{"type":"text","text":"ok"},{"type":"tool_use","name":"Write","input":{"file_path":"/a/c.txt"}}]}}"#,
            #"{"type":"user","message":{"content":"about \"tool_use\""}}"#,
            #"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"Bash","input":{"command":"ls"}}]}}"#,
        ]
        try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: file)
        #expect(ClaudeTranscript.work(in: file) == [.init(path: "/a/c.txt", isEdit: true)])
    }

    @Test("A turn's end carries the agent's answer and where it was, for Claude and Codex")
    func replies() throws {
        func take(_ event: String, _ json: String) throws -> HookEvent? {
            let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).\(event).\(UUID()).json")
            try Data(json.utf8).write(to: file)
            return HookEvent.take(file)
        }
        let stop = try take("stop", #"{"last_assistant_message":"42","cwd":"/a"}"#)
        #expect(stop?.reply == "42" && stop?.folder == "/a")
        #expect(try take("codex", #"{"type":"agent-turn-complete","last-assistant-message":"43"}"#)?.reply == "43")
        #expect(try take("prompt", #"{"prompt":"hi","last_assistant_message":"old"}"#)?.reply == nil)
    }
}
