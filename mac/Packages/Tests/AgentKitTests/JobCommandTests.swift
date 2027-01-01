import Foundation
import HarmonicCore
import Testing

@testable import AgentKit

@Suite("Jobs, from the front desk (D62, D63)")
struct JobCommandTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return calendar
    }
    /// Monday 28 December 2026, 21:30 in India.
    private let now = ISO8601DateFormatter().date(from: "2026-12-28T16:00:00Z")!

    private func parsed(_ words: String...) throws -> ControlCommand { try ControlCommand.parse(words, now: now, calendar: calendar) }
    private func at(_ text: String) -> Date { ISO8601DateFormatter().date(from: text + ":00+05:30")! }

    @Test("A job is set with days and times, one time, or none")
    func set() throws {
        #expect(
            try parsed("job", "set", "Team asks", "--days", "weekdays", "--at", "14:00,10:00", "Read", "the channel")
                == .setJob(name: "Team asks", task: "Read the channel", schedule: .weekly(days: [2, 3, 4, 5, 6], times: [600, 840])))
        #expect(try parsed("job", "set", "Replies", "Draft replies") == .setJob(name: "Replies", task: "Draft replies", schedule: nil))
        #expect(try parsed("job", "set", "X", "--days", "Sun,monday", "--at", "9:05", "y") == .setJob(name: "X", task: "y", schedule: .weekly(days: [1, 2], times: [545])))
        #expect(try parsed("job", "set", "X", "--at", "18:00", "y") == .setJob(name: "X", task: "y", schedule: .once(at("2026-12-29T18:00"))), "18:00 has gone today")
        #expect(try parsed("job", "set", "X", "--on", "2026-12-31", "--at", "18:00", "y") == .setJob(name: "X", task: "y", schedule: .once(at("2026-12-31T18:00"))))
        #expect(try parsed("job", "set", "X", "--", "--at", "y") == .setJob(name: "X", task: "--at y", schedule: nil))
        #expect(try parsed("job", "pause", "Team asks") == .changeJob(name: "Team asks", .pause))
    }

    @Test("A job can be let do two things without asking, and nothing wider (D67)")
    func permissions() throws {
        #expect(try parsed("job", "allow", "Team asks", "drafts", "https://app.slack.com/client") == .allow(job: "Team asks", .drafts(on: "app.slack.com")))
        #expect(try parsed("job", "allow", "PRs", "pull-requests") == .allow(job: "PRs", .pullRequests))
        #expect(try parsed("job", "ask-first", "PRs") == .askFirst(job: "PRs", aboutDrafts: true, aboutPulls: true))
        #expect(try parsed("job", "ask-first", "PRs", "drafts") == .askFirst(job: "PRs", aboutDrafts: true, aboutPulls: false))
        for words in [
            ["job", "allow"], ["job", "allow", "X"], ["job", "allow", "X", "everything"], ["job", "allow", "X", "drafts"], ["job", "allow", "X", "drafts", "com"], ["job", "allow", "X", "merge"],
            ["job", "allow", "X", "drafts", "*.slack.com"], ["job", "allow", "X", "pull-requests", "merge"], ["job", "ask-first"], ["job", "ask-first", "X", "all"],
        ] { #expect(throws: ControlError.self, "\(words)") { try ControlCommand.parse(words) } }
        var job = Job(name: "Team asks", task: "Read #asks")
        #expect(!AgentLauncher.roundTask(for: job).contains("without asking") && !AgentLauncher.roundTask(for: job).contains("draft(\"TEXT\")"))
        job.allow(.drafts(on: "app.slack.com"))
        job.allow(.pullRequests)
        let task = AgentLauncher.roundTask(for: job)
        #expect(task.contains("app.slack.com") && task.contains(#"draft("TEXT")"#) && task.contains("crew pr push LINK"))
    }

    @Test("A round's work on a pull request names it by its link")
    func pulls() throws {
        let pull = try #require(PullRequests.Link("https://github.com/acme/site/pull/12"))
        let comment = try #require(PullRequests.Link("https://github.com/acme/site/pull/12#discussion_r345"))
        #expect(pull.repository == "acme/site" && pull.number == 12 && pull.comment == nil && comment.comment == 345)
        #expect(PullRequests.Link("https://github.com/acme/site/pull/12/files#r345")?.comment == 345)
        #expect(try parsed("pr", "push", "https://github.com/acme/site/pull/12") == .pushPull(pull))
        #expect(try parsed("pr", "reply", "--resolve", "https://github.com/acme/site/pull/12#discussion_r345", "Fixed", "in", "abc") == .replyToBot(comment, text: "Fixed in abc", resolving: true))
        #expect(try parsed("pr", "reply", "https://github.com/acme/site/pull/12#discussion_r345", "No") == .replyToBot(comment, text: "No", resolving: false))
        for words in [
            ["pr"], ["pr", "push"], ["pr", "push", "12"], ["pr", "push", "--force", "https://github.com/acme/site/pull/12"], ["pr", "push", "https://github.com/acme/site/pull/12", "main"],
            ["pr", "merge", "https://github.com/acme/site/pull/12"], ["pr", "reply", "https://github.com/acme/site/pull/12#discussion_r345"], ["pr", "push", "http://github.com/acme/site/pull/12"],
            ["pr", "push", "https://github.com/acme/site/pull/12;x"], ["pr", "push", "https://github.com/acme/../pull/12/x/y"],
        ] { #expect(throws: ControlError.self, "\(words)") { try ControlCommand.parse(words) } }
    }

    @Test("A round hears what other sessions have in hand (D66)")
    func inHand() {
        let task = AgentLauncher.roundTask(for: Job(name: "PRs", task: "Look at my PRs"), taken: ["“Fix icon” offers: push it"])
        #expect(task.contains("Other sessions have these in hand") && task.contains("- “Fix icon” offers: push it"))
        #expect(!AgentLauncher.roundTask(for: Job(name: "PRs", task: "x")).contains("in hand"))
    }

    @Test("A reminder is a time and some words")
    func remind() throws {
        #expect(try parsed("remind", "--in", "20m", "Call", "back") == .remind(text: "Call back", .once(now.addingTimeInterval(1200))))
        #expect(try parsed("remind", "--at", "22:00", "x") == .remind(text: "x", .once(at("2026-12-28T22:00"))))
        #expect(try parsed("remind", "--days", "daily", "--at", "08:00", "x") == .remind(text: "x", .weekly(days: JobSchedule.everyDay, times: [480])))
    }

    @Test("What can't be meant is refused, with what to write instead")
    func mistakes() {
        for words in [
            ["job"], ["job", "set"], ["job", "set", "--at", "10:00", "x"], ["job", "set", "X"], ["job", "set", "X", "--days", "weekdays", "y"],
            ["job", "set", "X", "--at", "25:00", "y"], ["job", "set", "X", "--at", "10", "y"], ["job", "set", "X", "--at", "10:00,11:00", "y"],
            ["job", "set", "X", "--days", "funday", "--at", "10:00", "y"], ["job", "set", "X", "--on", "2026-12-27", "--at", "10:00", "y"],
            ["job", "set", "X", "--on", "2027-02-30", "--at", "10:00", "y"], ["job", "set", "X", "--on", "2026-12-31", "--days", "daily", "--at", "10:00", "y"],
            ["job", "set", "X", "--every", "2h", "y"], ["job", "set", String(repeating: "x", count: 41), "y"], ["job", "stop", "X"], ["job", "run"],
            ["remind", "x"], ["remind", "--in", "soon", "x"], ["remind", "--in", "0m", "x"], ["remind", "--at", "10:00"],
            ["ready", "1. A reply"], ["finished", " "], ["approve", "1a2b"], ["jobs", "x"], ["guard"],
        ] { #expect(throws: ControlError.self, "\(words)") { try ControlCommand.parse(words, now: now, calendar: calendar) } }
    }

    @Test("A round ends with a report or a result, and the front desk passes on a yes")
    func rounds() throws {
        #expect(try parsed("ready") == .ready)
        #expect(try parsed("notify") == .notify && parsed("notify-result", "1") == .notifyResult(id: "1"))
        #expect(try parsed("finished", "Nothing", "new") == .finished(result: "Nothing new"))
        #expect(try parsed("approve", "1a2b", "yes to 1") == .approve(session: "1a2b", message: "yes to 1"))
        #expect(try parsed("jobs") == .jobs)
        #expect(try parsed("guard", "{}") == .mayUse(payload: "{}"))
    }

    @Test("Whose words a prompt is decides what it can lead to")
    func voices() {
        typealias Launcher = AgentLauncher
        for (isTyped, voice) in [(true, Launcher.Voice.user), (false, .app)] {
            #expect(Launcher.voice(of: "yes to 1", isTyped: isTyped) == voice && Launcher.voice(of: nil, isTyped: isTyped) == voice)
            #expect(Launcher.voice(of: Launcher.directionsChanged, isTyped: isTyped) == .user, "saving them is the user's own doing")
            #expect(Launcher.voice(of: Launcher.passedOn("yes"), isTyped: isTyped) == .frontDesk)
            #expect(Launcher.voice(of: Launcher.approved("yes to 1", said: nil), isTyped: isTyped) == .approval)
        }
        for text in [
            Launcher.hasReport("Team asks", session: "1a2b"), Launcher.hasResult("Team asks", result: "Posted"), Launcher.reminds("Call"), Launcher.carriesOn,
            Launcher.isStuck("Team asks", on: "Wants to run a command"), Launcher.hasFailed("Team asks", "Overloaded", session: "1a2b", next: "today at 14:00"),
            Launcher.roundTask(for: Job(name: "Team asks", task: "Read")), Launcher.helperTask("Read it", from: "x", in: .copy),
        ] { #expect(Launcher.voice(of: text, isTyped: true) == .app, "\(text.prefix(60))") }
        // Longer, and Claude would mark them as pasted from somewhere else.
        let long = String(repeating: "x", count: 900)
        for text in [
            Launcher.hasReport("Team asks", session: "1a2b"), Launcher.hasReport("Team asks", session: "1a2b", isLast: true),
            Launcher.carriesOn, Launcher.directionsChanged, Launcher.reminds(long),
            Launcher.hasFailed("Team asks", long, session: "1a2b", next: nil),
        ] {
            #expect(text.count < 600 && !text.contains("\n"), "\(text.count)")
        }
    }

    @Test("What waits is handed over one voice at a time, so a yes counts only for itself")
    func handingOver() {
        let (yes, no, news) = (AgentLauncher.approved("yes to 1", said: nil), AgentLauncher.passedOn("not 2"), AgentLauncher.carriesOn)
        #expect(AgentLauncher.next(of: []) == nil)
        let first = AgentLauncher.next(of: [no, no, yes, news])
        #expect(first?.text == no + "\n\n" + no && first?.rest == [yes, news])
        let second = AgentLauncher.next(of: first?.rest ?? [])
        #expect(second?.text == yes && second?.rest == [news])
    }

    @Test("A yes comes with what the user really said, when the front desk put it differently")
    func approval() {
        #expect(!AgentLauncher.approved("Yes to 1", said: "yes to 1").contains("What they said"))
        #expect(AgentLauncher.approved("Yes to item 1, the reply", said: "ya first\none ok").contains("“ya first one ok”"))
    }

    @Test("A long prompt that was pasted is read without the tags Claude puts round it")
    func pasted() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "pasted-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func prompt(_ text: String) throws -> String? {
            let file = folder.appending(path: "\(UUID()).prompt.1.json")
            try JSONSerialization.data(withJSONObject: ["prompt": text]).write(to: file)
            return HookEvent.take(file)?.prompt
        }
        let long = AgentLauncher.approved("yes\nto 1", said: nil)
        #expect(try prompt("\n\n<pasted_content id=\"340e\">\n\(long)\n</pasted_content id=\"340e\">\n") == long)
        #expect(try prompt("Fix this: <pasted_content id=\"a1\">\nfoo\n</pasted_content id=\"a1\">\nplease") == "Fix this:\nfoo\nplease")
        #expect(try prompt("  as typed ") == "  as typed ")
    }

    @Test("A round starts locked, and knows its job, its notes and when the last one was")
    func launch() {
        let paths = AppPaths(root: URL(filePath: "/tmp/zc"))
        let project = Project(name: "Quick Sessions", path: "/tmp/x", kind: .quick, hue: "indigo")
        var job = Job(name: "Team asks", task: "Read #asks")
        #expect(AgentLauncher.roundTask(for: job).contains("first round"))
        job.lastRun = now
        let task = AgentLauncher.roundTask(for: job, now: now)
        #expect(task.contains("“Team asks”") && task.contains("Read #asks") && task.contains("The last round began"))
        #expect(!task.contains("still wait"))
        // It knows what waits already, so it isn't brought twice.
        job.rounds = ["**One thing:** Ana asks about the price.\n\nDraft: …", nil, "Two things."].map { report in
            var round = Job.Round(id: UUID())
            round.report = report
            return round
        }
        let second = AgentLauncher.roundTask(for: job, now: now)
        #expect(second.contains("- `crew read \(job.rounds[0].id.uuidString.prefix(8).lowercased())`: One thing: Ana asks about the price.\n- "))
        #expect(second.contains("Two things.\n\nThe job: Read #asks") && !second.contains("Draft"))
        var idea = Idea(title: "Team asks", task: task, agent: .claude, slug: "team-asks", copyPath: "/tmp/x")
        func command() -> String { AgentLauncher.command(for: idea, in: project, resume: false, options: LaunchOptions(helpers: 3), paths: paths) }
        #expect(command().contains("claude-settings.json") && !command().contains("crew ready"))
        idea.jobID = job.id
        #expect(command().contains("round-settings.json") && command().contains("crew ready"))
        var desk = idea
        (desk.jobID, desk.isFrontDesk) = (nil, true)
        #expect(AgentLauncher.command(for: desk, in: project, resume: false, options: LaunchOptions(), paths: paths).contains("desk-settings.json"))
        idea.helperOf = UUID()
        #expect(!idea.isRound && command().contains("round-settings.json"), "its helpers are locked too")
        #expect(!command().contains("crew ready"))
    }
}
