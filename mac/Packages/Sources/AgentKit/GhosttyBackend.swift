import AppKit
import Foundation
import GhosttyTerminal
import SwiftTerm

/// Ghostty's engine. The agent still runs in a PTY that we own (SwiftTerm's `LocalProcess`, read on a
/// queue of its own); its bytes go to a host-managed Ghostty surface, which parses them on its own
/// queue and draws with Metal on its own thread. The main thread only handles input and layout.
///
/// Owning the PTY keeps D16 intact: we see every byte go past, so output volume and liveness work
/// as before, and the text is still never read.
@MainActor
final class GhosttyBackend: TerminalBackend {
    weak var owner: AgentTerminal? {
        didSet { links.owner = owner }
    }
    let surface: AppTerminalView
    var view: NSView { surface }
    var backgroundColor: NSColor { GhosttyTheming.backgroundColor }
    var processID: pid_t? { pipe.processID }
    var pendingOutputBytes: Int { session.pendingOutputByteCount }
    var reportsOutput: Bool {
        get { pipe.reportsOutput }
        set { pipe.reportsOutput = newValue }
    }

    private let pipe: ProcessPipe
    private let session: InMemoryTerminalSession
    private let links = LinkHandler()

    init() {
        let pipe = ProcessPipe()
        self.pipe = pipe
        session = InMemoryTerminalSession(
            write: { data in pipe.write(data) },
            resize: { viewport in pipe.resize(viewport) })
        pipe.session = session
        surface = AppTerminalView(frame: NSRect(x: 0, y: 0, width: 480, height: 640))
        // Our fork's setting (D27): output frames draw on Ghostty's renderer thread, not ours.
        surface.drawsOutputOnRendererThread = true
        surface.controller = GhosttyTheming.controller
        surface.delegate = links
        surface.configuration = TerminalSurfaceOptions(backend: .inMemory(session))
        pipe.onEvent = { [weak self] event in
            Task { @MainActor in self?.handle(event) }
        }
    }

    func start(_ plan: LaunchPlan) { pipe.start(plan) }

    /// Straight to the agent's PTY, the way SwiftTerm's `send` does: not through Ghostty's key path.
    func send(_ bytes: [UInt8]) { pipe.send(bytes[...]) }

    func stop() { pipe.stop() }

    private func handle(_ event: ProcessPipe.Event) {
        switch event {
        case .output:
            pipe.outputHandled()
            owner?.output()
        case .prompt(let edit): owner?.edited(edit)
        case .exit(let code): owner?.exited(code)
        case .failure(let message): owner?.failed(message)
        }
    }
}

/// Cmd-clicked links: the app's handler first (localhost goes to the result pane), then the browser
/// for web links. Ghostty's own opener refuses links found in the terminal.
@MainActor
private final class LinkHandler: TerminalSurfaceOpenURLHandlingDelegate {
    weak var owner: AgentTerminal?

    func terminalShouldHandleOpenURL(_ link: String, kind: TerminalOpenURLKind) -> Bool {
        guard let url = URL(string: link) else { return false }
        if owner?.openLink(url) == true { return true }
        guard let scheme = url.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) else {
            return false
        }
        NSWorkspace.shared.open(url)
        return true
    }
}

/// The PTY side, off the main thread. Bytes from the agent go to the Ghostty session; keys from
/// Ghostty go to the agent. Only events the app cares about hop to the main actor, and output is
/// coalesced so a flood of bytes costs the main thread one hop at a time, not one per read.
final class ProcessPipe: LocalProcessDelegate, @unchecked Sendable {
    enum Event: Sendable {
        case output
        case prompt(PromptEdit)
        case exit(Int32?)
        case failure(String)
    }

    var onEvent: (@Sendable (Event) -> Void)?
    var session: InMemoryTerminalSession?

    private let queue = DispatchQueue(label: "build.harmonic.next.pty", qos: .userInitiated)
    private let lock = NSLock()
    private var process: LocalProcess?
    private var size = winsize(ws_row: 24, ws_col: 80, ws_xpixel: 0, ws_ypixel: 0)
    private var outputInFlight = false
    private var _reportsOutput = false

    var reportsOutput: Bool {
        get { lock.withLock { _reportsOutput } }
        set { lock.withLock { _reportsOutput = newValue } }
    }

    var processID: pid_t? { lock.withLock { process?.shellPid } }

    func start(_ plan: LaunchPlan) {
        let process = LocalProcess(delegate: self, dispatchQueue: queue)
        lock.withLock { self.process = process }
        process.startProcess(
            executable: plan.executable, args: plan.arguments, environment: plan.environment,
            currentDirectory: plan.directory)
    }

    func stop() { lock.withLock { process }?.terminate() }

    func send(_ bytes: ArraySlice<UInt8>) { lock.withLock { process }?.send(data: bytes) }

    /// Keys and pastes from the Ghostty surface.
    func write(_ data: Data) {
        send(ArraySlice(data))
        if let edit = data.promptEdit { onEvent?(.prompt(edit)) }
    }

    func resize(_ viewport: InMemoryTerminalViewport) {
        var next = winsize(
            ws_row: viewport.rows, ws_col: viewport.columns,
            ws_xpixel: UInt16(clamping: viewport.widthPixels), ws_ypixel: UInt16(clamping: viewport.heightPixels))
        let process = lock.withLock {
            size = next
            return self.process
        }
        process?.updateWindowSize(&next)
    }

    func outputHandled() { lock.withLock { outputInFlight = false } }

    // MARK: LocalProcessDelegate (on `queue`)

    func dataReceived(slice: ArraySlice<UInt8>) {
        session?.receive(Data(slice))
        let notify = lock.withLock {
            guard _reportsOutput, !outputInFlight else { return false }
            outputInFlight = true
            return true
        }
        if notify { onEvent?(.output) }
    }

    func processTerminated(_ source: LocalProcess, exitCode: Int32?) {
        onEvent?(.exit(exitCode))
    }

    func processFailedToStart(_ source: LocalProcess, error: LocalProcessError) {
        onEvent?(.failure(String(describing: error)))
    }

    func getWindowSize() -> winsize { lock.withLock { size } }
}
