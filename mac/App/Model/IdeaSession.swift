import AgentKit
import AppKit
import HarmonicCore

/// One session's live state: its agent's terminal, and what the agent is doing, which comes from the
/// agent's hooks (D16) and what the user does in the terminal, never from reading its text.
@MainActor @Observable
final class IdeaSession {
    let ideaID: UUID
    let agent: AgentKind
    /// What the agent is doing, and whether it needs the user. The rules are in `TurnState`.
    private(set) var turn = TurnState()
    var status: IdeaStatus { turn.status }
    private(set) var statusSince = Date.now
    @ObservationIgnored private var isClosed = false
    private(set) var sessionID: String?
    private(set) var isPreparing = false
    private(set) var isRunning = false
    /// Its agent was stopped because nothing was happening, to free its memory. It wakes with its
    /// conversation when you open it (D56).
    private(set) var isAsleep = false
    /// The last thing you asked in it, to know it by while it sleeps.
    @ObservationIgnored var lastPrompt: String?
    /// When you last typed in it or opened it.
    @ObservationIgnored private(set) var lastTouched = Date.distantPast
    /// Whether this run of Claude started with Remote Control. Nil when the agent isn't running.
    private(set) var runningRemoteControl: Bool?

    /// When this run of the agent began.
    @ObservationIgnored private(set) var startedAt = Date.distantPast
    /// The conversations it has been in since then: `/clear` and `/resume` change it.
    @ObservationIgnored private var conversations: Set<String> = []
    /// What the agent left running at the end of its turn, which a restart would stop.
    @ObservationIgnored var leftRunning = 0
    /// Until when something the agent scheduled can still wake it. Claude brings that back with the
    /// conversation, but only fires it while it runs, so it's saved with the session (D56).
    @ObservationIgnored private(set) var wakesUntil: Date?
    var hasWakeUp: Bool { sessionID != nil && (wakesUntil ?? .distantPast) > .now }
    /// How often Claude has shortened this conversation to a summary. Each time it forgets more (D58).
    var compactions = 0
    /// How many prompts its agent has taken since the app opened, so the front desk knows one arrived (D60).
    @ObservationIgnored var promptsTaken = 0
    /// Whose words it's acting on. That decides what the front desk and a job's round may do (D63).
    private(set) var turns = TurnVoice()
    var voice: AgentLauncher.Voice { turns.voice }
    /// You've typed here since it was last asked something.
    @ObservationIgnored var hasBeenTypedIn = false
    /// Claude has said that it's up. Before that, what's typed can be lost or answer a question of its own.
    @ObservationIgnored private var hasReported = false
    var isReady: Bool { isRunning && (hasReported || (agent != .claude && startedAt.timeIntervalSinceNow < -5)) }
    /// The folders its agent has worked in since the app opened, while it has no project (D55).
    @ObservationIgnored var tally = WorkTally()
    /// Claude was asked to move to its project's folder in this run. Once is enough.
    @ObservationIgnored var hasTriedToSettle = false
    /// Where the agent works, for files it names by a short path.
    @ObservationIgnored var folder = URL.homeDirectory
    /// The agent has been started at least once since the app opened.
    @ObservationIgnored private(set) var hasRun = false
    @ObservationIgnored let terminal = AgentTerminal()
    @ObservationIgnored var onSave: () -> Void = {}
    /// Called with what it was before.
    @ObservationIgnored var onStatusChange: (IdeaStatus) -> Void = { _ in }
    /// What it needs from the user changed, or it needs nothing now.
    @ObservationIgnored var onRequestChange: () -> Void = {}
    /// The user pressed Return in Claude, which may have been a `/rename`.
    @ObservationIgnored var onClaudeSubmit: () -> Void = {}
    /// The user emptied the prompt line, so a Remote Control change waiting on it can go ahead.
    @ObservationIgnored var onClear: () -> Void = {}
    /// The user cleared the conversation with /clear.
    @ObservationIgnored var onConversationCleared: () -> Void = {}
    /// A key was pressed in it while it slept.
    @ObservationIgnored var onWake: () -> Void = {}
    /// Its agent ended, and nobody here asked it to.
    @ObservationIgnored var onExit: () -> Void = {}
    @ObservationIgnored private var isFallingAsleep = false
    /// Set while the agent stops to be started again: what to do once it has exited.
    @ObservationIgnored private var afterStop: (() -> Void)?
    /// What to go back to once the agent has started again: a finished turn still shows as done, and a
    /// question is still open.
    @ObservationIgnored private var turnAcrossRestart: TurnState?
    @ObservationIgnored private var work: [Task<Void, Never>] = []
    @ObservationIgnored private var quietTimer: Task<Void, Never>?
    @ObservationIgnored private var lastOutput = Date.distantPast
    /// When its agent last reported anything.
    @ObservationIgnored private(set) var lastHeard = Date.distantPast
    /// How often in a row it was told something and didn't take it.
    @ObservationIgnored private var missed = 0
    /// The user has pressed something in this run of the agent.
    @ObservationIgnored private var hasTyped = false
    @ObservationIgnored private var hasOutput = false
    @ObservationIgnored private var hasHeardFromAgent = false

    init(idea: Idea) {
        ideaID = idea.id
        agent = idea.agent
        sessionID = idea.sessionID
        wakesUntil = idea.wakesUntil
        if let question = idea.openQuestion {
            turn = TurnState(.needsYou, detail: .asksInText(question))
            turnAcrossRestart = turn
        }
    }

    /// The question it ended its turn with, kept while its agent isn't running too.
    var openQuestion: String? { turn.question ?? turnAcrossRestart?.question }

    /// What it offered to do next as it finished.
    var offer: String? { if case .offers(let text) = turn.detail { text } else { nil } }

    var canStart: Bool { !isRunning && !isPreparing }

    /// Its agent ran and has ended, and it isn't asleep.
    var hasClosed: Bool { hasRun && canStart && !isAsleep }

    /// Between turns with nothing typed: the app can type a command, or restart the agent, without
    /// losing anything the user wrote.
    var isBetweenTurns: Bool { hasFinished && !terminal.hasUnsentInput }

    /// You're writing something there. Left alone for a while, a draft no longer holds up what others have to say to
    /// Claude: it's set aside for that, and comes back (D66).
    var isBeingTypedIn: Bool {
        terminal.hasUnsentInput && (agent != .claude || terminal.lastEdit.timeIntervalSinceNow > -Self.draftRests)
    }
    private static let draftRests: TimeInterval = 2 * 60

    /// Its turn is over. You may be typing the next thing.
    var hasFinished: Bool {
        isRunning && afterStop == nil && !isFallingAsleep && (status == .done || status == .idle || turn.question != nil)
    }

    /// A restart would stop something it still has to do: a dev server, a scheduled wake-up, or a task it
    /// goes on with when a usage limit resets.
    var wouldLoseWork: Bool { hasSomethingGoing || turn.isPausedByLimit }

    /// Something it started is running, or will wake it later.
    var hasSomethingGoing: Bool { leftRunning > 0 || hasWakeUp }

    func scheduled(_ schedule: HookEvent.Schedule) {
        let until: Date? =
            switch schedule {
            case .adds(let until): max(until, wakesUntil ?? until)
            case .all(let until): until
            }
        guard until != wakesUntil else { return }
        wakesUntil = until
        onSave()
    }

    /// Whether a conversation of this run has an ID that begins like this.
    func hasConversation(_ prefix: String) -> Bool {
        conversations.contains { $0.hasPrefix(prefix) }
    }

    /// It's going on, but held up by something outside it, until this is nil.
    func waits(_ reason: String?) {
        if status == .working { set(.working, reason.map(TurnState.Detail.says)) }
    }

    /// Claude's Remote Control changed while it kept running.
    func remoteControlChanged(_ on: Bool) {
        if runningRemoteControl != nil { runningRemoteControl = on }
    }

    enum Typed { case notYet, interrupted, sent }

    /// Switches Claude's Remote Control with its own `/remote-control`, as if the user typed it, so the
    /// conversation stays on screen and anything Claude started keeps running (D33). Turning it on
    /// connects at once. Turning it off opens Claude's panel on Continue, and Down wraps round to
    /// "Disconnect this session". At an empty prompt Down and Return do nothing, so a panel that opens
    /// late costs nothing. Stops if the user types or a turn starts.
    func typeRemoteControl(_ on: Bool) async -> Typed {
        guard isBetweenTurns else { return .notYet }
        // One write, so nothing the user types can land between the command and its Return.
        terminal.type("/remote-control\r")
        guard !on else { return .sent }
        try? await Task.sleep(for: .seconds(1))
        guard isBetweenTurns else { return .interrupted }
        terminal.press(.down)
        try? await Task.sleep(for: .milliseconds(150))
        guard isBetweenTurns else { return .interrupted }
        terminal.press(.returnKey)
        return .sent
    }

    /// Moves Claude to another folder with its own `/cd`, which keeps the conversation (D55).
    func typeMove(to folder: String) {
        guard isBetweenTurns else { return }
        // Marked as pasted, like `answer`, so no list of folders opens and takes the Return.
        terminal.type("\u{1B}[200~/cd \(folder)\u{1B}[201~\r")
    }

    /// Starts a new conversation with Claude's own `/clear`, which keeps its place on the phone (D64).
    func typeClear() {
        guard hasFinished, !isBeingTypedIn else { return }
        terminal.type(setsAside + "/clear\r")
    }

    /// Claude's own Control-S, which takes a draft out of its prompt line and puts it back after the next thing that's
    /// sent. When the line turns out to be empty it does nothing (tested 31 Dec, 2.1.358).
    private var setsAside: String { agent == .claude && terminal.hasUnsentInput ? "\u{13}" : "" }

    /// What was typed didn't reach Claude, because it had something else on screen, such as a tip with choices. The first
    /// time, Esc closes that. After that it takes you.
    func didNotTake() {
        missed += 1
        guard missed == 1 else { return set(.needsYou, .says(String(localized: "\(agent.displayName) is showing something that needs an answer"))) }
        terminal.type("\u{1B}")
        set(.idle)
    }

    /// Starts another conversation in the same place, or goes back to an earlier one and what it had
    /// scheduled (D58).
    func restart(in conversation: String?, wakesUntil: Date? = nil, then: @escaping () -> Void) {
        sessionID = conversation
        self.wakesUntil = wakesUntil
        compactions = 0
        restart(then: then)
        turnAcrossRestart = nil
    }

    /// Stops the agent; once it has exited, `then` starts it again, keeping the status it had.
    func restart(then: @escaping () -> Void) {
        guard isRunning else { return then() }
        afterStop = then
        turnAcrossRestart = turn
        terminal.stop()
    }

    /// Whether stopping its agent now would lose nothing: it has finished, it has a conversation to come
    /// back to, and nothing you typed, no question and nothing it started is waiting.
    var canSleep: Bool { canStop && turn.question == nil }
    private var canStop: Bool { isBetweenTurns && sessionID != nil && agent != .deepseek && !wouldLoseWork }

    /// Stops the agent until the session is wanted again. It keeps what it said, such as an offer.
    func sleep(evenWithQuestion: Bool = false) {
        guard evenWithQuestion ? canStop : canSleep else { return }
        isFallingAsleep = true
        turnAcrossRestart = turn
        terminal.stop()
    }

    /// Opens the app with a session that was asleep, or that hasn't been used for as long as that takes.
    func startAsleep() {
        guard canStart, !hasRun, sessionID != nil else { return }
        isAsleep = true
    }

    /// You're looking at it, so it isn't idle.
    func touched() { lastTouched = .now }

    /// The tab shows straight away while the copy is made.
    func prepare(copying: Bool = true) {
        isPreparing = true
        set(.working, .says(copying ? "Making a copy…" : "Starting…"))
    }

    func fail(_ message: String) {
        isPreparing = false
        set(.failed, .says(message))
    }

    func start(_ plan: LaunchPlan, folder: URL, remoteControl: Bool) {
        let agent = agent
        isPreparing = false
        cancelWork()
        runningRemoteControl = agent == .claude ? remoteControl : nil
        terminal.onClear = { [weak self] in self?.onClear() }
        terminal.onInput = { [weak self] edit in
            guard self?.isAsleep != true else {
                self?.onWake()
                return
            }
            self?.touched()
            self?.hasTyped = true
            if edit == .choose, let turn = self?.turn, turn.status == .needsYou, turn.question == nil { self?.terminal.tookChoice() }
            if edit == .type || edit == .submit { self?.hasBeenTypedIn = true }
            self?.change { $0.typed(edit, into: agent) }
        }
        terminal.onNotification = { [weak self] message in
            // Claude's hooks say more. Codex only sends the kinds that wait for the user.
            guard agent == .codex else { return }
            self?.change { $0.handle(.asks(AgentRequest(codex: message))) }
        }
        terminal.onSubmit = { [weak self] in
            // Claude's hooks say when a turn starts. Return alone may be a slash command such as
            // /rename or a menu choice, which never ends in a Stop and would stay "working".
            guard agent != .claude else {
                self?.onClaudeSubmit()
                return
            }
            self?.set(.working)
            self?.waitForQuiet(agent)
        }
        terminal.onExit = { [weak self] code in self?.exited(code) }
        terminal.onFailure = { [weak self] message in self?.exited(nil, failure: message) }
        self.folder = folder
        hasTriedToSettle = false
        terminal.onOpenLink = { [weak self] link in
            guard let folder = self?.folder, let file = LinkedFile(link, folder: folder) else { return false }
            if file.opens {
                NSWorkspace.shared.open(file.url)
            } else {
                NSWorkspace.shared.activateFileViewerSelecting([file.url])
            }
            return true
        }
        terminal.onOutput = { [weak self] in
            self?.hasOutput = true
            self?.waitForQuiet(agent)
        }
        hasOutput = false
        hasHeardFromAgent = false
        hasReported = false
        startedAt = .now
        conversations = sessionID.map { [$0] } ?? []
        leftRunning = 0
        isAsleep = false
        turns = TurnVoice()
        hasBeenTypedIn = false
        touched()
        terminal.start(plan)
        isRunning = true
        hasRun = true
        hasTyped = false
        let turn = plan.startsTask ? TurnState(.working) : turnAcrossRestart ?? TurnState()
        turnAcrossRestart = nil
        change { $0 = turn }
        checkStartup(expectsHook: plan.startsTask && agent == .claude, agent: agent)
    }

    func handle(_ event: HookEvent.Kind) {
        hasReported = true
        lastHeard = .now
        if case .working = event { missed = 0 }
        switch event {
        case .session, .started: break
        default: hasHeardFromAgent = true
        }
        change { $0.handle(event) }
        switch event {
        case .started(let cleared):
            guard cleared else { return }
            // Nothing on screen and nothing to resume: a new session in the same place (D48).
            sessionID = nil
            onConversationCleared()
        case .session(let id):
            conversations.insert(id)
            guard id != sessionID else { return }
            sessionID = id
            onSave()
        default: break
        }
    }

    /// Follows whose words it's acting on. What it's asked can be from you if you typed here, or could on your phone.
    func hear(_ event: HookEvent) -> TurnVoice.Change? {
        var next = turns
        let change = next.hear(event, isTyped: hasBeenTypedIn || runningRemoteControl == true)
        if case .working(byUser: true) = event.kind { hasBeenTypedIn = false }
        if next != turns { turns = next }
        return change
    }

    func readsOn() -> Bool { turns.readsOn() }

    /// Nothing can be sent from here until the user says so again.
    func lock() { turns.lock() }

    /// The user has looked at what a finished session made, so it stops saying so.
    func seen() { change { $0.seen() } }

    /// It waits for the user's answer to this, whatever its last message was.
    func asks(_ question: String) { change { $0.become(.needsYou, .asksInText(question)) } }

    /// The user says the question it ended with needs no answer.
    func dismissQuestion() { change { $0.dismissQuestion() } }

    /// Sends an answer the user typed outside the terminal, as if it was typed there.
    func answer(_ reply: String) {
        // Marked as pasted, so the Return after it is a Return however long the text is. In one write, so
        // nothing the user types can land between the two.
        terminal.type(setsAside + "\u{1B}[200~\(reply)\u{1B}[201~\r")
        change { $0.become(.working) }
        waitForQuiet(agent)
    }

    /// Ends the session for good. It's let go of once its agent has exited.
    func close() {
        isClosed = true
        cancelWork()
        if isRunning { terminal.stop() } else { onStatusChange = { _ in } }
    }

    func stop() {
        cancelWork()
        terminal.stop()
    }

    private func set(_ status: IdeaStatus, _ detail: TurnState.Detail? = nil) {
        change { $0.become(status, detail) }
    }

    private func change(_ update: (inout TurnState) -> Void) {
        var next = turn
        update(&next)
        guard next != turn else { return }
        let before = turn
        turn = next
        if next.status != before.status {
            statusSince = .now
            onStatusChange(before.status)
        }
        if next.question != before.question { onSave() }
        if next.status == .needsYou || before.status == .needsYou { onRequestChange() }
    }

    /// An agent that's silent, or hasn't taken its task, a few seconds after starting is waiting on
    /// someone: a macOS privacy prompt (agents run as Harmonic) or its own question, like Claude's
    /// "trust this folder?". Say so instead of showing "Working" over a blank terminal.
    private func checkStartup(expectsHook: Bool, agent: AgentKind) {
        work.append(
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(8))
                guard !Task.isCancelled, let self, status == .working, !hasHeardFromAgent else { return }
                if !hasOutput {
                    set(
                        .needsYou,
                        .says(
                            String(
                                localized:
                                    "\(agent.displayName) hasn't started. Is macOS asking for access to a folder?")))
                } else if expectsHook {
                    set(.needsYou, .says(String(localized: "\(agent.displayName) is asking something")))
                }
            })
    }

    /// For agents that don't say everything: about 3 seconds without output means DeepSeek's turn is over,
    /// or that Codex stopped without a word. `TurnState` decides what it means.
    private func waitForQuiet(_ agent: AgentKind) {
        lastOutput = .now
        guard agent != .claude, status == .working, quietTimer == nil else { return }
        quietTimer = Task { [weak self] in
            while let quiet = self.map({ Date.now.timeIntervalSince($0.lastOutput) }), quiet < 3 {
                try? await Task.sleep(for: .seconds(3 - quiet))
                guard !Task.isCancelled else { return }
            }
            guard let self else { return }
            quietTimer = nil
            change { $0.wentQuiet(agent, beforeItsFirstTurn: !hasHeardFromAgent && !hasTyped) }
        }
    }

    private func exited(_ code: Int32?, failure: String? = nil) {
        isRunning = false
        runningRemoteControl = nil
        leftRunning = 0
        cancelWork()
        if isFallingAsleep {
            // It still shows as done until you've looked.
            isFallingAsleep = false
            isAsleep = true
            return
        }
        if let then = afterStop {
            afterStop = nil
            if failure == nil {
                then()
                return
            }
            turnAcrossRestart = nil
        }
        if let failure {
            set(.failed, .says(failure))
        } else if code != 0 {
            // No code means that something stopped it, such as macOS when memory runs out.
            set(.failed, .says(code.map { "The agent stopped with exit code \($0)." } ?? "Something stopped the agent."))
        } else {
            set(.idle, .says("The agent closed."))
        }
        // The library's callback holds this session, so its last status still reaches the Dock badge.
        if isClosed { onStatusChange = { _ in } } else { onExit() }
    }

    private func cancelWork() {
        work.forEach { $0.cancel() }
        work = []
        quietTimer?.cancel()
        quietTimer = nil
    }
}
