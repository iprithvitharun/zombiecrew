import Foundation
import Testing

@testable import HarmonicCore

@Suite("Links you ⌘-click in a terminal")
struct LinkedFileTests {
    private let home: URL
    private let session: URL

    init() throws {
        home = FileManager.default.temporaryDirectory.appending(path: "crew-links-\(UUID().uuidString)").standardized
        session = home.appending(path: "work/session")
        try FileManager.default.createDirectory(at: session, withIntermediateDirectories: true)
    }

    @discardableResult
    private func make(_ path: String, permissions: Int = 0o644) throws -> String {
        let file = home.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: file.path)
        return file.path
    }

    private func link(_ text: String) -> LinkedFile? { LinkedFile(text, folder: session, home: home) }

    @Test("Finds a file however it's written")
    func spellings() throws {
        let file = try make("Downloads/Launch reel.mp4")
        for text in [
            file, "~/Downloads/Launch reel.mp4", "~/Downloads/Launch%20reel.mp4", "`\(file)`.",
            "file://\(file.replacing(" ", with: "%20"))", "file://my-mac.local\(file.replacing(" ", with: "%20"))",
        ] {
            #expect(link(text)?.url.path == file, "\(text)")
            #expect(link(text)?.opens == true, "\(text)")
        }
        let inside = try make("work/session/out/a.png")
        #expect(link("out/a.png")?.url.path == inside)
    }

    @Test("Web links and files that aren't there are left alone")
    func leaves() {
        for text in ["https://example.com/a.mp4", "http://localhost:5173/a", "ssh://host/a.mp4", "/nope/a.mp4", ""] {
            #expect(link(text) == nil, "\(text)")
        }
    }

    @Test("Nothing that could run is opened by a click, only shown in Finder")
    func neverRuns() throws {
        for name in ["run.sh", "go.command", "x.terminal", "setup.pkg", "disk.dmg", "a.workflow", "b.scpt", "c.webloc", "noextension"] {
            try make("work/session/\(name)")
            #expect(link(name)?.opens == false, "\(name)")
        }
        // An executable with an innocent name.
        try make("work/session/photo.png", permissions: 0o755)
        #expect(link("photo.png")?.opens == false)
        try make("work/session/Game.app/Contents/Info.plist")
        #expect(link("Game.app")?.opens == false)
        for name in ["a.xlsm", "b.pptm", "c.xlsb", "d.POTM"] {
            try make("work/session/\(name)")
            #expect(link(name)?.opens == false, "\(name) can carry a program")
        }
        // An app that doesn't look like one: Finder's flag makes any folder an app.
        let hidden = session.appending(path: "renders-v2")
        try make("work/session/renders-v2/Contents/Info.plist")
        #expect(link("renders-v2")?.opens == true)
        var info = [UInt8](repeating: 0, count: 32)
        info[8] = 0x20
        #expect(setxattr(hidden.path, "com.apple.FinderInfo", info, 32, 0, 0) == 0)
        #expect(link("renders-v2")?.opens == false)
        // A link with an innocent name that leads to a program.
        try FileManager.default.createSymbolicLink(
            at: session.appending(path: "report.pdf"), withDestinationURL: session.appending(path: "Game.app"))
        #expect(link("report.pdf")?.opens == false)
    }

    @Test("Pictures, films, documents, 3D models, pages and folders open")
    func opens() throws {
        for name in ["a.png", "b.mov", "c.pdf", "d.stl", "e.3mf", "f.html", "g.md", "h.txt", "i.csv", "j.pptx", "k.svg", "l.wav"] {
            try make("work/session/\(name)")
            #expect(link(name)?.opens == true, "\(name)")
        }
        try make("work/session/renders/x.png")
        #expect(link("renders")?.opens == true)
    }
}

@Suite("Search")
struct SearchMatchTests {
    @Test("Closest first: the name's words, inside the name, then the project or last request, then letters in order")
    func scores() {
        #expect(SearchMatch.score("check", name: "Checkout copy") == 0)
        #expect(SearchMatch.score("copy check", name: "Checkout copy") == 0, "any order")
        #expect(SearchMatch.score("out", name: "Checkout copy") == 1)
        #expect(SearchMatch.score("storefront checkout", name: "Checkout copy", context: "Storefront") == 2)
        #expect(SearchMatch.score("dead links", name: "Footer", context: "Fix the two dead links") == 2)
        #expect(SearchMatch.score("mpl", name: "meal-planner") == 3)
        #expect(SearchMatch.score("café", name: "Cafe menu") == 0)
    }

    @Test("No match")
    func misses() {
        #expect(SearchMatch.score("zebra", name: "Checkout copy", context: "Storefront") == nil)
        #expect(SearchMatch.score("", name: "Checkout copy") == nil)
        #expect(SearchMatch.score("  - ", name: "Checkout copy") == nil)
        #expect(SearchMatch.score("checkout zebra", name: "Checkout copy") == nil)
    }
}
