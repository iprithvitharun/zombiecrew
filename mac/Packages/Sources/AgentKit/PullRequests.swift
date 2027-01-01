import Foundation

/// What a job's round may do to the user's own pull requests without asking, once they've said so (D67): bring the
/// branch up to date, and answer review bots. The app does it, after looking on GitHub that it's really theirs.
/// Never a merge, never a forced push, and never a word to a person.
public struct PullRequests: Sendable {
    /// Runs `git` or `gh` with the user's own setup, and returns what it prints.
    public typealias Run = @Sendable (_ program: String, _ arguments: [String], _ folder: URL?) async throws -> String

    private let run: Run

    public init(run: @escaping Run) { self.run = run }

    /// `https://github.com/acme/site/pull/12`, with or without a comment's `#discussion_r345`.
    public struct Link: Equatable, Sendable {
        public let host: String
        public let repository: String
        public let number: Int
        public let comment: Int?

        public init?(_ text: String) {
            // `gh` can hand a token to any server it's told to ask, so only GitHub's own.
            guard let match = text.wholeMatch(of: /https:\/\/([A-Za-z0-9.-]+)\/([\w.-]+\/[\w.-]+)\/pull\/(\d+)(?:\/[a-z]*)?(?:#(?:discussion_)?r(\d+))?/),
                let number = Int(match.output.3), match.output.1.lowercased() == "github.com" || match.output.1.lowercased().hasSuffix(".ghe.com"),
                !match.output.2.split(separator: "/").contains(where: { $0.allSatisfy { $0 == "." } })
            else { return nil }
            (host, repository) = (match.output.1.lowercased(), String(match.output.2))
            (self.number, comment) = (number, match.output.4.flatMap { Int($0) })
        }
    }

    // MARK: Pushing

    private struct Pull: Decodable {
        struct Repository: Decodable {
            let full_name: String
            let default_branch: String
        }
        struct Side: Decodable {
            let ref: String
            let sha: String
            let repo: Repository?
        }
        struct Author: Decodable { let login: String }
        struct AutoMerge: Decodable {}
        let state: String
        let user: Author?
        let auto_merge: AutoMerge?
        let head: Side
        let base: Side
    }

    /// Branches that others build on, whatever the repository calls its main one.
    private static let shared: Set = ["main", "master", "trunk", "develop", "development", "dev", "staging", "production", "release"]

    /// Pushes what's committed in `folder` to the pull request's branch.
    public func push(_ link: Link, from folder: URL) async throws -> String {
        let me = Self.last(try await gh(link, ["user", "--jq", ".login"]))
        let pull = try decode(Pull.self, await gh(link, ["repos/\(link.repository)/pulls/\(link.number)"]))
        guard pull.state == "open" else { throw ControlError("#\(link.number) isn't open any more, so nothing was pushed.") }
        guard let author = pull.user?.login, author.caseInsensitiveCompare(me) == .orderedSame else {
            throw waits("#\(link.number) isn't the user's own: \(pull.user?.login ?? "someone else") opened it.")
        }
        guard pull.auto_merge == nil else { throw waits("#\(link.number) merges by itself once its checks pass, so a push could merge it.") }
        guard let home = pull.head.repo, let base = pull.base.repo else { throw ControlError("The repository #\(link.number) comes from is gone.") }
        let branch = pull.head.ref
        guard branch != home.default_branch, !Self.shared.contains(branch.lowercased()), !(branch == pull.base.ref && home.full_name == base.full_name) else {
            throw waits("Its branch is `\(branch)`, which others build on.")
        }
        let name = branch.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? branch
        guard Self.last(try await gh(link, ["repos/\(home.full_name)/branches/\(name)", "--jq", ".protected"])) == "false" else {
            throw waits("`\(branch)` is a protected branch.")
        }
        // Pushing another pull request's commits to the branch it goes into would merge that one.
        guard Self.last(try await gh(link, ["repos/\(home.full_name)/pulls?state=open&per_page=1&base=\(name)", "--jq", "length"])) == "0" else {
            throw waits("Another open pull request goes into `\(branch)`, and a push there could merge it.")
        }

        let top = Self.last(try await run("git", ["rev-parse", "--show-toplevel"], folder))
        let common = Self.last(try await run("git", ["rev-parse", "--path-format=absolute", "--git-common-dir"], folder))
        let commit = Self.last(try await run("git", ["rev-parse", "HEAD"], folder))
        guard commit != pull.head.sha else { throw ControlError("There's nothing new to push: #\(link.number) has your last commit already.") }
        let hooks = Self.last(try await run("git", ["rev-parse", "--path-format=absolute", "--git-path", "hooks"], folder))
        let clean = FileManager.default.temporaryDirectory.appending(path: "crew-push-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: clean) }
        let git = try await cleanGit(at: clean, objects: URL(filePath: common), workingIn: URL(filePath: top), link.host)
        try await checkHooks(hooks, against: git)
        func address(_ repository: String) -> String { "https://\(link.host)/\(repository).git" }
        // Called `origin`, as in the user's own copies: hooks look for that.
        _ = try await git(["remote", "add", "origin", address(home.full_name)])
        _ = try await git(["fetch", "--quiet", "--no-tags", "origin", "+refs/heads/\(branch):refs/crew/head"])
        _ = try await git(["fetch", "--quiet", "--no-tags", address(base.full_name), "+refs/heads/\(pull.base.ref):refs/crew/base"])
        guard Self.last(try await git(["rev-parse", "refs/crew/head"])) == pull.head.sha else {
            throw ControlError("Nothing was pushed: `\(branch)` changed on GitHub just now. Run it again.")
        }
        guard (try? await git(["merge-base", "--is-ancestor", pull.head.sha, commit])) != nil else {
            throw ControlError("Nothing was pushed: `\(branch)` on GitHub has commits that aren't here. Merge them in first, without a rebase, and run this where the commits are.")
        }
        // What it changes there would run on GitHub, with the repository's secrets.
        let automation = try await git(["diff", "--name-only", "--no-renames", "refs/crew/base...\(commit)", "--", ":/.github"])
        guard automation.isEmpty else {
            throw waits("It changes what runs on GitHub (\(automation.split(separator: "\n").prefix(3).joined(separator: ", "))).")
        }
        _ = try await git(["push", "--no-follow-tags", "origin", "\(commit):refs/heads/\(branch)"])
        return "Pushed \(commit.prefix(9)) to `\(branch)`, #\(link.number). It isn't merged. Say so in your notes, and in your report if you write one."
    }

    /// Git in a repository of the app's own, which only borrows the folder's commits. The round can change its folder's
    /// settings, remotes, tags and what a commit seems to hold, so nothing is read or pushed through those (D67). The
    /// user's own settings count as always, and so do the hooks that this Mac gives every new repository.
    private func cleanGit(at clean: URL, objects common: URL, workingIn top: URL, _ host: String) async throws -> (_ arguments: [String]) async throws -> String {
        let files = FileManager.default
        try files.createDirectory(at: clean, withIntermediateDirectories: true)
        _ = try await run("git", ["init", "--quiet", clean.path], clean)
        let its = clean.appending(path: ".git", directoryHint: .isDirectory)
        try files.createDirectory(at: its.appending(path: "objects/info"), withIntermediateDirectories: true)
        try Data((common.appending(path: "objects").path + "\n").utf8).write(to: its.appending(path: "objects/info/alternates"))
        // As the same account that was asked whose pull request it is.
        let helper = "credential.https://\(host).helper"
        let before = ["--git-dir", its.path, "--work-tree", top.path, "-c", "\(helper)=", "-c", "\(helper)=!gh auth git-credential", "-c", "core.commitGraph=false"]
        let run = run
        return { try await run("git", before + $0, top) }
    }

    /// A project can have a check of its own before a push. It's never skipped, and never run here either: a round can
    /// write one. So that push is the user's to allow.
    private func checkHooks(_ folder: String, against git: (_ arguments: [String]) async throws -> String) async throws {
        let own = Self.last(try await git(["rev-parse", "--path-format=absolute", "--git-path", "hooks"]))
        let hook = URL(filePath: folder).appending(path: "pre-push").path
        guard FileManager.default.isExecutableFile(atPath: hook) else { return }
        guard FileManager.default.contentsEqual(atPath: hook, andPath: URL(filePath: own).appending(path: "pre-push").path) else {
            throw waits("This project runs a check of its own before a push.")
        }
    }

    // MARK: Answering a review bot

    private struct Threads: Decodable {
        struct Named: Decodable { let login: String }
        struct AutoMerge: Decodable {}
        struct Author: Decodable {
            let login: String
            let __typename: String
        }
        struct Comment: Decodable {
            let databaseId: Int?
            let author: Author?
        }
        struct List<Item: Decodable>: Decodable {
            let totalCount: Int
            let nodes: [Item]
        }
        struct Thread: Decodable {
            let id: String
            let comments: List<Comment>
        }
        struct Pull: Decodable {
            let state: String
            let author: Named?
            let autoMergeRequest: AutoMerge?
            let reviewThreads: List<Thread>
        }
        struct Repository: Decodable { let pullRequest: Pull? }
        struct Answer: Decodable {
            let viewer: Named
            let repository: Repository?
        }
        let data: Answer
    }

    private static let threads = """
        query($owner: String!, $name: String!, $number: Int!) { viewer { login } repository(owner: $owner, name: $name) { pullRequest(number: $number) { \
        state author { login } autoMergeRequest { enabledAt } reviewThreads(first: 100) { totalCount nodes { id comments(first: 50) { totalCount nodes { databaseId author { login __typename } } } } } } } }
        """

    /// Answers a review comment, when only bots and the user have written there.
    public func reply(to link: Link, _ text: String, resolving: Bool) async throws -> String {
        guard let comment = link.comment else {
            throw ControlError("Give the link of the review comment itself, which ends in #discussion_r and a number.")
        }
        let parts = link.repository.split(separator: "/")
        let found = try decode(
            Threads.self,
            await gh(link, ["graphql", "-f", "query=\(Self.threads)", "-f", "owner=\(parts[0])", "-f", "name=\(parts[1])", "-F", "number=\(link.number)"])).data
        guard let pull = found.repository?.pullRequest else { throw ControlError("GitHub doesn't show #\(link.number) to this account.") }
        guard pull.state == "OPEN" else { throw ControlError("#\(link.number) isn't open any more, so nothing was posted.") }
        guard pull.author?.login.caseInsensitiveCompare(found.viewer.login) == .orderedSame else {
            throw waits("#\(link.number) isn't the user's own: \(pull.author?.login ?? "someone else") opened it.")
        }
        guard let thread = pull.reviewThreads.nodes.first(where: { $0.comments.nodes.contains { $0.databaseId == comment } }), let first = thread.comments.nodes.first?.databaseId
        else { throw ControlError("That comment isn't in a review thread of #\(link.number) that can be answered from here.") }
        let people = thread.comments.nodes.filter { $0.author?.__typename != "Bot" && $0.author?.login.caseInsensitiveCompare(found.viewer.login) != .orderedSame }
        guard people.isEmpty, thread.comments.totalCount == thread.comments.nodes.count, thread.comments.nodes.contains(where: { $0.author?.__typename == "Bot" }) else {
            throw waits("\(people.first?.author?.login ?? "A person") has written there, and only bots are answered without a yes.")
        }
        guard pull.autoMergeRequest == nil else { throw waits("#\(link.number) merges by itself once everything is settled, so an answer could merge it.") }
        // The answer is in the bot's own thread, so it needs no name. In any form, one would notify somebody.
        guard text.firstMatch(of: /@|&(#|commat)/) == nil else { throw ControlError("It has an @ in it, which could notify someone. Write it without.") }
        guard text.firstMatch(of: /(?im)^\W*[\/!.]\s*\w|^\W*(bors|please\s+)?\s*(squash|merge|automerge|queue|enqueue|land|ship|approve|deploy|release|r\+)\b|\bbors\b|\b(please|you can|go ahead and)\s+(squash|merge|deploy|approve|release)\b/) == nil else {
            throw waits("A bot could take that for an order to merge or deploy.")
        }
        let posted = try await gh(link, ["-X", "POST", "repos/\(link.repository)/pulls/\(link.number)/comments/\(first)/replies", "-f", "body=\(text)", "--jq", ".html_url"])
        guard resolving else { return "Posted: \(posted)" }
        do {
            _ = try await gh(link, ["graphql", "-f", "query=mutation($thread: ID!) { resolveReviewThread(input: { threadId: $thread }) { thread { isResolved } } }", "-f", "thread=\(thread.id)"])
        } catch { return "Posted: \(posted)\nIt couldn't be marked as resolved. \(error.localizedDescription.prefix(200))" }
        return "Posted and marked as resolved: \(posted)"
    }

    // MARK: Asking GitHub

    private func gh(_ link: Link, _ arguments: [String]) async throws -> String { try await run("gh", ["api", "--hostname", link.host] + arguments, nil) }

    /// Anything the shell says before the answer is left out.
    private static func last(_ text: String) -> String { text.split(whereSeparator: \.isNewline).last.map(String.init) ?? "" }

    private func decode<Value: Decodable>(_ type: Value.Type, _ text: String) throws -> Value {
        let json = text.firstIndex(of: "{").map { String(text[$0...]) } ?? text
        guard let value = try? JSONDecoder().decode(type, from: Data(json.utf8)) else {
            throw ControlError("GitHub's answer couldn't be read: \(text.prefix(200))")
        }
        return value
    }

    private func waits(_ why: String) -> ControlError {
        ControlError("\(why) That waits for the user's yes: put it in your report.")
    }
}
