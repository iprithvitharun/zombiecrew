import Darwin
import Foundation
import HarmonicCore

/// Makes the copies sessions work in when they don't work in the real folder (D42), and puts copies
/// away or in the original's place. Repos get a git worktree on `idea/<slug>`; any other folder gets an
/// instant APFS clone; a quick session that needs one (DeepSeek) gets an empty folder.
///
/// Everything here that moves a folder or puts one in the Trash checks `isDisposable` first, so a real
/// folder (a project's own, the home folder, one a session works in place) is never touched.
public enum Copies {
    public enum Failure: Error, LocalizedError {
        /// The folder is on a volume that can't clone (another disk, exFAT). We never copy gigabytes silently.
        case cannotClone(String)
        /// Asked to move or trash a folder the app didn't make (D42). Nothing was touched.
        case notACopy(String)
        /// A session that works in a real folder can't come back once that folder is gone (D42).
        case folderGone(String)

        public var errorDescription: String? {
            switch self {
            case .cannotClone(let folder):
                "“\(folder)” is on a drive that can't make instant copies. Move it to your Mac's disk to try ideas on it."
            case .notACopy(let folder):
                "“\(folder)” is a real folder, not a copy, so \(AppPaths.appName) leaves it where it is."
            case .folderGone(let folder):
                "Its folder is gone from \(folder)."
            }
        }
    }

    /// Where a new idea's copy will go, with the slug made unique. A closed session's place stays its own
    /// while it can still be reopened: `closed` has their folders, and git keeps a record of its worktrees.
    public static func plan(for project: Project, title: String, paths: AppPaths, closed: Set<String> = []) -> (
        slug: String, path: URL
    ) {
        let base = title.slugified
        let worktrees = project.isGitRepository ? worktreeNames(of: URL(filePath: project.path)) : []
        var slug = base
        var number = 2
        while project.ideas.contains(where: { $0.slug == slug })
            || worktrees.contains(slug) || closed.contains(destination(for: project, slug: slug, paths: paths).path)
            || FileManager.default.fileExists(
                atPath: destination(for: project, slug: slug, paths: paths).path)
        {
            slug = "\(base)-\(number)"
            number += 1
        }
        return (slug, destination(for: project, slug: slug, paths: paths))
    }

    /// What the folders of a repo's worktrees are called, as git has them on record, even if one is in the
    /// Trash. Only the names: git spells a path its own way, such as `/private/var` for `/var`.
    private static func worktreeNames(of repo: URL) -> Set<String> {
        let records = repo.appending(path: ".git/worktrees")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: records.path)) ?? []
        return Set(
            names.compactMap { name in
                // Each names the `.git` file inside its worktree.
                (try? String(contentsOf: records.appending(path: "\(name)/gitdir"), encoding: .utf8))
                    .map { URL(filePath: $0.trimmingCharacters(in: .whitespacesAndNewlines)).deletingLastPathComponent().lastPathComponent }
            })
    }

    /// Makes the copy at `path`. Returns the branch for repo ideas. `source` is another copy of the project
    /// to start from: a helper starts from the work of the session that asked for it (D57).
    public static func make(for project: Project, slug: String, at path: URL, from source: URL? = nil) async throws -> String? {
        try FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
        if project.kind == .quick {
            try FileManager.default.createDirectory(at: path, withIntermediateDirectories: false)
            return nil
        }
        let original = URL(filePath: project.path)
        if project.isGitRepository {
            let branch = try await freeBranchName("idea/\(slug)", in: original)
            let start = if let source { try await [commit(in: source)] } else { [String]() }
            try await Shell.git(["worktree", "add", "-b", branch, path.path] + start, in: original)
            return branch
        }
        guard clonefile((source ?? original).path, path.path, 0) == 0 else {
            if errno == EXDEV || errno == ENOTSUP { throw Failure.cannotClone(project.name) }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        return nil
    }

    /// The last commit in a repo folder.
    public static func commit(in folder: URL) async throws -> String {
        try await Shell.git(["rev-parse", "--verify", "HEAD"], in: folder)
    }

    /// Whether a repo folder has changes that aren't committed, so a new worktree wouldn't have them.
    public static func hasUncommittedChanges(in folder: URL) async -> Bool {
        (try? await Shell.git(["status", "--porcelain"], in: folder))?.isEmpty == false
    }

    /// Whether anything was changed in a copy since it was made, at `start`. When it can't tell, it says yes, because
    /// the answer decides whether the copy may be put away.
    public static func hasChanges(in copy: URL, of project: Project, startingAt commit: String?, since start: Date) async -> Bool {
        if project.isGitRepository {
            guard let commit, let now = try? await self.commit(in: copy), now == commit,
                let status = try? await Shell.git(["status", "--porcelain"], in: copy)
            else { return true }
            return !status.isEmpty
        }
        // When something last changed about each file and folder, which no program can set. Adding, deleting
        // or renaming one changes the folder it's in.
        func isChanged(_ item: URL) -> Bool {
            guard let changed = try? item.resourceValues(forKeys: [.attributeModificationDateKey]).attributeModificationDate
            else { return true }
            return changed > start
        }
        var isUnreadable = false
        guard !isChanged(copy),
            let items = FileManager.default.enumerator(
                at: copy, includingPropertiesForKeys: [.attributeModificationDateKey],
                errorHandler: { _, _ in
                    isUnreadable = true
                    return false
                })
        else { return true }
        while let item = items.nextObject() as? URL {
            if isChanged(item) { return true }
        }
        return isUnreadable
    }

    /// Whether `idea`'s folder is a copy the app made, which it may put in the Trash or in the
    /// original's place (D42). Fails closed: never a session that works in place, and never the home
    /// folder, the shared folder for sessions with no project, the project's own folder or a folder holding either, however the path is spelled.
    public static func isDisposable(_ idea: Idea, of project: Project) -> Bool {
        guard !idea.isInPlace else { return false }
        let copy = canonical(idea.copyPath)
        guard copy != "/", !copy.isEmpty else { return false }
        for kept in [canonical(NSHomeDirectory()), canonical(AppPaths.workspace.path), canonical(project.path)] where kept == copy || kept.hasPrefix(copy + "/") {
            return false
        }
        return isWhereCopiesGo(copy)
    }

    /// A copy only ever lives where `plan` puts one: `<data>/Worktrees/<project>/<slug>`,
    /// `<data>/Quick Sessions/<slug>`, or `<project>.ideas/<slug>` beside the project. A saved path
    /// anywhere else isn't treated as the app's, even if a real folder has since appeared there.
    static func isWhereCopiesGo(_ copy: String) -> Bool {
        let parts = URL(filePath: copy).pathComponents
        guard parts.count >= 3 else { return false }
        let parent = parts[parts.count - 2]
        let grandparent = parts[parts.count - 3]
        return parent.hasSuffix(".ideas") || parent == "Quick Sessions" || grandparent == "Worktrees"
    }

    /// Puts back `inPlace` on sessions saved without it, open and closed. On 24 Dec 2026 every session
    /// from before 19 Dec had lost it; an app from before D42 saving the library would do that, but the
    /// cause wasn't found. A session in a real folder then passes for a copy: it can't be reopened, and
    /// another session can start in its project's folder. Copies live only where `isDisposable` says,
    /// so any other folder is a real one.
    public static func restoringInPlace(_ file: LibraryFile) -> LibraryFile {
        var file = file
        for project in file.projects {
            func restore(_ idea: inout Idea) {
                if idea.inPlace == nil, !isDisposable(idea, of: project) { idea.inPlace = true }
            }
            if let index = file.projects.firstIndex(where: { $0.id == project.id }) {
                for idea in file.projects[index].ideas.indices { restore(&file.projects[index].ideas[idea]) }
            }
            for closed in file.closed.indices where file.closed[closed].projectID == project.id {
                restore(&file.closed[closed].idea)
            }
        }
        return file
    }

    /// A path with `..`, `.` and symlinks resolved, so two spellings of one folder compare equal.
    public static func canonical(_ path: String) -> String {
        URL(filePath: path).standardizedFileURL.resolvingSymlinksInPath().path
    }

    /// Locks a repo idea's worktree before its folder goes to the Trash, so `git worktree prune` at
    /// launch keeps git's record of it and the folder can be put back days later (D39).
    public static func lock(_ idea: Idea, of project: Project) async {
        guard isDisposable(idea, of: project), project.isGitRepository, FileManager.default.fileExists(atPath: idea.copyPath)
        else { return }
        _ = try? await Shell.git(
            ["worktree", "lock", "--reason", "Closed in \(AppPaths.appName); reopening it puts it back", idea.copyPath],
            in: URL(filePath: project.path))
    }

    /// Puts a closed idea's copy back where it was (D39): from the Trash if it's still there, else a
    /// fresh copy (a repo idea's worktree on its own branch, so committed work comes back). Returns
    /// whether the files themselves came back.
    /// A session that worked in place comes back in that same folder, or not at all: its conversation
    /// belongs to the folder, so no new one is ever made for it (D42).
    @discardableResult
    public static func reopen(_ closed: ClosedIdea, in project: Project) async throws -> Bool {
        let idea = closed.idea
        let copy = URL(filePath: idea.copyPath)
        let original = URL(filePath: project.path)
        if idea.isInPlace {
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: copy.path, isDirectory: &isFolder), isFolder.boolValue else {
                throw Failure.folderGone(copy.path)
            }
            return true
        }
        guard isDisposable(idea, of: project) else { throw Failure.notACopy(copy.path) }
        if FileManager.default.fileExists(atPath: copy.path) { return true }
        if let trashed = closed.trashedPath, FileManager.default.fileExists(atPath: trashed) {
            try move(URL(filePath: trashed), to: copy)
            if project.isGitRepository {
                _ = try? await Shell.git(["worktree", "unlock", copy.path], in: original)
                _ = try? await Shell.git(["worktree", "repair", copy.path], in: original)
            }
            return true
        }
        // The Trash was emptied.
        try FileManager.default.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
        if project.kind == .quick {
            try FileManager.default.createDirectory(at: copy, withIntermediateDirectories: false)
        } else if project.isGitRepository, let branch = idea.branch {
            _ = try? await Shell.git(["worktree", "unlock", copy.path], in: original)
            _ = try? await Shell.git(["worktree", "prune"], in: original)
            let exists =
                (try? await Shell.git(["rev-parse", "--verify", "--quiet", "refs/heads/\(branch)"], in: original))
                != nil
            try await Shell.git(
                exists ? ["worktree", "add", copy.path, branch] : ["worktree", "add", "-b", branch, copy.path],
                in: original)
        } else {
            guard clonefile(original.path, copy.path, 0) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
        }
        return false
    }

    /// Lets git forget a closed idea's worktree for good, once it's no longer offered for reopening.
    public static func forget(_ closed: ClosedIdea, in project: Project) async {
        guard isDisposable(closed.idea, of: project), project.isGitRepository else { return }
        let original = URL(filePath: project.path)
        _ = try? await Shell.git(["worktree", "unlock", closed.idea.copyPath], in: original)
        _ = try? await Shell.git(["worktree", "prune"], in: original)
    }

    /// Moves an idea's copy to the Trash and returns where it went, so it can be put back.
    /// Repo worktrees are locked first (`lock`), so git keeps them until they're reopened or forgotten.
    /// Refuses anything that isn't a copy (D42).
    public static func discard(_ idea: Idea, of project: Project) throws -> URL? {
        guard isDisposable(idea, of: project) else { throw Failure.notACopy(idea.copyPath) }
        let copy = URL(filePath: idea.copyPath)
        guard FileManager.default.fileExists(atPath: copy.path) else { return nil }
        var trashed: NSURL?
        try FileManager.default.trashItem(at: copy, resultingItemURL: &trashed)
        tidy(after: copy)
        return trashed as URL?
    }

    /// Puts something back where it was before `discard` or `keep`.
    public static func restore(_ trashed: URL, to path: String) throws {
        try move(trashed, to: URL(filePath: path))
    }

    /// Keeps a folder idea: the original goes to the Trash and the copy takes its place.
    /// Returns where the original went. Repo ideas are kept by their agent merging instead.
    public static func keep(_ idea: Idea, of project: Project) throws -> URL {
        guard isDisposable(idea, of: project), canonical(project.path) != canonical(NSHomeDirectory()) else {
            throw Failure.notACopy(idea.copyPath)
        }
        let original = URL(filePath: project.path)
        var trashed: NSURL?
        try FileManager.default.trashItem(at: original, resultingItemURL: &trashed)
        guard let trashed = trashed as URL? else { throw CocoaError(.fileWriteUnknown) }
        do {
            try FileManager.default.moveItem(at: URL(filePath: idea.copyPath), to: original)
        } catch {
            try? restore(trashed, to: project.path)
            throw error
        }
        tidy(after: URL(filePath: idea.copyPath))
        return trashed
    }

    /// Undoes `keep`: the kept copy goes back to being an idea, and the original returns.
    public static func undoKeep(_ idea: Idea, of project: Project, original trashed: URL) throws {
        guard isDisposable(idea, of: project) else { throw Failure.notACopy(idea.copyPath) }
        let kept = URL(filePath: project.path)
        let copy = URL(filePath: idea.copyPath)
        try move(kept, to: copy)
        do {
            try restore(trashed, to: project.path)
        } catch {
            try? FileManager.default.moveItem(at: copy, to: kept)
            throw error
        }
    }

    /// Forgets worktrees whose folders were put in the Trash.
    public static func prune(_ project: Project) async {
        guard project.isGitRepository else { return }
        _ = try? await Shell.git(["worktree", "prune"], in: URL(filePath: project.path))
    }

    private static func move(_ item: URL, to destination: URL) throws {
        try FileManager.default.createDirectory(
            at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: item, to: destination)
    }

    /// Removes the folder that held a copy once it's empty, so `<folder>.ideas` doesn't linger.
    /// `rmdir` leaves a folder with anything in it alone.
    private static func tidy(after copy: URL) {
        _ = rmdir(copy.deletingLastPathComponent().path)
    }

    private static func destination(for project: Project, slug: String, paths: AppPaths) -> URL {
        if project.kind == .quick { return URL(filePath: project.path).appending(path: slug) }
        return project.isGitRepository
            ? paths.worktree(project: project, slug: slug) : AppPaths.clone(project: project, slug: slug)
    }

    private static func freeBranchName(_ name: String, in repo: URL) async throws -> String {
        var candidate = name
        var number = 2
        while (try? await Shell.git(["rev-parse", "--verify", "--quiet", "refs/heads/\(candidate)"], in: repo)) != nil {
            candidate = "\(name)-\(number)"
            number += 1
        }
        return candidate
    }
}
