import HarmonicCore
import SwiftUI

struct SettingsView: View {
    @Environment(Library.self) private var library
    @AppStorage(SettingsKey.shareUsage) private var shareUsage = true
    @AppStorage(SettingsKey.defaultAgent) private var defaultAgent = AgentKind.claude.rawValue
    @AppStorage(SettingsKey.remoteControl) private var remoteControl = true
    @AppStorage(SettingsKey.skipPermissions) private var skipPermissions = false
    @AppStorage(SettingsKey.holdSpaceToTalk) private var holdSpaceToTalk = true
    @AppStorage(SettingsKey.sleepAfterHours) private var sleepAfterHours = 24.0
    @AppStorage(SettingsKey.helpers) private var helpers = 3
    @AppStorage(SettingsKey.reopensItself) private var reopensItself = true
    @State private var notifies: Bool?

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
                Toggle("Open Claude sessions from your phone", isOn: $remoteControl)
            } footer: {
                Text(
                    "New Claude sessions start with Remote Control, so you can open them in the Claude app on your phone. Turn it off for one session with the phone button on its tile."
                )
            }
            Section {
                LabeledContent("Notify you when a session needs you") {
                    // macOS keeps this switch, so there's no second one here to disagree with it.
                    Button(notifies == true ? "Change…" : "Turn On…") { openNotificationSettings() }
                }
            } footer: {
                Text("When you're in another app. You can answer a question right in the notification.")
            }
            Section {
                Picker("Put idle sessions to sleep", selection: $sleepAfterHours) {
                    Text("After 1 hour").tag(1.0)
                    Text("After 3 hours").tag(3.0)
                    Text("After 8 hours").tag(8.0)
                    Text("After a day").tag(24.0)
                    Text("Never").tag(0.0)
                }
            } footer: {
                Text(
                    "Frees the memory of sessions that have finished. Open one and it carries on where it was. Until then it isn't on your phone, but the front desk can wake it from there. Pinned sessions stay awake, and so do ones with a question, a draft or a server."
                )
            }
            Section {
                Toggle("Open \(AppInfo.name) again if it closes by itself", isOn: $reopensItself)
                    .onChange(of: reopensItself) { Reopener.update() }
            } footer: {
                Text("After a crash, or when macOS stops it to free memory. Not when you quit it.")
            }
            Section {
                Picker("Helpers at once", selection: $helpers) {
                    Text("None").tag(0)
                    Text("1").tag(1)
                    Text("3").tag(3)
                    Text("5").tag(5)
                }
            } footer: {
                Text(
                    "Claude can start a helper by itself for a long, separate piece of work. It opens as a session you can watch, sends its answer back and closes. It uses your plan like any session. Applies to newly started sessions."
                )
            }
            Section {
                Toggle("Hold Space to talk to Claude", isOn: $holdSpaceToTalk)
                    .onChange(of: holdSpaceToTalk) { library.writeClaudeSettings() }
            } footer: {
                Text(
                    "Claude Code's own dictation. Hold Space in its prompt, say what you want, and let go. What you say goes to Anthropic, like what you type. Applies to newly started sessions."
                )
            }
            Section {
                Toggle("Start agents without permission prompts", isOn: $skipPermissions)
            } footer: {
                Text(
                    "Agents can then edit files and run commands in the session's folder without asking. Applies to newly started agents."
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
        .task { notifies = await library.notifier.isAllowed }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { notifies = await library.notifier.isAllowed }
        }
    }

    private func openNotificationSettings() {
        library.notifier.askPermission()
        let page = "x-apple.systempreferences:com.apple.Notifications-Settings.extension"
        guard let id = Bundle.main.bundleIdentifier, let url = URL(string: "\(page)?id=\(id)") else { return }
        NSWorkspace.shared.open(url)
    }

    private func isInstalled(_ kind: AgentKind) -> Bool {
        !library.hasDetectedAgents || library.agents.contains { $0.agent == kind && $0.isInstalled }
    }
}
