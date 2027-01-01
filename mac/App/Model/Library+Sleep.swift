import AgentKit
import AppKit
import HarmonicCore

/// Memory (D56): sessions with nothing to do sleep until you open them, and what they left running is
/// listed, with a way to stop it.
extension Library {
    // MARK: Sleeping

    /// How long a session has to be idle, or nil when they never sleep.
    var sleepsAfter: TimeInterval? {
        let hours = UserDefaults.standard.double(forKey: SettingsKey.sleepAfterHours)
        return hours > 0 ? hours * 3600 : nil
    }

    private func canSleep(_ ideaID: UUID) -> Bool {
        guard let idea = idea(ideaID), idea.pinnedAt == nil, idea.isFrontDesk != true, idea.messages?.isEmpty != false, sessions[ideaID]?.canSleep == true else { return false }
        // A change to Remote Control is waiting to be typed in, or a server would stop with it.
        return !remoteControlWaiting.contains(ideaID) && switchingRemoteControl[ideaID] == nil
            && !servers.contains { $0.sessionID == ideaID && $0.needsItsAgent }
    }

    func putToSleep(_ ideaID: UUID) {
        Task {
            // It may have started a server since the last look.
            await lookForServers()
            if sessions[ideaID]?.canSleep == true, !servers.contains(where: { $0.sessionID == ideaID && $0.needsItsAgent }) {
                sessions[ideaID]?.sleep()
            } else if let server = servers.first(where: { $0.sessionID == ideaID && $0.needsItsAgent }) {
                notice = Notice(message: String(localized: "It's running \(server.name), which would stop too. Stop that first."))
            }
        }
    }

    /// `crew sleep` from the front desk: the user wants its memory back (D68).
    func sleepForUser(_ idea: Idea, from caller: Idea) async throws(ControlError) -> String {
        guard caller.isFrontDesk == true else { throw ControlError("Only the front desk can put another session to sleep.") }
        guard idea.isFrontDesk != true, let session = sessions[idea.id] else { throw ControlError("The front desk stays awake.") }
        guard !session.canStart else { return "“\(idea.title)” is asleep already." }
        await lookForServers()
        guard canSleep(idea.id), !isWatched(idea.id) else {
            let reason =
                if session.status == .working { "it's still working" } else if session.openQuestion != nil || session.status == .needsYou { "it asks the user something" }
                else if idea.pinnedAt != nil { "the user has pinned it, to keep it awake" } else if isWatched(idea.id) || session.isBeingTypedIn { "the user has it in front of them" }
                else { "something it started is running or set for later, and would stop" }
            throw ControlError("“\(idea.title)” stays awake: \(reason).")
        }
        session.sleep()
        return "“\(idea.title)” goes to sleep. `crew tell` or `crew wake` brings it back where it was."
    }

    /// Everything that can sleep now, but the session you're in.
    private var sleepable: [UUID] {
        projects.flatMap(\.ideas).map(\.id).filter { $0 != selectedIdea?.id && canSleep($0) }
    }

    var canPutToSleep: Bool { !sleepable.isEmpty }

    func putIdleToSleep() {
        Task {
            await lookForServers()
            for id in sleepable { sessions[id]?.sleep() }
        }
    }

    private func sleepWhatIsIdle() {
        guard let sleepsAfter else { return }
        for ideaID in projects.flatMap(\.ideas).map(\.id) where canSleep(ideaID) {
            // The one you have open while you're here isn't idle, however long you read.
            if NSApp.isActive, selectedIdea?.id == ideaID { continue }
            if idleSince(ideaID).timeIntervalSinceNow < -sleepsAfter { sessions[ideaID]?.sleep() }
        }
        sleepWaitingRounds()
    }

    func idleSince(_ ideaID: UUID) -> Date {
        max(idea(ideaID)?.lastUsed ?? .now, sessions[ideaID]?.lastTouched ?? .distantPast)
    }

    // MARK: Waking

    /// A session's terminal came on screen: its agent starts, unless it has been idle for so long that it
    /// would be asleep. Opened on its own, it always starts.
    func show(_ idea: Idea) {
        guard let session = sessions[idea.id] else { return }
        if session.isAsleep {
            if layout == .focus { wake(idea.id) }
        } else if !session.hasRun {
            if let sleepsAfter, layout != .focus, idea.pinnedAt == nil, idea.messages?.isEmpty != false, session.openQuestion == nil,
                !session.hasWakeUp, idea.agent != .deepseek, idea.lastUsed.timeIntervalSinceNow < -sleepsAfter
            {
                session.startAsleep()
            }
            if !session.isAsleep { activate(idea) }
        }
    }

    func wake(_ ideaID: UUID) {
        guard let idea = idea(ideaID), sessions[ideaID]?.isAsleep == true else { return }
        select(idea)
        activate(idea)
    }

    // MARK: Servers

    /// While the app is open: looks for servers, often while you're here, and puts idle sessions to sleep.
    func keepHouse() async {
        retimeJobs()
        resumeRounds()
        await startWhatShouldBeAwake()
        await search.loadPrompts()
        var looks = 0
        while !Task.isCancelled {
            if NSApp.isActive || looks % 5 == 0 { await lookForServers() }
            looks += 1
            closeFinishedHelpers()
            settleRounds()
            runDueJobs()
            freshenFrontDesk()
            sleepWhatIsIdle()
            for idea in projects.flatMap(\.ideas) { passOn(idea.id) }
            try? await Task.sleep(for: .seconds(min(60, max(2, (sleepsAfter ?? 3600) / 4))))
        }
    }

    func lookForServers(after delay: Duration) {
        Task {
            try? await Task.sleep(for: delay)
            await lookForServers()
        }
    }

    func lookForServers() async {
        let inbox = paths.inbox.path
        let agents = agentProcesses
        let found = await Task.detached(priority: .utility) { Servers.running(inbox: inbox, agents: agents) }.value
        if found != servers { servers = found }
        stoppingServers.formIntersection(found.map(\.pid))
    }

    private var agentProcesses: Set<pid_t> { Set(sessions.values.compactMap(\.terminal.processID)) }

    func stop(_ server: RunningServer) {
        guard stoppingServers.insert(server.pid).inserted else { return }
        let inbox = paths.inbox.path
        let agents = agentProcesses
        Task {
            await Task.detached { await Servers.stop(server, inbox: inbox, agents: agents) }.value
            await lookForServers()
        }
    }

    /// The session a server came from, open or closed.
    func title(of server: RunningServer) -> String {
        idea(server.sessionID)?.title ?? closedIdeas.first { $0.id == server.sessionID }?.idea.title
            ?? String(localized: "A session that's gone")
    }
}
