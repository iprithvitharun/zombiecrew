import Foundation
import HarmonicCore

/// What the `crew` command in a session's terminal asks the app to do (D31): list, start and
/// organize sessions. Only the front desk can say something to another session (D60), and a session can
/// only close the helpers it started itself (D57).
public enum ControlCommand: Equatable, Sendable {
    case sessions
    case projects
    case new(NewSession)
    /// A session that does a piece of the caller's work, and answers it (D57).
    case helper(NewSession)
    /// The caller waits for a helper: has it answered?
    case helperResult(session: String)
    case close(session: String)
    case pin(session: String, on: Bool)
    case remoteControl(session: String, on: Bool)
    case addProject(path: String)
    /// What waits for the user, across sessions (D60).
    case waiting
    /// The last thing asked in a session, and what its agent said to it.
    case read(session: String)
    /// Starts a session that's asleep, so it can be opened from the phone again.
    case wake(session: String)
    /// The front desk passes on what the user said.
    case tell(session: String, message: String)
    /// The front desk waits for what a session says as its turn ends.
    case hear(session: String)
    /// Has it said it?
    case hearResult(id: String)
    case closed
    case reopen(session: String)
    /// A session was refused the computer because another one has it.
    case freeComputer(ComputerUse.Request)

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
    public static func parse(_ arguments: [String]) throws(ControlError) -> ControlCommand {
        guard let verb = arguments.first else { throw ControlError(usage) }
        let rest = Array(arguments.dropFirst())
        switch verb {
        case "sessions", "projects", "waiting", "closed":
            guard rest.isEmpty else { throw ControlError("`crew \(verb)` takes no arguments.") }
            return switch verb {
            case "sessions": .sessions
            case "projects": .projects
            case "waiting": .waiting
            default: .closed
            }
        case "read", "wake", "hear", "reopen":
            guard rest.count == 1, !rest[0].isEmpty else { throw ControlError("usage: crew \(verb) SESSION") }
            return switch verb {
            case "read": .read(session: rest[0])
            case "wake": .wake(session: rest[0])
            case "hear": .hear(session: rest[0])
            default: .reopen(session: rest[0])
            }
        case "hear-result":
            // Asked by the command itself while it waits, so it isn't in the usage.
            guard rest.count == 1 else { throw ControlError(usage) }
            return .hearResult(id: rest[0])
        case "tell":
            let message = typeable(rest.dropFirst().joined(separator: " "))
            guard let session = rest.first, !session.isEmpty, !message.isEmpty else {
                throw ControlError("usage: crew tell SESSION \"MESSAGE\"")
            }
            guard message.count <= maxTask else {
                throw ControlError("The message is too long: keep it under \(maxTask) characters.")
            }
            return .tell(session: session, message: message)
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
            guard rest.count == 1 else { throw ControlError("usage: crew close SESSION") }
            return .close(session: rest[0])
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
          crew close SESSION                  close a helper this session started
          crew tell SESSION MESSAGE           pass on what the user said (only the front desk can)
          crew hear SESSION                   wait until it has finished, and print what it says (only the front
                                              desk can; run it in the background)
          crew pin SESSION                    pin it to the Pinned board
          crew unpin SESSION                  take it off the Pinned board
          crew remote-control SESSION on|off  open a Claude session from the phone, or stop
          crew add-project FOLDER             add a folder as a project
        SESSION is an ID from `crew sessions`, or `this` for this session.
        TASK and MESSAGE can be `-`, to read them from standard input.
        Other sessions can't be closed from here: close them in the app.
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

    static let maxBytes = 64 * 1024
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
        switch SmallFile.read(file, limit: maxBytes) {
        case .data(let read): data = read
        case .tooLarge:
            return ControlRequest(
                callerID: callerID, replyID: replyID, directory: "", arguments: [],
                problem: "That command is too long: keep it under \(maxBytes / 1024) KB.")
        case .unreadable: return nil
        }
        var parts = data.split(separator: 0, omittingEmptySubsequences: false).map {
            String(decoding: $0, as: UTF8.self)
        }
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
