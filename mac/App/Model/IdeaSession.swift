import AgentKit
import Foundation
import HarmonicCore
import ResultKit
import Workspace

/// One idea's live state: its agent's terminal, its status and its result.
/// Status comes from agent hooks (D16); the result from servers the agent starts, files it makes,
/// or `crew show`.
@MainActor @Observable
final class IdeaSession {
    let ideaID: UUID
    private(set) var status: IdeaStatus = .idle
    /// One plain line under the status, such as Claude's permission question.
    private(set) var detail: String?
    private(set) var statusSince = Date.now
    private(set) var result: ResultTarget?
    /// Goes up when the result's file changed, so viewers reload.
    private(set) var revision = 0
    /// A locked result stops switching when the agent makes something new.
    var locksResult = false { didSet { onSave() } }
    private(set) var sessionID: String?
    private(set) var isPreparing = false
    private(set) var isRunning = false
    /// Whether this run of Claude started with Remote Control. Nil when the agent isn't running.
    private(set) var runningRemoteControl: Bool?

    /// The agent has been started at least once since the app opened.
    @ObservationIgnored private(set) var hasRun = false
    @ObservationIgnored let terminal = AgentTerminal()
    @ObservationIgnored var onSave: () -> Void = {}
    @ObservationIgnored var onStatusChange: () -> Void = {}
    /// The user pressed Return in Claude, which may have been a `/rename`.
    @ObservationIgnored var onClaudeSubmit: () -> Void = {}
    /// The user emptied the prompt line, so a Remote Control change waiting on it can go ahead.
    @ObservationIgnored var onClear: () -> Void = {}
    /// Set while the agent stops to be started again: what to do once it has exited.
    @ObservationIgnored private var afterStop: (() -> Void)?
    /// The status to keep across a restart, so a finished turn still shows as done.
    @ObservationIgnored private var statusAcrossRestart: IdeaStatus?
    @ObservationIgnored private var work: [Task<Void, Never>] = []
    @ObservationIgnored private var pendingFile: Task<Void, Never>?
    @ObservationIgnored private var quietTimer: Task<Void, Never>?
    @ObservationIgnored private var hasOutput = false
    @ObservationIgnored private var hasHeardFromAgent = false
    /// "Needs you" is only Claude's reminder that it's waiting at its prompt.
    @ObservationIgnored private var isAtPromptReminder = false

    init(idea: Idea) {
        ideaID = idea.id
        sessionID = idea.sessionID
        result = idea.result.flatMap(ResultTarget.init)
        locksResult = idea.locksResult == true
    }

    var canStart: Bool { !isRunning && !isPreparing }

    /// Between turns with nothing typed: the app can type a command, or restart the agent, without
    /// losing anything the user wrote.
    var isBetweenTurns: Bool {
        isRunning && afterStop == nil && !terminal.hasUnsentInput
            && (status == .done || status == .idle || status == .needsYou && isAtPromptReminder)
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

    /// Stops the agent; once it has exited, `then` starts it again, keeping the status it had.
    func restart(then: @escaping () -> Void) {
        afterStop = then
        statusAcrossRestart = status
        terminal.stop()
    }

    /// The tab shows straight away while the copy is made.
    func prepare(copying: Bool = true) {
        isPreparing = true
        set(.working, detail: copying ? "Making a copy…" : "Starting…")
    }

    func fail(_ message: String) {
        isPreparing = false
        set(.failed, detail: message)
    }

    func start(_ plan: LaunchPlan, folder: URL, agent: AgentKind, remoteControl: Bool, watchesFolder: Bool = true) {
        isPreparing = false
        cancelWork()
        runningRemoteControl = agent == .claude ? remoteControl : nil
        terminal.onClear = { [weak self] in self?.onClear() }
        terminal.onSubmit = { [weak self] in
            // Claude's hooks say when a turn starts. Return alone may be a slash command such as
            // /rename or a menu choice, which never ends in a Stop and would stay "working".
            guard agent != .claude else {
                self?.onClaudeSubmit()
                return
            }
            self?.set(.working)
            if agent == .deepseek { self?.waitForQuiet() }
        }
        terminal.onExit = { [weak self] code in self?.exited(code) }
        terminal.onFailure = { [weak self] message in self?.exited(nil, failure: message) }
        terminal.onOpenLink = { [weak self] url in
            guard let self, let target = ResultTarget(url.absoluteString), target.isLocalServer else { return false }
            show(target, explicit: true)
            return true
        }
        terminal.onOutput = { [weak self] in
            self?.hasOutput = true
            if agent == .deepseek { self?.waitForQuiet() }
        }
        hasOutput = false
        hasHeardFromAgent = false
        terminal.start(plan)
        isRunning = true
        hasRun = true
        if watchesFolder, result == nil, let page = ResultTarget.staticSite(in: folder) { show(page, explicit: false) }
        set(plan.startsTask ? .working : statusAcrossRestart ?? .idle)
        statusAcrossRestart = nil
        watch(folder, files: watchesFolder)
        checkStartup(expectsHook: plan.startsTask && agent == .claude, agent: agent)
    }

    func handle(_ event: HookEvent.Kind) {
        switch event {
        case .session, .started: break
        default: hasHeardFromAgent = true
        }
        switch event {
        case .working: set(.working)
        case .started: break
        case .needsYou(let message, let atPrompt):
            set(.needsYou, detail: message)
            isAtPromptReminder = atPrompt
        case .done:
            set(.done)
            Task { await findServer() }
        case .session(let id):
            guard id != sessionID else { return }
            sessionID = id
            onSave()
        case .show(let text):
            if let target = ResultTarget(text) { show(target, explicit: true) }
        }
    }

    /// Offers a new result. A locked result never changes; a running site only gives way to
    /// something the agent showed on purpose.
    func show(_ target: ResultTarget, explicit: Bool) {
        if target == result {
            if target.url.isFileURL { revision += 1 }
            return
        }
        guard !locksResult, explicit || result?.isLocalServer != true else { return }
        result = target
        revision += 1
        onSave()
    }

    func reload() { revision += 1 }

    func stop() {
        cancelWork()
        terminal.stop()
    }

    private func set(_ status: IdeaStatus, detail: String? = nil) {
        isAtPromptReminder = false
        let changed = status != self.status
        self.status = status
        self.detail = detail
        if changed {
            statusSince = .now
            onStatusChange()
        }
    }

    /// Looks for results: files the agent changes in its folder (unless `files` is false, as in the
    /// home folder), and servers it starts.
    private func watch(_ folder: URL, files watchesFiles: Bool) {
        if watchesFiles {
            watchFiles(in: folder)
        }
        // Servers usually start while the agent works, so look only then.
        work.append(
            Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(2))
                    guard let self else { return }
                    if status == .working { await findServer() }
                }
            })
    }

    private func watchFiles(in folder: URL) {
        work.append(
            Task { [weak self] in
                for await files in FolderWatcher.changes(in: folder) {
                    // FSEvents reports changes in order, so the last match is the newest.
                    guard let target = files.compactMap({ ResultTarget.changedFile($0, in: folder) }).last else {
                        continue
                    }
                    self?.settle(target)
                }
            })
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
                        detail: String(
                            localized:
                                "\(agent.displayName) hasn't started. If macOS is asking for access to a folder, answer it."
                        ))
                } else if expectsHook {
                    set(
                        .needsYou,
                        detail: String(localized: "\(agent.displayName) is asking something in the agent panel."))
                }
            })
    }

    private func findServer() async {
        guard result?.isLocalServer != true, let pid = terminal.processID,
            let port = await ListeningPorts.under(pid).first
        else { return }
        show(ResultTarget(localPort: port), explicit: false)
    }

    /// Files change in bursts (a render writes for seconds); show one once it settles.
    private func settle(_ target: ResultTarget) {
        pendingFile?.cancel()
        pendingFile = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            self?.show(target, explicit: false)
        }
    }

    /// DeepSeek has no hooks: about 3 seconds without output after input means its turn is over.
    private func waitForQuiet() {
        quietTimer?.cancel()
        quietTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, let self, status == .working else { return }
            set(.done)
        }
    }

    private func exited(_ code: Int32?, failure: String? = nil) {
        isRunning = false
        runningRemoteControl = nil
        cancelWork()
        if let then = afterStop {
            afterStop = nil
            if failure == nil {
                then()
                return
            }
            statusAcrossRestart = nil
        }
        if let failure {
            set(.failed, detail: failure)
        } else if let code, code != 0 {
            set(.failed, detail: "The agent stopped with exit code \(code).")
        } else {
            set(.idle, detail: "The agent closed.")
        }
    }

    private func cancelWork() {
        work.forEach { $0.cancel() }
        work = []
        pendingFile?.cancel()
        quietTimer?.cancel()
    }
}
