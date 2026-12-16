import HarmonicCore
import SwiftUI

struct SettingsView: View {
    @Environment(Library.self) private var library
    @AppStorage(SettingsKey.shareUsage) private var shareUsage = true
    @AppStorage(SettingsKey.defaultAgent) private var defaultAgent = AgentKind.claude.rawValue
    @AppStorage(SettingsKey.remoteControl) private var remoteControl = true
    @AppStorage(SettingsKey.skipPermissions) private var skipPermissions = false

    var body: some View {
        Form {
            Section {
                Picker("Default agent", selection: $defaultAgent) {
                    ForEach(AgentKind.allCases) { kind in
                        Text(isInstalled(kind) ? kind.displayName : "\(kind.displayName) (not installed)")
                            .tag(kind.rawValue)
                    }
                }
            } footer: {
                Text("New sessions open it straight away. If you're signed out, it signs you in itself. Pick another for one session with ⌃1–3 on its prompt line.")
            }
            Section {
                Toggle("Open Claude ideas from your phone", isOn: $remoteControl)
            } footer: {
                Text(
                    "New Claude sessions start with Remote Control, so you can open them in the Claude app on your phone. Turn it off for one session with the phone button on its tile."
                )
            }
            Section {
                Toggle("Start agents without permission prompts", isOn: $skipPermissions)
            } footer: {
                Text(
                    "Agents can then edit files and run commands in the idea's copy without asking. Applies to newly started agents."
                )
            }
            if Analytics.isAvailable {
                Section {
                    Toggle("Share anonymous usage counts", isOn: $shareUsage)
                } footer: {
                    Text("Counts like how many sessions start and which agent they use. Never your prompts, files, paths or project names.")
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func isInstalled(_ kind: AgentKind) -> Bool {
        !library.hasDetectedAgents || library.agents.contains { $0.agent == kind && $0.isInstalled }
    }
}
