import Foundation
import HarmonicCore

/// Looks at a folder the user opened and describes it as a project.
public enum ProjectInspector {
    public static func project(at url: URL, hue: String) async -> Project {
        Project(
            name: url.lastPathComponent, path: url.path, kind: kind(of: url), hue: hue,
            baseBranch: await baseBranch(of: url))
    }

    /// The checked-out branch, or nil when the folder isn't a repo with at least one commit
    /// (a worktree needs a commit to start from; anything else gets an APFS clone).
    static func baseBranch(of url: URL) async -> String? {
        guard FileManager.default.fileExists(atPath: url.appending(path: ".git").path) else { return nil }
        guard let branch = try? await Shell.git(["rev-parse", "--abbrev-ref", "HEAD"], in: url) else { return nil }
        return branch == "HEAD" ? nil : branch
    }

    /// A guess from the files in the folder and one level down. Only picks the glyph.
    static func kind(of url: URL) -> ProjectKind {
        let extensions = Set(files(in: url, depth: 2).map { $0.pathExtension.lowercased() })
        let names = Set(files(in: url, depth: 1).map { $0.lastPathComponent.lowercased() })
        if !names.isDisjoint(with: [
            "package.json", "index.html", "vite.config.ts", "next.config.js", "astro.config.mjs",
        ]) {
            return .website
        }
        if !extensions.isDisjoint(with: ["mp4", "mov", "m4v", "prproj", "fcpxml", "drp", "aep"]) { return .video }
        if !extensions.isDisjoint(with: ["stl", "3mf", "obj", "usdz", "scad", "step", "blend", "f3d"]) {
            return .model3D
        }
        if !extensions.isDisjoint(with: ["key", "pptx", "pdf"]) { return .deck }
        if !extensions.isDisjoint(with: ["html", "css"]) { return .website }
        return .folder
    }

    private static func files(in url: URL, depth: Int) -> [URL] {
        guard depth > 0,
            let items = try? FileManager.default.contentsOfDirectory(
                at: url, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)
        else { return [] }
        return items.flatMap { item -> [URL] in
            let isDirectory = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            guard isDirectory else { return [item] }
            return item.lastPathComponent == "node_modules" ? [] : files(in: item, depth: depth - 1)
        }
    }
}
