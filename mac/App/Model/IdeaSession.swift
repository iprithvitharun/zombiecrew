import AgentKit
import Foundation
import HarmonicCore
import ResultKit
import Workspace

/// One idea's live state: its agent's terminal, its status and its result.
/// Status comes from agent hooks (D16); the result from servers the agent starts, files it makes or
/// names when it finishes (D45), or `crew show`.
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
    /// The revision the user asked to see, so a video they opened plays and one that arrives doesn't.
    private(set) var openedRevision: Int?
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
    /// The user ⌘-clicked something in the terminal that belongs beside it.
    @ObservationIgnored var onOpenResult: () -> Void = {}
    /// The user pressed Return in Claude, which may have been a `/rename`.
    @ObservationIgnored var onClaudeSubmit: () -> Void = {}
    /// The user emptied the prompt line, so a Remote Control change waiting on it can go ahead.
    @ObservationIgnored var onClear: () -> Void = {}
    /// Set while the agent stops to be started again: what to do once it has exited.
    @ObservationIgnored private var afterStop: (() -> Void)?
    /// The status to keep across a restart, so a finished turn still shows as done.
    @ObservationIgnored private var statusAcrossRestart: IdeaStatus?
    @ObservationIgnored private var folder: URL?
    @ObservationIgnored private var work: [Task<Void, Never>] = []
    @ObservationIgnored private var pendingFile: Task<Void, Never>?
    /// Files that changed before this were there the last time the agent finished, or before it started.
    @ObservationIgnored private var lastLook = Date.now
    @ObservationIgnored private var resultShownAt = Date.distantPast
    @ObservationIgnored private var shownOnPurposeAt = Date.distantPast
    /// Servers already offered once. One that keeps running doesn't push out something made since.
    @ObservationIgnored private var offeredPorts: Set<Int> = []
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
        terminal.onOpenLink = { [weak self] link in
            guard let self, let target = ResultTarget.linked(link, folder: folder) else { return false }
            open(target)
            return true
        }
        terminal.onOutput = { [weak self] in
            self?.hasOutput = true
            if agent == .deepseek { self?.waitForQuiet() }
        }
        hasOutput = false
        hasHeardFromAgent = false
        self.folder = folder
        lastLook = .now
        offeredPorts = []
        terminal.start(plan)
        isRunning = true
        hasRun = true
        if watchesFolder, result == nil, let page = ResultTarget.staticSite(in: folder) { show(page, explicit: false) }
        set(plan.startsTask ? .working : statusAcrossRestart ?? .idle)
        statusAcrossRestart = nil
        watch(folder, files: watchesFolder)
        // A server saved from last time ended with its agent.
        Task { await dropDeadServer() }
        checkStartup(expectsHook: plan.startsTask && agent == .claude, agent: agent)
    }

    /// `message` is what the agent said to end its turn.
    func handle(_ event: HookEvent.Kind, message: String? = nil) {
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
            let since = lastLook
            lastLook = .now
            Task {
                await dropDeadServer()
                await findServer()
                if let message { await lookForResult(in: message, since: since) }
            }
        case .session(let id):
            guard id != sessionID else { return }
            sessionID = id
            onSave()
        case .show(let text):
            if let target = ResultTarget(text) { show(target, explicit: true, onPurpose: true) }
        }
    }

    /// Offers a new result. A locked result never changes; a running site only gives way to
    /// something the agent showed on purpose.
    func show(_ target: ResultTarget, explicit: Bool, onPurpose: Bool = false) {
        if onPurpose { shownOnPurposeAt = .now }
        if target == result {
            if target.url.isFileURL {
                revision += 1
                resultShownAt = .now
            }
            return
        }
        guard !locksResult, explicit || result?.isLocalServer != true else { return }
        replaceResult(with: target)
    }

    /// Something the user picked themselves, so it shows even over a locked result.
    private func open(_ target: ResultTarget) {
        if target != result { replaceResult(with: target) }
        onOpenResult()
    }

    /// The user opened the result: a video plays.
    func opened() { openedRevision = revision }

    /// The result's file is gone.
    func forgetResult() { replaceResult(with: nil) }

    private func replaceResult(with target: ResultTarget?) {
        result = target
        revision += 1
        resultShownAt = .now
        onSave()
    }

    /// The agent finished: show the file it says it made, wherever it saved it (D45). Something it put
    /// up with `crew show` in the same turn stays. A running site gives way to a video or a model, or to
    /// another file saved outside the session's folder, but not to an image or page of its own.
    private func lookForResult(in message: String, since: Date) async {
        guard let folder else { return }
        let found = await Task.detached { ResultTarget.announced(in: message, folder: folder, since: since) }.value
        guard let found, shownOnPurposeAt < since else { return }
        // Already showing it as it is now, from watching the folder: don't start a video over.
        if found == result, let changed = found.changedAt, changed <= resultShownAt { return }
        pendingFile?.cancel()
        let isOwnFile = found.url.resolvingSymlinksInPath().path
            .hasPrefix(folder.resolvingSymlinksInPath().path + "/")
        let isFinishedWork = found.kind == .video || found.kind == .model || (found.kind == .preview && !isOwnFile)
        show(found, explicit: isFinishedWork)
    }

    /// Clears a local page whose server has gone, so it can't stand in the way of something new. A
    /// server that's restarting gets a few seconds to come back. Returns true if it cleared it.
    @discardableResult
    func dropDeadServer(afterWaiting wait: Duration = .zero) async -> Bool {
        guard !locksResult, let shown = result, shown.isLocalServer, await !shown.isReachable() else { return false }
        if wait > .zero {
            try? await Task.sleep(for: wait)
            guard await !shown.isReachable() else { return false }
        }
        guard result == shown, !locksResult else { return false }
        replaceResult(with: nil)
        return true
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
                var looks = 0
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(2))
                    guard let self else { return }
                    if status == .working { await findServer() }
                    looks += 1
                    if looks.isMultiple(of: 10) { await dropDeadServer(afterWaiting: .seconds(4)) }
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
            case let ports = await ListeningPorts.under(pid),
            let port = result == nil ? ports.first : ports.first(where: { !offeredPorts.contains($0) })
        else { return }
        offeredPorts.formUnion(ports)
        show(ResultTarget(localPort: port), explicit: false)
    }

    /// Files change in bursts (a render writes for seconds); show one once it settles.
    private func settle(_ target: ResultTarget) {
        pendingFile?.cancel()
        pendingFile = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled, let self else { return }
            await dropDeadServer()
            guard !Task.isCancelled else { return }
            show(target, explicit: false)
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
