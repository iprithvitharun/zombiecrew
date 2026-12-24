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
    let surface: SurfaceView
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
    /// Calls off an agent still waiting for its surface's size.
    private var cancelPendingStart: (() -> Void)?

    init() {
        let pipe = ProcessPipe()
        self.pipe = pipe
        session = InMemoryTerminalSession(
            write: { data in pipe.write(data) },
            resize: { viewport in pipe.resize(viewport) })
        pipe.session = session
        surface = SurfaceView(frame: NSRect(x: 0, y: 0, width: 480, height: 640))
        // Our fork's setting (D27): output frames draw on Ghostty's renderer thread, not ours.
        surface.drawsOutputOnRendererThread = true
        surface.controller = GhosttyTheming.controller
        surface.delegate = links
        surface.configuration = TerminalSurfaceOptions(backend: .inMemory(session))
        pipe.onEvent = { [weak self] event in
            Task { @MainActor in self?.handle(event) }
        }
    }

    /// The agent starts once the surface's size has settled in a window. A tile asks for its agent
    /// as it appears, before layout, while the surface still has its placeholder frame, and layout
    /// can pass through that frame again on the way to the real one. An agent started at the
    /// placeholder size (55x18) draws its first screen for it; when the real size arrives the
    /// terminal rewraps those lines, and the spilled characters and duplicated status lines stay
    /// on screen (17 Dec). So the agent waits until the size has held for a moment. A surface that
    /// never gets a size (it isn't shown) starts its agent after a second anyway.
    func start(_ plan: LaunchPlan) {
        var started = false
        var settle: Task<Void, Never>?
        let finish = { [weak self] in
            started = true
            settle?.cancel()
            self?.surface.onResize = nil
            self?.cancelPendingStart = nil
        }
        let begin = { [pipe] in
            guard !started else { return }
            finish()
            pipe.start(plan)
        }
        cancelPendingStart = finish
        let waitForQuiet = {
            settle?.cancel()
            settle = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(80))
                if !Task.isCancelled { begin() }
            }
        }
        surface.onResize = waitForQuiet
        if surface.window != nil { waitForQuiet() }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            begin()
        }
    }

    /// Straight to the agent's PTY, the way SwiftTerm's `send` does: not through Ghostty's key path.
    func send(_ bytes: [UInt8]) { pipe.send(bytes[...]) }

    func stop() {
        cancelPendingStart?()
        pipe.stop()
    }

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

/// Ghostty's view, telling the backend each time its size changes in a window. Ghostty sends the
/// new grid size to the PTY inside `setFrameSize`, so by the time `onResize` runs the PTY has it.
@MainActor
final class SurfaceView: AppTerminalView {
    var onResize: (() -> Void)?

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        guard window != nil, newSize.width > 0, newSize.height > 0 else { return }
        onResize?()
    }

    /// ⌘ with a number picks a session, from the menu. With no session at that number it came here, was
    /// typed as the number alone, and could answer a permission prompt ("2. Yes, and don't ask again").
    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command,
            event.charactersIgnoringModifiers?.first?.isNumber == true
        {
            NSSound.beep()
            return
        }
        super.keyDown(with: event)
    }
}

/// Cmd-clicked links: the app's handler first, for files, then the browser
/// for web links. Ghostty's own opener refuses links found in the terminal.
@MainActor
private final class LinkHandler: TerminalSurfaceOpenURLHandlingDelegate, TerminalSurfaceDesktopNotificationDelegate {
    weak var owner: AgentTerminal?

    func terminalDidRequestDesktopNotification(title: String, body: String) {
        owner?.notified(body.isEmpty ? title : body)
    }

    func terminalShouldHandleOpenURL(_ link: String, kind: TerminalOpenURLKind) -> Bool {
        if owner?.openLink(link) == true { return true }
        guard let url = URL(string: link), let scheme = url.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) else {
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
    private var early: [UInt8] = []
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
        let held = lock.withLock {
            defer { early = [] }
            return early
        }
        if !held.isEmpty { process.send(data: held[...]) }
    }

    func stop() { lock.withLock { process }?.terminate() }

    /// Keys typed while the agent waits to start (GhosttyBackend.start) are held, then sent.
    func send(_ bytes: ArraySlice<UInt8>) {
        let process = lock.withLock {
            if self.process == nil { early.append(contentsOf: bytes) }
            return self.process
        }
        process?.send(data: bytes)
    }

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
