import AgentKit
import Foundation
import HarmonicCore
import Workspace

/// The `crew` command in a session's terminal: an agent can list, start and organize sessions
/// (D31), through the same code as the menus. It can't keep a session, or close any but the helpers it
/// started (D57), and only the front desk can say something to one (D60) or close it (D66), in a turn the user began (D63). Any
/// program on the Mac can leave a request, so each one is checked here, whoever sent it.
extension Library {
    /// The most sessions the command starts in a minute, so a runaway agent can't flood the app.
    static let controlStartsPerMinute = 5

    func listenToRequests() {
        for folder in [paths.requests, paths.replies] {
            let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            for file in files { try? FileManager.default.removeItem(at: file) }
        }
        let requests = paths.requests
        requestsTask = Task { [weak self] in
            var last: Task<Void, Never>?
            for await files in FolderWatcher.changes(in: requests) {
                for file in files {
                    // Read off the main actor: whatever is in the folder, the app never waits on it.
                    guard let request = await Task.detached(operation: { ControlRequest.take(file) }).value else {
                        continue
                    }
                    // One after another, some take seconds. A round asks before each tool, and gives up after 15.
                    let before = request.isGuard ? nil : last
                    let answering = Task {
                        await before?.value
                        await self?.answer(request)
                    }
                    if !request.isGuard { last = answering }
                }
            }
        }
    }

    private func answer(_ request: ControlRequest) async {
        do throws(ControlError) {
            if let problem = request.problem { throw ControlError(problem) }
            guard let caller = idea(request.callerID) else {
                throw ControlError("That isn't one of \(AppInfo.name)'s sessions.")
            }
            let text = try await run(try ControlCommand.parse(request.arguments), from: caller, in: request.directory)
            request.reply(text, in: paths.replies)
        } catch {
            request.reply(error.message, failed: true, in: paths.replies)
        }
    }

    private func run(_ command: ControlCommand, from caller: Idea, in directory: String) async throws(ControlError)
        -> String
    {
        try checkWhoSpeaks(to: command, in: caller)
        noticeReading(of: command, by: caller)
        switch command {
        case .sessions: return sessionsTable(caller: caller)
        case .projects: return projectsTable()
        case .new(let new): return try await start(new, from: caller, in: directory)
        case .helper(let helper): return try await startHelper(helper, from: caller, in: directory)
        case .helperResult(let reference): return try answer(ofHelper: reference, for: caller)
        case .close(let reference, let unasked): return try closeHelper(try session(reference, caller: caller), of: caller, unasked: unasked)
        case .pin(let reference, let on):
            let idea = try session(reference, caller: caller)
            if (idea.pinnedAt != nil) != on { togglePin(idea) }
            return on ? "Pinned “\(idea.title)”." : "Unpinned “\(idea.title)”."
        case .remoteControl(let reference, let on):
            return try await setRemoteControl(on, for: try session(reference, caller: caller), caller: caller)
        case .addProject(let path):
            return try await addProject(at: path, from: directory)
        case .waiting: return waitingList(for: caller)
        case .read(let reference): return try await lastExchange(of: try session(reference, caller: caller), for: caller)
        case .wake(let reference): return try wakeInBackground(try session(reference, caller: caller))
        case .sleep(let reference): return try await sleepForUser(try session(reference, caller: caller), from: caller)
        case .tell(let reference, let message):
            return try await tell(try session(reference, caller: caller), message, from: caller)
        case .hear(let reference): return try await hear(try session(reference, caller: caller), from: caller)
        case .hearResult(let id): return try answer(toHearing: id, from: caller)
        case .notify: return try notify(from: caller)
        case .notifyResult(let id): return try canNotify(since: id, from: caller)
        case .closed: return closedTable()
        case .reopen(let reference): return try await reopenFromCommand(reference)
        case .jobs: return jobsTable()
        case .setJob(let name, let task, let schedule): return try setJob(name: name, task: task, schedule: schedule, from: caller)
        case .changeJob(let name, let change): return try changeJob(called: name, change, from: caller)
        case .allow(let name, let permission): return try allow(permission, jobCalled: name, from: caller)
        case .askFirst(let name, let drafts, let pulls): return try askFirst(aboutDrafts: drafts, aboutPulls: pulls, jobCalled: name, from: caller)
        case .pushPull(let link): return try workOnPull(link, from: caller) { try await $0.push(link, from: URL(filePath: directory)) }
        case .replyToBot(let link, let text, let resolving):
            return try workOnPull(link, from: caller) { try await $0.reply(to: link, text, resolving: resolving) }
        case .pullResult(let id): return try pullResult(id, for: caller)
        case .remind(let text, let schedule): return try remind(text, schedule, from: caller)
        case .approve(let reference, let message):
            return try await approve(try session(reference, caller: caller), message, from: caller)
        case .ready: return try ready(caller)
        case .finished(let result): return try finished(result, from: caller)
        case .mayUse(let payload): return try await mayUse(payload, in: caller)
        case .freeComputer(let request):
            return await freeComputer(request, for: caller).reply(to: request.event)
        }
    }

    /// What a session may ask for depends on whose words it's acting on (D63). Anyone may look. Without the
    /// user's word, a job's round only gets help and ends, and the front desk only looks.
    private func checkWhoSpeaks(to command: ControlCommand, in caller: Idea) throws(ControlError) {
        switch command {
        case .sessions, .projects, .waiting, .read, .hear, .hearResult, .notify, .notifyResult, .helperResult, .closed, .jobs, .freeComputer, .mayUse: return
        case .helper, .close, .ready, .finished: if caller.isFrontDesk != true { return }
        // They ask for themselves whether the user lets this job do that (D67).
        case .pushPull, .replyToBot, .pullResult: return
        default: break
        }
        if isLocked(caller) {
            throw ControlError("Not yet: that has to wait until the user says yes. Put it in your report.")
        }
        // What a session told it isn't the user's word, even when they had asked for it.
        if caller.isFrontDesk == true, let desk = sessions[caller.id], desk.voice != .user || desk.turns.isOnNews {
            throw ControlError("The user hasn't said so. Tell them what you'd do, and do it when they answer.")
        }
    }

    // MARK: Starting

    private func start(_ new: ControlCommand.NewSession, from caller: Idea, in directory: String) async
        throws(ControlError) -> String
    {
        let agent = new.agent ?? newIdeaAgent
        guard startableAgents.contains(agent) else {
            throw ControlError("\(agent.displayName) isn't installed on this Mac.")
        }
        if new.remoteControl != nil, agent != .claude {
            throw ControlError("Remote Control is for Claude sessions only.")
        }
        let project = try destination(new.project, caller: caller, in: directory)
        try countStart()

        let idea = startIdea(
            new.task, agent: agent, in: project, remoteControl: new.remoteControl, askedForCopy: new.copy,
            showing: false)
        let place =
            switch (project, idea.isInPlace) {
            case (let project?, true): "in \(project.name)'s own folder"
            case (let project?, false): "in its own copy of \(project.name)"
            case (nil, true): "with no project, in ~/\(AppPaths.workspace.lastPathComponent)"
            case (nil, false): "with no project, in its own folder"
            }
        notice = Notice(message: String(localized: "“\(caller.title)” started “\(idea.title)”"))
        let copied = try await waitForCopy(of: idea)

        var lines = ["Started \(shortID(idea)) “\(idea.title)” \(place), with \(agent.displayName)."]
        if !copied { lines.append("It's still making its copy of the project.") }
        if let project, !idea.isInPlace, !new.copy, let occupant = occupant(of: project), occupant.id != idea.id {
            lines.append("It got a copy because “\(occupant.title)” is working in the folder itself.")
        }
        if agent == .claude {
            lines.append(
                usesRemoteControl(idea)
                    ? "Remote Control is on: it shows in the Claude app on the phone once it starts."
                    : "Remote Control is off.")
            if !ClaudeTrust.isTrusted(idea.copyPath) {
                lines.append(
                    "Claude may first ask at the Mac whether it can work in this folder; it waits for that answer.")
            }
        }
        if new.task.isEmpty { lines.append("It has no task, so it waits for a prompt.") }
        lines.append("Run `crew sessions` to see how it's doing.")
        return lines.joined(separator: "\n")
    }

    func countStart() throws(ControlError) {
        controlStarts.removeAll { $0 < .now.addingTimeInterval(-60) }
        guard controlStarts.count < Self.controlStartsPerMinute else {
            throw ControlError(
                "\(Self.controlStartsPerMinute) sessions started in the last minute already. Try again in a minute.")
        }
        controlStarts.append(.now)
    }

    /// Waits for a new session's copy of its project, so a start that fails is reported to the caller,
    /// not only on the Mac. False when the copy is still being made after 10 s.
    func waitForCopy(of idea: Idea) async throws(ControlError) -> Bool {
        for _ in 0..<100 {
            if let failure = startFailures.removeValue(forKey: idea.id) {
                throw ControlError("Couldn't start “\(idea.title)”. \(failure)")
            }
            guard let session = sessions[idea.id] else {
                throw ControlError("“\(idea.title)” was closed before it started.")
            }
            if session.status == .failed {
                throw ControlError("Couldn't start “\(idea.title)”. \(session.detail ?? "")")
            }
            if !session.isPreparing || awaitingTrust.contains(where: { $0.ideaID == idea.id }) { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }

    /// Where `new` starts a session: nil for no project.
    func destination(_ choice: ControlCommand.ProjectChoice, caller: Idea, in directory: String)
        throws(ControlError) -> Project?
    {
        switch choice {
        case .none: return nil
        case .caller:
            // A quick session's "project" is just a home for sessions with none: a new one has none either.
            return project(containing: caller.id).flatMap { $0.kind == .quick ? nil : $0 }
        case .named(let name):
            if name == "this" { return try destination(.caller, caller: caller, in: directory) }
            if name.contains("/") || name.hasPrefix("~") {
                let path = Self.absolutePath(name, from: directory)
                if let project = openProjects.first(where: { Self.realPath($0.path) == path }) { return project }
                throw ControlError("\(path) isn't a project yet. Add it with `crew add-project \(name)`.")
            }
            if name.compare(String(localized: "Quick Sessions"), options: .caseInsensitive) == .orderedSame {
                return nil
            }
            let exact = openProjects.filter { $0.name.compare(name, options: .caseInsensitive) == .orderedSame }
            let found = exact.isEmpty ? openProjects.filter { $0.name.lowercased().hasPrefix(name.lowercased()) } : exact
            if found.count == 1 { return found[0] }
            let names = openProjects.map(\.name).joined(separator: ", ")
            throw ControlError(
                found.isEmpty
                    ? "No project is called “\(name)”. Projects: \(names.isEmpty ? "none yet" : names). To add a folder, run `crew add-project FOLDER`."
                    : "More than one project matches “\(name)”: \(found.map(\.name).joined(separator: ", ")).")
        }
    }

    // MARK: Organizing

    private func setRemoteControl(_ on: Bool, for idea: Idea, caller: Idea) async throws(ControlError) -> String {
        guard idea.agent == .claude else {
            throw ControlError(
                "Remote Control is for Claude sessions only; “\(idea.title)” runs \(idea.agent.displayName).")
        }
        if usesRemoteControl(idea) != on { toggleRemoteControl(idea) }
        let state = on ? "on" : "off"
        // A running Claude gets `/remote-control` typed in (D33): now if it's between turns, else later.
        // The caller's own session is mid-turn until this replies, so it's never awaited.
        if let switching = switchingRemoteControl[idea.id] {
            if await switching.value { return "Remote Control is \(state) for “\(idea.title)”, in the same conversation." }
            if !remoteControlWaiting.contains(idea.id) {
                return "Remote Control didn't turn \(state) for “\(idea.title)”. Run `crew sessions` to see where it is."
            }
        }
        if remoteControlWaiting.contains(idea.id) {
            let when = idea.id == caller.id ? "this turn ends" : "it's between turns with nothing typed"
            return "Remote Control turns \(state) for “\(idea.title)” when \(when), in the same conversation."
        }
        return "Remote Control is \(state) for “\(idea.title)”."
    }

    private func addProject(at path: String, from directory: String) async throws(ControlError) -> String {
        let path = Self.absolutePath(path, from: directory)
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), isFolder.boolValue else {
            throw ControlError("There's no folder at \(path).")
        }
        if let existing = projects.first(where: { Self.realPath($0.path) == path }) {
            return "“\(existing.name)” is already a project."
        }
        let project = await open(URL(filePath: path, directoryHint: .isDirectory), showing: false)
        notice = Notice(message: String(localized: "Added “\(project.name)”"))
        return "Added “\(project.name)” as a project. Start sessions in it with `crew new --project \"\(project.name)\" TASK`."
    }

    // MARK: Listing

    private func sessionsTable(caller: Idea) -> String {
        let rows = projects.flatMap { project in project.ideas.map { (project, $0) } }
        guard !rows.isEmpty else { return "No sessions." }
        var table = [["ID", "STATUS", "AGENT", "REMOTE", "PINNED", "USED", "PROJECT", "TITLE"]]
        var details: [Int: String] = [:]
        for (project, idea) in rows {
            let state = usesRemoteControl(idea) ? "on" : "off"
            let changing = remoteControlWaiting.contains(idea.id) || switchingRemoteControl[idea.id] != nil
            let remote = idea.agent == .claude ? (changing ? "turning \(state)" : state) : "-"
            var title = idea.id == caller.id ? "\(idea.title)  (this session)" : idea.title
            if idea.isFrontDesk == true { title += "  (the front desk)" }
            if idea.isRound { title += idea.id == caller.id ? "" : "  (a job's round)" }
            if let parent = idea.helperOf { title += parent == caller.id ? "  (your helper)" : "  (a helper)" }
            table.append([
                shortID(idea), status(of: idea), idea.agent.rawValue, remote, idea.pinnedAt == nil ? "no" : "yes",
                sessions[idea.id]?.status == .working ? "now" : Self.ago.localizedString(for: min(.now, idleSince(idea.id)), relativeTo: .now),
                project.name, title,
            ])
            if let detail = sessions[idea.id]?.detail { details[table.count - 1] = detail }
        }
        return Self.format(table, details: details)
    }

    private func projectsTable() -> String {
        guard !projects.isEmpty else { return "No projects yet. Add one with `crew add-project FOLDER`." }
        var table = [["NAME", "SESSIONS", "FOLDER"]]
        for project in openProjects + (quickProject.map { [$0] } ?? []) {
            let folder = project.kind == .quick ? "(sessions with no project)" : project.path
            table.append([project.name, "\(project.ideas.count)", folder])
        }
        return Self.format(table, details: [:])
    }

    /// One word for what a session is doing.
    private func status(of idea: Idea) -> String {
        if awaitingTrust.contains(where: { $0.ideaID == idea.id }) { return "asking-trust" }
        guard let session = sessions[idea.id] else { return "stopped" }
        if session.isPreparing { return "starting" }
        if session.isAsleep { return "asleep" }
        if !session.isRunning { return session.status == .failed ? "failed" : "stopped" }
        return switch session.status {
        case .working: "working"
        case .needsYou: "needs-you"
        case .done: "done"
        case .failed: "failed"
        case .idle: "idle"
        }
    }

    /// Columns padded to line up. A detail, such as Claude's question, goes on its own line below.
    private static func format(_ table: [[String]], details: [Int: String]) -> String {
        let widths = (0..<(table.first?.count ?? 0)).map { column in table.map { $0[column].count }.max() ?? 0 }
        return table.enumerated().map { index, row in
            let line = row.enumerated().map { column, cell in
                column == row.count - 1 ? cell : cell.padding(toLength: widths[column] + 2, withPad: " ", startingAt: 0)
            }.joined()
            guard let detail = details[index] else { return line }
            return line + "\n" + String(repeating: " ", count: widths[0] + 2) + "↳ " + detail
        }.joined(separator: "\n")
    }

    // MARK: Finding things

    /// A session by its ID (or the start of it), its exact title, or `this`.
    private func session(_ reference: String, caller: Idea) throws(ControlError) -> Idea {
        if reference == "this" { return caller }
        let ideas = projects.flatMap(\.ideas)
        let lowered = reference.lowercased()
        if lowered.count >= 4 {
            let byID = ideas.filter { $0.id.uuidString.lowercased().hasPrefix(lowered) }
            if byID.count == 1 { return byID[0] }
        }
        let byTitle = ideas.filter { $0.title.compare(reference, options: .caseInsensitive) == .orderedSame }
        if byTitle.count == 1 { return byTitle[0] }
        throw ControlError(
            byTitle.isEmpty
                ? "No session matches “\(reference)”. Run `crew sessions` for their IDs."
                : "More than one session is called “\(reference)”. Use its ID from `crew sessions`.")
    }

    func shortID(_ idea: Idea) -> String {
        String(idea.id.uuidString.lowercased().prefix(8))
    }

    /// A path as typed in the session's folder, with `~` and symlinks resolved, so `/tmp/site` and
    /// `/private/tmp/site` are the same project.
    static func absolutePath(_ path: String, from directory: String) -> String {
        let expanded = (path as NSString).expandingTildeInPath
        let url =
            expanded.hasPrefix("/")
            ? URL(filePath: expanded) : URL(filePath: directory, directoryHint: .isDirectory).appending(path: expanded)
        return realPath(url.standardizedFileURL.path(percentEncoded: false))
    }

    /// The real path of a folder that exists; otherwise the path without a trailing slash.
    static func realPath(_ path: String) -> String {
        guard let resolved = realpath(path, nil) else { return path.count > 1 ? path.replacing(/\/$/, with: "") : path }
        defer { free(resolved) }
        return String(cString: resolved)
    }
}
