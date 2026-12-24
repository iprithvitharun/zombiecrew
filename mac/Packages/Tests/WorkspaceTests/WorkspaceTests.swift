import Foundation
import HarmonicCore
import Testing

@testable import Workspace

private func makeFolder(_ files: [String: String]) throws -> URL {
    let root = FileManager.default.temporaryDirectory.appending(path: "harmonic-ws-\(UUID().uuidString)/project")
    for (path, contents) in files {
        let file = root.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: file)
    }
    return root
}

@Suite("Projects")
struct ProjectInspectorTests {
    @Test(
        "Guesses the kind from the files inside",
        arguments: [
            (["package.json": "{}"], ProjectKind.website),
            (["footage/intro.mp4": ""], .video),
            (["models/bracket.stl": ""], .model3D),
            (["pitch.key": ""], .deck),
            (["notes.txt": ""], .folder),
        ])
    func kind(files: [String: String], expected: ProjectKind) throws {
        #expect(ProjectInspector.kind(of: try makeFolder(files)) == expected)
    }

    @Test("A folder without git is not a repository")
    func plainFolder() async throws {
        let project = await ProjectInspector.project(at: try makeFolder(["a.txt": "a"]), hue: "blue")
        #expect(project.baseBranch == nil)
        #expect(project.name == "project")
    }
}

@Suite("Copies")
struct CopiesTests {
    @Test("A quick session (no project) gets its own empty folder inside Quick Sessions")
    func quickSession() async throws {
        let paths = AppPaths(
            root: FileManager.default.temporaryDirectory.appending(path: "harmonic-q-\(UUID().uuidString)"))
        let project = Project(name: "Quick Sessions", path: paths.quickSessions.path, kind: .quick, hue: "blue")

        let (slug, path) = Copies.plan(for: project, title: "Rename my photos", paths: paths)
        #expect(path == paths.quickSessions.appending(path: "rename-my-photos"))
        #expect(try await Copies.make(for: project, slug: slug, at: path) == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: path.path).isEmpty)
    }

    @Test("A folder idea is an APFS clone next to the original, and keeping it swaps the folders (with undo)")
    func cloneAndKeep() async throws {
        let folder = try makeFolder(["scene.txt": "original"])
        var project = await ProjectInspector.project(at: folder, hue: "blue")
        let paths = AppPaths(root: folder.deletingLastPathComponent().appending(path: "support"))

        let (slug, path) = Copies.plan(for: project, title: "Warmer grade", paths: paths)
        #expect(slug == "warmer-grade")
        #expect(path.path.hasSuffix("project.ideas/warmer-grade"))
        #expect(try await Copies.make(for: project, slug: slug, at: path) == nil)
        try Data("idea".utf8).write(to: path.appending(path: "scene.txt"))

        let idea = Idea(title: "Warmer grade", task: "", agent: .claude, slug: slug, copyPath: path.path)
        project.ideas = [idea]
        #expect(Copies.plan(for: project, title: "Warmer grade", paths: paths).slug == "warmer-grade-2")

        let original = try Copies.keep(idea, of: project)
        #expect(try String(contentsOf: folder.appending(path: "scene.txt"), encoding: .utf8) == "idea")

        try Copies.undoKeep(idea, of: project, original: original)
        #expect(try String(contentsOf: folder.appending(path: "scene.txt"), encoding: .utf8) == "original")
        #expect(try String(contentsOf: path.appending(path: "scene.txt"), encoding: .utf8) == "idea")
        try? FileManager.default.removeItem(at: original)
    }

    @Test("A repo idea is a worktree on its own branch; discarding it can be undone")
    func worktree() async throws {
        let folder = try makeFolder(["index.html": "<h1>Hi</h1>"])
        for args in [
            ["init", "-q", "-b", "main"], ["add", "."],
            ["-c", "user.email=t@t", "-c", "user.name=t", "commit", "-qm", "start"],
        ] {
            try await Shell.git(args, in: folder)
        }
        let project = await ProjectInspector.project(at: folder, hue: "blue")
        #expect(project.baseBranch == "main")

        let paths = AppPaths(root: folder.deletingLastPathComponent().appending(path: "support"))
        let (slug, path) = Copies.plan(for: project, title: "Dark theme", paths: paths)
        let branch = try await Copies.make(for: project, slug: slug, at: path)
        #expect(branch == "idea/dark-theme")
        #expect(FileManager.default.fileExists(atPath: path.appending(path: "index.html").path))
        #expect(try await Shell.git(["branch", "--show-current"], in: path) == "idea/dark-theme")

        let idea = Idea(title: "Dark theme", task: "", agent: .claude, slug: slug, copyPath: path.path, branch: branch)
        let trashed = try #require(try Copies.discard(idea, of: project))
        #expect(!FileManager.default.fileExists(atPath: path.path))
        try Copies.restore(trashed, to: idea.copyPath)
        #expect(FileManager.default.fileExists(atPath: path.appending(path: "index.html").path))
    }

    @Test("A helper's copy starts from the other session's work, and says whether anything changed in it (D57)")
    func helperCopies() async throws {
        let folder = try makeFolder(["a.txt": "one"])
        func git(_ arguments: String..., at place: URL? = nil) async throws {
            _ = try await Shell.git(["-c", "user.name=t", "-c", "user.email=t@t"] + arguments, in: place ?? folder)
        }
        try await git("init", "-q")
        try await git("add", ".")
        try await git("commit", "-qm", "one")
        let project = await ProjectInspector.project(at: folder, hue: "blue")
        let paths = AppPaths(root: folder.deletingLastPathComponent().appending(path: "support"))
        let (first, session) = Copies.plan(for: project, title: "Session", paths: paths)
        _ = try await Copies.make(for: project, slug: first, at: session)
        try Data("two".utf8).write(to: session.appending(path: "a.txt"))
        #expect(await Copies.hasUncommittedChanges(in: session))
        try await git("commit", "-qam", "two", at: session)
        #expect(await !Copies.hasUncommittedChanges(in: session))

        let commit = try await Copies.commit(in: session)
        let (slug, helper) = Copies.plan(for: project, title: "Helper", paths: paths)
        #expect(try await Copies.make(for: project, slug: slug, at: helper, from: session) == "idea/helper")
        #expect(try String(contentsOf: helper.appending(path: "a.txt"), encoding: .utf8) == "two")
        #expect(await !Copies.hasChanges(in: helper, of: project, startingAt: commit, since: .now))
        try Data("three".utf8).write(to: helper.appending(path: "b.txt"))
        #expect(await Copies.hasChanges(in: helper, of: project, startingAt: commit, since: .now))
        try await git("add", ".", at: helper)
        try await git("commit", "-qm", "three", at: helper)
        #expect(await Copies.hasChanges(in: helper, of: project, startingAt: commit, since: .now), "committed too")
        #expect(await Copies.hasChanges(in: helper, of: project, startingAt: nil, since: .now), "unsure means yes")
    }

    @Test("A closed session's place isn't given to a new one with the same name, so both can be open later")
    func closedPlaces() async throws {
        let repo = try makeFolder(["a.txt": "one"])
        for arguments in [["init", "-q"], ["add", "."], ["-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "one"]] {
            try await Shell.git(arguments, in: repo)
        }
        let project = await ProjectInspector.project(at: repo, hue: "blue")
        let paths = AppPaths(root: repo.deletingLastPathComponent().resolvingSymlinksInPath().appending(path: "support"))
        let (slug, copy) = Copies.plan(for: project, title: "Run the tests", paths: paths)
        var idea = Idea(title: "Run the tests", task: "", agent: .claude, slug: slug, copyPath: copy.path)
        idea.branch = try await Copies.make(for: project, slug: slug, at: copy)
        await Copies.lock(idea, of: project)
        let trashed = try Copies.discard(idea, of: project)

        let (second, place) = Copies.plan(for: project, title: "Run the tests", paths: paths)
        #expect(second == "run-the-tests-2")
        _ = try await Copies.make(for: project, slug: second, at: place)
        let closed = ClosedIdea(idea: idea, projectID: project.id, trashedPath: trashed?.path)
        #expect(try await Copies.reopen(closed, in: project))
        #expect(FileManager.default.fileExists(atPath: copy.appending(path: "a.txt").path))

        // A plain folder has no record of its copies, so the app says which are taken.
        let plain = await ProjectInspector.project(at: try makeFolder(["a.txt": "one"]), hue: "blue")
        let (_, first) = Copies.plan(for: plain, title: "Run the tests", paths: paths)
        #expect(Copies.plan(for: plain, title: "Run the tests", paths: paths, closed: [first.path]).slug == "run-the-tests-2")
    }

    @Test("In a plain copy, anything written, deleted, added or put back since it was made is a change")
    func plainCopyChanges() async throws {
        let folder = try makeFolder(["a/b.txt": "one"])
        let project = await ProjectInspector.project(at: folder, hue: "blue")
        let paths = AppPaths(root: folder.deletingLastPathComponent().appending(path: "support"))
        let files = FileManager.default
        let changes: [(String, (URL) throws -> Void)] = [
            ("written", { try Data("two".utf8).write(to: $0.appending(path: "a/b.txt")) }),
            ("deleted", { try files.removeItem(at: $0.appending(path: "a/b.txt")) }),
            ("a new folder", { try files.createDirectory(at: $0.appending(path: "c"), withIntermediateDirectories: false) }),
            ("a link", { try files.createSymbolicLink(at: $0.appending(path: "a/l"), withDestinationURL: $0) }),
            (
                "written with its old date",
                {
                    let file = $0.appending(path: "a/b.txt")
                    let date = try files.attributesOfItem(atPath: file.path)[.modificationDate]!
                    let handle = try FileHandle(forWritingTo: file)
                    try handle.write(contentsOf: Data("two".utf8))
                    try handle.close()
                    try files.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
                }
            ),
        ]
        for (name, change) in changes {
            let (slug, copy) = Copies.plan(for: project, title: "Helper", paths: paths)
            _ = try await Copies.make(for: project, slug: slug, at: copy)
            let start = Date.now
            _ = try String(contentsOf: copy.appending(path: "a/b.txt"), encoding: .utf8)
            #expect(await !Copies.hasChanges(in: copy, of: project, startingAt: nil, since: start), "only read")
            try await Task.sleep(for: .milliseconds(5))
            try change(copy)
            #expect(await Copies.hasChanges(in: copy, of: project, startingAt: nil, since: start), "\(name)")
        }
    }

    @Test("A session in a real folder is never trashed, replaced or made again (D42)")
    func realFoldersStay() async throws {
        let folder = try makeFolder(["notes.txt": "mine"])
        let project = await ProjectInspector.project(at: folder, hue: "blue")
        var here = Idea(title: "Here", task: "", agent: .claude, slug: "here", copyPath: folder.path)
        here.inPlace = true
        #expect(!Copies.isDisposable(here, of: project))
        #expect(throws: Copies.Failure.self) { try Copies.discard(here, of: project) }
        #expect(throws: Copies.Failure.self) { try Copies.keep(here, of: project) }
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "notes.txt").path))

        // Without the flag too: the project's own folder however it's spelled, and a folder above it.
        // Only these throwaway folders ever reach `discard` here.
        for path in [folder.path + "/.", folder.deletingLastPathComponent().path] {
            let unflagged = Idea(title: "Old", task: "", agent: .claude, slug: "old", copyPath: path)
            #expect(!Copies.isDisposable(unflagged, of: project), "\(path)")
            #expect(throws: Copies.Failure.self) { try Copies.discard(unflagged, of: project) }
        }
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "notes.txt").path))
        // A saved path that isn't where the app makes copies isn't the app's, whatever is there now.
        let stray = folder.deletingLastPathComponent().appending(path: "elsewhere/x")
        try FileManager.default.createDirectory(at: stray, withIntermediateDirectories: true)
        let strayIdea = Idea(title: "Stray", task: "", agent: .claude, slug: "x", copyPath: stray.path)
        #expect(!Copies.isDisposable(strayIdea, of: project))
        #expect(throws: Copies.Failure.self) { try Copies.discard(strayIdea, of: project) }
        #expect(FileManager.default.fileExists(atPath: stray.path))
        // Home, the shared folder for sessions with no project and the disk's root are checked without
        // ever being handed to anything that moves files.
        let shared = AppPaths.workspace.path
        for path in [NSHomeDirectory(), "/", shared, shared + "/"] {
            let unflagged = Idea(title: "Old", task: "", agent: .claude, slug: "old", copyPath: path)
            #expect(!Copies.isDisposable(unflagged, of: project), "\(path)")
        }

        // Reopening comes back in the same folder, and never makes one when it's gone.
        #expect(try await Copies.reopen(ClosedIdea(idea: here, projectID: project.id, trashedPath: nil), in: project))
        var moved = here
        moved.copyPath = folder.appending(path: "moved-away").path
        await #expect(throws: Copies.Failure.self) {
            try await Copies.reopen(ClosedIdea(idea: moved, projectID: project.id, trashedPath: nil), in: project)
        }
        #expect(!FileManager.default.fileExists(atPath: moved.copyPath))
    }

    @Test("Sessions saved before D42 read as copies")
    func olderSessionsAreCopies() throws {
        let json = #"{"id":"6F1B7C1E-0000-4000-8000-000000000001","title":"Old","task":"","agent":"claude","slug":"old","copyPath":"/tmp/x","createdAt":0}"#
        let idea = try JSONDecoder().decode(Idea.self, from: Data(json.utf8))
        #expect(idea.inPlace == nil)
        #expect(!idea.isInPlace)
    }

    @Test("Sessions in a real folder get back a flag they lost; copies stay copies")
    func restoresInPlace() async throws {
        let folder = try makeFolder(["notes.txt": "mine"])
        var project = await ProjectInspector.project(at: folder, hue: "blue")
        let paths = AppPaths(root: folder.deletingLastPathComponent().appending(path: "support"))
        var quick = Project(name: "Quick Sessions", path: paths.quickSessions.path, kind: .quick, hue: "indigo")
        func idea(at path: String) -> Idea {
            Idea(title: "Old", task: "", agent: .claude, slug: "old", copyPath: path)
        }
        let clone = AppPaths.clone(project: project, slug: "old").path
        project.ideas = [idea(at: folder.path), idea(at: clone)]
        quick.ideas = [idea(at: AppPaths.workspace.path)]
        let closed = [
            ClosedIdea(idea: idea(at: folder.path), projectID: project.id, trashedPath: nil),
            ClosedIdea(idea: idea(at: NSHomeDirectory()), projectID: quick.id, trashedPath: nil),
            ClosedIdea(idea: idea(at: AppPaths.workspace.path), projectID: quick.id, trashedPath: nil),
            ClosedIdea(idea: idea(at: clone), projectID: project.id, trashedPath: "/x"),
            ClosedIdea(
                idea: idea(at: paths.worktree(project: project, slug: "old").path), projectID: project.id,
                trashedPath: "/x"),
            ClosedIdea(
                idea: idea(at: paths.quickSessions.appending(path: "old").path), projectID: quick.id, trashedPath: "/x"),
        ]

        // The app refuses this one before the repair, and reopens it after.
        await #expect(throws: Copies.Failure.self) { try await Copies.reopen(closed[0], in: project) }
        let file = Copies.restoringInPlace(LibraryFile(projects: [project, quick], closed: closed))
        #expect(file.projects.map { $0.ideas.map(\.inPlace) } == [[true, nil], [true]])
        #expect(file.closed.map(\.idea.inPlace) == [true, true, true, nil, nil, nil])
        #expect(try await Copies.reopen(file.closed[0], in: project))
        #expect(Copies.restoringInPlace(file) == file)
    }

    @Test("A closed repo idea survives a relaunch's prune and comes back, from the Trash or from its branch")
    func reopenClosed() async throws {
        let folder = try makeFolder(["index.html": "<h1>Hi</h1>"])
        for args in [
            ["init", "-q", "-b", "main"], ["add", "."],
            ["-c", "user.email=t@t", "-c", "user.name=t", "commit", "-qm", "start"],
        ] {
            try await Shell.git(args, in: folder)
        }
        let project = await ProjectInspector.project(at: folder, hue: "blue")
        let paths = AppPaths(root: folder.deletingLastPathComponent().appending(path: "support"))
        let (slug, path) = Copies.plan(for: project, title: "Pricing", paths: paths)
        let branch = try await Copies.make(for: project, slug: slug, at: path)
        let idea = Idea(title: "Pricing", task: "", agent: .claude, slug: slug, copyPath: path.path, branch: branch)
        try Data("unsaved work".utf8).write(to: path.appending(path: "notes.txt"))

        // Closed, then the app relaunches and prunes.
        await Copies.lock(idea, of: project)
        let trashed = try #require(try Copies.discard(idea, of: project))
        await Copies.prune(project)
        let closed = ClosedIdea(idea: idea, projectID: project.id, trashedPath: trashed.path)

        #expect(try await Copies.reopen(closed, in: project))
        #expect(try String(contentsOf: path.appending(path: "notes.txt"), encoding: .utf8) == "unsaved work")
        #expect(try await Shell.git(["branch", "--show-current"], in: path) == branch)

        // Closed again, and this time the Trash is emptied: the branch brings back what was committed.
        await Copies.lock(idea, of: project)
        let again = try #require(try Copies.discard(idea, of: project))
        try FileManager.default.removeItem(at: again)
        await Copies.prune(project)
        let gone = ClosedIdea(idea: idea, projectID: project.id, trashedPath: again.path)
        #expect(try await Copies.reopen(gone, in: project) == false)
        #expect(FileManager.default.fileExists(atPath: path.appending(path: "index.html").path))
        #expect(try await Shell.git(["branch", "--show-current"], in: path) == branch)
    }
}
