import AgentKit
import AppKit
import HarmonicCore
import HarmonicDesign
import Workspace

/// A session started with no project files itself under the one it turns out to work on (D55). The app sees
/// which files its agent changes, never what the terminal says (D16).
extension Library {
    // MARK: Seeing where it works

    /// Its agent changed a file, or ran a command somewhere.
    func noticeWork(_ work: HookEvent.Work, in ideaID: UUID) {
        guard let session = sessions[ideaID], canBeFiled(ideaID), let folder = projectFolder(of: work) else { return }
        session.tally.add(folder, isEdit: work.isEdit)
    }

    /// Only a session with no project, in the folder they share, that you haven't placed yourself.
    private func canBeFiled(_ ideaID: UUID) -> Bool {
        guard let project = project(containing: ideaID), project.kind == .quick, let idea = idea(ideaID) else { return false }
        return idea.isInPlace && idea.isPlacedByUser != true && idea.helperOf == nil
    }

    private func projectFolder(of work: HookEvent.Work) -> String? {
        WorkFolder.root(
            of: work.path, isFolder: !work.isEdit, projects: openProjects.map(\.path), excluding: [AppPaths.workspace.path])
            .map(Self.trueSpelling)
    }

    /// The folder as the disk spells it: `~/Documents/Site` and `~/Documents/site` are one project.
    private static func trueSpelling(_ path: String) -> String {
        (try? URL(filePath: path).resourceValues(forKeys: [.canonicalPathKey]))?.canonicalPath ?? path
    }

    // MARK: Filing

    /// A turn is over: if it's clear by now where the session works, it's filed there.
    func fileIfReady(_ ideaID: UUID) {
        guard canBeFiled(ideaID), let folder = sessions[ideaID]?.tally.home else { return }
        file([(ideaID, folder)])
    }

    /// Lists sessions under the projects they work on, adding the ones that aren't in the sidebar yet.
    /// Nothing else about them changes here, so it can be undone at any time.
    private func file(_ found: [(id: UUID, folder: String)]) {
        let found = found.filter { !beingFiled.contains($0.id) }
        guard !found.isEmpty else { return }
        beingFiled.formUnion(found.map(\.id))
        Task {
            defer { beingFiled.subtract(found.map(\.id)) }
            // A moment for its name: Claude often writes that during the first turn.
            try? await Task.sleep(for: .milliseconds(500))
            var filed: [(id: UUID, project: Project)] = []
            var added: Set<UUID> = []
            for (id, folder) in found where Self.isFolder(folder) {
                let known = Set(projects.map(\.id))
                let project = await open(URL(filePath: folder), showing: false)
                if !known.contains(project.id) { added.insert(project.id) }
                // It may have been closed, or moved by you, while the folder was looked at.
                guard canBeFiled(id) else { continue }
                list(id, under: project.id, workingIn: project.path)
                filed.append((id, project))
            }
            guard let first = filed.first, let title = idea(first.id)?.title else { return }
            offerUndo(
                filed.count == 1
                    ? String(localized: "Moved “\(title)” to \(first.project.name)")
                    : String(localized: "Moved \(filed.count) quick sessions to their projects"),
                named: String(localized: "Move Session")
            ) { [weak self] in
                self?.unfile(filed.map(\.id), removing: added)
            }
            for (id, _) in filed { settleIn(id) }
        }
    }

    /// Back among the quick sessions, for good. A project that was only added for them goes too.
    private func unfile(_ ids: [UUID], removing added: Set<UUID>) {
        for id in ids where idea(id) != nil {
            list(id, under: makeQuickProject().id, workingIn: idea(id)?.workFolder)
            updateIdea(id) { $0.isPlacedByUser = true }
        }
        for project in projects where added.contains(project.id) && project.ideas.isEmpty { remove(project) }
    }

    /// Moves a session's tab. In the grid its tile stays where it is until you go somewhere else, so
    /// nothing you're looking at jumps away.
    private func list(_ ideaID: UUID, under projectID: UUID, workingIn folder: String?) {
        guard var idea = idea(ideaID), let from = project(containing: ideaID) else { return }
        idea.workFolder = folder
        if from.id != projectID {
            if scope == .project(from.id), let place = ideasInScope.firstIndex(where: { $0.id == ideaID }) {
                lingering[ideaID] = place
            }
            update(from.id) { $0.ideas.removeAll { $0.id == ideaID } }
            update(projectID) { $0.ideas.append(idea) }
        }
        scheduleSave()
    }

    // MARK: By hand

    /// Where a session can be moved from its menu: any project but its own, and out of a project it only
    /// works on. A copy stays with the project it's a copy of.
    func destinations(for idea: Idea) -> [Project] {
        guard idea.isInPlace, idea.isFrontDesk != true, let project = project(containing: idea.id) else { return [] }
        let others = openProjects.filter { $0.id != project.id }
        let isAtHome = WorkFolder.contains(project.path, idea.copyPath)
        return others + (project.kind == .quick || isAtHome ? [] : [quickProject].compactMap(\.self))
    }

    func move(_ idea: Idea, to project: Project) {
        list(idea.id, under: project.id, workingIn: project.kind == .quick ? idea.workFolder : project.path)
        updateIdea(idea.id) { $0.isPlacedByUser = true }
        settleIn(idea.id)
    }

    // MARK: Settling in

    /// Has Claude itself work in the project's folder, with its own `/cd`: it reads the project's
    /// instructions and settings, and keeps the conversation. Only where Claude is trusted already, so it
    /// never brings up a question; only with nothing else working there; and only while you're not looking,
    /// since it redraws the terminal. Until then the session works as it did.
    func settleIn(_ ideaID: UUID) {
        guard let idea = idea(ideaID), idea.agent == .claude, idea.isInPlace, let session = sessions[ideaID],
            !session.hasTriedToSettle, let conversation = session.sessionID, session.isBetweenTurns,
            let project = project(containing: ideaID), project.kind != .quick, idea.workFolder == project.path,
            !WorkFolder.contains(project.path, idea.copyPath), !isOnScreen(ideaID),
            occupant(of: project, except: ideaID) == nil, ClaudeTrust.isTrusted(project.path)
        else { return }
        session.hasTriedToSettle = true
        session.typeMove(to: project.path)
        Task {
            // Claude moves the conversation's file at once. If it said no, nothing here has changed.
            for _ in 0..<20 {
                try? await Task.sleep(for: .milliseconds(500))
                guard await conversationIndex.isFiled(conversation, under: project.path) else { continue }
                if self.idea(ideaID) != nil { moved(ideaID, to: project.path) }
                return
            }
        }
    }

    /// Sessions that couldn't settle in yet, tried again when you've turned to something else.
    func settleWaiting() {
        for idea in openProjects.flatMap(\.ideas) where idea.workFolder != nil { settleIn(idea.id) }
    }

    private func isOnScreen(_ ideaID: UUID) -> Bool {
        guard NSApp.isActive else { return false }
        return layout == .focus ? selectedIdea?.id == ideaID : ideasInScope.contains { $0.id == ideaID }
    }

    /// Claude keeps a conversation under the folder it works in, and can only resume it from there. So when
    /// it has moved, by the app or because you typed `/cd`, the session starts there from now on.
    private func moved(_ ideaID: UUID, to folder: String) {
        updateIdea(ideaID) { $0.copyPath = folder }
        sessions[ideaID]?.folder = URL(filePath: folder)
    }

    /// Claude names its transcript in every hook. One in another place means the conversation has moved.
    func followFolder(_ folder: String, transcript: URL, of ideaID: UUID) {
        guard let idea = idea(ideaID), idea.isInPlace, ClaudeConversationIndex.isFiled(transcript, under: folder),
            !ClaudeConversationIndex.isFiled(transcript, under: idea.copyPath)
        else { return }
        moved(ideaID, to: folder)
        // You took a quick session somewhere: that says where it belongs better than any count.
        guard canBeFiled(ideaID), let project = projectFolder(of: .init(path: folder, isEdit: false)) else { return }
        file([(ideaID, project)])
    }

    // MARK: Closed sessions

    /// The project a closed session belongs to: where it worked, if it had none. It may not be in the
    /// sidebar: reopening the session adds it.
    func home(of closed: ClosedIdea) -> Project? {
        let project = projects.first { $0.id == closed.projectID }
        if let project, project.kind != .quick { return project }
        guard closed.idea.isInPlace, let folder = closed.idea.workFolder, closed.idea.isPlacedByUser != true || project == nil
        else { return project }
        return projectOrPreview(at: folder)
    }

    /// Closed sessions of one project, the latest first.
    func closedSessions(of project: Project) -> [ClosedIdea] {
        reopenable.filter { home(of: $0)?.path == project.path }
    }

    /// The project at a folder, or what it would look like in the sidebar.
    private func projectOrPreview(at folder: String) -> Project {
        openProjects.first { $0.path == folder }
            ?? Project(name: URL(filePath: folder).lastPathComponent, path: folder, kind: .folder, hue: ProjectHue.blue.rawValue)
    }

    // MARK: From the first message

    /// Projects that aren't in the sidebar but that sessions have worked on. Naming one in a new session's
    /// first message starts it there. Only the folder's name counts: tried on 188 real conversations,
    /// guessing from what earlier sessions were called was wrong six times for each time it was right.
    var pastProjects: [Project] {
        let folders = projects.flatMap(\.ideas).compactMap(\.workFolder) + closedIdeas.compactMap(\.idea.workFolder)
        let known = Set(openProjects.map(\.path))
        return Set(folders).subtracting(known).sorted().map(projectOrPreview)
    }

    // MARK: Sessions from before

    /// Once, after the update that brought this: works out where earlier quick sessions worked, from
    /// Claude's own record of them. Open ones are filed. Closed ones only remember it, so they don't fill
    /// the sidebar with old projects.
    func lookBack() async {
        let key = SettingsKey.hasLookedBack
        guard !UserDefaults.standard.bool(forKey: key), let quick = quickProject else { return }
        let open = quick.ideas.filter { canBeFiled($0.id) }
        let closed = closedIdeas.filter { $0.projectID == quick.id && $0.idea.isInPlace }.map(\.idea)
        let index = conversationIndex
        let ids = Set((open + closed).filter { $0.agent == .claude }.compactMap(\.sessionID))
        let work = await Task.detached(priority: .utility) { await index.work(of: ids) }.value
        var homes: [String: String] = [:]
        for (id, done) in work {
            var tally = WorkTally()
            for one in done { if let folder = projectFolder(of: one) { tally.add(folder, isEdit: one.isEdit) } }
            homes[id] = tally.home
        }
        for index in closedIdeas.indices where closedIdeas[index].idea.workFolder == nil {
            closedIdeas[index].idea.workFolder = closedIdeas[index].idea.sessionID.flatMap { homes[$0] }
        }
        file(open.compactMap { idea in idea.sessionID.flatMap { homes[$0] }.map { (idea.id, $0) } })
        UserDefaults.standard.set(true, forKey: key)
        scheduleSave()
    }

    private static func isFolder(_ path: String) -> Bool {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) && isFolder.boolValue
    }
}
