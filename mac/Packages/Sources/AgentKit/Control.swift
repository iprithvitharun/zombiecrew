import Foundation
import HarmonicCore

/// What the `crew` command in a session's terminal asks the app to do (D31): list, start and
/// organize sessions. Only the front desk can say something to another session (D60) or close it (D66), and any
/// other session can only close the helpers it started itself (D57).
public enum ControlCommand: Equatable, Sendable {
    case sessions
    case projects
    case new(NewSession)
    /// A session that does a piece of the caller's work, and answers it (D57).
    case helper(NewSession)
    /// The caller waits for a helper: has it answered?
    case helperResult(session: String)
    /// `unasked`: the front desk chose it, because the user lets it tidy up (D68).
    case close(session: String, unasked: Bool = false)
    case pin(session: String, on: Bool)
    case remoteControl(session: String, on: Bool)
    case addProject(path: String)
    /// What waits for the user, across sessions (D60).
    case waiting
    /// The last thing asked in a session, and what its agent said to it.
    case read(session: String)
    /// Starts a session that's asleep, so it can be opened from the phone again.
    case wake(session: String)
    /// The front desk puts one to sleep when the user asks, which frees its memory (D68).
    case sleep(session: String)
    /// The front desk passes on what the user said.
    case tell(session: String, message: String)
    /// The front desk waits for what a session says as its turn ends.
    case hear(session: String)
    /// Has it said it?
    case hearResult(id: String)
    /// The front desk waits until a notification can get through (D62).
    case notify
    case notifyResult(id: String)
    case closed
    case reopen(session: String)
    /// The user's jobs: when they run, and what waits for a yes (D62).
    case jobs
    case setJob(name: String, task: String, schedule: JobSchedule?)
    case changeJob(name: String, JobChange)
    /// The user lets a job do something without asking each time, or takes that back (D67).
    case allow(job: String, Job.Permission)
    case askFirst(job: String, aboutDrafts: Bool, aboutPulls: Bool)
    /// The front desk says it to the user at that time.
    case remind(text: String, JobSchedule)
    /// The front desk passes on the user's yes to what a round has ready (D63).
    case approve(session: String, message: String)
    /// A round has something for the user, and waits for their answer.
    case ready
    /// A round is over. Nothing waits for the user.
    case finished(result: String)
    /// A round pushes to one of the user's own pull requests, or answers a review bot there (D67).
    case pushPull(PullRequests.Link)
    case replyToBot(PullRequests.Link, text: String, resolving: Bool)
    /// Is that done?
    case pullResult(id: String)
    /// A round's session is about to use a tool: may it?
    case mayUse(payload: String)
    /// A session was refused the computer because another one has it.
    case freeComputer(ComputerUse.Request)

    public enum JobChange: String, Equatable, Sendable { case run, pause, resume, remove }

    public struct NewSession: Equatable, Sendable {
        public var task = ""
        public var project = ProjectChoice.caller
        /// Nil: the app's default agent.
        public var agent: AgentKind?
        /// Nil: the setting for new sessions.
        public var remoteControl: Bool?
        /// Work in a copy of the project even when its folder is free (D42).
        public var copy = false
        /// A helper that works in the folder of the session that asked, because it only reads.
        public var here = false

        public init(
            task: String = "", project: ProjectChoice = .caller, agent: AgentKind? = nil, remoteControl: Bool? = nil,
            copy: Bool = false, here: Bool = false
        ) {
            self.task = task
            self.project = project
            self.agent = agent
            self.remoteControl = remoteControl
            self.copy = copy
            self.here = here
        }
    }

    public enum ProjectChoice: Equatable, Sendable {
        /// The project of the session that asked.
        case caller
        /// A project's name or folder.
        case named(String)
        /// No project: a quick session, in `~/ZombieCrew` (D42, D44).
        case none
    }

    /// The longest first prompt `new` takes.
    static let maxTask = 8000

    /// Reads the words after `crew`. The error is the message to print.
    public static func parse(
        _ arguments: [String], now: Date = .now, calendar: Calendar = .current
    ) throws(ControlError) -> ControlCommand {
        guard let verb = arguments.first else { throw ControlError(usage) }
        let rest = Array(arguments.dropFirst())
        switch verb {
        case "sessions", "projects", "waiting", "closed", "jobs", "ready", "notify":
            guard rest.isEmpty else {
                throw ControlError(
                    "`crew \(verb)` takes no arguments." + (verb == "ready" ? " Run it on its own, then write the report as your last message." : ""))
            }
            return switch verb {
            case "sessions": .sessions
            case "projects": .projects
            case "waiting": .waiting
            case "jobs": .jobs
            case "ready": .ready
            case "notify": .notify
            default: .closed
            }
        case "read", "wake", "sleep", "hear", "reopen":
            guard rest.count == 1, !rest[0].isEmpty else { throw ControlError("usage: crew \(verb) SESSION") }
            return switch verb {
            case "read": .read(session: rest[0])
            case "wake": .wake(session: rest[0])
            case "sleep": .sleep(session: rest[0])
            case "hear": .hear(session: rest[0])
            default: .reopen(session: rest[0])
            }
        case "hear-result", "notify-result":
            // Asked by the command itself while it waits, so it isn't in the usage.
            guard rest.count == 1 else { throw ControlError(usage) }
            return verb == "hear-result" ? .hearResult(id: rest[0]) : .notifyResult(id: rest[0])
        case "tell", "approve":
            let message = typeable(rest.dropFirst().joined(separator: " "))
            guard let session = rest.first, !session.isEmpty, !message.isEmpty else {
                throw ControlError("usage: crew \(verb) SESSION \"\(verb == "tell" ? "MESSAGE" : "WHAT THE USER SAID YES TO")\"")
            }
            guard message.count <= maxTask else {
                throw ControlError("The message is too long: keep it under \(maxTask) characters.")
            }
            return verb == "tell" ? .tell(session: session, message: message) : .approve(session: session, message: message)
        case "finished":
            let result = typeable(rest.joined(separator: " "))
            guard !result.isEmpty else { throw ControlError("usage: crew finished \"WHAT CAME OF IT, IN A LINE\"") }
            return .finished(result: String(result.prefix(1000)))
        case "job": return try parseJob(rest, now: now, calendar: calendar)
        case "remind":
            let (schedule, words) = try parseWhen(rest, now: now, calendar: calendar)
            let text = typeable(words.joined(separator: " "))
            guard let schedule, !text.isEmpty else {
                throw ControlError("usage: crew remind --in 20m|--at 18:00 [--on 2026-12-31 | --days weekdays] \"WHAT TO REMIND THEM OF\"")
            }
            return .remind(text: text, schedule)
        case "pr": return try parsePull(rest)
        case "pr-result":
            // Asked by the command itself while it waits, so it isn't in the usage.
            guard rest.count == 1 else { throw ControlError(usage) }
            return .pullResult(id: rest[0])
        case "guard":
            // Asked by the hook in a round's session, so it isn't in the usage.
            guard rest.count == 1 else { throw ControlError(usage) }
            return .mayUse(payload: rest[0])
        case "new":
            return .new(try parseNew(rest))
        case "helper":
            let helper = try parseNew(rest, isHelper: true)
            guard !helper.task.isEmpty else { throw ControlError("A helper needs a task: crew helper \"TASK\"") }
            return .helper(helper)
        case "helper-result":
            // Asked by the command itself while it waits, so it isn't in the usage.
            guard rest.count == 1 else { throw ControlError(usage) }
            return .helperResult(session: rest[0])
        case "close":
            let names = rest.filter { $0 != "--unasked" }
            guard names.count == 1, rest.count <= 2 else { throw ControlError("usage: crew close [--unasked] SESSION") }
            return .close(session: names[0], unasked: names.count != rest.count)
        case "pin", "unpin":
            guard rest.count == 1 else { throw ControlError("usage: crew \(verb) SESSION") }
            return .pin(session: rest[0], on: verb == "pin")
        case "remote-control":
            // `crew remote-control off` means this session.
            let (session, value) = rest.count == 1 ? ("this", rest[0]) : (rest.first ?? "", rest.last ?? "")
            guard (1...2).contains(rest.count), let on = ["on": true, "off": false][value.lowercased()] else {
                throw ControlError("usage: crew remote-control SESSION on|off")
            }
            return .remoteControl(session: session, on: on)
        case "add-project":
            guard rest.count == 1, !rest[0].isEmpty else { throw ControlError("usage: crew add-project FOLDER") }
            return .addProject(path: rest[0])
        case "computer":
            // Asked by the app's own hook, so it isn't in the usage.
            guard let request = ComputerUse.request(rest) else { throw ControlError(usage) }
            return .freeComputer(request)
        default:
            throw ControlError("Unknown command “\(verb)”.\n\n" + usage)
        }
    }

    // MARK: Jobs

    private static func parseJob(
        _ arguments: [String], now: Date, calendar: Calendar
    ) throws(ControlError) -> ControlCommand {
        let example = "crew job set \"Inbox\" --days weekdays --at 09:00,14:00 \"WHAT TO DO\""
        guard let verb = arguments.first else { throw ControlError("usage: \(example), or crew job run|pause|resume|remove NAME") }
        let rest = Array(arguments.dropFirst())
        if let change = JobChange(rawValue: verb) {
            guard rest.count == 1, let name = Job.name(from: rest[0]) else { throw ControlError("usage: crew job \(verb) NAME") }
            return .changeJob(name: name, change)
        }
        if verb == "allow" || verb == "ask-first" { return try parsePermission(rest, isGiven: verb == "allow") }
        guard verb == "set" else { throw ControlError("Unknown: crew job \(verb). Use set, run, pause, resume, remove, allow or ask-first.") }
        guard let first = rest.first, !first.hasPrefix("-"), let name = Job.name(from: first) else {
            throw ControlError("The job's name comes first: \(example)")
        }
        guard first.count <= Job.longestName else { throw ControlError("Give the job a name under \(Job.longestName) characters.") }
        let (schedule, words) = try parseWhen(Array(rest.dropFirst()), now: now, calendar: calendar)
        let task = typeable(words.joined(separator: " "))
        guard !task.isEmpty else { throw ControlError("Say what the job does: \(example)") }
        guard task.count <= maxTask else { throw ControlError("That's too long: keep it under \(maxTask) characters.") }
        return .setJob(name: name, task: task, schedule: schedule)
    }

    private static func parsePermission(_ arguments: [String], isGiven: Bool) throws(ControlError) -> ControlCommand {
        let usage = isGiven ? "usage: crew job allow NAME drafts WEBSITE, or crew job allow NAME pull-requests" : "usage: crew job ask-first NAME [drafts|pull-requests]"
        guard let name = arguments.first.flatMap(Job.name(from:)) else { throw ControlError(usage) }
        switch (Array(arguments.dropFirst()), isGiven) {
        case (["pull-requests"], true): return .allow(job: name, .pullRequests)
        case (let words, true) where words.count == 2 && words[0] == "drafts":
            guard let site = Job.website(from: words[1]) else { throw ControlError("“\(words[1])” isn't a website. Write it as in its address, such as mail.example.com.") }
            return .allow(job: name, .drafts(on: site))
        case ([], false): return .askFirst(job: name, aboutDrafts: true, aboutPulls: true)
        case (["drafts"], false): return .askFirst(job: name, aboutDrafts: true, aboutPulls: false)
        case (["pull-requests"], false): return .askFirst(job: name, aboutDrafts: false, aboutPulls: true)
        default: throw ControlError(usage)
        }
    }

    private static func parsePull(_ arguments: [String]) throws(ControlError) -> ControlCommand {
        let usage = "usage: crew pr push LINK, or crew pr reply [--resolve] COMMENT-LINK \"TEXT\""
        let words = arguments.dropFirst().filter { $0 != "--resolve" }
        guard let verb = arguments.first, let address = words.first else { throw ControlError(usage) }
        guard let link = PullRequests.Link(address) else {
            throw ControlError("“\(address)” isn't a pull request's link, such as https://github.com/acme/site/pull/12.")
        }
        let text = typeable(words.dropFirst().joined(separator: " "))
        switch verb {
        case "push" where words.count == 1 && arguments.count == 2: return .pushPull(link)
        case "reply" where !text.isEmpty:
            guard text.count <= maxTask else { throw ControlError("That's too long: keep it under \(maxTask) characters.") }
            return .replyToBot(link, text: text, resolving: arguments.contains("--resolve"))
        default: throw ControlError(usage)
        }
    }

    /// Takes `--days`, `--at`, `--on` and `--in` out of the words. No schedule when there's none of them.
    private static func parseWhen(
        _ arguments: [String], now: Date, calendar: Calendar
    ) throws(ControlError) -> (JobSchedule?, [String]) {
        var given: [String: String] = [:]
        var words: [String] = []
        var index = 0
        while index < arguments.count {
            let argument = arguments[index]
            if words.isEmpty, argument == "--" {
                words = Array(arguments[(index + 1)...])
                break
            }
            if words.isEmpty, argument.hasPrefix("--") {
                guard ["--days", "--at", "--on", "--in"].contains(argument) else {
                    throw ControlError("Unknown option \(argument): use --days, --at, --on or --in.")
                }
                index += 1
                guard index < arguments.count, !arguments[index].hasPrefix("--") else { throw ControlError("\(argument) needs a value.") }
                given[argument] = arguments[index].lowercased()
            } else {
                words.append(argument)
            }
            index += 1
        }
        if let wait = given["--in"] {
            guard given.count == 1, let match = wait.wholeMatch(of: /(\d{1,4})(m|min|h|d)/), let amount = Double(match.output.1), amount > 0 else {
                throw ControlError("--in takes a time from now by itself, such as 20m, 2h or 3d.")
            }
            let unit: Double = ["h": 3600, "d": 86400][String(match.output.2)] ?? 60
            return (.once(now.addingTimeInterval(amount * unit)), words)
        }
        guard let at = given["--at"] else {
            guard given.isEmpty else { throw ControlError("Say at what time too: --at 09:00, or several, --at 09:00,14:00.") }
            return (nil, words)
        }
        var times: Set<Int> = []
        for part in at.split(separator: ",") {
            guard let match = part.trimmingCharacters(in: .whitespaces).wholeMatch(of: /(\d{1,2}):(\d{2})/), let hour = Int(match.output.1),
                let minute = Int(match.output.2), hour < 24, minute < 60
            else { throw ControlError("“\(part)” isn't a time. Write it as 09:00 or 18:30, with a comma between several.") }
            times.insert(hour * 60 + minute)
        }
        guard !times.isEmpty, times.count <= 48 else { throw ControlError("--at takes 1 to 48 times.") }
        if let days = given["--days"] {
            guard given["--on"] == nil else { throw ControlError("Use --days to repeat it, or --on for one day, not both.") }
            return (.weekly(days: try weekdays(in: days), times: times.sorted()), words)
        }
        guard times.count == 1, let time = times.first else {
            throw ControlError("Several times a day need --days: daily, weekdays, weekends, or mon,wed,fri.")
        }
        var day = DateComponents(hour: time / 60, minute: time % 60)
        if let on = given["--on"] {
            guard let match = on.wholeMatch(of: /(\d{4})-(\d{2})-(\d{2})/) else { throw ControlError("--on takes a date such as 2026-12-31.") }
            (day.year, day.month, day.day) = (Int(match.output.1), Int(match.output.2), Int(match.output.3))
            guard let date = calendar.date(from: day), date > now, calendar.component(.day, from: date) == day.day else {
                throw ControlError("\(on) at \(at) isn't a time still to come.")
            }
            return (.once(date), words)
        }
        guard let date = calendar.nextDate(after: now, matching: day, matchingPolicy: .nextTime) else { throw ControlError("\(at) isn't a time.") }
        return (.once(date), words)
    }

    private static func weekdays(in text: String) throws(ControlError) -> [Int] {
        switch text {
        case "daily", "everyday", "every-day", "all": return JobSchedule.everyDay
        case "weekdays": return JobSchedule.weekdays
        case "weekends": return JobSchedule.weekends
        default:
            var days: Set<Int> = []
            for part in text.split(separator: ",") {
                let names = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
                guard let day = names.firstIndex(of: String(part.trimmingCharacters(in: .whitespaces).prefix(3))) else {
                    throw ControlError("“\(part)” isn't a day. Use daily, weekdays, weekends, or mon,wed,fri.")
                }
                days.insert(day + 1)
            }
            guard !days.isEmpty else { throw ControlError("--days takes daily, weekdays, weekends, or mon,wed,fri.") }
            return days.sorted()
        }
    }

    /// Text that's safe to type into a terminal: no control characters, which could end the paste it's typed
    /// as and press keys of their own.
    static func typeable(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { scalar in
            scalar == "\n" || scalar == "\t" || scalar.properties.generalCategory != .control
        })).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func parseNew(_ arguments: [String], isHelper: Bool = false) throws(ControlError) -> NewSession {
        var session = NewSession()
        var words: [String] = []
        var index = 0
        var optionsEnded = false
        func value(for option: String) throws(ControlError) -> String {
            index += 1
            guard index < arguments.count, !arguments[index].isEmpty else {
                throw ControlError("\(option) needs a value.")
            }
            return arguments[index]
        }
        while index < arguments.count {
            let argument = arguments[index]
            if optionsEnded || !argument.hasPrefix("-") {
                words.append(argument)
            } else {
                switch argument {
                case "--": optionsEnded = true
                case "--project", "-p": session.project = .named(try value(for: argument))
                case "--here" where isHelper: session.here = true
                case "--quick" where !isHelper: session.project = .none
                case "--copy" where !isHelper: session.copy = true
                case "--agent", "-a":
                    let name = try value(for: argument)
                    guard let agent = AgentKind(rawValue: name.lowercased()) else {
                        throw ControlError("Unknown agent “\(name)”: use claude, codex or deepseek.")
                    }
                    session.agent = agent
                case "--remote-control" where !isHelper: session.remoteControl = true
                case "--no-remote-control" where !isHelper: session.remoteControl = false
                default: throw ControlError("Unknown option \(argument) for `crew \(isHelper ? "helper" : "new")`.\n\n" + usage)
                }
            }
            index += 1
        }
        session.task = words.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard session.task.count <= maxTask else {
            throw ControlError("The task is too long: keep it under \(maxTask) characters.")
        }
        return session
    }

    /// Printed by `crew help` and with mistakes. The helper script prints the same text.
    public static let usage = """
        usage:
          crew sessions                       list sessions and what each is doing
          crew waiting                        what waits for the user, in every session
          crew read SESSION                   the last thing asked there, and the agent's whole answer
          crew wake SESSION                   start one that's asleep, so the phone can open it again
          crew sleep SESSION                  free its memory until it's wanted again (only the front desk can)
          crew closed                         list closed sessions
          crew reopen SESSION                 bring back a closed one, with its conversation
          crew projects                       list projects
          crew new [options] [TASK]           start a session; TASK is its first prompt
              --project NAME        in this project (default: this session's project)
              --quick               with no project, in ~/ZombieCrew
              --copy                in its own copy of the project, even if its folder is free
              --agent NAME          claude, codex or deepseek (default: the app's setting)
              --no-remote-control   don't open it from the phone (Claude only; on by default)
          crew helper [options] TASK          start a session for a piece of this session's work, wait for it,
                                              and print its answer; run it in the background
              --here                in this session's own folder, for work that changes no files
              --project NAME, --agent claude|codex
          crew close SESSION                  close a helper this session started, or any session when the user
                                              asks the front desk to; --unasked when they let it choose
          crew tell SESSION MESSAGE           pass on what the user said (only the front desk can)
          crew hear SESSION                   wait until it has finished, with what it left running, and print what
                                              it says (only the front desk can; run it in the background)
          crew jobs                           the user's jobs: when each runs, and what waits for their yes
          crew job set NAME [when] TASK       add a job, or change the one with that name (only the front desk);
                                              without a time it runs only when the user asks
              --days weekdays --at 09:00,14:00    every week: daily, weekdays, weekends, or mon,wed,fri;
                                                  for every hour, list the hours (48 times at most)
              --at 18:00, --on 2026-12-31 --at 18:00, --in 2h    once
          crew job run|pause|resume|remove NAME
          crew job allow NAME drafts WEBSITE  let it leave messages typed and unsent there, without asking
          crew job allow NAME pull-requests   let it push to the user's own open pull requests and answer review
                                              bots there, without asking; it never merges
          crew job ask-first NAME [drafts|pull-requests]    have it ask first again
          crew remind [when] TEXT             remind the user of it at that time (only the front desk)
          crew notify                         wait until a notification can reach the user's phone, or none is
                                              needed (only the front desk; run it in the background)
          crew approve SESSION MESSAGE        pass on the user's yes to what a job has ready (only the front desk)
          crew ready                          in a job's session: the message this turn ends with is a report, and
                                              waits for the user's answer
          crew finished RESULT                in a job's session: it's done, and nothing waits for the user
          crew pr push LINK                   in a job's session that may: push the last commit in this folder to
                                              the user's own pull request
          crew pr reply [--resolve] COMMENT-LINK TEXT    the same: answer a review bot's comment
          crew pin SESSION                    pin it to the Pinned board
          crew unpin SESSION                  take it off the Pinned board
          crew remote-control SESSION on|off  open a Claude session from the phone, or stop
          crew add-project FOLDER             add a folder as a project
        SESSION is an ID from `crew sessions`, or `this` for this session.
        TASK, MESSAGE, TEXT and RESULT can be `-`, to read them from standard input.
        """
}

/// A message for the person or agent who ran the command.
public struct ControlError: Error, Equatable, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
}

/// One `crew` command waiting in the requests folder: `<caller>.<reply id>.request`, holding the
/// caller's working folder and then each argument, every one ending in a NUL byte. Anything else in
/// the folder is removed. Requests can come from any program on the Mac, so the app checks each one.
public struct ControlRequest: Equatable, Sendable {
    /// The session whose terminal ran the command, as its environment says.
    public let callerID: UUID
    /// Names the reply file the command waits for.
    public let replyID: String
    /// Where the command ran, for relative paths.
    public let directory: String
    public let arguments: [String]
    /// Set when the request can't be run as sent, such as one that's too long: the reply says why.
    public let problem: String?

    /// It's from a hook, before a job's round uses a tool.
    public var isGuard: Bool { arguments.first == "guard" }

    static let maxBytes = 64 * 1024
    /// What a tool is about to do comes whole, with the file it writes.
    static let maxPayload = 4 * 1024 * 1024
    static let maxArguments = 64

    public init(callerID: UUID, replyID: String, directory: String, arguments: [String], problem: String? = nil) {
        self.callerID = callerID
        self.replyID = replyID
        self.directory = directory
        self.arguments = arguments
        self.problem = problem
    }

    /// Reads one request and deletes it. Nil for anything that isn't a whole request.
    public static func take(_ file: URL) -> ControlRequest? {
        let name = file.lastPathComponent
        // Hidden files are the helper's, still being written.
        guard !name.hasPrefix(".") else { return nil }
        defer { try? FileManager.default.removeItem(at: file) }
        let fields = name.split(separator: ".", omittingEmptySubsequences: false)
        guard fields.count == 3, fields[2] == "request", let callerID = UUID(uuidString: String(fields[0])),
            isReplyID(fields[1])
        else { return nil }
        let replyID = String(fields[1])
        let data: Data
        let tooLong = ControlRequest(
            callerID: callerID, replyID: replyID, directory: "", arguments: [],
            problem: "That command is too long: keep it under \(maxBytes / 1024) KB.")
        switch SmallFile.read(file, limit: maxPayload) {
        case .data(let read): data = read
        case .tooLarge: return tooLong
        case .unreadable: return nil
        }
        var parts = data.split(separator: 0, omittingEmptySubsequences: false).map {
            String(decoding: $0, as: UTF8.self)
        }
        guard data.count <= maxBytes || parts.dropFirst().first == "guard" else { return tooLong }
        // Every part ends in a NUL, so the last split is empty.
        guard parts.last == "", parts.count >= 2 else { return nil }
        parts.removeLast()
        let directory = parts.removeFirst()
        guard parts.count <= maxArguments else {
            return ControlRequest(
                callerID: callerID, replyID: replyID, directory: directory, arguments: [],
                problem: "That command has more than \(maxArguments) words. Put the task in quotes.")
        }
        return ControlRequest(callerID: callerID, replyID: replyID, directory: directory, arguments: parts)
    }

    /// Writes the answer the command prints: a first line with its exit status, then the text.
    public func reply(_ text: String, failed: Bool = false, in folder: URL) {
        let body = (failed ? "1" : "0") + "\n" + text + (text.isEmpty || text.hasSuffix("\n") ? "" : "\n")
        let hidden = folder.appending(path: ".\(replyID)")
        do {
            try Data(body.utf8).write(to: hidden)
            try FileManager.default.moveItem(at: hidden, to: folder.appending(path: replyID))
        } catch {
            try? FileManager.default.removeItem(at: hidden)
        }
    }

    /// Letters, digits and dashes only, so it's always a plain file name.
    static func isReplyID(_ id: Substring) -> Bool {
        (8...64).contains(id.count) && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
    }
}

/// Reads the small files agents' helpers leave for the app. Any program can put something in those
/// folders, so this never follows a link, never waits on a pipe or device, and stops at a size limit.
enum SmallFile {
    enum Read: Equatable {
        case data(Data)
        case tooLarge
        /// Missing, not a plain file, or unreadable.
        case unreadable
    }

    static func read(_ file: URL, limit: Int) -> Read {
        let descriptor = open(file.path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW)
        guard descriptor >= 0 else { return .unreadable }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return .unreadable }
        guard info.st_size <= limit else { return .tooLarge }
        do {
            let data = try handle.read(upToCount: limit + 1) ?? Data()
            return data.count > limit ? .tooLarge : .data(data)
        } catch {
            return .unreadable
        }
    }
}
