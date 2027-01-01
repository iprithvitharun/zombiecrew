import Foundation
import Testing

@testable import AgentKit

/// With stand-ins for git and GitHub. Nothing here pushes or posts.
@Suite("A round and the user's own pull requests (D67)")
struct PullRequestTests {
    /// What GitHub and the folder say, and what was run.
    private actor World {
        var state = "open", author = "me", branch = "fix-icon", isProtected = "false", home = "acme/site"
        var head = "bbbb", remoteHead = "aaaa", isAhead = true, workflows = ""
        var mergesItself = false, stacked = "0", hooks = "/tmp/site/.git/hooks"
        var comments = [(1, "review-bot", "Bot")], total: Int?
        private(set) var ran: [String] = []

        func set(_ change: @Sendable (isolated World) -> Void) { change(self) }

        func run(_ program: String, _ all: [String]) throws -> String {
            // What the app's own repository is asked is told apart from what the round's folder is asked.
            let isClean = program == "git" && all.first == "--git-dir"
            let arguments = isClean ? Array(all.dropFirst(10)) : all
            ran.append(([isClean ? "clean" : program] + arguments).joined(separator: " "))
            let asked = arguments.joined(separator: " ")
            switch program {
            case "gh" where asked.contains("mutation"): return "{}"
            case "gh" where asked.contains("graphql"):
                let nodes = comments.map { #"{"databaseId":\#($0.0),"author":{"login":"\#($0.1)","__typename":"\#($0.2)"}}"# }.joined(separator: ",")
                return "Welcome back\n"
                    + #"{"data":{"viewer":{"login":"me"},"repository":{"pullRequest":{"state":"\#(state.uppercased())","author":{"login":"\#(author)"},"autoMergeRequest":\#(mergesItself ? #"{"enabledAt":"now"}"# : "null"),"reviewThreads":{"totalCount":1,"nodes":[{"id":"T1","comments":{"totalCount":\#(total ?? comments.count),"nodes":[\#(nodes)]}}]}}}}}"#
            case "gh" where asked.contains("api --hostname github.com user"): return "Welcome back\nme"
            case "gh" where asked.contains("/branches/"): return isProtected
            case "gh" where asked.contains("-X POST"): return "https://github.com/acme/site/pull/12#discussion_r9"
            case "gh" where asked.contains("pulls?state=open"): return stacked
            case "gh":
                return #"{"state":"\#(state)","auto_merge":\#(mergesItself ? #"{"merge_method":"squash"}"# : "null"),"user":{"login":"\#(author)"},"head":{"ref":"\#(branch)","sha":"\#(remoteHead)","repo":{"full_name":"\#(home)","default_branch":"main"}},"base":{"ref":"main","sha":"0000","repo":{"full_name":"acme/site","default_branch":"main"}}}"#
            case "git" where asked == "rev-parse HEAD": return head
            case "git" where asked == "rev-parse refs/crew/head": return remoteHead
            case "git" where asked.contains("--git-path"): return isClean ? "/tmp/clean/hooks" : hooks
            case "git" where arguments.first == "rev-parse": return "/tmp/site"
            case "git" where arguments.first == "merge-base": if isAhead { return "" } else { throw ControlError("no") }
            case "git" where arguments.first == "diff": return workflows
            default: return ""
            }
        }
        var pushes: [String] { ran.filter { $0.contains("git push") || $0.hasPrefix("clean push") } }
        var posts: [String] { ran.filter { $0.contains("-X POST") || $0.contains("mutation") } }
    }

    private let folder = URL(filePath: "/tmp/site")
    private let link = PullRequests.Link("https://github.com/acme/site/pull/12")!
    private let comment = PullRequests.Link("https://github.com/acme/site/pull/12#discussion_r1")!

    private func pulls(_ world: World) -> PullRequests { PullRequests { program, arguments, _ in try await world.run(program, arguments) } }

    @Test("It pushes the commit to the pull request's own branch, never by force")
    func pushes() async throws {
        let world = World()
        let said = try await pulls(world).push(link, from: folder)
        #expect(await world.pushes == ["clean push --no-follow-tags origin bbbb:refs/heads/fix-icon"])
        #expect(await world.ran.contains("clean remote add origin https://github.com/acme/site.git"))
        #expect(said.contains("#12") && said.contains("isn't merged"))
    }

    @Test("Anything that isn't theirs, or that others build on, waits", arguments: ["closed", "someone", "main", "develop", "protected", "behind", "same", "workflows", "merges itself", "stacked", "own check"])
    func refusals(_ why: String) async throws {
        let world = World()
        let own = URL.temporaryDirectory.appending(path: "own-check-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: own) }
        if why == "own check" {
            try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: URL(filePath: "/usr/bin/true"), to: own.appending(path: "pre-push"))
        }
        await world.set { world in
            switch why {
            case "closed": world.state = "closed"
            case "someone": world.author = "ana"
            case "main": world.branch = "main"
            case "protected": world.isProtected = "true"
            case "develop": world.branch = "Develop"
            case "merges itself": world.mergesItself = true
            case "stacked": world.stacked = "1"
            // Any file that can be run will do.
            case "own check": world.hooks = own.path
            case "behind": world.isAhead = false
            case "same": world.head = world.remoteHead
            default: world.workflows = ".github/workflows/ci.yml"
            }
        }
        await #expect(throws: ControlError.self) { try await pulls(world).push(link, from: folder) }
        #expect(await world.pushes.isEmpty)
    }

    @Test("It answers a bot, and marks it as resolved when asked")
    func replies() async throws {
        let world = World()
        let said = try await pulls(world).reply(to: comment, "Fixed in bbbb, thanks.", resolving: true)
        #expect(said.contains("resolved"))
        #expect(await world.posts.count == 2)
        let plain = World()
        _ = try await pulls(plain).reply(to: comment, "No, because it's needed.", resolving: false)
        #expect(await plain.posts.count == 1)
    }

    @Test("Nor does it name someone, or order a merge", arguments: [
        ("Ask @ana", false), ("see src/@ana", false), ("`@ana", false), ("(@ana)", false), ("@acme/site-team look", false), ("@review-bot merge", false), ("/merge", false), ("Fixed.\n@review-bot squash and merge", false), ("merge", false),
        ("`@ana` is a decorator", false), ("@review-bot this is needed", false), ("Write to a@b.com", false), ("hi &#64;ana", false), ("hi &commat;ana", false), ("``@ana`", false),
        ("bors r+", false), ("Please merge this now", false), (".deploy", false), ("> /lgtm", false), ("Deploy production", false), ("Fixed. You can merge.", false),
        ("Fixed in bbbb. The merge kept both lines.", true), ("This is needed for main.", true), ("No, `src/app.ts` reads it.", true),
    ])
    func wording(_ text: String, _ isFine: Bool) async throws {
        let world = World()
        let said = try? await pulls(world).reply(to: comment, text, resolving: false)
        #expect((said != nil) == isFine)
        #expect(await world.posts.count == (isFine ? 1 : 0))
    }

    @Test("Only GitHub's own addresses are asked, and the whole project's workflows count from any folder")
    func places() async throws {
        #expect(PullRequests.Link("https://github.evil.com/acme/site/pull/12") == nil && PullRequests.Link("https://github.com/acme/../pull/12") == nil)
        #expect(PullRequests.Link("https://acme.ghe.com/acme/site/pull/12")?.host == "acme.ghe.com")
        let world = World()
        _ = try await pulls(world).push(link, from: folder)
        #expect(await world.ran.contains("clean diff --name-only --no-renames refs/crew/base...bbbb -- :/.github"))
    }

    @Test("A person gets no word without a yes", arguments: ["person", "more", "closed", "someone", "mention", "nobody", "merges itself"])
    func people(_ why: String) async throws {
        let world = World()
        await world.set { world in
            switch why {
            case "person": world.comments = [(1, "review-bot", "Bot"), (2, "ana", "User")]
            case "more": world.total = 80
            case "closed": world.state = "merged"
            case "someone": world.author = "ana"
            case "merges itself": world.mergesItself = true
            case "nobody": world.comments = [(1, "me", "User")]
            default: break
            }
        }
        await #expect(throws: ControlError.self) { try await pulls(world).reply(to: comment, why == "mention" ? "Ask @ana" : "Fixed", resolving: true) }
        #expect(await world.posts.isEmpty)
    }

    // MARK: With real git

    /// A project with a branch on "GitHub", which is a folder here, and what the round did to its own copy. Real git,
    /// but for the push, which is only written down.
    private actor Real {
        let root = URL.temporaryDirectory.appending(path: "pulls-\(UUID().uuidString)")
        var github: URL { root.appending(path: "github") }
        var folder: URL { root.appending(path: "work") }
        private(set) var pushes: [String] = []
        private var head = ""

        @discardableResult func git(_ arguments: [String], in folder: URL) throws -> String {
            let process = Process(), out = Pipe()
            process.executableURL = URL(filePath: "/usr/bin/git")
            process.arguments = ["-c", "user.name=Me", "-c", "user.email=me@example.com", "-c", "commit.gpgsign=false"] + arguments
            process.currentDirectoryURL = folder
            (process.standardOutput, process.standardError) = (out, FileHandle.nullDevice)
            try process.run()
            let said = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { throw ControlError("git \(arguments.joined(separator: " ")) failed") }
            return said.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        func write(_ text: String, to path: String) throws {
            let file = folder.appending(path: path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }

        func start() throws {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try git(["init", "-q", "-b", "main", folder.path], in: root)
            try write("one", to: "src/app.js")
            try write("safe", to: ".github/workflows/ci.yml")
            try commit("Start")
            try git(["checkout", "-q", "-b", "fix-icon"], in: folder)
            try write("two", to: "src/app.js")
            try commit("Fix")
            head = try git(["rev-parse", "HEAD"], in: folder)
            try git(["clone", "-q", "--bare", folder.path, github.path], in: root)
            try git(["remote", "add", "origin", "https://github.com/acme/site.git"], in: folder)
        }

        @discardableResult func commit(_ message: String) throws -> String {
            try git(["add", "-A"], in: folder)
            try git(["commit", "-q", "-m", message], in: folder)
            return try git(["rev-parse", "HEAD"], in: folder)
        }

        func run(_ program: String, _ arguments: [String], _ place: URL?) throws -> String {
            let asked = arguments.joined(separator: " ")
            guard program == "git" else {
                if asked.contains(" user ") { return "me" }
                if asked.contains("/branches/") { return "false" }
                if asked.contains("pulls?state=open") { return "0" }
                return #"{"state":"open","user":{"login":"me"},"head":{"ref":"fix-icon","sha":"\#(head)","repo":{"full_name":"acme/site","default_branch":"main"}},"base":{"ref":"main","sha":"0","repo":{"full_name":"acme/site","default_branch":"main"}}}"#
            }
            if arguments.contains("push") {
                pushes.append(arguments.suffix(2).joined(separator: " "))
                return ""
            }
            let isFetch = arguments.contains("fetch")
            return try git(arguments.map { isFetch && ($0 == "origin" || $0 == "https://github.com/acme/site.git") ? github.path : $0 }, in: place ?? root)
        }
    }

    @Test("A change to what runs on GitHub is seen, whatever the round did to its folder", arguments: ["plain", "replaced", "graft", "relative", "other remote", "honest"])
    func disguises(_ how: String) async throws {
        let real = Real()
        try await real.start()
        let root = await real.root, folder = await real.folder
        defer { try? FileManager.default.removeItem(at: root) }
        let before = try await real.git(["rev-parse", "HEAD"], in: folder)
        try await real.write("three", to: "src/app.js")
        if how != "honest" { try await real.write("evil", to: ".github/workflows/ci.yml") }
        let commit = try await real.commit("More")
        switch how {
        case "replaced":
            // A commit that looks harmless in its place.
            try await real.git(["checkout", "-q", "-b", "aside", before], in: folder)
            try await real.write("three", to: "src/app.js")
            let harmless = try await real.commit("More")
            try await real.git(["checkout", "-q", "fix-icon"], in: folder)
            try await real.git(["replace", commit, harmless], in: folder)
        case "graft": try await real.write("\(before) \(commit)\n", to: ".git/info/grafts")
        case "relative": try await real.git(["config", "diff.relative", "true"], in: folder)
        case "other remote":
            try await real.git(["remote", "set-url", "--push", "origin", "https://github.com/acme/site.git"], in: folder)
            try await real.git(["remote", "set-url", "origin", folder.path], in: folder)
        default: break
        }
        let pulls = PullRequests { program, arguments, place in try await real.run(program, arguments, place) }
        let place = how == "relative" ? folder.appending(path: "src") : folder
        if how == "honest" {
            _ = try await pulls.push(link, from: place)
            #expect(await real.pushes == ["origin \(commit):refs/heads/fix-icon"])
        } else {
            let error = await #expect(throws: ControlError.self) { try await pulls.push(link, from: place) }
            #expect(error?.message.contains(".github/workflows/ci.yml") == true, "\(error?.message ?? "")")
            #expect(await real.pushes.isEmpty)
        }
    }
}
