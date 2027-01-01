import AgentKit
import AppKit
import HarmonicCore
import Workspace

/// How a helper starts (D57).
struct HelperOrder {
    let callerID: UUID
    /// The task with a helper's rules added. The session is still named after the task alone.
    let task: String
    let copies: Bool
    /// The folder it works in when that isn't a copy.
    var folder: String?
    /// The copy its own copy starts from, when the session that asked works in one.
    var source: URL?
    /// The job it helps with, when a round asked. Then it can't send anything either (D63).
    var jobID: UUID?
}

/// A helper at work.
struct HelperRun {
    let callerID: UUID
    /// When its copy was ready.
    var startedAt: Date
    /// The commit its copy started from.
    let commit: String?
    /// What it said as its turn ended, and when. Nil while it works.
    var answer: (text: String, at: Date)? { didSet { isChanged = nil } }
    /// Whether it changed files in its copy, once that has been looked at.
    var isChanged: Bool?
    var isLookingForChanges = false
    /// How often it was asked something. More than once means you've joined in.
    var prompts = 0
    /// Its answer was handed over, so it closes as soon as you aren't looking at it.
    var isReported = false

    var isJoinedByUser: Bool { prompts > 1 }
}

/// Helpers (D57): a session hands a long, separate piece of its work to another, which answers it and
/// closes. The session that asked runs `crew helper` in the background, which waits here for the answer.
extension Library {
    /// How long an answer waits for something the helper left running, such as a build, to end first.
    private static let patience: TimeInterval = 15 * 60

    // MARK: Starting

    func startHelper(_ new: ControlCommand.NewSession, from caller: Idea, in directory: String) async
        throws(ControlError) -> String
    {
        let limit = UserDefaults.standard.integer(forKey: SettingsKey.helpers)
        guard limit > 0 else { throw ControlError("The user has turned helpers off, so do this yourself.") }
        guard caller.helperOf == nil else { throw ControlError("A helper can't start helpers. Do this yourself.") }
        let working = projects.flatMap(\.ideas).filter { idea in
            idea.helperOf != nil && [.working, .needsYou].contains(sessions[idea.id]?.status)
        }
        guard working.count < limit else {
            throw ControlError(
                "\(working.count) helper\(working.count == 1 ? " is" : "s are") working already, the most the user allows. Wait for one to finish, or do this yourself.")
        }
        // Of the agents, DeepSeek can't say what it answered.
        let agent = new.agent ?? (newIdeaAgent == .deepseek || caller.jobID != nil ? .claude : newIdeaAgent)
        // Only Claude asks the app before it uses a tool.
        guard caller.jobID == nil || agent == .claude else { throw ControlError("A round's helper has to be claude.") }
        guard agent != .deepseek else { throw ControlError("A helper can be claude or codex.") }
        guard startableAgents.contains(agent) else {
            throw ControlError("\(agent.displayName) isn't installed on this Mac.")
        }
        let project = try destination(new.project, caller: caller, in: directory)
        try countStart()

        // It goes on from the caller's own work when that's in a copy of the same project.
        let isSameProject = project != nil && project?.id == self.project(containing: caller.id)?.id
        let callersCopy = isSameProject && !caller.isInPlace ? URL(filePath: caller.copyPath) : nil
        let copies = project != nil && !new.here
        let isRepository = project?.isGitRepository == true
        let place: AgentLauncher.HelperPlace =
            project == nil ? .workspace : new.here ? .shared : isRepository ? .branch : .copy
        var order = HelperOrder(
            callerID: caller.id, task: AgentLauncher.helperTask(new.task, from: caller.title, in: place), copies: copies)
        order.source = callersCopy
        order.jobID = caller.jobID
        if new.here { order.folder = callersCopy?.path ?? project?.path }

        var commit: String?
        var leavesChangesBehind = false
        if copies, isRepository, let from = callersCopy ?? project.map({ URL(filePath: $0.path) }) {
            commit = try? await Copies.commit(in: from)
            leavesChangesBehind = await Copies.hasUncommittedChanges(in: from)
            guard self.idea(caller.id) != nil else { throw ControlError("The session that asked was closed.") }
        }
        let startedAt = Date.now
        let idea = startIdea(new.task, agent: agent, in: project, remoteControl: false, showing: false, as: .helper(order))
        helpers[idea.id] = HelperRun(callerID: caller.id, startedAt: startedAt, commit: commit)
        notice = Notice(message: String(localized: "“\(caller.title)” started a helper: “\(idea.title)”"))
        _ = try await waitForCopy(of: idea)

        // The command prints everything but the ID, then waits.
        var lines = [shortID(idea), "Started helper \(shortID(idea)) “\(idea.title)”. Its answer comes here when it's done."]
        if leavesChangesBehind { lines.append("It doesn't have your uncommitted changes: it started from the last commit.") }
        return lines.joined(separator: "\n")
    }

    // MARK: Its answer

    /// Something a helper's agent reported.
    func noticeHelper(_ event: HookEvent) {
        guard helpers[event.ideaID] != nil || idea(event.ideaID)?.helperOf != nil else { return }
        if event.prompt != nil {
            helpers[event.ideaID]?.prompts += 1
            // The first was its task. Another is yours, so it's your session now, and nobody else closes it.
            // A round's helper stays one unless you typed here yourself: it can't send anything until then.
            if helpers[event.ideaID]?.isJoinedByUser ?? true {
                updateIdea(event.ideaID) {
                    guard $0.jobID == nil || sessions[event.ideaID]?.turns.lastVoice == .user else { return }
                    $0.helperOf = nil
                    $0.jobID = nil
                }
            }
        }
        switch event.kind {
        case .done: helpers[event.ideaID]?.answer = (event.reply ?? "", .now)
        case .working, .goesOn, .waitingForAgents, .interrupted, .limited: helpers[event.ideaID]?.answer = nil
        default: break
        }
    }

    /// What `crew helper` prints as it ends, or "wait".
    func answer(ofHelper reference: String, for caller: Idea) throws(ControlError) -> String {
        guard let (id, run) = helpers.first(where: { id, run in
            run.callerID == caller.id && !run.isReported && id.uuidString.lowercased().hasPrefix(reference.lowercased())
        }) else { throw ControlError("That helper is gone.") }
        guard let idea = idea(id), let session = sessions[id] else {
            helpers[id] = nil
            throw ControlError("The helper was closed before it finished.")
        }
        if session.status == .failed {
            helpers[id] = nil
            throw ControlError(
                "The helper stopped with an error: \(session.detail ?? "unknown"). Its session \(shortID(idea)) “\(idea.title)” is still open.")
        }
        guard let answer = run.answer, session.status != .working else { return "wait" }
        let hasServer = servers.contains { $0.sessionID == id }
        if session.leftRunning > 0, !hasServer, answer.at.timeIntervalSinceNow > -Self.patience { return "wait" }

        // Looking through a big copy can take longer than the command waits for one reply, and an answer
        // given too late would be lost. So it's looked at on the side, and the command asks again.
        guard let isChanged = idea.isInPlace ? false : run.isChanged else {
            lookForChanges(byHelper: idea, since: answer.at)
            return "wait"
        }

        var lines = [answer.text.isEmpty ? "The helper finished without an answer." : answer.text, ""]
        if isChanged {
            let branch = idea.branch.map { " on branch \($0)," } ?? ""
            let next =
                run.isJoinedByUser
                ? "Check them and bring over what you want. The user has carried on in that session, so leave it open."
                : "Check them and bring over what you want, then run `crew close \(shortID(idea))`."
            lines.append("[Helper \(shortID(idea)) changed files. They're in \(idea.copyPath),\(branch) and nowhere else yet. \(next)]")
        } else if session.leftRunning > 0 {
            lines.append("[Helper \(shortID(idea)) is done, but its session stays open, because something it started is still running.]")
        } else {
            lines.append(idea.isInPlace ? "[Helper \(shortID(idea)) is done.]" : "[Helper \(shortID(idea)) is done and changed no files in its copy\(idea.branch == nil ? "" : ", other than any git ignores").]")
        }
        if isChanged || session.leftRunning > 0 || answer.text.isEmpty {
            helpers[id] = nil
            // Its memory isn't needed while its files wait to be looked at.
            if !isLookedAt(id) { session.sleep() }
        } else {
            helpers[id]?.isReported = true
            Task {
                try? await Task.sleep(for: .seconds(1))
                closeFinishedHelpers()
            }
        }
        return lines.joined(separator: "\n")
    }

    private func lookForChanges(byHelper idea: Idea, since answered: Date) {
        guard let run = helpers[idea.id], !run.isLookingForChanges else { return }
        // With no project to compare with, it can't tell.
        guard let project = project(containing: idea.id) else { helpers[idea.id]?.isChanged = true; return }
        helpers[idea.id]?.isLookingForChanges = true
        Task {
            let isChanged = await Copies.hasChanges(
                in: URL(filePath: idea.copyPath), of: project, startingAt: run.commit, since: run.startedAt)
            helpers[idea.id]?.isLookingForChanges = false
            // It may have gone on working meanwhile.
            if helpers[idea.id]?.answer?.at == answered { helpers[idea.id]?.isChanged = isChanged }
        }
    }

    // MARK: Closing

    /// A session that asked for help was closed, so nobody waits for the answer. Its helpers stay open.
    func forgetHelpers(of callerID: UUID) {
        for (id, run) in helpers where run.callerID == callerID { helpers[id] = nil }
    }

    /// Helpers that have answered close by themselves, but never under your eyes, and not once you've asked
    /// one something yourself, pinned it or started typing: then it's your session.
    func closeFinishedHelpers() {
        for (id, run) in helpers where run.isReported {
            guard let idea = idea(id), let session = sessions[id], !run.isJoinedByUser, idea.pinnedAt == nil,
                !session.terminal.hasUnsentInput
            else {
                helpers[id] = nil
                continue
            }
            if isLookedAt(id) { continue }
            helpers[id] = nil
            let caller = self.idea(run.callerID)?.title
            close(
                idea,
                saying: caller.map { String(localized: "“\($0)” has the answer from its helper “\(idea.title)”") }
                    ?? String(localized: "The helper “\(idea.title)” is done"))
        }
    }

    func isLookedAt(_ ideaID: UUID) -> Bool {
        selectedIdea?.id == ideaID && (layout == .focus || NSApp.isActive)
    }

    /// The user has this session in front of them right now, so there's no need to tell them about it. A Mac
    /// they have walked away from still shows what they looked at last.
    func isWatched(_ ideaID: UUID) -> Bool { NSApp.isActive && selectedIdea?.id == ideaID && Presence.isAtMac }

    /// `crew close` from the front desk: the user asked for it, in this turn. It can be reopened for 30 days.
    /// `unasked` is one it chose itself, because they let it tidy up (D68). Then it has to be plain that they're done
    /// with it.
    private func closeForUser(_ idea: Idea, unasked: Bool) throws(ControlError) -> String {
        guard idea.isFrontDesk != true, let session = sessions[idea.id] else { throw ControlError("The front desk stays open.") }
        if unasked {
            if let question = session.openQuestion { throw ControlError("“\(idea.title)” still asks the user: \(question)\nSo it stays, unless they say to close it.") }
            guard idleSince(idea.id).timeIntervalSinceNow < -Self.stillInUse else { throw ControlError("The user had “\(idea.title)” open in the last day, so it stays, unless they say to close it.") }
            guard !session.turn.isPausedByLimit, idea.helperOf == nil, let project = project(containing: idea.id), !Copies.isDisposable(idea, of: project) else {
                throw ControlError("“\(idea.title)” may have work that isn't anywhere else yet, so it stays, unless the user says to close it.")
            }
        }
        if jobRound(idea.id)?.round.report != nil {
            throw ControlError("“\(idea.title)” has something that waits for the user. Pass on their no with `crew tell`, and it closes by itself.")
        }
        if session.isPreparing || session.status == .working { throw ControlError("“\(idea.title)” is still working, so it was left open. The user can close it in the app.") }
        if session.status == .needsYou, session.openQuestion == nil {
            throw ControlError("“\(idea.title)” is in the middle of something, and asks the user: \(session.detail ?? "it needs them"). They can answer or close it in the app.")
        }
        guard idea.pinnedAt == nil else { throw ControlError("The user has pinned “\(idea.title)” to keep it. If they mean it, run `crew unpin \(shortID(idea))` first.") }
        guard !session.isBeingTypedIn, !isWatched(idea.id) else { throw ControlError("The user has “\(idea.title)” in front of them, so leave it to them.") }
        guard !session.hasSomethingGoing else {
            throw ControlError("Something “\(idea.title)” started is still running or set for later, and would stop. Tell the user: they can close it in the app.")
        }
        let asked = session.openQuestion ?? session.offer
        close(idea, saying: String(localized: "Front Desk closed “\(idea.title)”"))
        return "Closed “\(idea.title)”. `crew reopen \(shortID(idea))` brings it back, for 30 days." + (asked.map { "\nIt had asked: \($0)" } ?? "")
    }

    /// The front desk leaves one alone that was used since, unless it's told to close it.
    private static let stillInUse: TimeInterval = 24 * 3600

    /// `crew close`: only a session's own helpers, and not one the user has taken over. The front desk can close any
    /// session, when the user says so or lets it choose.
    func closeHelper(_ helper: Idea, of caller: Idea, unasked: Bool) throws(ControlError) -> String {
        if caller.isFrontDesk == true { return try closeForUser(helper, unasked: unasked) }
        guard helper.helperOf == caller.id else {
            throw ControlError("You can only close helpers this session started, and not once the user has carried on in them. The user closes other sessions in the app.")
        }
        guard helper.pinnedAt == nil, sessions[helper.id]?.terminal.hasUnsentInput != true, !isLookedAt(helper.id) else {
            throw ControlError("The user has “\(helper.title)” open, so leave it to them.")
        }
        helpers[helper.id] = nil
        close(helper, saying: String(localized: "“\(caller.title)” closed its helper “\(helper.title)”"))
        return "Closed “\(helper.title)”. The user can still reopen it."
    }
}
