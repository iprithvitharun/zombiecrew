import AgentKit
import AppKit
import HarmonicCore

/// How a round is ending. Whatever anyone says to it starts this afresh.
struct RoundRun {
    /// It has something for the user: what this turn ends with is its report.
    var isReady = false
    /// It said that nothing waits, so it closes as soon as you aren't looking at it.
    var isFinished = false
    /// It was finished, and you've asked it something more there. What it answers isn't news.
    var isAfterwards = false
    /// What it said as its turn ended, and when, if it said neither. `isToYou`: you were talking to it there.
    var ending: (text: String, at: Date, isToYou: Bool)?
    /// It pushed or posted something the user lets it do without asking (D67).
    var hasSent = false
    /// It's over because its report was left unanswered.
    var keepsReport = false
}

/// Jobs (D62): what the user wants done again and again, from directions in their own words. The front desk
/// makes the list, and the app keeps the times. Each time is a round: a new session that reads the job's notes,
/// works, saves them and closes. It can prepare anything, and the app stops it from sending until the user
/// has said yes (D63).
extension Library {
    /// The most rounds that work at the same time, so a full morning doesn't slow the Mac down.
    private static let roundsAtOnce = 2
    private static let mostJobs = 30
    /// How long a round's ending waits before it counts, if you were talking to it or it left something running, such as
    /// a server.
    private static let patience: TimeInterval = 15 * 60
    /// How long a round stays awake once it has brought you something.
    private static let waitsAwake: TimeInterval = 10 * 60
    /// How long one that ended without a word is left alone before the next one takes its place.
    private static let keepsItsPlace: TimeInterval = 30 * 60
    /// The same for one a usage limit stopped. Claude goes on by itself when that resets, unless it's switched off.
    private static let waitsForLimit: TimeInterval = 6 * 3600

    // MARK: Directions

    /// The user saved their directions: the front desk brings the jobs in line with them.
    func saveDirections(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text != directions else { return }
        directions = text
        writeDirections()
        scheduleSave()
        guard !text.isEmpty else {
            for job in jobs where job.isFromDirections == true { removeJob(job.id) }
            return
        }
        if !isReadingDirections { tellFrontDesk(AgentLauncher.directionsChanged) }
    }

    /// The front desk has yet to read them, or is making the list.
    var isReadingDirections: Bool {
        guard let desk = frontDesk else { return false }
        if desk.messages?.contains(AgentLauncher.directionsChanged) == true { return true }
        return sessions[desk.id]?.status == .working && sessions[desk.id]?.lastPrompt?.hasPrefix(AgentLauncher.directionsChanged) == true
    }

    /// The copy agents read. It's written over before each round, so nothing changes what they're told but you.
    /// Without a front desk there's nobody to read it.
    func writeDirections() {
        let text = """
            <!-- Written by \(AppInfo.name). Change it at the Front Desk in the app: anything changed here is lost. -->

            \(directions.isEmpty ? "The user hasn't written any directions yet." : directions)

            """
        try? FileManager.default.createDirectory(at: AppPaths.frontDesk, withIntermediateDirectories: true)
        // Read each time a conversation begins, so it's there from the start.
        let notes = AppPaths.frontDesk.appending(path: AppPaths.notesName)
        if !FileManager.default.fileExists(atPath: notes.path) { try? Data().write(to: notes) }
        guard (try? String(contentsOf: AppPaths.directions, encoding: .utf8)) != text else { return }
        try? text.write(to: AppPaths.directions, atomically: true, encoding: .utf8)
    }

    /// Types something into the front desk once it can take it, and starts it if it isn't running. The message
    /// says who's speaking.
    func tellFrontDesk(_ message: String) {
        let desk = frontDesk ?? startIdea("", agent: .claude, in: nil, showing: false, as: .frontDesk)
        // Still waiting to hear the same, it hears it once.
        if desk.messages?.contains(message) != true { updateIdea(desk.id) { $0.messages = ($0.messages ?? []) + [message] } }
        if sessions[desk.id]?.canStart == true { activate(desk) } else { passOnSoon(desk.id) }
    }

    // MARK: The list

    func updateJob(_ id: UUID, _ change: (inout Job) -> Void) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        change(&jobs[index])
        scheduleSave()
    }

    /// The job a session does a round of, and how that round stands. Nil for any other session, and once it's over.
    func jobRound(_ id: UUID) -> (job: Job, round: Job.Round)? {
        for job in jobs { if let round = job.rounds.first(where: { $0.id == id }) { return (job, round) } }
        return nil
    }

    private func updateRound(_ id: UUID, _ change: (inout Job.Round) -> Void) {
        guard let job = jobs.firstIndex(where: { $0.rounds.contains { $0.id == id } }), let round = jobs[job].rounds.firstIndex(where: { $0.id == id })
        else { return }
        change(&jobs[job].rounds[round])
        scheduleSave()
    }

    private func job(called name: String) throws(ControlError) -> Job {
        if let job = jobs.first(where: { $0.isCalled(name) }) { return job }
        throw ControlError("There's no job called “\(name)”. Run `crew jobs` for their names.")
    }

    func setJob(name: String, task: String, schedule: JobSchedule?, from caller: Idea) throws(ControlError) -> String {
        guard caller.isFrontDesk == true else {
            throw ControlError("Only the front desk sets up jobs. The user can ask it, or write it in their directions there.")
        }
        let isFromDirections = sessions[caller.id]?.lastPrompt?.hasPrefix(AgentLauncher.directionsChanged) == true
        var job = (try? self.job(called: name)) ?? Job(name: name, task: task)
        let isNew = !jobs.contains { $0.id == job.id }
        guard !isNew || jobs.count < Self.mostJobs else { throw ControlError("There are \(jobs.count) jobs already. Remove one first.") }
        job.task = task
        job.schedule = schedule
        job.nextRun = schedule?.next(after: .now)
        if isFromDirections { job.isFromDirections = true }
        if isNew { jobs.append(job) } else { updateJob(job.id) { $0 = job } }
        scheduleSave()
        return (isNew ? "Added" : "Changed") + " “\(job.name)”: \(Self.words(for: job))."
    }

    func remind(_ text: String, _ schedule: JobSchedule, from caller: Idea) throws(ControlError) -> String {
        guard caller.isFrontDesk == true else { throw ControlError("Only the front desk keeps reminders.") }
        guard jobs.count < Self.mostJobs else { throw ControlError("There are \(jobs.count) jobs already. Remove one first.") }
        let base = Job.name(from: text) ?? "Reminder"
        var name = base
        var number = 2
        while (try? job(called: name)) != nil {
            name = "\(base.prefix(Job.longestName - 4)) \(number)"
            number += 1
        }
        let job = Job(name: name, task: text, schedule: schedule, nextRun: schedule.next(after: .now), isReminder: true)
        jobs.append(job)
        scheduleSave()
        return "A reminder, \(Self.words(for: job)). You're told when it's time. `crew job remove \"\(name)\"` takes it away."
    }

    func changeJob(called name: String, _ change: ControlCommand.JobChange, from caller: Idea) throws(ControlError) -> String {
        guard caller.isFrontDesk == true else { throw ControlError("Only the front desk looks after jobs.") }
        let job = try job(called: name)
        switch change {
        case .run:
            let round = try runNow(job.id, isAskedFor: true)
            return "Started a round of “\(job.name)” in \(shortID(round)). You're told how it went."
        case .pause:
            setPaused(true, job.id)
            return "Paused “\(job.name)”."
        case .resume:
            setPaused(false, job.id)
            return "“\(job.name)” goes on: \(jobs.first { $0.id == job.id }.map(Self.words) ?? "")."
        case .remove:
            removeJob(job.id, saying: String(localized: "Front Desk removed “\(job.name)”"))
            return "Removed “\(job.name)”. Its notes stay in \(AppPaths.folder(ofJob: job.name).path)."
        }
    }

    func setPaused(_ isPaused: Bool, _ id: UUID) {
        updateJob(id) { job in
            job.isPaused = isPaused ? true : nil
            // What it missed while it was paused isn't made up for.
            if !isPaused { job.nextRun = job.schedule?.next(after: .now) }
        }
    }

    /// Its rounds go with it, and Undo brings it all back. The notes stay in its folder. `message` replaces the usual
    /// notice when it wasn't you who removed it.
    func removeJob(_ id: UUID, saying message: String? = nil) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        let job = jobs.remove(at: index)
        for state in job.rounds { if let round = idea(state.id) { close(round, quietly: true, keepsReport: state.report != nil) } }
        scheduleSave()
        if let message {
            notice = Notice(message: message) { [weak self] in self?.putBack(job, at: index) }
        } else {
            offerUndo(String(localized: "Removed “\(job.name)”"), named: String(localized: "Remove Job")) { [weak self] in self?.putBack(job, at: index) }
        }
    }

    /// It goes on as it was, with what it had waiting for you. What was still at work starts over at its next time.
    private func putBack(_ removed: Job, at index: Int) {
        guard !jobs.contains(where: { $0.id == removed.id || $0.isCalled(removed.name) }) else { return }
        var job = removed
        job.rounds.removeAll { $0.report == nil }
        if case .weekly = job.schedule { job.nextRun = job.schedule?.next(after: .now) }
        comingBack.formUnion(job.rounds.map(\.id))
        jobs.insert(job, at: min(index, jobs.count))
        for round in job.rounds { if let closed = closedIdeas.first(where: { $0.id == round.id }) { reopen(closed, showing: false) } }
        Task {
            try? await Task.sleep(for: .seconds(20))
            comingBack.subtract(job.rounds.map(\.id))
        }
        scheduleSave()
    }

    /// `crew jobs`.
    func jobsTable() -> String {
        guard !jobs.isEmpty else {
            return "No jobs yet. " + (directions.isEmpty ? "The user hasn't written directions either." : "The user's directions are in \(AppPaths.directions.path).")
        }
        return jobs.map { job in
            var lines = ["“\(job.name)”: \(Self.words(for: job))" + (job.isFromDirections == true ? " (from the directions)" : "")]
            lines.append("    does: \(job.task)")
            if let may = Self.permissions(of: job) { lines.append("    without asking, it may: \(may)") }
            for round in job.rounds {
                guard let idea = idea(round.id) else { continue }
                if let report = round.report {
                    lines.append("    WAITS FOR THE USER'S ANSWER in \(shortID(idea)): \(AgentLauncher.headline(of: report))")
                } else {
                    let what = round.isAnswered ? "does what the user answered, in" : "a round is open in"
                    lines.append("    \(what) \(shortID(idea)): \(sessions[idea.id]?.note ?? "")")
                }
            }
            if let result = job.result { lines.append("    last time: \(result)") }
            return lines.joined(separator: "\n")
        }.joined(separator: "\n")
    }

    /// When it runs, for the front desk: "weekdays at 10:00 and 14:00, next on Tue 29 Dec at 10:00".
    private static func words(for job: Job) -> String {
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_GB")
        func write(_ date: Date, _ format: String) -> String {
            clock.dateFormat = format
            return clock.string(from: date)
        }
        guard let schedule = job.schedule else { return "only when the user asks" }
        let words = schedule.words(time: { write($0, "HH:mm") }, day: { write($0, "EEE d MMM") })
        if job.isPaused == true { return words + ", paused" }
        if job.isFull { return words + ", but not until the user has answered one of its \(job.reports.count) reports" }
        guard case .weekly = schedule, let next = job.nextRun else { return words }
        return words + ", next on \(write(next, "EEE d MMM")) at \(write(next, "HH:mm"))"
    }

    // MARK: Time

    /// Starts what's due. A time that passed while the Mac slept is made up for once.
    func runDueJobs() {
        guard frontDesk != nil else { return }
        var free = Self.roundsAtOnce - openRounds.count { sessions[$0.id]?.status == .working }
        for job in jobs where job.isPaused != true && (job.nextRun ?? .distantFuture) <= .now {
            guard job.isReminder != true else {
                tellFrontDesk(AgentLauncher.reminds(job.task))
                if let next = job.schedule?.next(after: .now) { updateJob(job.id) { $0.nextRun = next } } else { jobs.removeAll { $0.id == job.id } }
                continue
            }
            // It stays due until there's room.
            guard free > 0 else { continue }
            updateJob(job.id) { $0.nextRun = job.schedule?.next(after: .now) }
            clearRounds(of: job)
            letGo(of: job.id)
            // Reports the user hasn't got round to don't pile up.
            guard looking(for: job.id) == nil, jobs.contains(where: { $0.id == job.id && !$0.isFull }) else { continue }
            do {
                try startRound(of: job.id)
                free -= 1
            } catch {
                updateJob(job.id) { $0.result = error.message }
            }
        }
    }

    /// 9:00 is 9:00 wherever the user is.
    func retimeJobs() {
        NSTimeZone.resetSystemTimeZone()
        for job in jobs where (job.nextRun ?? .distantPast) > .now {
            guard case .weekly = job.schedule else { continue }
            updateJob(job.id) { $0.nextRun = $0.schedule?.next(after: .now) }
        }
    }

    /// The round that's looking for something to bring. There's one at a time. Others can wait for you meanwhile, or do
    /// what you answered.
    private func looking(for id: UUID) -> Idea? {
        jobs.first { $0.id == id }?.rounds.first { $0.isLooking && rounds[$0.id]?.isAfterwards != true }.flatMap { idea($0.id) }
    }

    /// A round that failed makes way for the next, and so does one that ended without a word, such as after you stopped it.
    private func makesWay(_ round: Job.Round, atOnce: Bool) -> Bool {
        guard round.report == nil, !round.isAnswered || round.wasStopped == true, let session = sessions[round.id] else { return false }
        if session.status == .failed || session.hasClosed { return true }
        let patience =
            atOnce ? (session.leftRunning > 0 ? Self.patience : 0) : session.turn.isPausedByLimit ? Self.waitsForLimit : Self.keepsItsPlace
        return [.idle, .done].contains(session.status) && idleSince(round.id).timeIntervalSinceNow < -patience
    }

    /// The next round takes their place, and they close once you're done with them.
    private func clearRounds(of job: Job, atOnce: Bool = false) {
        let over = job.rounds.filter { makesWay($0, atOnce: atOnce) }.map(\.id)
        guard !over.isEmpty else { return }
        updateJob(job.id) { $0.rounds.removeAll { over.contains($0.id) } }
        for id in over { rounds[id] = RoundRun(isFinished: true) }
        settleRounds()
    }

    /// The report they've seen and left makes way when there are too many, so the job goes on looking (D66). Its session
    /// can be reopened for 30 days.
    private func letGo(of id: UUID) {
        guard let left = jobs.first(where: { $0.id == id })?.skipped, let report = left.report else { return }
        updateJob(id) {
            $0.rounds.removeAll { $0.id == left.id }
            $0.result = "Let go, because it was left unanswered: \(AgentLauncher.headline(of: report))"
        }
        rounds[left.id] = RoundRun(isFinished: true, keepsReport: true)
        settleRounds()
    }

    /// The user says something to the front desk, so what they could already read there and don't answer now, they've left.
    private func countWhatIsLeft() {
        for round in jobs.flatMap(\.rounds) where round.report != nil { updateRound(round.id) { $0.leave() } }
    }

    /// What other sessions offer or are doing, so a round doesn't do it again (D66).
    private func inHand(besides job: UUID) -> [String] {
        let others = projects.flatMap(\.ideas).filter {
            $0.isFrontDesk != true && $0.jobID != job && $0.helperOf == nil && $0.lastUsed.timeIntervalSinceNow > -Self.staysInHand
        }
        return others.sorted { $0.lastUsed > $1.lastUsed }.compactMap { idea -> String? in
            guard let session = sessions[idea.id] else { return nil }
            let id = shortID(idea)
            func line(_ verb: String, _ words: String) -> String {
                let plain = words.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                return "“\(idea.title)” (`crew read \(id)`) \(verb): \(plain.prefix(240))"
            }
            if let report = jobRound(idea.id)?.round.report { return line("has ready", AgentLauncher.headline(of: report)) }
            if let question = session.openQuestion { return line("asks", question) }
            if let offer = session.offer { return line("offers", offer) }
            return session.status == .working ? session.lastPrompt.map { line("is working on", $0) } : nil
        }.prefix(12).map(\.self)
    }

    /// How long something a session offered counts.
    private static let staysInHand: TimeInterval = 3 * 24 * 3600

    // MARK: A round

    /// You ask for a round now, so one that's over doesn't keep its place.
    @discardableResult
    func runNow(_ id: UUID, isAskedFor: Bool = false) throws(ControlError) -> Idea {
        if let job = jobs.first(where: { $0.id == id }) { clearRounds(of: job, atOnce: true) }
        return try startRound(of: id, isAskedFor: isAskedFor)
    }

    @discardableResult
    private func startRound(of id: UUID, isAskedFor: Bool = false) throws(ControlError) -> Idea {
        guard let job = jobs.first(where: { $0.id == id }), job.isReminder != true else { throw ControlError("That job is gone.") }
        if let open = looking(for: id) { throw ControlError("“\(job.name)” has a round at work in \(shortID(open)) already.") }
        guard startableAgents.contains(.claude) else { throw ControlError("Jobs need Claude Code, which isn't installed on this Mac.") }
        let folder = AppPaths.folder(ofJob: job.name)
        let notes = folder.appending(path: AppPaths.notesName)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if !FileManager.default.fileExists(atPath: notes.path) { try Data().write(to: notes) }
        } catch {
            throw ControlError("Couldn't make the folder for “\(job.name)”. \(error.localizedDescription)")
        }
        writeDirections()
        let round = startIdea(job.name, agent: .claude, in: nil, remoteControl: false, showing: false, as: .round(job, taken: inHand(besides: id)))
        rounds[round.id] = RoundRun()
        updateJob(id) { $0.rounds.append(Job.Round(id: round.id, isAskedFor: isAskedFor)) }
        return round
    }

    private func checkRound(_ idea: Idea) throws(ControlError) {
        guard idea.isRound else { throw ControlError("This is only for a job's own session. This isn't one.") }
    }

    /// The next round knows only what's in the notes, so they come first.
    private func checkNotes(of round: Idea) throws(ControlError) {
        let notes = URL(filePath: round.copyPath).appending(path: AppPaths.notesName)
        let changed = (try? FileManager.default.attributesOfItem(atPath: notes.path))?[.modificationDate] as? Date
        guard let changed, let asked = sessions[round.id]?.turns.askedAt, changed >= asked else {
            throw ControlError("Save \(AppPaths.notesName) first: it's all the next round knows, and it hasn't changed since you were last asked something.")
        }
    }

    /// What the user said meanwhile belongs in the round, and it only hears that between turns.
    private func checkMessages(for round: Idea) throws(ControlError) {
        guard round.messages?.isEmpty != false else { throw ControlError("The user has said something more. End your turn, and it comes to you.") }
    }

    /// What a helper is still at work on belongs in the round too.
    private func checkHelpers(of round: Idea) throws(ControlError) {
        let working = helpers.first { $0.value.callerID == round.id && sessions[$0.key]?.status == .working }.flatMap { idea($0.key) }
        if let working { throw ControlError("Your helper “\(working.title)” is still working. Wait for its answer, or close it: crew close \(shortID(working)).") }
    }

    /// `crew ready`: what it says next is for the user. It stays open for their answer.
    func ready(_ round: Idea) throws(ControlError) -> String {
        try checkRound(round)
        guard let state = jobRound(round.id)?.round else { throw ControlError("The user has removed this job. Run `crew finished`.") }
        try checkMessages(for: round)
        try checkNotes(of: round)
        try checkHelpers(of: round)
        rounds[round.id, default: RoundRun()].isReady = true
        return "Now write your report as your last message. The front desk tells the user, and their answer comes here, however long it takes."
            + (state.report == nil ? "" : " It takes the place of the one that waits, so say again what still counts.")
    }

    /// Its report, for the user. They see it in the session too, so the front desk says nothing while they're there.
    private func bring(_ words: String, of job: Job, from round: Idea) {
        rounds[round.id] = RoundRun(hasSent: rounds[round.id]?.hasSent == true)
        let report = words.isEmpty ? String(localized: "It ended without saying anything. Its session is still open.") : words
        updateRound(round.id) { $0.bring(report, isSeen: isWatched(round.id)) }
        noticeCovered(by: round)
        // Whatever was said yes to is over, also when something it started still runs.
        sessions[round.id]?.lock()
        sessions[round.id]?.asks(AgentLauncher.headline(of: report))
        guard !isWatched(round.id) else { return }
        let isFull = jobs.first { $0.id == job.id }?.isFull == true
        tellFrontDesk(AgentLauncher.hasReport(job.name, session: shortID(round), isLast: isFull && job.schedule != nil))
    }

    /// It got to its end, so the next one goes on from when it began. One that failed on the way leaves that as it was.
    private func noticeCovered(by round: Idea) {
        guard let job = round.jobID else { return }
        updateJob(job) { $0.lastRun = max($0.lastRun ?? .distantPast, round.createdAt) }
    }

    /// They've seen what a round has, so what they say from now on can be an answer to it.
    func noticeLook(at round: UUID) {
        guard let state = jobRound(round)?.round, state.report != nil, state.shownAt == nil else { return }
        updateRound(round) { $0.shownAt = .now }
    }

    /// `crew finished`: nothing waits for the user, so the session closes.
    func finished(_ result: String, from round: Idea) throws(ControlError) -> String {
        try checkRound(round)
        let open = jobRound(round.id)
        let session = sessions[round.id]
        if let state = open?.round, state.report != nil, session?.turns.heardUserAt ?? .distantPast <= state.reportedAt ?? .distantPast {
            throw ControlError("Your report still waits for the user's answer, so this session stays open. End your turn.")
        }
        try checkMessages(for: round)
        try checkNotes(of: round)
        try checkHelpers(of: round)
        let hasSent = rounds[round.id]?.hasSent == true
        rounds[round.id] = RoundRun(isFinished: true)
        if let (job, state) = open {
            // They answered, or asked for this round, or something went out in their name, so they hear how it went. Otherwise
            // there's nothing to say.
            if state.isAnswered || state.isAskedFor == true || hasSent { tellFrontDesk(AgentLauncher.hasResult(job.name, result: result)) }
            updateJob(job.id) { $0.result = result }
            noticeCovered(by: round)
            updateRound(round.id) {
                $0.forgetReport()
                $0.isAskedFor = nil
            }
        }
        session?.lock()
        return "Noted. End your turn now, and this session closes."
    }

    /// Whose words a session acts on, and how a round's turn ended.
    func noticeTurn(_ event: HookEvent) {
        guard let session = sessions[event.ideaID], let idea = idea(event.ideaID) else { return }
        switch session.hear(event) {
        case .asked:
            if idea.isRound { noticeWords(to: idea, by: session.voice) }
            if idea.isFrontDesk == true, session.voice == .user { countWhatIsLeft() }
        case .ended(let voice):
            guard idea.isRound else { _ = session.readsOn(); return }
            noticeEnd(event, of: idea, by: voice)
            // Something was said as it wrote its last words, and that's what it does now.
            if session.readsOn() { noticeWords(to: idea, by: session.voice) }
        case nil: break
        }
    }

    /// Something was said to a round, so how it ends starts afresh.
    private func noticeWords(to round: Idea, by voice: AgentLauncher.Voice) {
        let run = rounds[round.id]
        rounds[round.id] = RoundRun(isAfterwards: run?.isFinished == true || run?.isAfterwards == true, hasSent: run?.hasSent == true)
        // One that was over goes on when you ask it something more.
        if jobRound(round.id) == nil, let job = round.jobID { updateJob(job) { $0.rounds.append(Job.Round(id: round.id)) } }
        updateRound(round.id) {
            $0.wasStopped = nil
            // Passed on, it's your answer. Typed here it can be a question about the report, which waits until the
            // round says that it's settled.
            if [.frontDesk, .approval].contains(voice) { $0.report = nil }
        }
    }

    private func noticeEnd(_ event: HookEvent, of round: Idea, by voice: AgentLauncher.Voice) {
        let open = jobRound(round.id)
        switch event.kind {
        case .waitingForAgents, .done:
            if let (job, state) = open, let run = rounds[round.id], !run.isFinished {
                if run.isReady {
                    bring(event.reply ?? "", of: job, from: round)
                } else if let report = state.report {
                    sessions[round.id]?.asks(AgentLauncher.headline(of: report))
                } else if !run.isAfterwards, case .done = event.kind {
                    rounds[round.id]?.ending = (event.reply ?? "", .now, isToYou: voice == .user)
                }
            }
            guard case .done = event.kind else { return }
            Task {
                try? await Task.sleep(for: .seconds(1))
                settleRounds()
            }
        case .interrupted, .atPrompt: updateRound(round.id) { $0.wasStopped = true }
        case .errored(let error): noticeFailure(error ?? "Claude doesn't say which", of: round, isYours: voice == .user)
        default: break
        }
    }

    /// A round's agent closed by itself. If that was no error, you closed it, so you know.
    func noticeExit(of ideaID: UUID) {
        guard let round = idea(ideaID), let session = sessions[ideaID], let state = jobRound(ideaID)?.round,
            state.isAnswered || session.status == .failed
        else { return }
        noticeFailure(session.detail ?? String(localized: "Its agent closed."), of: round, isYours: session.voice == .user)
    }

    /// An error stopped a round, such as one from Claude's servers. If it was doing what the user answered, they say what
    /// happens next, because some of it can be done. Otherwise the next round takes over.
    private func noticeFailure(_ error: String, of round: Idea, isYours: Bool) {
        guard rounds[round.id]?.isFinished != true, let (job, state) = jobRound(round.id) else { return }
        guard !state.isAnswered else { return bring(Self.stoppedHalfway(error), of: job, from: round) }
        // Typing there, you see it yourself. A report still waits for you, whatever happened since.
        guard !isYours, state.report == nil else { return }
        // One that keeps coming back is news once, unless they asked for this round.
        let isNews = state.isAskedFor == true || job.result?.hasPrefix(Self.stopped) != true
        updateJob(job.id) { $0.result = Self.stopped + error }
        guard isNews else { return }
        let time = job.isPaused == true ? nil : job.nextRun.map { Self.soon.string(from: $0) }
        tellFrontDesk(AgentLauncher.hasFailed(job.name, error, session: shortID(round), next: time))
    }

    private static let stopped = "Stopped with an error: "

    private static func stoppedHalfway(_ why: String) -> String {
        String(localized: "It stopped before it was done with what you said: \(why)\n\nAnswer again, and it looks at what's done already and does the rest.")
    }

    /// "today at 14:00".
    private static let soon: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        formatter.formattingContext = .middleOfSentence
        return formatter
    }()

    /// Closes the rounds that are over, and brings the user what one said when it ended without a report.
    func settleRounds() {
        for (id, run) in rounds {
            guard let round = idea(id), let session = sessions[id] else {
                rounds[id] = nil
                continue
            }
            let open = jobRound(id)
            if run.isFinished {
                guard !session.isRunning || session.hasFinished || session.status == .failed else { continue }
                if let job = open?.job {
                    // Done for good, if it was for one time.
                    if case .once = job.schedule, job.nextRun == nil, job.rounds.count == 1 {
                        jobs.removeAll { $0.id == job.id }
                    } else {
                        updateJob(job.id) { $0.rounds.removeAll { $0.id == id } }
                    }
                }
                // Pinned, it's yours to keep.
                guard round.pinnedAt == nil, !isLookedAt(id), !session.terminal.hasUnsentInput else { continue }
                rounds[id] = nil
                close(round, quietly: true, keepsReport: run.keepsReport)
            } else if let job = open?.job, let ending = run.ending {
                let isDue = (session.leftRunning == 0 && !ending.isToYou) || ending.at.timeIntervalSinceNow < -Self.patience
                guard isDue, session.hasFinished, round.messages?.isEmpty != false, !session.terminal.hasUnsentInput else { continue }
                bring(ending.text, of: job, from: round)
            } else if let (job, state) = open, state.isAnswered, session.turn.isPausedByLimit, idleSince(id).timeIntervalSinceNow < -Self.waitsForLimit {
                bring(Self.stoppedHalfway(session.detail ?? String(localized: "a usage limit.")), of: job, from: round)
            }
        }
        // Closed by you: the next one can come.
        func isGone(_ round: Job.Round) -> Bool { idea(round.id) == nil && !comingBack.contains(round.id) }
        for job in jobs where job.rounds.contains(where: isGone) { updateJob(job.id) { $0.rounds.removeAll(where: isGone) } }
    }

    /// A round, or its helper, wants a permission, which only the user can give.
    func noticeStuckRound(_ idea: Idea) {
        guard let job = jobs.first(where: { $0.id == idea.jobID }), let session = sessions[idea.id] else { return }
        guard session.status == .needsYou, session.turn.question == nil else {
            knownStuck.remove(idea.id)
            return
        }
        guard knownStuck.insert(idea.id).inserted else { return }
        tellFrontDesk(AgentLauncher.isStuck(job.name, on: session.detail ?? String(localized: "it needs them")))
    }

    /// Rounds that wait for you give their memory back. Your answer wakes them.
    func sleepWaitingRounds() {
        for state in jobs.flatMap(\.rounds) where state.report != nil {
            guard let round = idea(state.id), round.pinnedAt == nil, !isLookedAt(round.id), round.messages?.isEmpty != false,
                idleSince(round.id).timeIntervalSinceNow < -Self.waitsAwake
            else { continue }
            sessions[round.id]?.sleep(evenWithQuestion: true)
        }
    }

    /// The app was closed while these were at work, so each picks up where it was. Those you had stopped don't.
    func resumeRounds() {
        guard frontDesk != nil else { return }
        writeDirections()
        // Those that were over, and only open because you were looking.
        for round in openRounds where jobRound(round.id) == nil { rounds[round.id] = RoundRun(isFinished: true) }
        for state in jobs.flatMap(\.rounds) where state.report == nil && state.wasStopped != true {
            guard let round = idea(state.id) else { continue }
            rounds[round.id] = RoundRun()
            if conversationID(of: round) != nil, round.messages?.isEmpty != false {
                updateIdea(round.id) { $0.messages = [AgentLauncher.carriesOn] }
            }
            if let current = idea(round.id) { activate(current) }
        }
    }

    // MARK: The user's yes

    /// Whether a session can't send anything yet: a round's or its helper's, unless the user is talking to it. Of
    /// Claude's own agents there, each goes by the turn that started it.
    func isLocked(_ idea: Idea, agent: String? = nil) -> Bool {
        idea.jobID != nil && sessions[idea.id]?.turns.voice(of: agent).canSend != true
    }

    /// `crew guard`, which a round's hook runs before each tool.
    func mayUse(_ payload: String, in idea: Idea) async throws(ControlError) -> String {
        guard idea.jobID != nil else { return "" }
        let paths = paths
        let sites = jobs.first { $0.id == idea.jobID }?.draftsOn ?? []
        // Looked at on the side: a long command can take a moment, and the app goes on meanwhile.
        let verdict = await Task.detached { RoundGuard.verdict(on: payload, draftsOn: sites, paths: paths) }.value
        if let instead = verdict.instead { return instead }
        guard let objection = verdict.objection, isLocked(idea, agent: verdict.agent) else { return "" }
        throw ControlError(objection)
    }

    // MARK: A new day

    /// The front desk begins a new conversation each day, once it has been quiet for a while and nothing waits.
    /// All it needs is in the app and its notes, and a long conversation only makes it slower and forgetful.
    func freshenFrontDesk() {
        guard let desk = frontDesk, let session = sessions[desk.id] else { return }
        // It never sleeps: if its agent closed, it starts again, but not over and over.
        guard !session.hasClosed else {
            if session.startedAt.timeIntervalSinceNow < -Self.patience { activate(desk) }
            return
        }
        let defaults = UserDefaults.standard
        guard session.sessionID != nil, let began = defaults.object(forKey: SettingsKey.frontDeskBegan) as? Date else {
            defaults.set(Date.now, forKey: SettingsKey.frontDeskBegan)
            return
        }
        guard !Calendar.current.isDateInToday(began), idleSince(desk.id).timeIntervalSinceNow < -Self.quietHours,
            session.hasFinished, !session.isBeingTypedIn, session.openQuestion == nil, session.leftRunning == 0, desk.messages?.isEmpty != false,
            jobs.allSatisfy(\.reports.isEmpty), !isWatched(desk.id)
        else { return }
        defaults.set(Date.now, forKey: SettingsKey.frontDeskBegan)
        session.typeClear()
    }

    private static let quietHours: TimeInterval = 3 * 3600
}
