import Darwin
import Foundation
import HarmonicCore

/// Gives each idea its own copy of the project, and puts copies away or in the original's place.
/// Repos get a git worktree on `idea/<slug>`; any other folder gets an instant APFS clone;
/// a quick session (no project) gets an empty folder.
public enum Copies {
    public enum Failure: Error, LocalizedError {
        /// The folder is on a volume that can't clone (another disk, exFAT). We never copy gigabytes silently.
        case cannotClone(String)

        public var errorDescription: String? {
            switch self {
            case .cannotClone(let folder):
                "“\(folder)” is on a drive that can't make instant copies. Move it to your Mac's disk to try ideas on it."
            }
        }
    }

    /// Where a new idea's copy will go, with the slug made unique.
    public static func plan(for project: Project, title: String, paths: AppPaths) -> (slug: String, path: URL) {
        let base = title.slugified
        var slug = base
        var number = 2
        while project.ideas.contains(where: { $0.slug == slug })
            || FileManager.default.fileExists(
                atPath: destination(for: project, slug: slug, paths: paths).path)
        {
            slug = "\(base)-\(number)"
            number += 1
        }
        return (slug, destination(for: project, slug: slug, paths: paths))
    }

    /// Makes the copy at `path`. Returns the branch for repo ideas.
    public static func make(for project: Project, slug: String, at path: URL) async throws -> String? {
        try FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
        if project.kind == .quick {
            try FileManager.default.createDirectory(at: path, withIntermediateDirectories: false)
            return nil
        }
        let original = URL(filePath: project.path)
        if project.isGitRepository {
            let branch = try await freeBranchName("idea/\(slug)", in: original)
            try await Shell.git(["worktree", "add", "-b", branch, path.path], in: original)
            return branch
        }
        guard clonefile(original.path, path.path, 0) == 0 else {
            if errno == EXDEV || errno == ENOTSUP { throw Failure.cannotClone(project.name) }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        return nil
    }

    /// Locks a repo idea's worktree before its folder goes to the Trash, so `git worktree prune` at
    /// launch keeps git's record of it and the folder can be put back days later (D39).
    public static func lock(_ idea: Idea, of project: Project) async {
        guard project.isGitRepository, FileManager.default.fileExists(atPath: idea.copyPath) else { return }
        _ = try? await Shell.git(
            ["worktree", "lock", "--reason", "Closed in \(AppPaths.appName); reopening it puts it back", idea.copyPath],
            in: URL(filePath: project.path))
    }

    /// Puts a closed idea's copy back where it was (D39): from the Trash if it's still there, else a
    /// fresh copy (a repo idea's worktree on its own branch, so committed work comes back). Returns
    /// whether the files themselves came back.
    @discardableResult
    public static func reopen(_ closed: ClosedIdea, in project: Project) async throws -> Bool {
        let idea = closed.idea
        let copy = URL(filePath: idea.copyPath)
        let original = URL(filePath: project.path)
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
        guard project.isGitRepository else { return }
        let original = URL(filePath: project.path)
        _ = try? await Shell.git(["worktree", "unlock", closed.idea.copyPath], in: original)
        _ = try? await Shell.git(["worktree", "prune"], in: original)
    }

    /// Moves an idea's copy to the Trash and returns where it went, so it can be put back.
    /// Repo worktrees are locked first (`lock`), so git keeps them until they're reopened or forgotten.
    public static func discard(_ idea: Idea) throws -> URL? {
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
