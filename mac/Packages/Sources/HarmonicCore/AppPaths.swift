import Foundation

/// Every place the app writes to. Kept apart from the old app's `~/Harmonic`.
public struct AppPaths: Sendable {
    public let root: URL

    public init(root: URL = .applicationSupportDirectory.appending(path: dataFolder, directoryHint: .isDirectory)) {
        self.root = root
    }

    /// Named in Config/Brand.xcconfig and read from Info.plist (D29); tests and tools get the default.
    /// The app was called Harmonic Next until 16 Dec 2026. A Mac that already has that folder and not
    /// the new one keeps using it: worktrees, Claude's conversations (keyed by folder path) and the
    /// folder-trust answer all point into it, so moving it would break every existing session.
    public static var dataFolder: String {
        let name = (Bundle.main.object(forInfoDictionaryKey: "AppDataFolder") as? String) ?? ""
        let chosen = name.isEmpty ? "ZombieCrew" : name
        let support = URL.applicationSupportDirectory
        let exists = { (folder: String) in
            FileManager.default.fileExists(atPath: support.appending(path: folder).path)
        }
        return !exists(chosen) && exists(legacyDataFolder) ? legacyDataFolder : chosen
    }

    public static let legacyDataFolder = "Harmonic Next"

    /// The app's name for text inside the packages (the app itself uses AppInfo.name).
    public static var appName: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let name = (info["CFBundleDisplayName"] as? String) ?? (info["CFBundleName"] as? String) ?? ""
        // Tests and tools run inside xctest or swift, whose bundle names aren't ours.
        return Bundle.main.bundlePath.hasSuffix(".app") && !name.isEmpty ? name : "ZombieCrew"
    }

    public var library: URL { root.appending(path: "library.json") }
    /// Holds the `crew` script that each idea's terminal has on its PATH.
    public var bin: URL { root.appending(path: "bin", directoryHint: .isDirectory) }
    public var helper: URL { bin.appending(path: "crew") }
    /// The command's name before D43, kept as a link to `crew` for conversations that learned it.
    public var legacyHelper: URL { bin.appending(path: "harmonic") }
    public var claudeSettings: URL { root.appending(path: "hooks/claude-settings.json") }
    /// The same for the front desk, which may run every `crew` command: the app checks who's speaking (D63).
    public var deskSettings: URL { root.appending(path: "hooks/desk-settings.json") }
    /// The same for a job's rounds, which ask the app before they use a tool that could send something (D63).
    public var roundSettings: URL { root.appending(path: "hooks/round-settings.json") }
    /// Agents' hooks drop one small file here per event; the app reads and deletes them.
    public var inbox: URL { root.appending(path: "inbox", directoryHint: .isDirectory) }
    /// The `crew` command leaves its requests here and waits for the app's reply in `replies` (D31).
    public var requests: URL { root.appending(path: "requests", directoryHint: .isDirectory) }
    public var replies: URL { root.appending(path: "replies", directoryHint: .isDirectory) }
    /// A downloaded update waits here, checked, until the app quits (D29).
    public var updates: URL { root.appending(path: "Updates", directoryHint: .isDirectory) }
    /// Sessions with no project each get an empty folder in here.
    public var quickSessions: URL { root.appending(path: "Quick Sessions", directoryHint: .isDirectory) }

    /// Where sessions with no project work, together, like terminal tabs: `~/ZombieCrew`. Claude Code
    /// remembers its trust answer for this folder, which it never does for the home folder, so it asks
    /// only once. Sessions started before 18 Dec 2026 keep working in the home folder.
    public static var workspace: URL { .homeDirectory.appending(path: appName, directoryHint: .isDirectory) }

    /// The front desk's own folder, where it works: the user's directions, its notes, and a folder for each
    /// job (D62). The trust answer for the workspace covers it.
    public static var frontDesk: URL { workspace.appending(path: "Front Desk", directoryHint: .isDirectory) }
    /// A copy of the directions for agents to read. The app writes it, and never reads it back.
    public static var directions: URL { frontDesk.appending(path: "Directions.md") }
    public static let notesName = "Notes.md"
    /// `name` comes from `Job.name(from:)`, so it's a single folder.
    public static func folder(ofJob name: String) -> URL { frontDesk.appending(path: name, directoryHint: .isDirectory) }

    /// Where a repo idea's worktree goes.
    public func worktree(project: Project, slug: String) -> URL {
        root.appending(path: "Worktrees/\(project.name)-\(project.id.uuidString.prefix(4))/\(slug)")
    }

    /// Where a folder idea's APFS clone goes: next to the original, so the clone stays on the same volume.
    public static func clone(project: Project, slug: String) -> URL {
        URL(filePath: project.path).deletingLastPathComponent()
            .appending(path: "\(project.name).ideas/\(slug)")
    }
}
