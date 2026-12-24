import AgentKit
import AppKit
import HarmonicCore
import HarmonicDesign
import SwiftUI

/// A session's agent, live in its own CLI (D8), with a way to start it again once it has closed.
/// Nothing else ever covers the terminal's text: what the agent is waiting for is in the header.
struct SessionTerminal: View {
    @Environment(Library.self) private var library
    let idea: Idea
    let session: IdeaSession
    /// The selected idea's terminal takes the keyboard when it appears.
    var takesFocus = false

    var body: some View {
        // Clicking into a terminal selects its idea, so menus and shortcuts act on the one you're typing in.
        // The new-session line and search keep the keyboard while they're open.
        TerminalHost(terminal: session.terminal, takesFocus: takesFocus && !library.isTyping) {
            library.select(idea, byClicking: true)
        }
        .padding(Spacing.s)
        .background(Color(nsColor: session.terminal.backgroundColor))
        .overlay(alignment: .bottom) {
            if hasStopped { restartBar }
        }
        .overlay {
            if session.isAsleep { AsleepCover(idea: idea, session: session) }
        }
        // Showing an idea starts its agent, resuming its last conversation. Once an agent has ended,
        // only Start Again brings it back.
        .task(id: idea.id) { library.show(idea) }
    }

    /// The agent ran and ended (it closed, crashed, or asked to be restarted after an update).
    private var hasStopped: Bool { session.canStart && !session.isAsleep && (session.status == .failed || session.detail != nil) }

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

/// Over the terminal of a session that's asleep: what it was, and that a click brings it back (D56).
private struct AsleepCover: View {
    @Environment(Library.self) private var library
    let idea: Idea
    let session: IdeaSession

    var body: some View {
        let background = session.terminal.backgroundColor
        Button { library.wake(idea.id) } label: {
            VStack(spacing: Spacing.s) {
                Image(systemName: "moon.zzz").font(.system(size: 22)).foregroundStyle(.secondary)
                Text("Asleep").textStyle(.bodyStrong)
                if let asked = session.lastPrompt ?? library.search.request(of: idea) {
                    Text(asked).textStyle(.detail).lineLimit(3).multilineTextAlignment(.center)
                        .frame(maxWidth: 320)
                }
                Text("Click or press a key to carry on").textStyle(.detail).foregroundStyle(.tertiary)
            }
            .padding(Spacing.l)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .background(Color(nsColor: background))
        .environment(\.colorScheme, background.isDark ? .dark : .light)
        .help("Its conversation is kept. Claude starts again when you open it.")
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
