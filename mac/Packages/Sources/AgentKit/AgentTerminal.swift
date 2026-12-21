import AppKit

/// Which engine draws the terminals. Spike for revisiting D15: SwiftTerm draws on the main thread,
/// Ghostty parses on its own queue and draws with Metal on its own thread.
/// `defaults write build.harmonic.next TerminalEngine swiftterm` (or `ghostty`) picks one; new terminals use it.
public enum TerminalEngine: String, Sendable, CaseIterable {
    case swiftTerm = "swiftterm"
    case ghostty

    public static var current: TerminalEngine {
        UserDefaults.standard.string(forKey: "TerminalEngine").flatMap(TerminalEngine.init(rawValue:)) ?? .ghostty
    }
}

/// An idea's terminal: a PTY running the agent's own CLI, drawn by the chosen engine.
/// Lives as long as the idea's session, so switching tabs never restarts an agent.
@MainActor
public final class AgentTerminal {
    public let engine: TerminalEngine
    public var view: NSView { backend.view }
    /// The terminal's own background, so the area around it can match.
    public var backgroundColor: NSColor { backend.backgroundColor }

    /// The colours new terminals will have, for things drawn to look like one before it exists,
    /// such as the new-session prompt line.
    public static var themeColors: (background: NSColor, foreground: NSColor) {
        switch TerminalEngine.current {
        case .ghostty: (GhosttyTheming.backgroundColor, GhosttyTheming.foregroundColor)
        case .swiftTerm: (.textBackgroundColor, .textColor)
        }
    }
    /// The user pressed Return: the agent is probably working now.
    public var onSubmit: (() -> Void)?
    /// The user emptied the prompt line without sending it, with Control-C or Control-U.
    public var onClear: (() -> Void)?
    /// Something typed or pasted that hasn't been sent, which restarting the agent would lose.
    public private(set) var hasUnsentInput = false
    /// A link or a file's path was ⌘-clicked, as it's written in the terminal. Return true to handle it
    /// (the app opens localhost links and files it can show beside the terminal).
    public var onOpenLink: ((String) -> Bool)?
    public var onExit: ((Int32?) -> Void)?
    /// The agent couldn't be started at all.
    public var onFailure: ((String) -> Void)?
    /// Output arrived. Says only that the agent is alive (and, for agents without hooks, when it falls
    /// silent); the text itself is never read (D16).
    public var onOutput: (() -> Void)? {
        didSet { backend.reportsOutput = onOutput != nil }
    }
    public private(set) var isRunning = false

    private var backend: any TerminalBackend

    public init(engine: TerminalEngine = .current) {
        self.engine = engine
        backend = switch engine {
        case .swiftTerm: SwiftTermBackend()
        case .ghostty: GhosttyBackend()
        }
        backend.owner = self
    }

    /// The shell's process id, for finding servers the agent started.
    public var processID: pid_t? { isRunning ? backend.processID : nil }

    /// Output received from the agent that the engine hasn't parsed yet. Always 0 for SwiftTerm,
    /// which parses as it reads.
    public var pendingOutputBytes: Int { backend.pendingOutputBytes }

    public func start(_ plan: LaunchPlan) {
        guard !isRunning else { return }
        isRunning = true
        hasUnsentInput = false
        backend.start(plan)
    }

    /// Types a message into the agent and presses Return, as if the user did.
    public func submit(_ message: String) {
        backend.send(Array(message.utf8))
        backend.send([13])
    }

    /// A key the app presses for the user, such as in Claude's `/remote-control` panel.
    public enum Key: Sendable {
        case returnKey, down

        var bytes: [UInt8] {
            switch self {
            case .returnKey: [13]
            case .down: [0x1B, 0x5B, 0x42]  // ESC [ B
            }
        }
    }

    /// Types text into the agent for the user. Unlike the user's own typing, it doesn't count as
    /// something unsent.
    public func type(_ text: String) { backend.send(Array(text.utf8)) }

    public func press(_ key: Key) { backend.send(key.bytes) }

    public func stop() {
        guard isRunning else { return }
        backend.stop()
    }

    // Called by the backends, on the main actor.

    func edited(_ edit: PromptEdit) {
        hasUnsentInput = edit == .type
        switch edit {
        case .submit: onSubmit?()
        case .clear: onClear?()
        case .type: break
        }
    }
    func output() { onOutput?() }
    func openLink(_ link: String) -> Bool { onOpenLink?(link) ?? false }

    func exited(_ code: Int32?) {
        isRunning = false
        onExit?(code)
    }

    func failed(_ message: String) {
        isRunning = false
        onFailure?(message)
    }
}

/// What an engine has to provide. Both own a PTY and the agent's process; they differ in who parses
/// and draws the output.
@MainActor
protocol TerminalBackend: AnyObject {
    var owner: AgentTerminal? { get set }
    var view: NSView { get }
    var backgroundColor: NSColor { get }
    var processID: pid_t? { get }
    var pendingOutputBytes: Int { get }
    var reportsOutput: Bool { get set }
    func start(_ plan: LaunchPlan)
    func send(_ bytes: [UInt8])
    func stop()
}

/// What keys or a paste did to the agent's prompt line.
enum PromptEdit: Sendable {
    case submit, type, clear
}

extension Collection<UInt8> {
    /// Return sends the prompt line; Control-C or Control-U empties it; text or a paste adds to it.
    /// Other keys, like arrows, and the terminal's own replies start with Escape and change nothing.
    var promptEdit: PromptEdit? {
        if containsReturn { return .submit }
        guard let first else { return nil }
        if count == 1, first == 0x03 || first == 0x15 { return .clear }
        if first != 0x1B || starts(with: Self.pasteStart) { return .type }
        return nil
    }

    private static var pasteStart: [UInt8] { [0x1B, 0x5B, 0x32, 0x30, 0x30, 0x7E] }  // ESC [ 2 0 0 ~

    /// Return, as a plain CR or as the kitty keyboard protocol's `CSI 13 u` / `CSI 13 ; …`,
    /// which agents that turn the protocol on receive instead.
    var containsReturn: Bool {
        if contains(13) { return true }
        let bytes = Array(self)
        guard bytes.count >= 5 else { return false }
        for i in 0...(bytes.count - 5)
        where bytes[i] == 0x1B && bytes[i + 1] == 0x5B && bytes[i + 2] == 0x31 && bytes[i + 3] == 0x33
            && (bytes[i + 4] == 0x75 || bytes[i + 4] == 0x3B) {
            return true
        }
        return false
    }
}
