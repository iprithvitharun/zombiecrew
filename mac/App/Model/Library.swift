import AgentKit
import AppKit
import HarmonicCore
import HarmonicDesign
import SwiftUI
import Workspace

/// A short message at the bottom of the window, with Undo where the action can be undone (D5).
struct Notice: Identifiable {
    let id = UUID()
    let message: String
    var undo: (() -> Void)?
    /// Something the user has to decide. It stays until they do.
    var choice: (title: String, act: () -> Void)?
}

/// A new session being typed, before it starts (D28). Shows as the last tile in the grid, or as an
/// empty project's prompt line.
struct SessionDraft: Equatable {
    /// Where it goes: guessed from the text, or picked on the draft's project chip.
    enum Pick: Equatable {
        case guess
        case project(UUID)
        case none
    }

    var text = ""
    /// Nil until the user picks one on the draft: then the Settings default.
    var agent: AgentKind?
    var pick = Pick.guess
    /// Work in a copy of the project even if its folder is free (D42).
    var inCopy = false
    /// Goes up when New Session is chosen again while the draft is open, so its line takes the keyboard back.
    var focusRequest = 0
}

/// What the sidebar has selected: the pinned sessions, every session, or one project's.
enum Scope: Hashable {
    /// The session that keeps track of the others (D60). It's only ever shown on its own.
    case frontDesk
    case pinned
    case all
    case project(UUID)
}

/// How the main area shows the sessions in scope (D24).
enum Layout: String, CaseIterable {
    /// Every session's terminal at once.
    case grid
    /// One session's terminal, filling the window.
    case focus
}

/// What a new session is for.
enum SessionRole {
    case usual
    case frontDesk
    case helper(HelperOrder)
    /// One round of a job (D62). `taken`: what other sessions have in hand, so it isn't done twice (D66).
    case round(Job, taken: [String])
}

/// The app's state: projects, their ideas, and each idea's live session. One per app.
@MainActor @Observable
final class Library {
    private(set) var projects: [Project] = []
    var scope: Scope? {
        didSet {
            if scope != oldValue { lingering = [:] }
            rememberView()
        }
    }
    /// Sessions that were filed under another project while you were looking at them (D55): each keeps its
    /// place in the grid until you go somewhere else.
    var lingering: [UUID: Int] = [:]
    @ObservationIgnored var beingFiled: Set<UUID> = []
    private var selectedIdeaIDs: [Scope: UUID] = [:]
    private(set) var sessions: [UUID: IdeaSession] = [:]
    private(set) var agents: [AgentInstall] = []
    private(set) var hasDetectedAgents = false
    var layout = Layout.grid {
        didSet {
            // Back from the front desk is back to every session.
            if layout == .grid, scope == .frontDesk { scope = .all }
            if layout == .grid, oldValue != .grid, let idea = selectedIdea { gridReveal = idea.id.uuidString }
            rememberView()
        }
    }
    var draft: SessionDraft?
    /// The grid's cell to scroll to, until the grid has (D46).
    var gridReveal: String?
    /// The search field and its list (⌘K, D49).
    @ObservationIgnored private(set) lazy var search = Search(library: self)
    /// Sessions closed recently, newest first, to reopen with their conversation (D39).
    var closedIdeas: [ClosedIdea] = []
    /// Claude sessions held back while Claude asks, once, whether it may work in Harmonic's folders (D28).
    private(set) var awaitingTrust: [(ideaID: UUID, resume: Bool)] = []
    var isAskingTrust: Bool { !awaitingTrust.isEmpty }
    /// The user chose to answer in each session instead, until the app quits.
    @ObservationIgnored private var asksTrustPerSession = false
    /// The new session's line is on screen, so it has the keyboard and the selection border. It's a tile in
    /// the grid, so not while one session fills the window.
    var isDrafting: Bool { draft != nil && layout == .grid }
    /// Something of Harmonic's own has the keyboard, so terminals don't take it back.
    var isTyping: Bool { isDrafting || search.isOpen }
    var notice: Notice? {
        didSet {
            // A question to the user outlasts a message that comes after it.
            if let notice, notice.choice == nil {
                if oldValue?.choice != nil { openChoice = oldValue }
            } else if notice == nil, let choice = openChoice {
                openChoice = nil
                notice = choice
            } else {
                openChoice = nil
            }
        }
    }
    @ObservationIgnored private var openChoice: Notice?

    let paths: AppPaths
    /// False when library.json couldn't be read, so we never overwrite data we didn't understand.
    @ObservationIgnored private var canSave = true
    @ObservationIgnored private var isRestoringView = false
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var hooksTask: Task<Void, Never>?
    /// Looks for servers and puts idle sessions to sleep (D56).
    @ObservationIgnored private var housekeeping: Task<Void, Never>?
    /// What sessions have listening on a port.
    var servers: [RunningServer] = []
    /// Servers being stopped, so they can't be stopped twice.
    var stoppingServers: Set<pid_t> = []
    /// Helpers whose answer a session still waits for, or that are about to close (D57).
    @ObservationIgnored var helpers: [UUID: HelperRun] = [:]
    /// What the user wants done, in their own words, and the jobs made from it (D62).
    var directions = ""
    var jobs: [Job] = []
    @ObservationIgnored var rounds: [UUID: RoundRun] = [:]
    /// Rounds and their helpers that wait for a permission, which the front desk knows.
    @ObservationIgnored var knownStuck: Set<UUID> = []
    /// The sessions the front desk is waiting to hear from (D60).
    @ObservationIgnored var heard: [String: HearRun] = [:]
    /// What rounds have the app do to pull requests, and how that went (D67).
    @ObservationIgnored var pullRuns: [String: PullRun] = [:]
    /// Rounds of a job that Undo brings back, until they're open again.
    @ObservationIgnored var comingBack: Set<UUID> = []
    /// When the front desk last read what another session says.
    @ObservationIgnored var deskReadAt = Date.distantPast
    /// Sessions writing a note for the conversation that takes over (D58).
    var handovers: [UUID: HandoverRun] = [:]
    /// Sessions waiting for a Remote Control change to reach Claude: it's typed in once they're between
    /// turns with nothing typed.
    private(set) var remoteControlWaiting: Set<UUID> = []
    /// Remote Control changes being typed into Claude now; each says whether Claude confirmed it.
    @ObservationIgnored private(set) var switchingRemoteControl: [UUID: Task<Bool, Never>] = [:]
    /// Each Claude session's transcript, as its hooks name it, and how far it has been read for
    /// the name in it. Runtime only.
    @ObservationIgnored var transcripts: [UUID: (file: URL, end: Int)] = [:]
    /// Which session was last restarted to free the computer for another, by who asked (D54).
    @ObservationIgnored var freedComputer: [UUID: (holder: UUID, at: Date)] = [:]
    /// The sessions whose agent has given them a name since the app opened.
    @ObservationIgnored private var named: Set<UUID> = []
    /// Reads the `crew` command's requests (D31). See Library+Control.swift.
    @ObservationIgnored var requestsTask: Task<Void, Never>?
    /// When the `crew` command started sessions, to cap how many it starts a minute.
    @ObservationIgnored var controlStarts: [Date] = []
    /// Why a session the `crew` command started couldn't get going, for its reply.
    @ObservationIgnored var startFailures: [UUID: String] = [:]
    @ObservationIgnored let notifier = Notifier()
    /// Claude conversations from terminals, for ⌘K (D42).
    @ObservationIgnored let conversationIndex = ClaudeConversationIndex()

    init(paths: AppPaths = AppPaths()) {
        self.paths = paths
        load()
        try? Helper.install(paths: paths)
        writeClaudeSettings()
        clearInbox()
        listenToHooks()
        listenToRequests()
        notifier.onOpen = { [weak self] in self?.showSession($0) }
        notifier.onAnswer = { [weak self] in self?.answer($0, with: $1, to: $2) }
        Task { await detectAgents() }
        Task {
            await takeClaudeNames()
            await lookBack()
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.settleWaiting() } }
        NotificationCenter.default.addObserver(
            forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.retimeJobs() } }
        housekeeping = Task { [weak self] in await self?.keepHouse() }
        Task { for project in projects { await Copies.prune(project) } }
    }

    // MARK: Selection

    var selectedProject: Project? {
        guard case .project(let id) = scope else { return nil }
        return projects.first { $0.id == id }
    }

    /// The ideas the main area shows: the pinned ones, every project's, or the selected project's.
    var ideasInScope: [Idea] {
        switch scope {
        case .frontDesk: [frontDesk].compactMap(\.self) + openRounds
        case .pinned: pinnedIdeas
        // Oldest first across projects, so a new session stays where its line was typed, at the end.
        case .all: projects.flatMap(\.ideas).filter { !$0.isFrontDesks }.sorted { $0.createdAt < $1.createdAt }
        case .project: withLingering((selectedProject?.ideas ?? []).filter { !$0.isFrontDesks })
        case nil: []
        }
    }

    /// The sessions of jobs that are at work or wait for you, listed under the front desk.
    var openRounds: [Idea] { projects.flatMap(\.ideas).filter(\.isRound).sorted { $0.createdAt < $1.createdAt } }

    private func withLingering(_ ideas: [Idea]) -> [Idea] {
        var ideas = ideas
        for (id, place) in lingering.sorted(by: { $0.value < $1.value }) {
            guard !ideas.contains(where: { $0.id == id }), let idea = idea(id) else { continue }
            ideas.insert(idea, at: min(place, ideas.count))
        }
        return ideas
    }

    /// Pinned ideas from any project, in the order they were pinned.
    var pinnedIdeas: [Idea] {
        projects.flatMap(\.ideas).filter { $0.pinnedAt != nil }
            .sorted { ($0.pinnedAt ?? .distantPast) < ($1.pinnedAt ?? .distantPast) }
    }

    /// The folders the user opened, without the home for quick sessions.
    var openProjects: [Project] { projects.filter { $0.kind != .quick } }

    /// Where sessions with no project live. Made the first time one starts.
    var quickProject: Project? { projects.first { $0.kind == .quick } }

    var selectedIdea: Idea? {
        let ideas = ideasInScope
        guard let scope else { return nil }
        return ideas.first { $0.id == selectedIdeaIDs[scope] } ?? (scope == .frontDesk ? ideas.first : ideas.last)
    }

    /// Selects an idea without changing the layout. Pinned and All Sessions stay where they are. The
    /// grid scrolls to it, unless you clicked the tile itself, which shouldn't move under the pointer.
    func select(_ idea: Idea, byClicking: Bool = false) {
        guard let project = project(containing: idea.id) else { return }
        switch scope {
        case _ where idea.isFrontDesks: scope = .frontDesk
        case .pinned, .all: break
        case .project where ideasInScope.contains { $0.id == idea.id }: break
        case .project, .frontDesk, nil: scope = .project(project.id)
        }
        // Looking at a finished session, or moving on from one, is having seen it.
        let left = selectedIdea
        if let scope { selectedIdeaIDs[scope] = idea.id }
        for looked in [left?.id, idea.id].compactMap(\.self) {
            sessions[looked]?.seen()
            sessions[looked]?.touched()
        }
        noticeLook(at: idea.id)
        if !byClicking { gridReveal = idea.id.uuidString }
        rememberView()
    }

    /// Pins an idea to the Pinned board, or takes it off.
    func togglePin(_ idea: Idea) {
        updateIdea(idea.id) { $0.pinnedAt = $0.pinnedAt == nil ? .now : nil }
    }

    /// Opens one session on its own: its terminal fills the window.
    func focus(_ idea: Idea) {
        select(idea)
        layout = .focus
    }

    /// Shows everything in a scope, as tiles.
    func showAll(in scope: Scope) {
        self.scope = scope
        layout = .grid
    }

    func selectIdea(at index: Int) {
        let ideas = ideasInScope
        guard ideas.indices.contains(index) else { return }
        select(ideas[index])
    }

    /// Grid and Focus, back and forth, around the selected idea.
    func toggleFocus() {
        layout = layout == .focus ? .grid : .focus
    }

    /// The Settings default when it's installed, signed in or not: its own CLI signs you in (D28).
    /// Otherwise the first agent that is installed.
    var newIdeaAgent: AgentKind {
        let preferred =
            AgentKind(rawValue: UserDefaults.standard.string(forKey: SettingsKey.defaultAgent) ?? "") ?? .claude
        let installed = agents.filter(\.isInstalled).map(\.agent)
        return installed.contains(preferred) || installed.isEmpty ? preferred : installed[0]
    }

    /// Agents a new session can use: the installed ones (all of them until detection finishes).
    var startableAgents: [AgentKind] {
        AgentKind.allCases.filter { kind in
            !hasDetectedAgents || agents.contains { $0.agent == kind && $0.isInstalled }
        }
    }

    // MARK: Going places

    /// The next or previous session in view, wrapping around.
    func selectAdjacent(_ step: Int) {
        let ideas = ideasInScope
        guard !ideas.isEmpty else { return }
        let current = selectedIdea.flatMap { idea in ideas.firstIndex { $0.id == idea.id } } ?? 0
        select(ideas[(current + step + ideas.count) % ideas.count])
    }

    /// Sessions that need you, the longest-waiting first.
    var waitingIdeas: [Idea] {
        projects.flatMap(\.ideas)
            .filter { sessions[$0.id]?.status == .needsYou && $0.isFrontDesk != true }
            .sorted { (sessions[$0.id]?.statusSince ?? .now) < (sessions[$1.id]?.statusSince ?? .now) }
    }

    /// Goes to the next session that needs you, after the one selected. Beeps when none does.
    func jumpToWaiting() {
        let waiting = waitingIdeas
        guard !waiting.isEmpty else {
            NSSound.beep()
            return
        }
        let after = selectedIdea.flatMap { idea in waiting.firstIndex { $0.id == idea.id } }.map { $0 + 1 } ?? 0
        go(to: waiting[after % waiting.count])
    }

    /// Shows a session wherever it is: in the current view if it's there, else in its project.
    func go(to idea: Idea) {
        if !idea.isFrontDesks, !ideasInScope.contains(where: { $0.id == idea.id }), let project = project(containing: idea.id) {
            selectedIdea.flatMap { sessions[$0.id] }?.seen()
            // Selected before it shows, or the project's last one would count as looked at.
            selectedIdeaIDs[.project(project.id)] = idea.id
            scope = .project(project.id)
        }
        select(idea)
        if idea.isFrontDesks { layout = .focus }
    }

    /// Goes to a session and opens it on its own: what picking it by name does, in the sidebar or in search.
    func open(_ idea: Idea) {
        go(to: idea)
        layout = .focus
    }

    // MARK: Projects

    /// Who's asked when a folder isn't found by name: the default agent if it can answer,
    /// else Claude Code or Codex, whichever is installed.
    var folderFindingAgent: AgentInstall? {
        let installed = agents.filter { $0.isInstalled && FolderFinder.canAsk($0.agent) }
        return installed.first { $0.agent == newIdeaAgent } ?? installed.first
    }

    func showOpenPanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = String(localized: "Open")
        panel.message = String(localized: "Choose a folder: a website, a video, a 3D print, anything.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await open(url) }
    }

    /// Adds a folder as a project and shows it. `showing: false` adds it without changing the view,
    /// for the `crew` command (D31).
    @discardableResult
    func open(_ url: URL, showing: Bool = true) async -> Project {
        if let existing = projects.first(where: { $0.path == url.path }) {
            if showing { scope = .project(existing.id) }
            return existing
        }
        let hue = ProjectHue.forNewProject(at: projects.count).rawValue
        let project = await ProjectInspector.project(at: url, hue: hue)
        // Two sessions can be filed under the same new project at once.
        if let existing = projects.first(where: { $0.path == url.path }) {
            if showing { scope = .project(existing.id) }
            return existing
        }
        projects.append(project)
        if showing { scope = .project(project.id) }
        scheduleSave()
        return project
    }

    /// Takes a project out of the app. Its folder and its ideas' copies stay on disk, and sessions that
    /// worked in a real folder can be reopened, which brings it back.
    func remove(_ project: Project) {
        for idea in project.ideas {
            let idea = current(idea)
            sessions.removeValue(forKey: idea.id)?.close()
            guard idea.isInPlace else { continue }
            var closed = ClosedIdea(idea: idea, projectID: project.id, trashedPath: nil)
            if closed.idea.workFolder == nil { closed.idea.workFolder = project.path }
            remember(closed)
        }
        projects.removeAll { $0.id == project.id }
        if scope == .project(project.id) { scope = projects.first.map { .project($0.id) } }
        scheduleSave()
    }

    // MARK: Ideas

    /// Opens a new session's prompt line in the current view (D28). Its project is guessed from what
    /// you type, unless `withoutProject`. Choosing it again while one is open just takes you back to it.
    func newSession(withoutProject: Bool = false) {
        if projects.isEmpty { scope = .project(makeQuickProject().id) }
        if layout != .grid { layout = .grid }
        search.close()
        if draft == nil { draft = SessionDraft() }
        if withoutProject { draft?.pick = .none }
        draft?.focusRequest += 1
        gridReveal = SessionGrid.draftID
    }

    /// Opens Quick Sessions with a prompt line, for starting with no project from onboarding.
    func openQuickSessions() {
        scope = .project(makeQuickProject().id)
        newSession(withoutProject: true)
    }

    /// The project in view, the guess when the text names none. Not in Pinned, All Sessions or Quick Sessions.
    var projectInView: Project? {
        guard let project = selectedProject, project.kind != .quick else { return nil }
        return project
    }

    /// Where a draft will start: the project it names or the one in view, or the one picked; nil for none.
    func destination(of draft: SessionDraft) -> Project? {
        switch draft.pick {
        case .guess:
            ProjectMatcher.named(in: draft.text, projects: openProjects, preferred: projectInView)
                ?? ProjectMatcher.named(in: draft.text, projects: pastProjects, preferred: nil) ?? projectInView
        case .project(let id): openProjects.first { $0.id == id }
        case .none: nil
        }
    }

    /// Starts the draft. With no text, the agent opens with nothing to do yet and you type into it.
    func startDraft() {
        guard let draft else { return }
        let agent = draft.agent ?? newIdeaAgent
        guard startableAgents.contains(agent) else {
            // It may have been installed since Harmonic opened: look again before saying so.
            Task {
                await detectAgents()
                if startableAgents.contains(self.draft?.agent ?? newIdeaAgent) {
                    startDraft()
                } else {
                    notice = Notice(
                        message: String(
                            localized:
                                "No coding agent found. Install Claude Code, Codex or DeepSeek, then press Return again."
                        ))
                }
            }
            return
        }
        let task = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let destination = destination(of: draft)
        self.draft = nil
        guard let destination, !projects.contains(where: { $0.id == destination.id }) else {
            startIdea(task, agent: agent, in: destination, askedForCopy: draft.inCopy)
            return
        }
        // It named a project that isn't in the sidebar yet.
        Task {
            let project = await open(URL(filePath: destination.path), showing: false)
            startIdea(task, agent: agent, in: project, askedForCopy: draft.inCopy)
        }
    }

    func cancelDraft() { draft = nil }

    func makeQuickProject() -> Project {
        if let quickProject { return quickProject }
        let quick = Project(
            name: String(localized: "Quick Sessions"), path: paths.quickSessions.path, kind: .quick,
            hue: ProjectHue.indigo.rawValue)
        projects.append(quick)
        scheduleSave()
        return quick
    }

    /// Whether a new session gets its own copy instead of working in the real folder (D42). A session
    /// with no project works in the home folder, any number at once, like terminal tabs. A session in
    /// a project works in its folder, unless another session already works there, or a copy is asked
    /// for. DeepSeek always gets a folder of its own: it can only pick up "its last conversation in
    /// this folder", which in a shared folder could be someone else's.
    func usesCopy(in project: Project?, agent: AgentKind, askedForCopy: Bool = false) -> Bool {
        if agent == .deepseek { return true }
        guard let project, project.kind != .quick else { return false }
        return askedForCopy || occupant(of: project) != nil
    }

    /// The session already working in a project's own folder or a folder inside it, if any, wherever it's
    /// listed (D55). The home folder has none: sessions with no project share it, like terminal tabs.
    func occupant(of project: Project, except ideaID: UUID? = nil) -> Idea? {
        guard project.kind != .quick else { return nil }
        let root = Copies.canonical(project.path)
        return projects.lazy.flatMap(\.ideas).first { idea in
            // A helper in the folder only reads (D57).
            guard idea.isInPlace, idea.id != ideaID, idea.helperOf == nil else { return false }
            return [idea.copyPath, idea.workFolder].compactMap(\.self)
                .contains { WorkFolder.contains(root, Copies.canonical($0)) }
        }
    }

    /// Starts an idea: the tab appears at once, then its copy is made if it needs one (D42), then the
    /// agent starts with the task. `remoteControl` overrides the setting for a Claude session.
    /// `showing: false` leaves the view and the selection alone, for sessions the `crew` command starts
    /// while you may be typing in another (D31).
    @discardableResult
    func startIdea(
        _ task: String, agent: AgentKind, in project: Project?, remoteControl: Bool? = nil, askedForCopy: Bool = false,
        showing: Bool = true, as role: SessionRole = .usual
    ) -> Idea {
        let caller: HelperOrder? = if case .helper(let order) = role { order } else { nil }
        // Decided and recorded in one go on the main actor, so two quick starts can't both take the folder.
        let copies = caller?.copies ?? usesCopy(in: project, agent: agent, askedForCopy: askedForCopy)
        let occupant = project.flatMap { occupant(of: $0) }
        let project = project ?? makeQuickProject()
        let title = task.isEmpty ? IdeaNamer.blankTitle : IdeaNamer.quickTitle(for: task)
        var made: Idea
        if copies {
            let (slug, path) = Copies.plan(
                for: project, title: title, paths: paths, closed: Set(closedIdeas.map(\.idea.copyPath)))
            made = Idea(title: title, task: task, agent: agent, slug: slug, copyPath: path.path)
        } else {
            let place =
                switch role {
                case .frontDesk: AppPaths.frontDesk
                case .round(let job, _): AppPaths.folder(ofJob: job.name)
                case .usual, .helper: AppPaths.workspace
                }
            if project.kind == .quick { try? FileManager.default.createDirectory(at: place, withIntermediateDirectories: true) }
            let folder = caller?.folder ?? (project.kind == .quick ? place.path : project.path)
            made = Idea(title: title, task: task, agent: agent, slug: title.slugified, copyPath: folder)
            made.inPlace = true
        }
        if agent == .claude { made.remoteControl = remoteControl }
        switch role {
        case .usual: break
        case .frontDesk:
            made.title = Self.frontDeskName
            made.isFrontDesk = true
        case .round(let job, let taken):
            // Several can be open at once, so it's called after its time too.
            let day = Date.now.formatted(.dateTime.weekday(.abbreviated))
            made.title = "\(job.name), \(day) \(Date.now.formatted(date: .omitted, time: .shortened))"
            made.jobID = job.id
            made.task = AgentLauncher.roundTask(for: job, taken: taken)
        case .helper(let order):
            made.helperOf = order.callerID
            made.jobID = order.jobID
            made.task = order.task
        }
        // These two are called what they are from the start, also in Claude.
        let isNamed = made.isFrontDesks && made.helperOf == nil
        if isNamed {
            made.isNamedByUser = true
            made.isPlacedByUser = true
        }
        let idea = made
        // Unselected scopes show their newest session, so hold on to the one in view.
        if !showing, let scope, selectedIdeaIDs[scope] == nil, let shown = selectedIdea {
            selectedIdeaIDs[scope] = shown.id
        }
        update(project.id) { $0.ideas.append(idea) }
        Analytics.capture(.sessionStarted(agent: agent, inProject: project.kind != .quick, withTask: !task.isEmpty))
        let session = makeSession(for: idea)
        session.prepare(copying: copies)
        if copies, !askedForCopy, let occupant, showing {
            notice = Notice(
                message: String(
                    localized:
                        "“\(title)” works in its own copy of \(project.name), because “\(occupant.title)” is working in the folder itself."
                ))
        }
        if showing {
            // A new idea isn't pinned yet, so from Pinned it opens in its project, where you can see it.
            if scope == .pinned { scope = .project(project.id) }
            select(idea)
        }
        scheduleSave()

        Task {
            do {
                if copies {
                    let branch = try await Copies.make(
                        for: project, slug: idea.slug, at: URL(filePath: idea.copyPath), from: caller?.source)
                    guard self.project(containing: idea.id) != nil else {
                        putAway(idea, of: project)  // Closed while its copy was being made.
                        return
                    }
                    updateIdea(idea.id) { $0.branch = branch }
                    // Whatever changes in its copy from here on is a helper's work.
                    helpers[idea.id]?.startedAt = .now
                } else if !FileManager.default.fileExists(atPath: idea.copyPath) {
                    throw Copies.Failure.folderGone(idea.copyPath)
                }
                launch(idea.id, resume: false, name: isNamed ? idea.title : nil)
            } catch {
                if !showing { startFailures[idea.id] = error.localizedDescription }
                if copies { putAway(idea, of: project) }
                sessions.removeValue(forKey: idea.id)
                update(project.id) { $0.ideas.removeAll { $0.id == idea.id } }
                notice = Notice(message: String(localized: "Couldn't start “\(title)”. \(error.localizedDescription)"))
                scheduleSave()
            }
        }
        return idea
    }

    /// Trashes the copy of an idea that never got going, and says where it is if that fails.
    private func putAway(_ idea: Idea, of project: Project) {
        do {
            _ = try Copies.discard(idea, of: project)
        } catch {
            notice = Notice(message: String(localized: "The copy for “\(idea.title)” is still at \(idea.copyPath)."))
        }
    }

    /// Starts the agent of an idea that isn't running, resuming its last conversation.
    func activate(_ idea: Idea) {
        guard let session = sessions[idea.id], session.canStart else { return }
        guard FileManager.default.fileExists(atPath: idea.copyPath) else {
            session.fail(
                idea.isInPlace
                    ? String(localized: "Its folder is gone from \(idea.copyPath).")
                    : String(localized: "Its copy is gone from \(idea.copyPath)."))
            return
        }
        launch(idea.id, resume: true)
    }

    /// Closes an idea: its agent stops and its copy goes to the Trash, with Undo. It stays in Recently
    /// Closed for 30 days, so it can be reopened with its conversation (D39). A session that works in a
    /// real folder only stops: its folder stays exactly where it is (D42).
    /// `message` replaces the usual notice when it wasn't you who closed it (D57). It still offers Undo, but
    /// leaves ⌘Z alone, which is for what you did.
    /// `quietly` says nothing at all, for a job's round that's over. `keepsReport`: what it had for you is unanswered.
    func close(_ idea: Idea, saying message: String? = nil, quietly: Bool = false, keepsReport: Bool = false) {
        guard let project = project(containing: idea.id) else { return }
        // Closing the one session on screen goes back to the others, not to whichever is next.
        if layout == .focus, selectedIdea?.id == idea.id { layout = .grid }
        // The one that moves into its place is selected next, not one at the far end.
        let shown = ideasInScope
        if let scope, selectedIdea?.id == idea.id, let place = shown.firstIndex(where: { $0.id == idea.id }) {
            let next = shown.indices.contains(place + 1) ? place + 1 : place - 1
            selectedIdeaIDs[scope] = shown.indices.contains(next) ? shown[next].id : nil
        }
        var idea = current(idea)
        idea.messages = nil
        sessions.removeValue(forKey: idea.id)?.close()
        forgetHelpers(of: idea.id)
        update(project.id) { $0.ideas.removeAll { $0.id == idea.id } }
        guard Copies.isDisposable(idea, of: project) else {
            var closed = ClosedIdea(idea: idea, projectID: project.id, trashedPath: nil)
            if keepsReport { closed.keepsReport = true }
            remember(closed)
            scheduleSave()
            if !quietly { sayClosed(closed, message) }
            return
        }
        Task {
            // Git keeps a locked worktree's record, so it can come back after a relaunch.
            await Copies.lock(idea, of: project)
            let trashed: URL?
            do {
                trashed = try Copies.discard(idea, of: project)
            } catch {
                restore(idea, to: project.id)
                notice = Notice(
                    message: String(localized: "Couldn't close “\(idea.title)”. \(error.localizedDescription)"))
                return
            }
            let closed = ClosedIdea(idea: idea, projectID: project.id, trashedPath: trashed?.path)
            remember(closed)
            scheduleSave()
            sayClosed(closed, message)
        }
    }

    private func sayClosed(_ closed: ClosedIdea, _ message: String?) {
        if let message {
            notice = Notice(message: message) { [weak self] in self?.reopen(closed) }
            return
        }
        offerUndo(String(localized: "Closed “\(closed.idea.title)”"), named: String(localized: "Close Session")) {
            [weak self] in
            self?.reopen(closed)
        }
    }

    /// Puts a closed session back where it was, with its files and its conversation (D39).
    /// `showing: false` leaves the view alone (D60).
    func reopen(_ closed: ClosedIdea, showing: Bool = true) {
        // Where it worked may not be a project yet, or not any more (D55).
        if let home = home(of: closed), home.id != closed.projectID, closed.idea.isInPlace {
            guard FileManager.default.fileExists(atPath: closed.idea.copyPath) else {
                notice = Notice(message: Copies.Failure.folderGone(closed.idea.copyPath).localizedDescription)
                return
            }
            Task {
                let project =
                    FileManager.default.fileExists(atPath: home.path)
                    ? await open(URL(filePath: home.path), showing: false) : makeQuickProject()
                var moved = closed
                moved.projectID = project.id
                remember(moved)
                reopenInPlace(moved, showing: showing)
            }
            return
        }
        reopenInPlace(closed, showing: showing)
    }

    private func reopenInPlace(_ closed: ClosedIdea, showing: Bool) {
        guard let project = projects.first(where: { $0.id == closed.projectID }) else {
            notice = Notice(
                message: String(
                    localized:
                        "Couldn't reopen “\(closed.idea.title)”: its project isn't in \(AppInfo.name) anymore. Open its folder, then try again."
                ))
            return
        }
        guard !project.ideas.contains(where: { $0.id == closed.id }) else { return }
        // Its conversation may be open already, resumed in another session: two agents can't share one.
        if closed.idea.isInPlace, let open = openIdea(resuming: closed.idea.sessionID) {
            closedIdeas.removeAll { $0.id == closed.id }
            go(to: open)
            scheduleSave()
            return
        }
        // A session that worked in place comes back there, so not while another session works in that folder (D42).
        if closed.idea.isInPlace, WorkFolder.contains(project.path, closed.idea.copyPath), let occupant = occupant(of: project) {
            notice = Notice(
                message: String(
                    localized:
                        "Close “\(occupant.title)” first: it's working in \(project.name), where “\(closed.idea.title)” worked."
                ))
            return
        }
        closedIdeas.removeAll { $0.id == closed.id }
        Task {
            do {
                let filesCameBack = try await Copies.reopen(closed, in: project)
                restore(closed.idea, to: project.id, showing: showing)
                if !filesCameBack {
                    notice = Notice(
                        message: project.isGitRepository
                            ? String(
                                localized:
                                    "Reopened “\(closed.idea.title)”. Its folder had left the Trash, so it starts from its last commit."
                            )
                            : String(
                                localized:
                                    "Reopened “\(closed.idea.title)”. Its folder had left the Trash, so it starts from a fresh copy."
                            ))
                }
            } catch {
                remember(closed)
                notice = Notice(
                    message: String(localized: "Couldn't reopen “\(closed.idea.title)”. \(error.localizedDescription)"))
            }
            scheduleSave()
        }
    }

    /// ⇧⌘T: the session closed last.
    func reopenLastClosed() {
        guard let last = reopenable.first else {
            NSSound.beep()
            return
        }
        reopen(last)
    }

    // MARK: Conversations from terminals (D42)

    /// Recent Claude conversations that aren't already sessions here, open or closed, for ⌘K.
    func conversationsToBringIn() async -> [ClaudeConversation] {
        let known = Set(projects.flatMap(\.ideas).compactMap(conversationID(of:)) + closedIdeas.compactMap(\.idea.sessionID))
        let found = await conversationIndex.recent(excluding: [paths.root.path, AppPaths.frontDesk.path])
        return found.filter { !known.contains($0.id) }
    }

    /// Brings a Claude conversation from a terminal into a tile. It resumes in the folder it was
    /// started in, the only place Claude can find it, so it works there in place: in the project that
    /// holds that folder, or a new one for it, or with no project when it's the home folder.
    func bringIn(_ conversation: ClaudeConversation) {
        if let open = openIdea(resuming: conversation.id) {
            go(to: open)
            return
        }
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: conversation.folder, isDirectory: &isFolder), isFolder.boolValue
        else {
            notice = Notice(message: String(localized: "“\(conversation.title)”'s folder is gone from \(conversation.folder)."))
            return
        }
        Task {
            // Looked at again now, not when ⌘K opened: it may have been resumed in a terminal since.
            guard await !conversationIndex.isOpenElsewhere(conversation.id) else {
                notice = Notice(
                    message: String(
                        localized:
                            "“\(conversation.title)” is open in another terminal. Quit Claude there, then bring it in here."
                    ))
                return
            }
            let folder = Copies.canonical(conversation.folder)
            let project: Project
            if folder == Copies.canonical(NSHomeDirectory()) || folder == Copies.canonical(AppPaths.workspace.path) {
                project = makeQuickProject()
            } else if let holder = openProjects.first(where: {
                let path = Copies.canonical($0.path)
                return folder == path || folder.hasPrefix(path + "/")
            }) {
                project = holder
            } else {
                project = await open(URL(filePath: conversation.folder), showing: false)
            }
            // It can only carry on in its own folder, so it can't take a copy: not while another session works there.
            if let occupant = occupant(of: project) {
                notice = Notice(
                    message: String(
                        localized:
                            "Close “\(occupant.title)” first: it's working in \(project.name), where “\(conversation.title)” has to carry on."
                    ))
                return
            }
            var idea = Idea(
                title: conversation.title, task: "", agent: .claude, slug: conversation.title.slugified,
                copyPath: conversation.folder, sessionID: conversation.id)
            idea.inPlace = true
            update(project.id) { $0.ideas.append(idea) }
            makeSession(for: idea)
            scope = .project(project.id)
            select(idea)
            scheduleSave()
            launch(idea.id, resume: true)
        }
    }

    /// Closed sessions whose project is still here, or can be added again, newest first.
    var reopenable: [ClosedIdea] { closedIdeas.filter { home(of: $0) != nil } }

    private func remember(_ closed: ClosedIdea) {
        closedIdeas.removeAll { $0.id == closed.id }
        // Of a job's rounds the last one is enough: they'd push out the sessions you closed yourself.
        // Those with something unanswered stay, up to a few.
        if closed.idea.isRound {
            let rounds = closedIdeas.filter { $0.idea.isRound && $0.idea.jobID == closed.idea.jobID }
            let kept = rounds.filter { $0.keepsReport == true }.prefix(ClosedIdea.mostReports - (closed.keepsReport == true ? 1 : 0))
            closedIdeas.removeAll { old in rounds.contains { $0.id == old.id } && !kept.contains { $0.id == old.id } }
        }
        closedIdeas.insert(closed, at: 0)
        let cutoff = Date.now.addingTimeInterval(-ClosedIdea.keptFor)
        let dropped = closedIdeas.enumerated().filter { $0.offset >= ClosedIdea.limit || $0.element.closedAt < cutoff }
        closedIdeas.removeAll { closed in dropped.contains { $0.element.id == closed.id } }
        forget(dropped.map(\.element))
    }

    /// Lets git drop the worktrees of closed sessions that are no longer offered.
    private func forget(_ dropped: [ClosedIdea]) {
        for closed in dropped {
            guard let project = projects.first(where: { $0.id == closed.projectID }) else { continue }
            Task { await Copies.forget(closed, in: project) }
        }
    }

    /// Keeps an idea. A repo idea's agent is asked to merge its branch (it can resolve conflicts);
    /// a folder idea's copy takes the original's place, and the original goes to the Trash, with Undo.
    func keep(_ idea: Idea) {
        // A quick session has no original to keep it over, and nor does one working in the original (D42).
        guard let project = project(containing: idea.id), project.kind != .quick else { return }
        let idea = current(idea)
        guard Copies.isDisposable(idea, of: project) else { return }
        // Keeping replaces or merges into the project's own folder: not while an agent works in it.
        if let occupant = occupant(of: project) {
            notice = Notice(
                message: String(
                    localized:
                        "Close “\(occupant.title)” first: it's working in \(project.name)'s own folder, which keeping “\(idea.title)” changes."
                ))
            return
        }
        if let branch = idea.branch, let base = project.baseBranch {
            select(idea)
            activate(idea)
            guard let session = sessions[idea.id], session.isRunning else {
                notice = Notice(
                    message: String(
                        localized:
                            "Couldn't ask \(idea.agent.displayName) to merge “\(idea.title)”: its copy isn't ready."))
                return
            }
            session.terminal.submit(
                "Keep this idea: commit everything on \(branch), then merge it into \(base) in the main checkout "
                    + "(git -C \(project.path.shellQuoted) merge \(branch)). Resolve any conflicts, then say when it's done."
            )
            Analytics.capture(.sessionKept(repo: true))
            notice = Notice(
                message: String(localized: "Asked \(idea.agent.displayName) to merge “\(idea.title)” into \(base)"))
            return
        }
        do {
            let original = try Copies.keep(idea, of: project)
            sessions.removeValue(forKey: idea.id)?.close()
            update(project.id) { $0.ideas.removeAll { $0.id == idea.id } }
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
            scheduleSave()
            Analytics.capture(.sessionKept(repo: false))
            offerUndo(
                String(localized: "Kept “\(idea.title)”. The original is in the Trash."),
                named: String(localized: "Keep Session")
            ) { [weak self] in
                try Copies.undoKeep(idea, of: project, original: original)
                self?.restore(idea, to: project.id)
            }
        } catch {
            notice = Notice(message: error.localizedDescription)
        }
    }

    /// Shows a notice with Undo and puts the same undo in Edit › Undo (⌘Z), so it outlasts the notice.
    /// Whichever is used first runs it; the other is withdrawn.
    func offerUndo(_ message: String, named action: String, _ undo: @escaping () throws -> Void) {
        // Not `mainWindow`: there is none while you're in another app, which is when sessions are often filed.
        let manager = Self.window?.undoManager
        let token = UndoToken()
        let run = { [weak self] in
            do {
                try undo()
            } catch {
                self?.notice = Notice(message: String(localized: "Couldn't undo. \(error.localizedDescription)"))
            }
        }
        // UndoManager doesn't retain its targets, so the handler holds the token itself.
        manager?.registerUndo(withTarget: token) { [token] _ in
            withExtendedLifetime(token) { run() }
        }
        manager?.setActionName(action)
        notice = Notice(message: message) { [weak manager] in
            manager?.removeAllActions(withTarget: token)
            run()
        }
    }

    // MARK: Agents

    func detectAgents() async {
        agents = await AgentDetector.detect()
        hasDetectedAgents = true
        if let version = agents.first(where: { $0.agent == .claude })?.version {
            UserDefaults.standard.set(version, forKey: SettingsKey.claudeVersion)
            writeClaudeSettings()
        }
        Analytics.activeToday(agents: agents.filter(\.isInstalled).map(\.agent))
    }

    /// The hooks and settings every Claude session starts with. Written with the Claude version found last
    /// time, so sessions that start before it's looked up again still get every hook it knows.
    func writeClaudeSettings() {
        let defaults = UserDefaults.standard
        try? Helper.installClaudeSettings(
            paths: paths, claudeVersion: defaults.string(forKey: SettingsKey.claudeVersion),
            holdSpaceToTalk: defaults.bool(forKey: SettingsKey.holdSpaceToTalk))
    }

    /// Whether this session opens from the phone: its own choice, or the setting for new sessions.
    func usesRemoteControl(_ idea: Idea) -> Bool {
        idea.remoteControl ?? UserDefaults.standard.bool(forKey: SettingsKey.remoteControl)
    }

    /// A running Claude gets Claude's own `/remote-control`, typed in as soon as it's between turns with
    /// nothing typed (D33). One that isn't running picks the change up when it starts.
    func toggleRemoteControl(_ idea: Idea) {
        let on = !usesRemoteControl(idea)
        updateIdea(idea.id) { $0.remoteControl = on }
        guard let running = sessions[idea.id]?.runningRemoteControl else { return }
        if running == on {
            remoteControlWaiting.remove(idea.id)
        } else {
            remoteControlWaiting.insert(idea.id)
            switchIfWaiting(idea.id)
        }
    }

    private func switchIfWaiting(_ ideaID: UUID) {
        guard remoteControlWaiting.contains(ideaID), switchingRemoteControl[ideaID] == nil,
            let session = sessions[ideaID], session.isBetweenTurns
        else { return }
        // The transcript is how the app sees Claude took it. Every Claude names its transcript in its
        // first hook, so this is a session whose hooks never reached the app: restart it as before D33.
        guard let transcript = transcripts[ideaID]?.file else {
            // It resumes its conversation, or opens fresh if nothing was sent yet. A task not yet sent
            // would be sent twice, so wait for it.
            guard
                session.sessionID != nil
                    || project(containing: ideaID)?.ideas.first(where: { $0.id == ideaID })?
                        .task.isEmpty == true
            else { return }
            remoteControlWaiting.remove(ideaID)
            session.restart { [weak self] in self?.launch(ideaID, resume: true) }
            return
        }
        switchingRemoteControl[ideaID] = Task { await switchInPlace(ideaID, session: session, transcript: transcript) }
    }

    /// Types `/remote-control` into Claude and waits for its transcript to show the change. If it doesn't,
    /// the button goes back to what Claude is doing and a notice says how to change it by hand. It never
    /// restarts Claude: that redraws the conversation and stops anything Claude started.
    private func switchInPlace(_ ideaID: UUID, session: IdeaSession, transcript: URL) async -> Bool {
        defer {
            switchingRemoteControl[ideaID] = nil
            // The button may have been clicked again while this was typed.
            if sessions[ideaID] === session, let running = session.runningRemoteControl,
                let idea = project(containing: ideaID)?.ideas.first(where: { $0.id == ideaID }),
                usesRemoteControl(idea) != running
            {
                remoteControlWaiting.insert(ideaID)
            }
            switchIfWaiting(ideaID)
        }
        // Give a turn that just ended a moment to hand the prompt back.
        try? await Task.sleep(for: .milliseconds(500))
        guard sessions[ideaID] === session, let running = session.runningRemoteControl,
            let idea = project(containing: ideaID)?.ideas.first(where: { $0.id == ideaID })
        else { return false }
        let wanted = usesRemoteControl(idea)
        guard running != wanted else {
            remoteControlWaiting.remove(ideaID)
            return true
        }
        let start = await Task.detached { ClaudeTranscript.remoteControl(in: transcript).end }.value
        switch await session.typeRemoteControl(wanted) {
        case .notYet:
            return false
        case .interrupted:
            // The user has Claude's panel now. What they pick shows up in the transcript after their Return.
            remoteControlWaiting.remove(ideaID)
            updateIdea(ideaID) { $0.remoteControl = running }
            return false
        case .sent:
            remoteControlWaiting.remove(ideaID)
        }
        // Claude records the change within a second or so.
        var seen: Bool?
        var looks = 0
        while seen != wanted, looks < 10 {
            looks += 1
            try? await Task.sleep(for: .milliseconds(500))
            guard sessions[ideaID] === session, session.isRunning else { return false }
            seen =
                await Task.detached { ClaudeTranscript.remoteControl(in: transcript, from: start) }.value.isOn ?? seen
        }
        if let seen { session.remoteControlChanged(seen) }
        if seen == wanted { return true }
        // Show what Claude is really doing, unless the user has clicked again meanwhile.
        if usesRemoteControl(idea) == wanted { updateIdea(ideaID) { $0.remoteControl = seen ?? running } }
        notice = Notice(
            message: wanted
                ? String(
                    localized:
                        "Remote Control didn't turn on in “\(idea.title)”. Type /remote-control there to turn it on.")
                : String(
                    localized:
                        "Remote Control didn't turn off in “\(idea.title)”. Type /remote-control there to turn it off.")
        )
        return false
    }

    private var launchOptions: LaunchOptions {
        let defaults = UserDefaults.standard
        return LaunchOptions(
            remoteControl: defaults.bool(forKey: SettingsKey.remoteControl),
            skipPermissions: defaults.bool(forKey: SettingsKey.skipPermissions), appName: AppInfo.name,
            helpers: defaults.integer(forKey: SettingsKey.helpers))
    }

    func launch(_ ideaID: UUID, resume: Bool, name: String? = nil) {
        guard let project = project(containing: ideaID), var idea = project.ideas.first(where: { $0.id == ideaID }),
            let session = sessions[ideaID]
        else { return }
        if needsTrust(idea) {
            if !awaitingTrust.contains(where: { $0.ideaID == ideaID }) { awaitingTrust.append((ideaID, resume)) }
            return
        }
        idea.sessionID = session.sessionID
        remoteControlWaiting.remove(ideaID)
        var options = launchOptions
        options.remoteControl = usesRemoteControl(idea)
        options.name = name
        options.prompt = takeMessages(for: idea, resume: resume)
        // The setting is for new sessions: once one starts, it keeps its own choice.
        if idea.agent == .claude, idea.remoteControl == nil {
            updateIdea(ideaID) { $0.remoteControl = options.remoteControl }
        }
        let plan = AgentLauncher.plan(for: idea, in: project, resume: resume, options: options, paths: paths)
        session.start(
            plan, folder: URL(filePath: idea.copyPath), remoteControl: options.remoteControl)
    }

    /// Claude asks "Do you trust this folder?" in every new copy unless a folder above it is trusted.
    /// Harmonic's own folder holds every worktree, and `~/ZombieCrew` every session with no project,
    /// so one answer for each covers them all.
    private func needsTrust(_ idea: Idea) -> Bool {
        idea.agent == .claude && !asksTrustPerSession && trustFolder(for: idea.copyPath) != nil
            && !ClaudeTrust.isTrusted(idea.copyPath)
    }

    /// The folder whose trust answer covers `path`, if the app asks about it up front.
    private func trustFolder(for path: String) -> String? {
        let workspace = AppPaths.workspace.path
        if path == workspace || path.hasPrefix(workspace + "/") { return workspace }
        return path.hasPrefix(paths.root.path + "/") ? paths.root.path : nil
    }

    /// The folder the trust sheet asks Claude about: the first held-back session's.
    var askingTrustFor: String? {
        awaitingTrust.lazy.compactMap { waiting in
            self.project(containing: waiting.ideaID)?.ideas.first { $0.id == waiting.ideaID }
                .flatMap { self.trustFolder(for: $0.copyPath) }
        }.first
    }

    /// Claude has its answer, or the user will answer in each session: start the sessions held back.
    func finishTrust(askingPerSession: Bool) {
        if askingPerSession { asksTrustPerSession = true }
        let waiting = awaitingTrust
        awaitingTrust = []
        for (ideaID, resume) in waiting { launch(ideaID, resume: resume) }
    }

    @discardableResult
    private func makeSession(for idea: Idea) -> IdeaSession {
        let session = IdeaSession(idea: idea)
        session.onSave = { [weak self] in self?.scheduleSave() }
        session.onStatusChange = { [weak self] in self?.statusChanged(session, from: $0) }
        session.onRequestChange = { [weak self] in self?.requestChanged(session) }
        session.onConversationCleared = { [weak self] in self?.conversationCleared(idea.id) }
        session.onClear = { [weak self] in
            self?.switchIfWaiting(idea.id)
            self?.settleIn(idea.id)
            self?.passOnSoon(idea.id)
        }
        session.onClaudeSubmit = { [weak self] in self?.followName(idea.id) }
        session.onWake = { [weak self] in self?.wake(idea.id) }
        session.onExit = { [weak self] in self?.noticeExit(of: idea.id) }
        sessions[idea.id] = session
        return session
    }

    private func restore(_ closed: Idea, to projectID: UUID, showing: Bool = true) {
        var idea = closed
        // There's one front desk. If a new one started meanwhile, this is a session like any other.
        if frontDesk != nil { idea.isFrontDesk = nil }
        // The same goes for a round, once its job has moved on.
        if jobRound(idea.id) == nil { idea.jobID = nil }
        update(projectID) { $0.ideas.append(idea) }
        makeSession(for: idea)
        if showing { go(to: idea) }
        scheduleSave()
    }

    private func updateBadge() {
        let waiting = waitingIdeas.count
        NSApplication.shared.dockTile.badgeLabel = waiting > 0 ? "\(waiting)" : nil
    }

    /// The Dock badge counts ideas that need you.
    private func statusChanged(_ session: IdeaSession, from before: IdeaStatus) {
        updateBadge()
        // When its agent last did something, which is the order search lists sessions in.
        if session.status != .idle || before == .working { updateIdea(session.ideaID) { $0.lastActiveAt = .now } }
        if session.status == .working, NSApp.isActive { notifier.askPermission() }
        // Claude has its title by the end of the first turn, however long it took to write.
        if session.status != .working {
            followName(session.ideaID, after: [.zero])
            fileIfReady(session.ideaID)
            lookForServers(after: .seconds(1))
            settleIn(session.ideaID)
            passOnSoon(session.ideaID)
        }
        switchIfWaiting(session.ideaID)
    }

    /// A session wants something else, or nothing any more: say so if you're in another app (D53).
    private func requestChanged(_ session: IdeaSession) {
        notifier.withdraw(session.ideaID)
        if let idea = idea(session.ideaID) { noticeStuckRound(idea) }
        // The front desk only asks while you're talking to it.
        guard session.status == .needsYou, !NSApp.isActive, session.ideaID != frontDesk?.id else { return }
        let turn = session.turn
        Task {
            // A moment, for a question you answer at once to go. A new session's name can take longer.
            for wait in 0..<4 where wait == 0 || !named.contains(session.ideaID) {
                try? await Task.sleep(for: .seconds(1))
                followName(session.ideaID, after: [.zero])
            }
            guard session.turn == turn, !NSApp.isActive, let note = session.note,
                let project = project(containing: session.ideaID),
                let idea = project.ideas.first(where: { $0.id == session.ideaID })
            else { return }
            notifier.show(
                session.ideaID, title: idea.title, project: project.kind == .quick ? nil : project.name,
                message: note, question: turn.question)
        }
    }

    /// An answer typed in a notification. It's sent only while the question it answers is still the one
    /// being asked, and never into the middle of something half typed.
    private func answer(_ ideaID: UUID, with reply: String, to question: String) {
        guard let session = sessions[ideaID], session.turn.question == question, session.isBetweenTurns else {
            showSession(ideaID)
            let title = project(containing: ideaID)?.ideas.first { $0.id == ideaID }?.title ?? ""
            notice = Notice(message: String(localized: "Your answer wasn't sent, because “\(title)” has moved on: \(reply)"))
            return
        }
        session.hasBeenTypedIn = true
        session.answer(reply)
    }

    /// Brings the app and one session to the front, from a notification.
    private func showSession(_ ideaID: UUID) {
        NSApp.activate()
        Self.window?.makeKeyAndOrderFront(nil)
        guard let idea = projects.flatMap(\.ideas).first(where: { $0.id == ideaID }) else { return }
        go(to: idea)
    }

    private static var window: NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true }
    }

    // MARK: Hooks

    private func clearInbox() {
        let files =
            (try? FileManager.default.contentsOfDirectory(at: paths.inbox, includingPropertiesForKeys: nil)) ?? []
        for file in files { try? FileManager.default.removeItem(at: file) }
    }

    private func listenToHooks() {
        let inbox = paths.inbox
        hooksTask = Task { [weak self] in
            for await files in FolderWatcher.changes(in: inbox) {
                for file in files {
                    guard let event = HookEvent.take(file) else { continue }
                    self?.sessions[event.ideaID]?.handle(event.kind)
                    if let count = event.leftRunning { self?.sessions[event.ideaID]?.leftRunning = count }
                    if let schedule = event.schedule { self?.sessions[event.ideaID]?.scheduled(schedule) }
                    self?.noticeTurn(event)
                    self?.noticeHelper(event)
                    self?.noticeHandover(event)
                    self?.noticeAnswer(event)
                    if let work = event.work { self?.noticeWork(work, in: event.ideaID) }
                    if let path = event.transcriptPath {
                        self?.watchTranscript(URL(filePath: path), of: event.ideaID, in: event.folder)
                    }
                    if let id = event.sessionID { self?.sessions[event.ideaID]?.handle(.session(id: id)) }
                    if let prompt = event.prompt {
                        self?.sessions[event.ideaID]?.promptsTaken += 1
                        self?.noticeArrival(of: prompt, in: event.ideaID)
                        self?.sessions[event.ideaID]?.lastPrompt = AgentLauncher.withoutHelperRules(prompt)
                        self?.nameBlankSession(event.ideaID, from: prompt)
                    }
                    if case .named(let title) = event.kind {
                        self?.take(SessionName(title), for: event.ideaID)
                    }
                }
            }
        }
    }

    /// A session started without a task is named after the first thing you ask its agent (D28).
    private func nameBlankSession(_ ideaID: UUID, from prompt: String) {
        guard let idea = project(containing: ideaID)?.ideas.first(where: { $0.id == ideaID }), idea.task.isEmpty,
            idea.title == IdeaNamer.blankTitle
        else { return }
        updateIdea(ideaID) { $0.title = IdeaNamer.quickTitle(for: prompt) }
    }

    /// A session is called what its agent calls it (D52). The app has no rename of its own, so the user's
    /// name, given with Claude's `/rename`, always wins.
    private func take(_ name: SessionName, for ideaID: UUID) {
        named.insert(ideaID)
        guard let idea = project(containing: ideaID)?.ideas.first(where: { $0.id == ideaID }),
            name.isUsers || idea.isNamedByUser != true, idea.title != name.text || name.isUsers != (idea.isNamedByUser == true)
        else { return }
        updateIdea(ideaID) {
            $0.title = name.text
            if name.isUsers { $0.isNamedByUser = true }
        }
    }

    /// Sessions from before D52, and closed ones, take the names Claude has for them.
    private func takeClaudeNames() async {
        let closed = closedIdeas.map(\.idea).filter { $0.agent == .claude && $0.isNamedByUser != true }
        let open = projects.flatMap(\.ideas).filter { $0.agent == .claude && $0.isNamedByUser != true }
        let names = await conversationIndex.names(of: Set((closed + open).compactMap(\.sessionID)))
        for idea in open { if let name = idea.sessionID.flatMap({ names[$0] }) { take(name, for: idea.id) } }
        for index in closedIdeas.indices {
            guard closedIdeas[index].idea.isNamedByUser != true,
                let name = closedIdeas[index].idea.sessionID.flatMap({ names[$0] })
            else { continue }
            closedIdeas[index].idea.title = name.text
            if name.isUsers { closedIdeas[index].idea.isNamedByUser = true }
        }
        scheduleSave()
    }

    /// After /clear the session is a new one: its old task isn't sent again when the app reopens, and the
    /// next thing you ask names it, unless the name is your own (D48).
    private func conversationCleared(_ ideaID: UUID) {
        updateIdea(ideaID) {
            $0.task = ""
            if $0.isNamedByUser != true { $0.title = IdeaNamer.blankTitle }
        }
    }

    /// A new or resumed session names its transcript: read all of it once, for a name given while the
    /// app wasn't watching.
    private func watchTranscript(_ file: URL, of ideaID: UUID, in folder: String?) {
        guard transcripts[ideaID]?.file != file else { return }
        transcripts[ideaID] = (file, 0)
        if let folder { followFolder(folder, transcript: file, of: ideaID) }
        followName(ideaID, after: [.zero])
    }

    /// A session's tab takes the name Claude has for it, and its Remote Control button follows
    /// `/remote-control`. Neither reaches a hook, so after each Return the app reads what Claude has added
    /// to the transcript since its last look.
    private func followName(_ ideaID: UUID, after delays: [Duration] = [.seconds(1), .seconds(4)]) {
        guard transcripts[ideaID] != nil else { return }
        Task {
            for delay in delays {
                try? await Task.sleep(for: delay)
                guard let (file, end) = transcripts[ideaID] else { return }
                let found = await Task.detached { ClaudeTranscript.changes(in: file, from: end) }.value
                // The file may have changed: a /clear starts a new transcript.
                guard let now = transcripts[ideaID], now.file == file else { return }
                // Another look may have counted these lines already.
                if now.end == end { sessions[ideaID]?.compactions = found.compactions + (end > 0 ? sessions[ideaID]?.compactions ?? 0 : 0) }
                transcripts[ideaID] = (file, found.end)
                // The first look reads the whole transcript, where Remote Control is history.
                if end > 0, let isOn = found.remoteControl { followRemoteControl(isOn, in: ideaID) }
                guard let name = found.name, let project = project(containing: ideaID) else { continue }
                // Sessions started before D30 have "project · title" saved as their Remote Control name.
                let legacy = "\(project.name) · "
                let isLegacy = name.text.hasPrefix(legacy) && name.text.count > legacy.count
                take(
                    isLegacy
                        ? SessionName(String(name.text.dropFirst(legacy.count)), isUsers: name.isUsers) : name,
                    for: ideaID)
            }
        }
    }

    /// The user typed `/remote-control` themselves, or picked in Claude's panel: the button follows.
    private func followRemoteControl(_ isOn: Bool, in ideaID: UUID) {
        guard switchingRemoteControl[ideaID] == nil, let session = sessions[ideaID],
            let idea = project(containing: ideaID)?.ideas.first(where: { $0.id == ideaID })
        else { return }
        session.remoteControlChanged(isOn)
        if remoteControlWaiting.contains(ideaID) {
            if usesRemoteControl(idea) == isOn { remoteControlWaiting.remove(ideaID) }
        } else if usesRemoteControl(idea) != isOn {
            updateIdea(ideaID) { $0.remoteControl = isOn }
        }
    }

    // MARK: Saving

    private func load() {
        guard FileManager.default.fileExists(atPath: paths.library.path) else { return }
        do {
            let file = Copies.restoringInPlace(try LibraryFile.decode(Data(contentsOf: paths.library)))
            projects = file.projects
            directions = file.directions
            jobs = file.jobs
            let cutoff = Date.now.addingTimeInterval(-ClosedIdea.keptFor)
            closedIdeas = Array(file.closed.filter { $0.closedAt >= cutoff }.prefix(ClosedIdea.limit))
            forget(file.closed.filter { closed in !closedIdeas.contains { $0.id == closed.id } })
        } catch {
            canSave = false
            notice = Notice(
                message: String(
                    localized: "Couldn't read your library, so \(AppInfo.name) won't change it. \(error.localizedDescription)")
            )
            return
        }
        for idea in projects.flatMap(\.ideas) { makeSession(for: idea) }
        // Questions from last time are still open.
        Task { updateBadge() }
        restoreView()
    }

    // MARK: Where you were

    /// What's on screen, so the app reopens there. After an update that's the sessions you were using.
    private func rememberView() {
        guard !isRestoringView else { return }
        let defaults = UserDefaults.standard
        let place: String? =
            switch scope {
            case .frontDesk: "frontDesk"
            case .pinned: "pinned"
            case .all: "all"
            case .project(let id): id.uuidString
            case nil: nil
            }
        defaults.set(place, forKey: SettingsKey.lastScope)
        defaults.set(layout.rawValue, forKey: SettingsKey.lastLayout)
        defaults.set(selectedIdea?.id.uuidString, forKey: SettingsKey.lastSession)
    }

    private func restoreView() {
        isRestoringView = true
        defer { isRestoringView = false }
        let defaults = UserDefaults.standard
        let place = defaults.string(forKey: SettingsKey.lastScope)
        let fallback = (openProjects.first ?? projects.first).map { Scope.project($0.id) }
        scope =
            switch place {
            case "frontDesk" where frontDesk != nil: .frontDesk
            case "pinned" where !pinnedIdeas.isEmpty: .pinned
            case "all": .all
            default: projects.first { $0.id.uuidString == place }.map { .project($0.id) } ?? fallback
            }
        // It always fills the window, whatever became of the session you had open there.
        if scope == .frontDesk { layout = .focus }
        let last = defaults.string(forKey: SettingsKey.lastSession)
        guard let scope, let idea = ideasInScope.first(where: { $0.id.uuidString == last }) else { return }
        selectedIdeaIDs[scope] = idea.id
        if scope != .frontDesk { layout = defaults.string(forKey: SettingsKey.lastLayout).flatMap(Layout.init) ?? .grid }
    }

    /// Writes are batched: 300 ms after the last change.
    func scheduleSave() {
        guard canSave else { return }
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            save()
        }
    }

    private func save() {
        let snapshot = projects.map { project in
            var project = project
            project.ideas = project.ideas.map(current)
            return project
        }
        do {
            try LibraryFile(projects: snapshot, closed: closedIdeas, directions: directions, jobs: jobs).write(to: paths.library)
        } catch {
            notice = Notice(message: String(localized: "Couldn't save your library. \(error.localizedDescription)"))
        }
    }

    // MARK: Helpers

    /// An idea with its live session's state folded in, for saving and for undo.
    func current(_ idea: Idea) -> Idea {
        guard let session = sessions[idea.id] else { return idea }
        var idea = idea
        idea.sessionID = session.sessionID
        idea.openQuestion = session.openQuestion
        idea.wakesUntil = session.wakesUntil
        return idea
    }

    /// The conversation a session is in now. Its saved record only catches up when the library is written.
    func conversationID(of idea: Idea) -> String? {
        if let session = sessions[idea.id] { session.sessionID } else { idea.sessionID }
    }

    /// The open session that has this Claude conversation. Asks the live sessions, since `/resume`
    /// changes theirs before `projects` hears of it.
    private func openIdea(resuming sessionID: String?) -> Idea? {
        guard let sessionID else { return nil }
        return projects.lazy.flatMap(\.ideas).first { self.conversationID(of: $0) == sessionID }
    }

    func idea(_ id: UUID) -> Idea? {
        projects.lazy.flatMap(\.ideas).first { $0.id == id }
    }

    func project(containing ideaID: UUID) -> Project? {
        projects.first { $0.ideas.contains { $0.id == ideaID } }
    }

    func update(_ projectID: UUID, _ change: (inout Project) -> Void) {
        guard let index = projects.firstIndex(where: { $0.id == projectID }) else { return }
        change(&projects[index])
    }

    func updateIdea(_ ideaID: UUID, _ change: (inout Idea) -> Void) {
        guard let project = project(containing: ideaID) else { return }
        update(project.id) { project in
            guard let index = project.ideas.firstIndex(where: { $0.id == ideaID }) else { return }
            change(&project.ideas[index])
        }
        scheduleSave()
    }
}

/// Identifies one undo action, so the notice's Undo button can withdraw it from Edit › Undo.
private final class UndoToken {}

/// UserDefaults keys, shared by the Settings window and the library.
enum SettingsKey {
    static let defaultAgent = "defaultAgent"
    static let remoteControl = "remoteControl"
    static let skipPermissions = "skipPermissions"
    /// Anonymous usage counts (D29): on unless turned off in Settings.
    static let shareUsage = "shareUsage"
    /// Claude's own dictation in its prompt (D50).
    static let holdSpaceToTalk = "holdSpaceToTalk"
    /// The Claude Code version found last time, which says which hooks it knows.
    static let claudeVersion = "claudeVersion"
    /// Where you were when the app last quit.
    static let lastScope = "lastScope"
    static let lastLayout = "lastLayout"
    static let lastSession = "lastSession"
    /// How long a session has to be idle before it sleeps, in hours; 0 for never (D56).
    static let sleepAfterHours = "sleepAfterHours"
    /// How many helpers can work at once; 0 for none (D57).
    static let helpers = "helpers"
    /// Open the app again when it closes by itself (D61).
    static let reopensItself = "reopensItself"
    /// When the front desk's conversation began (D64).
    static let frontDeskBegan = "frontDeskBegan"
    /// The directions and jobs are open beside the front desk.
    static let showsJobs = "showsJobs"
    /// Directions that are typed but not saved.
    static let directionsDraft = "directionsDraft"
    /// Where earlier quick sessions worked has been worked out (D55).
    static let hasLookedBack = "hasLookedBack"

    static func register() {
        UserDefaults.standard.register(defaults: [
            defaultAgent: AgentKind.claude.rawValue, remoteControl: true, skipPermissions: false, shareUsage: true,
            holdSpaceToTalk: true, sleepAfterHours: 3.0, helpers: 3, reopensItself: true, showsJobs: true,
        ])
    }
}
