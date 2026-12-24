import AgentKit
import Foundation
import HarmonicCore

/// Search (⌘K, D49): the field in the toolbar and the list under it. It finds open and closed sessions,
/// Claude conversations from other terminals, projects, and folders on this Mac to open as projects.
@MainActor @Observable
final class Search {
    enum Filter: CaseIterable {
        case all, open, closed
    }

    enum Item: Identifiable {
        case session(Idea, Project)
        case closed(ClosedIdea, Project)
        case conversation(ClaudeConversation)
        case project(Project)
        case folder(URL)
        /// Hand what was typed to an agent that knows this Mac, for a folder no name matches (D37).
        case ask(AgentInstall)

        var id: String {
            switch self {
            case .session(let idea, _): idea.id.uuidString
            case .closed(let closed, _): "closed-" + closed.id.uuidString
            case .conversation(let conversation): "claude-" + conversation.id
            case .project(let project): project.id.uuidString
            case .folder(let folder): "folder-" + folder.path
            case .ask: "ask"
            }
        }
    }

    struct Section: Identifiable {
        let title: String
        var items: [Item]
        var isUrgent = false
        /// How many there are when only the first few are listed.
        var total: Int?
        var id: String { title }
    }

    private(set) var isOpen = false
    var filter = Filter.all { didSet { highlighted = nil } }
    var query = "" {
        didSet {
            guard query != oldValue else { return }
            highlighted = nil
            problem = nil
            findFolders()
        }
    }
    /// The row Return opens; nil means the first.
    var highlighted: Item.ID?
    /// The agent looking for a folder, and why the last look found nothing.
    private(set) var asking: String?
    private(set) var problem: String?
    let dictation = Dictation()

    private var conversations: [ClaudeConversation] = []
    private var lastPrompts: [String: String] = [:]
    private var folders: [URL] = []

    @ObservationIgnored private weak var library: Library?
    @ObservationIgnored private var allFolders: [URL]?
    @ObservationIgnored private var lookingAtFolders: Task<Void, Never>?
    @ObservationIgnored private var askingTask: Task<Void, Never>?

    /// Closed sessions listed before you type or ask for all of them.
    private static let fewClosed = 3
    private static let fewMatches = 5

    init(library: Library) { self.library = library }

    /// Says what a sleeping session was about before search has been opened once.
    func loadPrompts() async {
        guard let library else { return }
        lastPrompts = await library.conversationIndex.lastPrompts()
    }

    // MARK: Opening and closing

    /// Opens it, or puts it away when it's already showing this.
    func toggle(_ filter: Filter = .all) {
        if isOpen, self.filter == filter { close() } else { open(filter) }
    }

    func open(_ filter: Filter = .all) {
        self.filter = filter
        guard !isOpen else { return }
        isOpen = true
        problem = nil
        allFolders = nil
        Task {
            guard let library else { return }
            async let prompts = library.conversationIndex.lastPrompts()
            async let found = library.conversationsToBringIn()
            lastPrompts = await prompts
            conversations = await found
        }
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        query = ""
        dictation.cancel()
        askingTask?.cancel()
        askingTask = nil
        asking = nil
    }

    // MARK: What it lists

    var sections: [Section] {
        guard let library else { return [] }
        let isTyping = !query.trimmingCharacters(in: .whitespaces).isEmpty
        return isTyping ? matches(in: library) : overview(of: library)
    }

    var openCount: Int { library?.projects.reduce(0) { $0 + $1.ideas.count } ?? 0 }
    var closedCount: Int { (library?.reopenable.count ?? 0) + conversations.count }

    /// Nothing typed: what needs you, then everything open by last use, then what you closed last.
    private func overview(of library: Library) -> [Section] {
        var sections: [Section] = []
        if filter != .closed {
            let waiting = library.waitingIdeas
            let open = library.projects.flatMap(\.ideas).filter { idea in !waiting.contains { $0.id == idea.id } }
                .sorted { $0.lastUsed > $1.lastUsed }
            sections = [
                Section(title: String(localized: "Needs you"), items: sessions(waiting, in: library), isUrgent: true),
                Section(title: String(localized: "Open, last used first"), items: sessions(open, in: library)),
            ]
        }
        switch filter {
        case .all:
            sections.append(
                Section(
                    title: String(localized: "Recently closed"),
                    items: Array(past(in: library).prefix(Self.fewClosed).map(\.item)),
                    total: closedCount > Self.fewClosed ? closedCount : nil))
        case .closed:
            sections = timeline(of: library)
        case .open: break
        }
        return sections.filter { !$0.items.isEmpty }
    }

    /// Sessions you closed here and Claude conversations from other terminals, newest first. Two lists one
    /// after the other hid that they were in order.
    private func past(in library: Library) -> [(item: Item, date: Date)] {
        let elsewhere = conversations.filter { !$0.isRunningElsewhere }.map { (Item.conversation($0), $0.lastUsed) }
        let closed = library.reopenable.compactMap { closed in
            library.home(of: closed).map { (Item.closed(closed, $0), closed.closedAt) }
        }
        return (closed + elsewhere).sorted { $0.1 > $1.1 }.map { (item: $0.0, date: $0.1) }
    }

    /// One timeline, under the day it happened.
    private func timeline(of library: Library) -> [Section] {
        let calendar = Calendar.current
        var sections: [Section] = []
        for (item, date) in past(in: library) {
            let day =
                if calendar.isDateInToday(date) {
                    String(localized: "Today")
                } else if calendar.isDateInYesterday(date) {
                    String(localized: "Yesterday")
                } else {
                    date.formatted(.dateTime.weekday(.wide).day().month(.wide))
                }
            if sections.last?.title == day {
                sections[sections.count - 1].items.append(item)
            } else {
                sections.append(Section(title: day, items: [item]))
            }
        }
        // Still going somewhere else: they can't be brought in until they're quit there.
        let elsewhere = conversations.filter(\.isRunningElsewhere).map(Item.conversation)
        return sections + [Section(title: String(localized: "Open in another terminal"), items: elsewhere)]
    }

    /// Something typed: the kinds with the closest match first, and the closest, then latest, in each.
    private func matches(in library: Library) -> [Section] {
        var found: [(section: Section, score: Int)] = []
        func add(_ title: String, _ items: [Item], limit: Int = .max) {
            let scored = items.compactMap { item in score(item).map { (item, $0) } }
            guard let best = scored.map(\.1).min() else { return }
            // Sorting is stable, so equally good matches stay in the order they came, latest first.
            let sorted = scored.sorted { $0.1 < $1.1 }.map(\.0)
            found.append((Section(title: title, items: Array(sorted.prefix(limit))), best))
        }
        if filter != .closed {
            let open = library.projects.flatMap(\.ideas).sorted { $0.lastUsed > $1.lastUsed }
            add(String(localized: "Open"), sessions(open, in: library))
        }
        if filter == .all { add(String(localized: "Projects"), library.openProjects.map(Item.project)) }
        if filter != .open {
            add(String(localized: "Closed"), closedItems(in: library), limit: filter == .all ? Self.fewMatches : .max)
            add(
                String(localized: "From other terminals"), conversations.map(Item.conversation),
                limit: filter == .all ? Self.fewMatches : .max)
        }
        var sections = found.enumerated().sorted { ($0.element.score, $0.offset) < ($1.element.score, $1.offset) }
            .map(\.element.section)
        guard filter == .all else { return sections }
        let known = Set(library.openProjects.map { URL(filePath: $0.path).standardizedFileURL.path })
        let new = folders.filter { !known.contains($0.standardizedFileURL.path) }
        if !new.isEmpty {
            sections.append(Section(title: String(localized: "Folders on this Mac"), items: new.map(Item.folder)))
        }
        if let agent = library.folderFindingAgent {
            sections.append(Section(title: String(localized: "Can't see it?"), items: [.ask(agent)]))
        }
        return sections
    }

    private func sessions(_ ideas: [Idea], in library: Library) -> [Item] {
        ideas.compactMap { idea in library.project(containing: idea.id).map { .session(idea, $0) } }
    }

    private func closedItems(in library: Library) -> [Item] {
        library.reopenable.compactMap { closed in library.home(of: closed).map { .closed(closed, $0) } }
    }

    private func score(_ item: Item) -> Int? {
        let (name, context) =
            switch item {
            case .session(let idea, let project): (idea.title, "\(project.name) \(request(of: idea) ?? "")")
            case .closed(let closed, let project): (closed.idea.title, "\(project.name) \(request(of: closed.idea) ?? "")")
            case .conversation(let conversation):
                (conversation.title, "\(conversation.folder) \(lastPrompts[conversation.id] ?? conversation.firstPrompt)")
            case .project(let project): (project.name, "")
            case .folder, .ask: ("", "")
            }
        // "Open the storefront repo" is how people say it.
        return SearchMatch.score(query, name: name, context: context)
            ?? SearchMatch.score(FolderMatcher.spokenName(in: query), name: name, context: context)
    }

    /// The last thing you asked in a session: what tells one from another. Claude keeps it; other agents'
    /// sessions have only what they were started with.
    func request(of idea: Idea) -> String? {
        if let id = library?.conversationID(of: idea), let last = lastPrompts[id] {
            return AgentLauncher.withoutHelperRules(last)
        }
        return idea.task.isEmpty ? nil : AgentLauncher.withoutHelperRules(idea.task)
    }

    func request(of conversation: ClaudeConversation) -> String {
        AgentLauncher.withoutHelperRules(lastPrompts[conversation.id] ?? conversation.firstPrompt)
    }

    // MARK: Keys

    /// The row Return opens.
    var target: Item? {
        let items = sections.flatMap(\.items)
        return items.first { $0.id == highlighted } ?? items.first
    }

    func move(_ step: Int) {
        let items = sections.flatMap(\.items)
        guard !items.isEmpty else { return }
        let current = items.firstIndex { $0.id == target?.id } ?? 0
        highlighted = items[min(max(current + step, 0), items.count - 1)].id
    }

    func nextFilter() {
        let all = Filter.allCases
        filter = all[((all.firstIndex(of: filter) ?? 0) + 1) % all.count]
    }

    func choose(_ item: Item) {
        guard let library else { return }
        if case .ask(let agent) = item {
            ask(agent)
            return
        }
        close()
        switch item {
        case .session(let idea, _): library.open(idea)
        case .closed(let closed, _): library.reopen(closed)
        case .conversation(let conversation): library.bringIn(conversation)
        case .project(let project): library.showAll(in: .project(project.id))
        case .folder(let folder): Task { await library.open(folder) }
        case .ask: break
        }
    }

    // MARK: Folders

    /// Folders are read only once something's typed, off the main thread.
    private func findFolders() {
        lookingAtFolders?.cancel()
        let request = query
        guard FolderMatcher.spokenName(in: request).count >= 3 else {
            folders = []
            return
        }
        lookingAtFolders = Task {
            let candidates = await folderCandidates()
            guard !Task.isCancelled else { return }
            folders = FolderMatcher.matches(for: request, among: candidates)
        }
    }

    private func folderCandidates() async -> [URL] {
        if let allFolders { return allFolders }
        let paths = library?.projects.map(\.path) ?? []
        let found = await Task.detached { FolderMatcher.candidates(home: .homeDirectory, projectPaths: paths) }.value
        allFolders = found
        return found
    }

    private func ask(_ agent: AgentInstall) {
        guard askingTask == nil, let executable = agent.path else { return }
        let request = query
        problem = nil
        asking = agent.agent.displayName
        askingTask = Task {
            let folder = await FolderFinder.find(request, agent: agent.agent, executable: executable)
            guard !Task.isCancelled else { return }
            askingTask = nil
            asking = nil
            guard let folder else {
                problem = String(localized: "\(agent.agent.displayName) couldn't tell which folder you mean.")
                return
            }
            close()
            await library?.open(folder)
        }
    }

    // MARK: Voice

    /// Typing takes over from talking, or the next words heard would replace what was typed.
    func typed() { dictation.cancel() }

    func toggleDictation() {
        guard dictation.phase == .off else {
            dictation.stop()
            return
        }
        Task {
            let candidates = await folderCandidates()
            guard isOpen else { return }
            dictation.start(folders: candidates) { [weak self] in self?.query = $0 }
        }
    }
}
