import Foundation

/// What kind of folder a project is. Only changes its glyph and colour; every project works the same,
/// except `quick`: the home for sessions with no project, which work in the home folder (D42).
public enum ProjectKind: String, Codable, CaseIterable, Sendable {
    case website, video, model3D, deck, folder, quick
}

/// The agent CLIs Harmonic can run.
public enum AgentKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case claude, codex, deepseek

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex"
        case .deepseek: "DeepSeek"
        }
    }
}

/// What an idea's agent is doing. Runtime only: rebuilt from hooks, never saved.
public enum IdeaStatus: String, Codable, CaseIterable, Sendable {
    case working, needsYou, done, failed, idle
}

/// One session in a project: its agent, and the folder it works in, the project's own or a copy (D42).
public struct Idea: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    /// Short, shown on the tab ("Pricing table").
    public var title: String
    /// What the user asked for. Sent to the agent as its first prompt.
    public var task: String
    public var agent: AgentKind
    /// Folder and branch name ("pricing-table").
    public var slug: String
    /// The folder the agent works in: a copy of the project, or a real folder when `inPlace`.
    public var copyPath: String
    /// The git branch, for ideas in a repo.
    public var branch: String?
    /// Claude's session id from its SessionStart hook, for `claude --resume`.
    public var sessionID: String?
    /// The title is the user's own, given with Claude's `/rename`, so /clear leaves it alone (D48).
    public var isNamedByUser: Bool?
    /// When its agent last started, finished or asked something. Search lists sessions in this order.
    public var lastActiveAt: Date?
    /// The question its agent ended its last turn with, still unanswered, so it's there after a relaunch
    /// too (D51).
    public var openQuestion: String?
    /// Until when something its agent scheduled can still wake it (D56).
    public var wakesUntil: Date?
    /// When the idea was pinned to the Pinned board, which shows pins in this order. Nil when not pinned.
    public var pinnedAt: Date?
    /// Claude only: open this session from the phone through Remote Control. Nil follows the setting
    /// for new sessions.
    public var remoteControl: Bool?
    /// The session works in a real folder, not a copy the app made (D42): the project's own folder,
    /// the home folder for a session with no project, or the folder a conversation brought in from a
    /// terminal started in. Such a folder is never moved, replaced or put in the Trash. Nil means a
    /// copy, so every session from before D42 keeps working as it did.
    public var inPlace: Bool?
    /// The project folder its work turned out to be in, when it was started with no project (D55). Its agent
    /// may still run in `copyPath`, which is where its conversation is filed.
    public var workFolder: String?
    /// The session that started this one to do a piece of its work, and gets its answer (D57).
    public var helperOf: UUID?
    /// The user chose where it's listed, so the app leaves it there.
    public var isPlacedByUser: Bool?
    /// The one session that keeps track of the others and passes on what the user says (D60).
    public var isFrontDesk: Bool?
    /// What waits to be typed into it, word for word, until it can take it.
    public var messages: [String]?
    /// The job this session does a round of, or helps with. It can't send, post or push anything before the
    /// user has said yes (D63).
    public var jobID: UUID?
    public var createdAt: Date

    public var isInPlace: Bool { inPlace == true }
    /// A round of a job, which is listed under the front desk. Its helpers are listed where they work.
    public var isRound: Bool { jobID != nil && helperOf == nil }
    /// The front desk itself, or a round of one of its jobs: not one of the user's own sessions.
    public var isFrontDesks: Bool { isFrontDesk == true || isRound }
    public var lastUsed: Date { lastActiveAt ?? createdAt }

    public init(
        id: UUID = UUID(), title: String, task: String, agent: AgentKind, slug: String, copyPath: String,
        branch: String? = nil, sessionID: String? = nil, createdAt: Date = .now
    ) {
        self.id = id
        self.title = title
        self.task = task
        self.agent = agent
        self.slug = slug
        self.copyPath = copyPath
        self.branch = branch
        self.sessionID = sessionID
        self.createdAt = createdAt
    }
}

/// A folder the user opened in Harmonic, and its ideas.
public struct Project: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var path: String
    public var kind: ProjectKind
    /// A `ProjectHue` raw value. Stored as text so this module stays free of UI types (D13).
    public var hue: String
    /// The branch ideas start from and merge back into. Nil when the folder isn't a git repo.
    public var baseBranch: String?
    public var ideas: [Idea]
    public var addedAt: Date

    public var isGitRepository: Bool { baseBranch != nil }

    public init(
        id: UUID = UUID(), name: String, path: String, kind: ProjectKind, hue: String, baseBranch: String? = nil,
        ideas: [Idea] = [], addedAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.path = path
        self.kind = kind
        self.hue = hue
        self.baseBranch = baseBranch
        self.ideas = ideas
        self.addedAt = addedAt
    }
}

extension String {
    /// "Make the hero punchier!" → "make-the-hero-punchier". Used for idea folders and branches.
    public var slugified: String {
        let words = lowercased().folding(options: .diacriticInsensitive, locale: .current)
            .split { !($0.isLetter || $0.isNumber) }
        let slug = words.prefix(5).joined(separator: "-")
        return slug.isEmpty ? "idea" : slug
    }

    /// Quotes a value for a POSIX shell: `it's` → `'it'\''s'`.
    public var shellQuoted: String { "'" + replacingOccurrences(of: "'", with: "'\\''") + "'" }
}

/// A session that was closed: everything needed to put it back, with its conversation (D39).
public struct ClosedIdea: Codable, Hashable, Identifiable, Sendable {
    public var idea: Idea
    public var projectID: UUID
    /// Where its copy went in the Trash; nil when there was no copy to keep.
    public var trashedPath: String?
    public var closedAt: Date
    /// A job's round that closed with something unanswered, so newer rounds don't take its place.
    public var keepsReport: Bool?

    public var id: UUID { idea.id }

    public init(idea: Idea, projectID: UUID, trashedPath: String?, closedAt: Date = .now) {
        self.idea = idea
        self.projectID = projectID
        self.trashedPath = trashedPath
        self.closedAt = closedAt
    }

    /// How many are kept, and for how long.
    public static let limit = 50
    /// How many of those are one job's rounds with something unanswered.
    public static let mostReports = 5
    public static let keptFor: TimeInterval = 30 * 24 * 60 * 60
}
