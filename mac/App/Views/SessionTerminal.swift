import AgentKit
import AppKit
import HarmonicCore
import HarmonicDesign
import SwiftUI

/// An idea's agent, live in its own CLI (D8). What the agent is waiting for sits above it,
/// and a way to start it again sits below it once it has closed.
struct SessionTerminal: View {
    @Environment(Library.self) private var library
    let idea: Idea
    let session: IdeaSession
    /// The selected idea's terminal takes the keyboard when it appears.
    var takesFocus = false

    var body: some View {
        // Clicking into a terminal selects its idea, so menus and shortcuts act on the one you're typing in.
        // The new-session line and the Go To palette keep the keyboard while they're open.
        TerminalHost(terminal: session.terminal, takesFocus: takesFocus && !library.isTyping) {
            library.select(idea, byClicking: true)
        }
        .padding(Spacing.s)
        .background(Color(nsColor: session.terminal.backgroundColor))
        // What the agent is waiting for floats over the terminal's top lines instead of taking rows
        // from it: a terminal that shrinks and grows as the agent asks and answers makes it redraw
        // mid-stream, and the agent's question is at the bottom anyway (17 Dec).
        .overlay(alignment: .top) {
            if session.status == .needsYou, let detail = session.detail { waitingNote(detail) }
        }
        .overlay(alignment: .bottom) {
            if hasStopped { restartBar }
        }
        // Showing an idea starts its agent, resuming its last conversation. Once an agent has ended,
        // only Start Again brings it back.
        .task(id: idea.id) { if !session.hasRun { library.activate(idea) } }
    }

    /// The agent ran and ended (it closed, crashed, or asked to be restarted after an update).
    private var hasStopped: Bool { session.canStart && (session.status == .failed || session.detail != nil) }

    private func waitingNote(_ detail: String) -> some View {
        Label(detail, systemImage: "exclamationmark.bubble")
            .textStyle(.detail)
            .foregroundStyle(Status.needsYou.color)
            .lineLimit(2)
            .padding(.horizontal, Spacing.m)
            .padding(.vertical, Spacing.xs)
            // Solid, in the terminal's own colour, so the lines underneath don't show through.
            .background(
                Color(nsColor: session.terminal.backgroundColor),
                in: .rect(cornerRadius: Radius.small))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.small)
                    .strokeBorder(Status.needsYou.color.opacity(0.5), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.4), radius: 6, y: 2)
            .padding(Spacing.s)
            .allowsHitTesting(false)
    }

    private var restartBar: some View {
        HStack(spacing: Spacing.s) {
            Text(session.detail ?? String(localized: "\(idea.agent.displayName) isn't running"))
                .textStyle(.detail)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: Spacing.s)
            Button("Start Again") { library.activate(idea) }
                .buttonStyle(.glassProminent)
                .help("Start \(idea.agent.displayName) again, where it left off")
        }
        .padding(.leading, Spacing.m)
        .padding(.trailing, Spacing.xs)
        .frame(height: 36)
        .glassEffect(.regular, in: .capsule)
        .padding(Spacing.s)
    }
}

/// Hosts an idea's terminal view. The same view moves between hosts, so agents keep running
/// (and keep their scrollback) when the layout changes.
struct TerminalHost: NSViewRepresentable {
    let terminal: AgentTerminal
    var takesFocus = false
    var onFocus: () -> Void = {}

    func makeNSView(context: Context) -> HostView { HostView() }

    func updateNSView(_ host: HostView, context: Context) {
        host.terminal = terminal.view
        host.onFocus = onFocus
        // A host that's going away may still be updated: it only takes a terminal nobody is showing.
        if terminal.view.window == nil { host.claim() }
        host.takesFocus = takesFocus
    }

    final class HostView: NSView {
        weak var terminal: NSView?
        var onFocus: () -> Void = {}
        /// Takes the keyboard when it becomes the selected idea's host, not on every update.
        var takesFocus = false {
            didSet { if takesFocus, !oldValue { focus() } }
        }
        private var observation: NSKeyValueObservation?

        /// The host that most recently came on screen shows the terminal.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observation = nil
            guard let window else { return }
            claim()
            if takesFocus { focus() }
            // SwiftTerm's responder methods can't be overridden, so watch the window's instead.
            observation = window.observe(\.firstResponder) { [weak self] window, _ in
                MainActor.assumeIsolated {
                    guard let self, let terminal = self.terminal, terminal.superview === self,
                        window.firstResponder === terminal
                    else { return }
                    self.onFocus()
                }
            }
        }

        func claim() {
            guard let terminal, terminal.superview !== self else { return }
            terminal.removeFromSuperview()
            terminal.translatesAutoresizingMaskIntoConstraints = false
            addSubview(terminal)
            NSLayoutConstraint.activate([
                terminal.leadingAnchor.constraint(equalTo: leadingAnchor),
                terminal.trailingAnchor.constraint(equalTo: trailingAnchor),
                terminal.topAnchor.constraint(equalTo: topAnchor),
                terminal.bottomAnchor.constraint(equalTo: bottomAnchor),
            ])
        }

        func focus() {
            Task {
                guard takesFocus, let terminal, terminal.superview === self, let window,
                    window.firstResponder !== terminal
                else { return }
                window.makeFirstResponder(terminal)
            }
        }
    }
}
