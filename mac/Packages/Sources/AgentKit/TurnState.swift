import HarmonicCore

/// What a session is doing, worked out from what its agent reports and the keys the user presses (D16,
/// D48, D51). Everything that decides whether a session needs you is here.
public struct TurnState: Equatable, Sendable {
    public enum Detail: Equatable, Sendable {
        case asks(AgentRequest)
        /// It ended its turn with a question it needs answered.
        case asksInText(String)
        /// It finished, and offered something more.
        case offers(String)
        case waitsForAgents(Int)
        case says(String)
    }

    public private(set) var status: IdeaStatus
    public private(set) var detail: Detail?
    /// A usage limit stopped it part-way. Claude goes on by itself at the reset, if it's still running.
    public private(set) var isPausedByLimit = false
    /// Open requests, oldest first: Claude and its agents can ask for several things at once.
    private var requests: [AgentRequest] = []
    /// A question still unanswered when Claude went on by itself, because something it started ended.
    private var unanswered: String?
    /// A question in text that a request now covers. It's back once the requests are answered.
    private var covered: String?

    public init(_ status: IdeaStatus = .idle, detail: Detail? = nil) {
        self.status = status
        self.detail = detail
    }

    /// The question it ended its turn with. Only an answer in its prompt clears it, not a key.
    public var question: String? {
        if case .asksInText(let question) = detail { question } else { nil }
    }

    public mutating func handle(_ event: HookEvent.Kind) {
        switch event {
        case .working(byUser: true):
            unanswered = nil
            become(.working)
        case .working(byUser: false), .goesOn:
            unanswered = question ?? covered ?? unanswered
            // One of Claude's agents can still be asking, whatever Claude itself is doing.
            if requests.isEmpty { become(.working) }
        case .waitingForAgents(let count, let asked):
            // It can ask while its agents go on without it.
            let question = asked.flatMap { $0.soundsOptional ? nil : $0.text }
            if !requests.isEmpty {
                covered = question
            } else if let question {
                become(.needsYou, .asksInText(question))
            } else {
                become(.working, .waitsForAgents(count))
            }
        case .asks(let request):
            // Claude also sends a message, six seconds later, that says less.
            if request.id == nil ? !requests.isEmpty : requests.contains(where: { $0.id == request.id }) { return }
            if requests.isEmpty { covered = question }
            requests.append(request)
            showRequests()
        case .usedTool(let id, let byItself):
            if let answered = requests.firstIndex(where: { $0.id == id }) ?? (byItself ? requests.firstIndex { $0.id == nil } : nil) {
                requests.remove(at: answered)
                showRequests()
            } else if byItself, requests.isEmpty {
                become(.working)
            }
        case .atPrompt:
            // It wants nothing. It does say the turn is over, which nothing else does when an older
            // Claude is stopped with Esc, or a question is dismissed.
            if question == nil, status == .working || status == .needsYou { become(.idle) }
        case .done(let asked):
            if let asked, asked.soundsOptional, unanswered == nil {
                become(.done, .offers(asked.text))
            } else if let question = asked.flatMap({ $0.soundsOptional ? nil : $0.text }) ?? unanswered {
                become(.needsYou, .asksInText(question))
            } else {
                become(.done)
            }
            unanswered = nil
        case .interrupted: become(.idle)
        case .limited(let message):
            become(.idle, .says(message ?? "Usage limit reached"))
            isPausedByLimit = true
        case .errored(let message): become(.failed, message.map(Detail.says))
        case .started(let cleared): if cleared { self = TurnState() }
        case .session, .named: break
        }
    }

    /// The user typed into the agent. A key can answer a permission, though Claude's hooks only say so
    /// once the command it allowed is over, which can be many minutes.
    public mutating func typed(_ edit: PromptEdit, into agent: AgentKind) {
        switch status {
        case .needsYou where question == nil:
            let takesOneKey = requests.first?.isAnsweredByKey != false
            if agent == .codex {
                // Its prompt has the keyboard: a letter, a number and Return all answer it. A question can
                // take a sentence.
                if !takesOneKey, edit == .type || edit == .clear { return }
                become(edit == .cancel ? .idle : .working)
            } else if edit == .cancel ? !requests.isEmpty : takesOneKey && (edit == .submit || edit == .choose) {
                if !requests.isEmpty { requests.removeFirst() }
                showRequests()
            }
        case .done where edit != .cancel && edit != .clear: seen()
        default: break
        }
    }

    /// The agent has written nothing for a few seconds. Agents with full hooks are never judged by this.
    public mutating func wentQuiet(_ agent: AgentKind, beforeItsFirstTurn: Bool) {
        guard status == .working else { return }
        switch agent {
        case .claude: break
        case .codex:
            // It redraws many times a second while it works, and says when a turn ends by itself. So it
            // was stopped or told no, or it's asking something before it starts.
            beforeItsFirstTurn ? become(.needsYou, .says("Codex is asking something")) : become(.idle)
        case .deepseek: become(.done)
        }
    }

    /// The user has looked at what a finished session made. Its offer still stands.
    public mutating func seen() {
        if status == .done { become(.idle, detail) }
    }

    /// The user says its question needs no answer.
    public mutating func dismissQuestion() {
        if question != nil { become(.idle) }
    }

    public mutating func become(_ status: IdeaStatus, _ detail: Detail? = nil) {
        self.status = status
        self.detail = detail
        isPausedByLimit = false
        requests = []
        covered = nil
    }

    private mutating func showRequests() {
        guard let first = requests.first else {
            return covered.map { become(.needsYou, .asksInText($0)) } ?? become(.working)
        }
        status = .needsYou
        detail = .asks(first)
    }
}
