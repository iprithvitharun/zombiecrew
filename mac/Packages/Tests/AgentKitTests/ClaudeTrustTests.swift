import Foundation
import Testing

@testable import AgentKit

@Suite("Claude's folder trust")
struct ClaudeTrustTests {
    private func config(_ projects: [String: Bool]) throws -> URL {
        let file = FileManager.default.temporaryDirectory.appending(path: "claude-\(UUID().uuidString).json")
        let body = ["projects": projects.mapValues { ["hasTrustDialogAccepted": $0] }]
        try JSONSerialization.data(withJSONObject: body).write(to: file)
        return file
    }

    @Test("A trusted folder covers the folders inside it")
    func parent() throws {
        let file = try config(["/Users/me/Library/Application Support/Harmonic Next": true])
        #expect(ClaudeTrust.isTrusted("/Users/me/Library/Application Support/Harmonic Next/Worktrees/a/b", config: file))
        #expect(ClaudeTrust.isTrusted("/Users/me/Library/Application Support/Harmonic Next", config: file))
        #expect(!ClaudeTrust.isTrusted("/Users/me/Library/Application Support", config: file))
    }

    @Test("A folder that was refused, or never asked about, isn't trusted")
    func refused() throws {
        let file = try config(["/Users/me": false, "/Users/me/code": true])
        #expect(!ClaudeTrust.isTrusted("/Users/me/notes", config: file))
        #expect(ClaudeTrust.isTrusted("/Users/me/code/app", config: file))
        #expect(!ClaudeTrust.isTrusted("/Users/me/codex", config: file), "a name that only starts the same doesn't count")
    }

    @Test("An unreadable file means ask again")
    func unreadable() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "claude-\(UUID().uuidString).json")
        try Data("{\"projects\": {".utf8).write(to: file)
        #expect(!ClaudeTrust.isTrusted("/anything", config: file))
    }
}
