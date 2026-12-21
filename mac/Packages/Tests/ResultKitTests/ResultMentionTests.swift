import Foundation
import Testing

@testable import ResultKit

/// A pretend home folder with a session's folder in it, removed when the test ends.
private final class Home {
    let url = FileManager.default.temporaryDirectory.appending(path: "home-\(UUID().uuidString)")
        .resolvingSymlinksInPath()
    var session: URL { url.appending(path: "work/session") }
    init() throws { try FileManager.default.createDirectory(at: session, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }

    @discardableResult
    func make(_ path: String) throws -> String {
        let file = url.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: file)
        return file.path
    }

    func announced(_ message: String, since: Date = .distantPast) -> String? {
        ResultTarget.announced(in: message, folder: session, since: since, home: url)?.url.path
    }

    func linked(_ link: String) -> String? {
        ResultTarget.linked(link, folder: session, home: url)?.storedValue
    }
}

@Suite("Files an agent says it made")
struct AnnouncedTests {
    @Test(
        "Finds the file however the agent writes it",
        arguments: [
            "Done. Saved to `HOME/Downloads/Launch reel.mp4`.",
            "Done. Saved to HOME/Downloads/Launch reel.mp4.",
            "The reel is at ~/Downloads/Launch reel.mp4, 21 MB.",
            "**Launch reel.mp4** is in your Downloads folder.",
            "I've put Launch reel.mp4 in Downloads.",
            "- Launch reel.mp4 (21 MB)\n\nIt's in your downloads folder.",
            "Here it is: [Launch reel](HOME/Downloads/Launch reel.mp4)",
            "Here it is: [Launch reel](file://HOME/Downloads/Launch%20reel.mp4)",
            "Saved in `~/Downloads`:\n\n1. “Launch reel.mp4”",
            "Final cut (HOME/Downloads/Launch reel.mp4) is ready 🎬",
            "[Launch reel](<HOME/Downloads/Launch reel.mp4>)",
            "🎬🎬 é — ~/Downloads/Launch reel.mp4",
        ])
    func forms(message: String) throws {
        let home = try Home()
        let file = try home.make("Downloads/Launch reel.mp4")
        #expect(home.announced(message.replacing("HOME", with: home.url.path)) == file)
    }

    @Test("Relative paths and bare names are looked for in the session's folder")
    func relative() throws {
        let home = try Home()
        let file = try home.make("work/session/out/final.mp4")
        #expect(home.announced("Rendered `out/final.mp4`.") == file)
        #expect(home.announced("Rendered out/final.mp4.") == file)
        #expect(home.announced("Rendered ./out/final.mp4") == file)
    }

    @Test("A bare name is only looked for in folders the message mentions")
    func unmentionedFolder() throws {
        let home = try Home()
        try home.make("Downloads/a.mp4")
        #expect(home.announced("I made a.mp4.") == nil)
    }

    @Test("Files that were there before the turn, are missing, or can't be shown open nothing")
    func nothingNew() throws {
        let home = try Home()
        let old = try home.make("Downloads/old.mp4")
        try home.make("work/session/main.swift")
        #expect(home.announced("I looked at \(old).", since: .now.addingTimeInterval(60)) == nil)
        #expect(home.announced("I'll save it to ~/Downloads/later.mp4.") == nil)
        #expect(home.announced("I changed main.swift.") == nil)
        #expect(home.announced("Nothing to see here.") == nil)
        #expect(home.announced("") == nil)
    }

    @Test("A finished video wins over its thumbnail and an older take")
    func best() throws {
        let home = try Home()
        try home.make("Downloads/thumb.png")
        let new = try home.make("Downloads/reel v2.mp4")
        #expect(home.announced("Thumbnail: ~/Downloads/thumb.png. Video: ~/Downloads/reel v2.mp4.") == new)

        let old = try home.make("Downloads/reel v1.mp4")
        let past = Date.now.addingTimeInterval(-3600)
        try FileManager.default.setAttributes([.modificationDate: past], ofItemAtPath: old)
        // Moving a file into place counts as new even when its contents are older.
        #expect(home.announced("It's ~/Downloads/reel v1.mp4", since: .now.addingTimeInterval(-60)) == old)
    }

    @Test("Two files in one line are both seen, and the first one wins")
    func severalOnALine() throws {
        let home = try Home()
        let first = try home.make("Movies/one take.mp4")
        try home.make("Movies/two take.mp4")
        #expect(home.announced("~/Movies/one take.mp4 and ~/Movies/two take.mp4 are ready") == first)
    }

    @Test("A folder named like a video isn't one")
    func folder() throws {
        let home = try Home()
        try home.make("Downloads/clips.mp4/readme.txt")
        #expect(home.announced("See ~/Downloads/clips.mp4") == nil)
    }

    @Test("Long, odd messages finish quickly", .timeLimit(.minutes(1)))
    func hostile() throws {
        let home = try Home()
        let start = ContinuousClock.now
        for text in [
            String(repeating: "/a ", count: 20_000), String(repeating: "a.mp4 ", count: 5_000),
            String(repeating: "`", count: 30_000), String(repeating: "/a.mp4 `b.mp4\n", count: 3_000), String(repeating: "/x/y.mp4 ", count: 4_000),
        ] { #expect(home.announced(text) == nil) }
        #expect(ContinuousClock.now - start < .seconds(3))
    }
}

@Suite("⌘-clicked links")
struct LinkedTests {
    @Test("Local pages and files the app can show open beside the terminal")
    func opens() throws {
        let home = try Home()
        let file = try home.make("Downloads/Launch reel.mp4")
        #expect(home.linked("http://localhost:5173/a") == "http://localhost:5173/a")
        #expect(home.linked(file) == file)
        #expect(home.linked("~/Downloads/Launch reel.mp4") == file)
        #expect(home.linked("~/Downloads/Launch%20reel.mp4") == file)
        #expect(home.linked("file://\(file.replacing(" ", with: "%20"))") == file)
        #expect(home.linked("file://my-mac.local\(file.replacing(" ", with: "%20"))") == file)
        #expect(home.linked("`\(file)`.") == file)
        let inside = try home.make("work/session/out/a.png")
        #expect(home.linked("out/a.png") == inside)
    }

    @Test("Everything else is left to the terminal")
    func leaves() throws {
        let home = try Home()
        try home.make("work/session/run.sh")
        for link in ["https://example.com/a.mp4", "mailto:a@b.c", "run.sh", "/nope/a.mp4", "", "ssh://host/a.mp4"] {
            #expect(home.linked(link) == nil, "\(link)")
        }
    }
}

@Suite("Local servers that stopped")
struct ReachableTests {
    @Test("A server that listens answers, on IPv4 or IPv6, and stops answering when it's gone", arguments: ["127.0.0.1", "::1"])
    func server(host: String) async throws {
        let port = Int.random(in: 40_000..<50_000)
        let target = ResultTarget(localPort: port)
        #expect(await !target.isReachable())
        let server = Process()
        server.executableURL = URL(filePath: "/usr/bin/python3")
        server.arguments = ["-m", "http.server", "\(port)", "--bind", host]
        server.standardError = FileHandle.nullDevice
        server.standardOutput = FileHandle.nullDevice
        try server.run()
        var answered = false
        for _ in 0..<60 where !answered {
            try await Task.sleep(for: .milliseconds(200))
            answered = await target.isReachable()
        }
        #expect(answered)
        server.terminate()
        server.waitUntilExit()
        #expect(await !target.isReachable())
    }

    @Test("Files and other websites are never treated as stopped")
    func others() async throws {
        #expect(await ResultTarget("/tmp/a.mp4")?.isReachable() == true)
        #expect(await ResultTarget("https://example.com")?.isReachable() == true)
    }
}
