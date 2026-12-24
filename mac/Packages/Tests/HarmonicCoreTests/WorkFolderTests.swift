import Foundation
import Testing

@testable import HarmonicCore

@Suite("Where a session works")
struct WorkFolderTests {
    private func root(_ path: String, isFolder: Bool = false, projects: [String] = [], repos: Set<String> = []) -> String? {
        WorkFolder.root(
            of: path, isFolder: isFolder, projects: projects, home: "/Users/me", excluding: ["/Users/me/ZombieCrew"],
            isRepository: repos.contains)
    }

    @Test("A file belongs to the folder on the shelf, however deep it is")
    func shelves() {
        #expect(root("/Users/me/Documents/site/src/app/page.tsx") == "/Users/me/Documents/site")
        #expect(root("/Users/me/Documents/GitHub/shop/package.json") == "/Users/me/Documents/GitHub/shop")
        #expect(root("/Users/me/Desktop/film/cut.py") == "/Users/me/Desktop/film")
        #expect(root("/Users/me/lamp/lamp.scad") == "/Users/me/lamp")
        #expect(root("/Users/me/Documents/site", isFolder: true) == "/Users/me/Documents/site")
    }

    @Test("A repo inside a folder is the project, the innermost one")
    func repositories() {
        let repos: Set = ["/Users/me/Documents/lab/one", "/Users/me/Documents/lab/one/vendor/kit"]
        #expect(root("/Users/me/Documents/lab/one/a.swift", repos: repos) == "/Users/me/Documents/lab/one")
        #expect(root("/Users/me/Documents/lab/one/vendor/kit/b.c", repos: repos) == "/Users/me/Documents/lab/one/vendor/kit")
        #expect(root("/Users/me/Documents/lab/notes/c.md", repos: repos) == "/Users/me/Documents/lab")
        // A shelf that happens to be a repo is still a shelf.
        #expect(root("/Users/me/Documents/GitHub/shop/a.ts", repos: ["/Users/me/Documents/GitHub"]) == "/Users/me/Documents/GitHub/shop")
    }

    @Test("An opened project wins, and its neighbours are projects too")
    func known() {
        let projects = ["/Volumes/Work/acme", "/Users/me/Clients/zed"]
        #expect(root("/Volumes/Work/acme/x/y.txt", projects: projects) == "/Volumes/Work/acme")
        #expect(root("/Users/me/Clients/other/a.md", projects: projects) == "/Users/me/Clients/other")
        #expect(root("/Users/me/Clients/zed-two/a.md", projects: projects) == "/Users/me/Clients/zed-two")
    }

    @Test("A worktree in a hidden folder is work on its project")
    func hidden() {
        let repos: Set = ["/Users/me/Documents/site", "/Users/me/Documents/site/.claude/worktrees/x"]
        #expect(root("/Users/me/Documents/site/.claude/worktrees/x/a.ts", repos: repos) == "/Users/me/Documents/site")
    }

    @Test("Loose files, hidden folders and other places aren't projects")
    func nowhere() {
        for path in [
            "/Users/me/Documents/note.md", "/Users/me/note.md", "/Users/me/Documents/GitHub/README.md",
            "/Users/me/.claude/settings.json", "/Users/me/Library/Application Support/x/y.json",
            "/Users/me/ZombieCrew/out/a.txt", "/private/tmp/scratch/a.py", "/etc/hosts", "/Users/mel/site/a.ts",
        ] { #expect(root(path) == nil, "\(path)") }
        #expect(root("/Users/me", isFolder: true) == nil)
        #expect(root("/Users/me/Documents", isFolder: true) == nil)
    }

    @Test("Where a command goes")
    func commands() {
        func folder(_ command: String) -> String? { WorkFolder.destination(of: command, home: "/Users/me") }
        #expect(folder("cd /Users/me/site && npm test") == "/Users/me/site")
        #expect(folder("  cd ~/Documents/site; ls") == "/Users/me/Documents/site")
        #expect(folder("cd \"/Users/me/My Site\" && ls") == "/Users/me/My Site")
        #expect(folder("cd ~/Downloads/\"Trunk organizer\"\nls") == "/Users/me/Downloads/Trunk organizer")
        #expect(folder(#"cd /Users/me/My\ Site/web && ls"#) == "/Users/me/My Site/web")
        #expect(folder("cd $HOME/site") == "/Users/me/site")
        for command in ["cd src && ls", "cd $PROJECT", "cd ..", "ls ~/site", "cdk deploy", "cd", "cd ~other/x"] {
            #expect(folder(command) == nil, "\(command)")
        }
    }

    @Test("Three things in one folder, one of them a change, make it home")
    func tally() {
        var tally = WorkTally()
        tally.add("/a", isEdit: false)
        tally.add("/a", isEdit: false)
        #expect(tally.home == nil)
        tally.add("/a", isEdit: true)
        #expect(tally.home == "/a")
        // Work split between two folders has no home.
        tally.add("/b", isEdit: true)
        tally.add("/b", isEdit: true)
        #expect(tally.home == nil)
    }

    @Test("Only looking around takes longer to count")
    func looking() {
        var tally = WorkTally()
        for _ in 0..<7 { tally.add("/a", isEdit: false) }
        #expect(tally.home == nil)
        tally.add("/a", isEdit: false)
        #expect(tally.home == "/a")
    }

    @Test("A folder's full path names it, and a longer name doesn't")
    func paths() {
        func names(_ text: String) -> Bool { ProjectMatcher.path(of: "/Users/me/Documents/site", isIn: text, home: "/Users/me") }
        #expect(names("fix the header in ~/Documents/site"))
        #expect(names("/Users/me/Documents/site/index.html is broken"))
        #expect(!names("look at ~/Documents/site-two"))
        #expect(!names("look at the site"))
    }
}
