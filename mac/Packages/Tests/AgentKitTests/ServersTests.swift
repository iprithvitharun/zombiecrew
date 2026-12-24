import Foundation
import Testing

@testable import AgentKit

@Suite("Servers sessions leave running (D56)")
struct ServersTests {
    private func table(_ rows: [(pid_t, pid_t, UUID?, [String])]) -> ([pid_t: Servers.Process], [pid_t: [pid_t]]) {
        let all = Dictionary(uniqueKeysWithValues: rows.map {
            ($0.0, Servers.Process(pid: $0.0, parent: $0.1, startedAt: 1, session: $0.2, arguments: $0.3))
        })
        return (all, Dictionary(grouping: all.values, by: \.parent).mapValues { $0.map(\.pid).sorted() })
    }

    @Test("Called what you'd call them")
    func names() {
        #expect(Servers.name(for: ["node", "/Users/me/site/node_modules/.bin/vite", "dev"]) == "vite")
        #expect(Servers.name(for: ["/opt/homebrew/bin/node", "--inspect", "/a/node_modules/next/dist/bin/next", "dev"]) == "next")
        #expect(Servers.name(for: ["python3", "-m", "http.server", "8000"]) == "http.server")
        #expect(Servers.name(for: ["/usr/bin/python3", "tools/serve.py"]) == "serve")
        #expect(Servers.name(for: ["next-server (v16.0.1)"]) == "next-server")
        #expect(Servers.name(for: ["/opt/homebrew/bin/redis-server", "*:6379"]) == "redis-server")
    }

    @Test("An agent's own helpers aren't servers")
    func helpers() {
        #expect(Servers.isPartOfAgent(["/Users/me/.local/share/claude/versions/2.1.358", "--resume", "x"]))
        #expect(Servers.isPartOfAgent(["node", "/Users/me/.npm/_npx/1/node_modules/.bin/mcp-remote", "https://a.b"]))
        #expect(Servers.isPartOfAgent(["/Applications/ZombieMac.app/Contents/Helpers/zombie", "mcp"]))
        #expect(Servers.isPartOfAgent(["/opt/homebrew/opt/podman/libexec/podman/gvproxy", "-mtu", "1500"]))
        #expect(!Servers.isPartOfAgent(["node", "/Users/me/tmcpanel/node_modules/.bin/vite"]))
    }

    @Test("What only started a server stops with it, and nothing beside it does")
    func family() {
        let session = UUID()
        // The agent (10) runs npm (20) → vite (21) → esbuild (22), and a shell (30) with two servers.
        let (all, children) = table([
            (10, 5, session, ["claude"]), (20, 10, nil, ["npm exec vite"]), (21, 20, session, ["node", "vite"]),
            (22, 21, session, ["esbuild"]), (30, 10, session, ["zsh"]), (31, 30, session, ["node", "a.js"]),
            (32, 30, session, ["node", "b.js"]),
        ])
        let vite = Servers.family(of: 21, in: all, children: children, agents: [10])
        #expect(Set(vite.members) == [20, 21, 22])
        #expect(vite.hasAgent)
        #expect(Servers.family(of: 31, in: all, children: children, agents: [10]).members == [31])
    }

    @Test("A server whose agent has gone still says whose it was")
    func orphans() {
        let session = UUID()
        let (all, children) = table([
            (40, 1, nil, ["npm exec vite"]), (41, 40, session, ["node", "vite"]),
            (50, 1, nil, ["next-server (v16)"]), (51, 50, session, ["esbuild"]), (60, 1, nil, ["postgres"]),
        ])
        #expect(Servers.owner(of: 41, in: all, children: children) == session)
        #expect(Servers.owner(of: 50, in: all, children: children) == session)
        #expect(Servers.owner(of: 60, in: all, children: children) == nil)
        #expect(!Servers.family(of: 41, in: all, children: children, agents: [10]).hasAgent)
    }

    @Test("Whatever else is above a server is left alone")
    func strangers() {
        let session = UUID()
        // Started from someone's shell, inside a terminal that runs nothing else.
        let (all, children) = table([
            (70, 1, nil, ["/Applications/Terminal.app/Contents/MacOS/Terminal"]), (71, 70, nil, ["-zsh"]),
            (72, 71, nil, ["npm run dev"]), (73, 72, session, ["node", "vite"]),
        ])
        #expect(Set(Servers.family(of: 73, in: all, children: children, agents: []).members) == [72, 73])
    }

    @Test("Finds a real server by its session, and stops it")
    func real() async throws {
        let session = UUID()
        let inbox = "/tmp/zombiecrew-test-\(session)"
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/env")
        process.arguments = ["python3", "-m", "http.server", "0", "--bind", "127.0.0.1"]
        process.environment = ["PATH": "/opt/homebrew/bin:/usr/bin:/bin", "HARMONIC_INBOX": inbox, "HARMONIC_IDEA_ID": session.uuidString]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        defer { process.terminate() }
        var found: [RunningServer] = []
        for _ in 0..<50 where found.isEmpty {
            try await Task.sleep(for: .milliseconds(100))
            found = Servers.running(inbox: inbox, agents: [])
        }
        let server = try #require(found.first)
        #expect(found.count == 1)
        #expect(server.sessionID == session)
        #expect(server.name == "http.server")
        #expect((server.ports.first ?? 0) > 1000)
        #expect(Servers.running(inbox: "/tmp/another-app", agents: []).isEmpty)
        // A process ID that now belongs to something else is left alone.
        let stale = RunningServer(
            pid: server.pid, startedAt: server.startedAt - 1, ports: server.ports, name: "", sessionID: session, memory: 0,
            needsItsAgent: false)
        await Servers.stop(stale, inbox: inbox, agents: [])
        #expect(process.isRunning)
        await Servers.stop(server, inbox: inbox, agents: [])
        #expect(!process.isRunning)
    }
}
