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
    /// Fixed when the sheet opens, so the answer it watches for can't change under it.
    @State private var folder: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text("Let Claude Code work in \(AppInfo.name)'s folders").textStyle(.heading)
            Text(explanation)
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
            let folder = library.askingTrustFor ?? library.paths.root.path
            self.folder = folder
            terminal.start(AgentLauncher.plan("claude", in: folder, paths: library.paths))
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

    private var isTrusted: Bool { ClaudeTrust.isTrusted(folder ?? library.paths.root.path) }

    private var explanation: String {
        let shared = (library.askingTrustFor ?? folder) == AppPaths.workspace.path
        return shared
            ? String(localized: "Claude asks once whether to trust ~/\(AppPaths.workspace.lastPathComponent), where sessions with no project work. Answer Yes below and new sessions start straight away.")
            : String(localized: "Claude asks once whether to trust the folder that holds every session's copy. Answer Yes below and new sessions start straight away.")
    }

    private func finish(askingPerSession: Bool) {
        guard library.isAskingTrust else { return }
        terminal.onExit = nil
        terminal.stop()
        library.finishTrust(askingPerSession: askingPerSession)
    }
}
