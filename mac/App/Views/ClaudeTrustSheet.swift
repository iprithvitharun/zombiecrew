import AgentKit
import HarmonicCore
import HarmonicDesign
import SwiftUI

/// Claude Code asks "Do you trust the files in this folder?" in every folder it hasn't seen. Every
/// session's copy is new, so it would ask every time. Here Claude asks once, about Harmonic's own
/// folder, which holds all the copies; its answer covers them (D28). Harmonic watches Claude's
/// settings file for the answer and never writes to it.
struct ClaudeTrustSheet: View {
    @Environment(Library.self) private var library
    @State private var terminal = AgentTerminal()

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text("Let Claude Code work in \(AppInfo.name)'s folders").textStyle(.heading)
            Text("Claude asks once whether to trust the folder that holds every session's copy. Answer Yes below and new sessions start straight away.")
                .textStyle(.detail)
                .fixedSize(horizontal: false, vertical: true)
            TerminalHost(terminal: terminal, takesFocus: true)
                .frame(height: 260)
                .background(Color(nsColor: terminal.backgroundColor))
                .clipShape(Shapes.small)
            HStack {
                Spacer()
                Button("Ask in Each Session") { finish(askingPerSession: true) }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(Spacing.l)
        .frame(width: Metrics.promptWidth)
        .onAppear {
            terminal.onExit = { _ in finish(askingPerSession: !isTrusted) }
            terminal.onFailure = { _ in finish(askingPerSession: true) }
            terminal.start(AgentLauncher.plan("claude", in: library.paths.root.path, paths: library.paths))
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(400))
                if isTrusted {
                    finish(askingPerSession: false)
                    return
                }
            }
        }
    }

    private var isTrusted: Bool { ClaudeTrust.isTrusted(library.paths.root.path) }

    private func finish(askingPerSession: Bool) {
        guard library.isAskingTrust else { return }
        terminal.onExit = nil
        terminal.stop()
        library.finishTrust(askingPerSession: askingPerSession)
    }
}
