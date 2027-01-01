import AgentKit
import Foundation
import HarmonicCore

/// Something a round has the app do to a pull request, and how that went.
struct PullRun {
    let callerID: UUID
    var answer: Result<String, ControlError>?
}

/// What the user lets a job do without asking each time (D67). There are two such things, and the app holds the job to
/// them: it types the draft itself, and it looks on GitHub before it pushes or answers.
extension Library {
    func allow(_ permission: Job.Permission, jobCalled name: String, from caller: Idea) throws(ControlError) -> String {
        let job = try jobToChange(name, from: caller)
        // It lasts, so it has to come from the user, and never from something the front desk has read since they spoke.
        guard let desk = sessions[caller.id], deskReadAt < desk.turns.askedAt else {
            throw ControlError("This lasts, and you've read what other sessions say since the user spoke. So ask the user whether “\(job.name)” may do this without asking, and run it first thing after their yes.")
        }
        updateJob(job.id) { $0.allow(permission) }
        let words = jobs.first { $0.id == job.id }.flatMap(Self.permissions) ?? ""
        notice = Notice(message: String(localized: "“\(job.name)” may do this without asking: \(words)")) { [weak self] in
            self?.updateJob(job.id) { ($0.draftsOn, $0.updatesPulls) = (job.draftsOn, job.updatesPulls) }
        }
        return "“\(job.name)” may do this without asking from its next round: \(words). Everything else still waits for a yes. Tell the user."
    }

    /// What sessions say can hold anything, also words that sound like the user's.
    func noticeReading(of command: ControlCommand, by caller: Idea) {
        guard caller.isFrontDesk == true else { return }
        switch command {
        case .read, .hear, .hearResult, .waiting: deskReadAt = .now
        // To make its jobs match the directions, it has to know which there are.
        case .jobs, .sessions: if sessions[caller.id]?.lastPrompt?.hasPrefix(AgentLauncher.directionsChanged) != true { deskReadAt = .now }
        default: break
        }
    }

    func askFirst(aboutDrafts: Bool, aboutPulls: Bool, jobCalled name: String, from caller: Idea) throws(ControlError) -> String {
        let job = try jobToChange(name, from: caller)
        updateJob(job.id) { $0.askFirst(aboutDrafts: aboutDrafts, aboutPulls: aboutPulls) }
        let left = jobs.first { $0.id == job.id }.flatMap(Self.permissions)
        return "“\(job.name)” asks first again." + (left.map { " It may still do this without asking: \($0)." } ?? "")
    }

    private func jobToChange(_ name: String, from caller: Idea) throws(ControlError) -> Job {
        guard caller.isFrontDesk == true else { throw ControlError("Only the user can let a job do something without asking, through the front desk.") }
        guard let job = jobs.first(where: { $0.isCalled(name) }) else { throw ControlError("There's no job called “\(name)”. The jobs are: \(jobs.map(\.name).joined(separator: ", ")).") }
        guard job.isReminder != true else { throw ControlError("“\(job.name)” is a reminder, so it does nothing by itself.") }
        return job
    }

    /// "leave unsent drafts on app.slack.com, and update your own pull requests". Nil when it always asks.
    static func permissions(of job: Job) -> String? {
        var parts: [String] = []
        if let sites = job.draftsOn, !sites.isEmpty { parts.append(String(localized: "leave unsent drafts on \(sites.formatted(.list(type: .and)))")) }
        if job.updatesPulls == true { parts.append(String(localized: "update your own pull requests and answer review bots")) }
        return parts.isEmpty ? nil : parts.formatted(.list(type: .and))
    }

    // MARK: Pull requests

    /// `crew pr`: the command waits for how it went, because a project's own checks can run as it pushes.
    func workOnPull(_ link: PullRequests.Link, from round: Idea, _ work: @escaping @Sendable (PullRequests) async throws -> String) throws(ControlError) -> String {
        guard round.isRound, let job = jobs.first(where: { $0.id == round.jobID }) else {
            throw ControlError("This is only for a job's own session. Use git and gh as usual.")
        }
        guard job.updatesPulls == true else { throw ControlError("The user hasn't let “\(job.name)” do this without asking, so it waits for their yes: put it in your report.") }
        let id = UUID().uuidString.lowercased()
        pullRuns[id] = PullRun(callerID: round.id)
        let pulls = PullRequests(run: Self.runner(paths))
        Task {
            do {
                let done = try await work(pulls)
                pullRuns[id]?.answer = .success(done)
                // It went out in the user's name, so they hear of it, also when there's nothing for them to do.
                rounds[round.id, default: RoundRun()].hasSent = true
            } catch {
                let why = (error as? ControlError)?.message ?? String(error.localizedDescription.suffix(1500))
                pullRuns[id]?.answer = .failure(ControlError(why))
            }
        }
        return id + "\nLooking at #\(link.number) on GitHub first."
    }

    func pullResult(_ id: String, for caller: Idea) throws(ControlError) -> String {
        guard let run = pullRuns[id], run.callerID == caller.id else { throw ControlError("Nobody waits for that any more.") }
        guard let answer = run.answer else { return "wait" }
        pullRuns[id] = nil
        return try answer.get()
    }

    /// `git` and `gh` as in the user's own terminal. Nobody is there to answer if one asks something.
    private static func runner(_ paths: AppPaths) -> PullRequests.Run {
        let shell = AgentDetector.loginShell
        let isUsual = ["zsh", "bash"].contains((shell as NSString).lastPathComponent)
        let script = "export PATH=\(paths.bin.path.shellQuoted):\"$PATH:\(AgentDetector.fallbackPath)\" GH_PROMPT_DISABLED=1 GIT_TERMINAL_PROMPT=0; exec \"$0\" \"$@\""
        return { program, arguments, folder in
            try await Shell.run(isUsual ? shell : "/bin/zsh", ["-l", "-c", script, program] + arguments, in: folder, timeout: .seconds(900))
        }
    }
}
