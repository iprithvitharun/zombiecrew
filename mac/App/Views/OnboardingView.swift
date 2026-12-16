import AgentKit
import HarmonicCore
import HarmonicDesign
import SwiftUI

/// First launch: find the agents already installed, help install or sign in to the rest, then open a folder.
struct OnboardingView: View {
    @Environment(Library.self) private var library
    @State private var running: SetupCommand?

    var body: some View {
        ZStack {
            Backdrop(tint: ProjectHue.blue.color)
            VStack(spacing: Spacing.xl) {
                VStack(spacing: Spacing.s) {
                    Text(verbatim: AppInfo.name).textStyle(.display)
                    Text("Try ideas side by side. Keep the one you like.")
                        .textStyle(.heading)
                        .foregroundStyle(.secondary)
                }

                VStack(spacing: 0) {
                    ForEach(AgentKind.allCases) { agent in
                        AgentRow(
                            agent: agent, install: library.agents.first { $0.agent == agent }, run: { running = $0 })
                        if agent != AgentKind.allCases.last { Divider().padding(.leading, Spacing.l) }
                    }
                }
                .glassEffect(.regular, in: Shapes.card)

                VStack(spacing: Spacing.s) {
                    Button("Open a folder…") { library.showOpenPanel() }
                        .buttonStyle(.glassProminent)
                        .controlSize(.extraLarge)
                        .keyboardShortcut("o")
                    Text("Websites, videos, 3D prints, decks: any project folder works. Or drop one here.")
                        .textStyle(.detail)
                    Button("Start a session without a project") { library.openQuickSessions() }
                        .buttonStyle(.borderless)
                        .padding(.top, Spacing.xs)
                }

                // The one notice for analytics, which start on (D29). Settings has the switch.
                if Analytics.isAvailable {
                    Text("Sends anonymous usage counts, never your prompts, files or project names. You can turn this off in Settings.")
                        .textStyle(.detail)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: Metrics.promptWidth)
            .padding(Spacing.xxl)
        }
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .dropDestination(for: URL.self) { urls, _ in
            let folders = urls.filter(\.hasDirectoryPath)
            Task { for folder in folders { await library.open(folder) } }
            return !folders.isEmpty
        }
        .sheet(item: $running) { command in
            SetupTerminal(command: command) {
                running = nil
                Task { await library.detectAgents() }
            }
        }
    }
}

/// A command onboarding runs in a terminal sheet, such as `codex login`.
struct SetupCommand: Identifiable {
    let title: String
    let command: String
    var id: String { command }
}

private struct AgentRow: View {
    @Environment(Library.self) private var library
    let agent: AgentKind
    let install: AgentInstall?
    let run: (SetupCommand) -> Void

    var body: some View {
        HStack(spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(agent.displayName).textStyle(.bodyStrong)
                Text(subtitle).textStyle(.detail).lineLimit(1)
                    .foregroundStyle(install?.isInstalled == false ? .tertiary : .secondary)
            }
            Spacer(minLength: Spacing.m)
            action
        }
        .padding(.horizontal, Spacing.l)
        .frame(height: 48)
    }

    private var subtitle: String {
        guard library.hasDetectedAgents else { return String(localized: "Looking…") }
        guard let install, install.isInstalled else { return String(localized: "Not installed") }
        // "codex-cli 0.160.1" and "2.1.339 (Claude Code)" both become the number.
        let version = install.version?.split(separator: " ").first { $0.first?.isNumber == true }.map(String.init) ?? ""
        return install.isSignedIn ? version : String(localized: "\(version) · not signed in")
    }

    @ViewBuilder private var action: some View {
        if let install, library.hasDetectedAgents {
            if install.isReady {
                Label("Ready", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Status.done.color)
                    .textStyle(.bodyStrong)
            } else if install.isInstalled {
                Button("Sign in") {
                    run(
                        SetupCommand(
                            title: String(localized: "Sign in to \(agent.displayName)"), command: agent.signInCommand))
                }
                .buttonStyle(.glass)
            } else if let command = agent.installCommand {
                Button("Install") {
                    run(SetupCommand(title: String(localized: "Install \(agent.displayName)"), command: command))
                }
                .buttonStyle(.glass)
            }
        }
    }
}

/// Runs a setup command in a real terminal, so prompts and browser sign-ins work as usual.
private struct SetupTerminal: View {
    @Environment(Library.self) private var library
    let command: SetupCommand
    let done: () -> Void
    @State private var terminal = AgentTerminal()
    @State private var finished = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(command.title).textStyle(.title)
                Text(command.command).textStyle(.mono).foregroundStyle(.secondary)
            }
            TerminalHost(terminal: terminal)
                .padding(Spacing.s)
                .background(Color(nsColor: terminal.backgroundColor), in: Shapes.card)
                .frame(minWidth: 640, minHeight: 360)
            HStack {
                Spacer()
                Button(finished ? "Done" : "Close") {
                    terminal.stop()
                    done()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(Spacing.xl)
        .task {
            terminal.onExit = { _ in finished = true }
            terminal.start(AgentLauncher.plan(command.command, in: URL.homeDirectory.path, paths: library.paths))
        }
    }
}
