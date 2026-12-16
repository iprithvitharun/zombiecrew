import AppKit
import SwiftTerm

/// SwiftTerm: reads the PTY, parses and draws, all on the main thread.
@MainActor
final class SwiftTermBackend: TerminalBackend {
    weak var owner: AgentTerminal? {
        didSet { surface.owner = owner }
    }
    let surface: TerminalSurface
    var view: NSView { surface }
    var backgroundColor: NSColor { .textBackgroundColor }
    var processID: pid_t? { surface.process.shellPid }
    var pendingOutputBytes: Int { 0 }
    var reportsOutput = false {
        didSet {
            surface.setProcessOutputHandler(
                reportsOutput ? { [weak self] in Task { @MainActor in self?.owner?.output() } } : nil)
        }
    }

    private let relay = Relay()

    init() {
        surface = TerminalSurface(frame: NSRect(x: 0, y: 0, width: 480, height: 640))
        surface.processDelegate = relay
        relay.backend = self
    }

    func start(_ plan: LaunchPlan) {
        surface.startProcess(
            executable: plan.executable, args: plan.arguments, environment: plan.environment,
            currentDirectory: plan.directory)
    }

    func send(_ bytes: [UInt8]) { surface.send(bytes) }

    func stop() { surface.terminate() }

    /// SwiftTerm wants a delegate object; this forwards to the terminal without a retain cycle.
    private final class Relay: LocalProcessTerminalViewDelegate {
        weak var backend: SwiftTermBackend?

        func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
        func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}
        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
        func processTerminated(source: TerminalView, exitCode: Int32?) {
            MainActor.assumeIsolated { backend?.owner?.exited(exitCode) }
        }
        func processFailedToStart(source: TerminalView, error: LocalProcessError) {
            MainActor.assumeIsolated { backend?.owner?.failed(error.localizedDescription) }
        }
    }
}

/// The terminal view, styled with the design system: SF Mono 12, system colours, follows light and dark.
public final class TerminalSurface: LocalProcessTerminalView {
    fileprivate weak var owner: AgentTerminal?

    override init(frame: NSRect) {
        super.init(frame: frame)
        font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        optionAsMetaKey = true
        applyColors()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    public override func send(source: TerminalView, data: ArraySlice<UInt8>) {
        if let edit = data.promptEdit { owner?.edited(edit) }
        super.send(source: source, data: data)
    }

    public override func requestOpenLink(source: TerminalView, request: TerminalLinkRequest) {
        if let url = URL(string: request.link), owner?.openLink(url) == true { return }
        super.requestOpenLink(source: source, request: request)
    }

    /// ANSI colours map to system colours, so agents' output matches the rest of the Mac.
    private func applyColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            nativeBackgroundColor = .textBackgroundColor
            nativeForegroundColor = .textColor
            caretColor = .controlAccentColor
            selectedTextBackgroundColor = .selectedTextBackgroundColor
            let palette: [NSColor] = [
                .black, .systemRed, .systemGreen, .systemYellow, .systemBlue, .systemPurple, .systemTeal, .lightGray,
                .darkGray, .systemRed, .systemGreen, .systemYellow, .systemBlue, .systemPink, .systemCyan, .white,
            ]
            installColors(palette.map(Self.terminalColor))
        }
    }

    private static func terminalColor(_ color: NSColor) -> SwiftTerm.Color {
        let rgb = color.usingColorSpace(.sRGB) ?? .black
        return SwiftTerm.Color(
            red: UInt16(rgb.redComponent * 65535), green: UInt16(rgb.greenComponent * 65535),
            blue: UInt16(rgb.blueComponent * 65535))
    }
}
