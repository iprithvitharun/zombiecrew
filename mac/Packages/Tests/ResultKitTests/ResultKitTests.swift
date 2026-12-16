import Foundation
import Testing

@testable import ResultKit

@Suite("Picking a viewer")
struct ResultTargetTests {
    @Test(
        "Each result gets the right viewer",
        arguments: [
            ("http://localhost:5173", ResultKind.web),
            ("/tmp/out/index.html", .web),
            ("/tmp/out/intro-v2.mp4", .video),
            ("/tmp/out/intro.mov", .video),
            ("/tmp/out/organizer.usdz", .model),
            ("/tmp/out/hero.png", .preview),
            ("/tmp/out/deck.pdf", .preview),
            ("/tmp/out/bracket.stl", .model),
        ])
    func viewer(text: String, expected: ResultKind) {
        #expect(ResultTarget(text)?.kind == expected)
    }

    @Test("Unknown files get no viewer")
    func unknown() {
        #expect(ResultTarget("/tmp/notes.xyz123") == nil)
        #expect(ResultTarget("/tmp/main.swift") == nil)
    }

    @Test("Labels are short")
    func labels() {
        #expect(ResultTarget(localPort: 5173).label == "localhost:5173")
        #expect(ResultTarget("/tmp/out/intro-v2.mp4")?.label == "intro-v2.mp4")
        #expect(ResultTarget(localPort: 3000).isLocalServer)
    }

    @Test("A changed stylesheet shows the plain site's page; a site with package.json waits for its server")
    func stylesheets() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        for name in ["index.html", "style.css"] { try Data().write(to: root.appending(path: name)) }
        #expect(ResultTarget.changedFile(root.appending(path: "style.css"), in: root)?.label == "index.html")
        try Data().write(to: root.appending(path: "package.json"))
        #expect(ResultTarget.changedFile(root.appending(path: "style.css"), in: root) == nil)
    }

    @Test("Changed files inside dependencies and hidden folders never become the result")
    func ignoredFolders() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        for path in ["out/a.png", "node_modules/pkg/b.png", ".cache/c.png"] {
            let file = root.appending(path: path)
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: file)
        }
        #expect(ResultTarget.changedFile(root.appending(path: "out/a.png"), in: root) != nil)
        #expect(ResultTarget.changedFile(root.appending(path: "node_modules/pkg/b.png"), in: root) == nil)
        #expect(ResultTarget.changedFile(root.appending(path: ".cache/c.png"), in: root) == nil)
        #expect(ResultTarget.changedFile(root.appending(path: "out/gone.png"), in: root) == nil)
    }
}

@Suite("Finding servers")
struct ListeningPortsTests {
    @Test("Walks the whole process tree below the agent, not the agent itself")
    func descendants() {
        let table = """
              1     0
            100     1
            200   100
            300   200
            400     1
            """
        #expect(Set(ListeningPorts.descendants(of: 100, in: table)) == [200, 300])
    }

    @Test("Reads lsof output, newest process first, without repeats")
    func ports() {
        let output = "p200\nn*:5173\nn[::1]:5173\np300\nn127.0.0.1:3000\n"
        #expect(ListeningPorts.ports(in: output) == [3000, 5173])
    }

    @Test("Finds a real server started below a process")
    func realServer() async throws {
        let port = Int.random(in: 40_000..<50_000)
        let shell = Process()
        shell.executableURL = URL(filePath: "/bin/sh")
        shell.arguments = ["-c", "/usr/bin/python3 -m http.server \(port) --bind 127.0.0.1 >/dev/null 2>&1 & wait"]
        try shell.run()
        defer { stopTree(shell.processIdentifier) }

        var found: [Int] = []
        for _ in 0..<40 where !found.contains(port) {
            try await Task.sleep(for: .milliseconds(250))
            found = await ListeningPorts.under(shell.processIdentifier)
        }
        #expect(found.contains(port))
    }

    private func stopTree(_ pid: pid_t) {
        let pkill = Process()
        pkill.executableURL = URL(filePath: "/usr/bin/pkill")
        pkill.arguments = ["-P", String(pid)]
        try? pkill.run()
        pkill.waitUntilExit()
        kill(pid, SIGTERM)
    }
}
