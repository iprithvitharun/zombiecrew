import HarmonicCore
import HarmonicDesign
import SwiftUI

/// The composition root: scenes and menu commands only (architecture.md).
@main
struct HarmonicApp: App {
    @State private var library: Library
    @State private var updater: Updater

    init() {
        Self.quitIfOldAppIsOpen()
        Self.quitIfAlreadyOpen()
        SettingsKey.register()
        Analytics.appLaunched()
        let library = Library()
        let updater = Updater()
        updater.report = { [weak library] message in library?.notice = Notice(message: message) }
        updater.start()
        _library = State(initialValue: library)
        _updater = State(initialValue: updater)
    }

    var body: some Scene {
        Window(AppInfo.name, id: "main") {
            RootView()
                .environment(library)
                .onOpenURL { url in
                    guard url.hasDirectoryPath else { return }
                    Task { await library.open(url) }
                }
        }
        .defaultSize(Metrics.windowDefault)
        .commands { HarmonicCommands(library: library, updater: updater) }

        Settings {
            SettingsView()
                .environment(library)
        }

        Window("Gallery", id: "gallery") {
            GalleryView()
        }
        .defaultSize(width: 1040, height: 820)
    }

    /// The app was called Harmonic Next until 16 Dec 2026, and on a Mac that had it, both read and
    /// write the same library (AppPaths.dataFolder). Two copies at once would overwrite each other's
    /// sessions, so this one waits for the old one to quit. This runs before the app has finished
    /// launching, where NSAlert returns without showing, so the alert is the system's own.
    private static func quitIfOldAppIsOpen() {
        guard AppPaths.dataFolder == AppPaths.legacyDataFolder,
            !NSRunningApplication.runningApplications(withBundleIdentifier: "build.harmonic.next").isEmpty
        else { return }
        let title = String(localized: "Quit Harmonic Next first")
        let message = String(
            localized: "\(AppInfo.name) opens the same sessions as Harmonic Next, and both can't have them at once. Quit Harmonic Next, then open \(AppInfo.name) again.")
        var response: CFOptionFlags = 0
        CFUserNotificationDisplayAlert(
            0, kCFUserNotificationCautionAlertLevel, nil, nil, nil, title as CFString, message as CFString,
            nil, nil, nil, &response)
        exit(0)
    }

    /// Only one copy runs at a time. Every copy with this bundle id shares one library, so a second
    /// copy would start every open session again, with two agents typing into each conversation.
    /// macOS can open a second copy from another folder (on 16 Dec System Settings reopened a build
    /// product after a permission was granted), so the newer copy brings the older one forward and
    /// quits. Comparing launch dates means two copies starting together can't both quit.
    private static func quitIfAlreadyOpen() {
        guard let id = Bundle.main.bundleIdentifier else { return }
        let me = NSRunningApplication.current
        let older = NSRunningApplication.runningApplications(withBundleIdentifier: id).first { other in
            guard other.processIdentifier != me.processIdentifier, !other.isTerminated else { return false }
            guard let theirs = other.launchDate, let mine = me.launchDate else { return true }
            return theirs < mine || (theirs == mine && other.processIdentifier < me.processIdentifier)
        }
        guard let older else { return }
        older.activate()
        exit(0)
    }
}

private struct HarmonicCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    let library: Library
    let updater: Updater

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            if updater.isAvailable {
                if case .ready(let version) = updater.state {
                    Button("Restart to Update to \(version)") { updater.restartToUpdate() }
                } else {
                    Button("Check for Updates…") { Task { await updater.check(fromMenu: true) } }
                        .disabled(updater.state == .checking)
                }
            }
        }
        CommandGroup(replacing: .newItem) {
            Button("New Session") { library.newSession() }
                .keyboardShortcut("t")
            Button("New Session Without a Project") { library.newSession(withoutProject: true) }
                .keyboardShortcut("n")
            // Closed sessions come back with their files and conversation (D39).
            Button("Reopen Closed Session") { library.reopenLastClosed() }
                .keyboardShortcut("t", modifiers: [.command, .shift])
                .disabled(library.reopenable.isEmpty)
            Menu("Reopen Recently Closed") {
                ForEach(library.reopenable.prefix(10)) { closed in
                    Button(closed.idea.title) { library.reopen(closed) }
                }
                Divider()
                Button("Search Closed Sessions…") { library.isShowingGoTo = true }
            }
            .disabled(library.reopenable.isEmpty)
            Button("Open Folder…") { library.showOpenPanel() }
                .keyboardShortcut("o")
            Button("Open Folder by Voice…") { library.openByVoice() }
                .keyboardShortcut("o", modifiers: [.command, .option])
        }
        CommandGroup(after: .saveItem) {
            Button("Close Idea") { if let idea = library.selectedIdea { library.close(idea) } }
                .keyboardShortcut("w", modifiers: [.command, .shift])
                .disabled(library.selectedIdea == nil)
        }
        CommandMenu("Idea") {
            Button(library.selectedIdea?.pinnedAt == nil ? "Pin" : "Unpin") {
                if let idea = library.selectedIdea { library.togglePin(idea) }
            }
            .keyboardShortcut("p", modifiers: [.command, .shift])
            .disabled(library.selectedIdea == nil)
            Button(
                library.selectedIdea.map(library.usesRemoteControl) == false
                    ? "Turn On Remote Control" : "Turn Off Remote Control"
            ) {
                if let idea = library.selectedIdea { library.toggleRemoteControl(idea) }
            }
            .disabled(library.selectedIdea?.agent != .claude)
            Button("Keep This One") { if let idea = library.selectedIdea { library.keep(idea) } }
                .disabled(!canKeep)
            Divider()
            Button(library.shownLayout == .focus ? "Show All in Grid" : "Focus on Idea") { library.toggleFocus() }
                .keyboardShortcut(.return)
                .disabled(library.selectedIdea == nil)
            Button(library.shownLayout == .compare ? "Stop Comparing" : "Compare Results") {
                library.layout = library.shownLayout == .compare ? .grid : .compare
            }
            .keyboardShortcut("c", modifiers: [.command, .shift])
            .disabled(!library.canCompare)
            Button(library.isShowingResult ? "Close Result" : "Open Result") {
                if library.isShowingResult {
                    library.closeResult()
                } else if let idea = library.selectedIdea {
                    library.openResult(of: idea)
                }
            }
            .keyboardShortcut("i", modifiers: [.command, .option])
            .disabled(library.selectedResult == nil)
            Button("Reload Result") { selectedSession?.reload() }
                .keyboardShortcut("r")
                .disabled(selectedSession?.result == nil)
            Divider()
            ForEach(Array(library.ideasInScope.prefix(9).enumerated()), id: \.element.id) { index, idea in
                Button(idea.title) { library.selectIdea(at: index) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
            }
        }
        CommandMenu("Go") {
            // Also brings in Claude conversations from terminals, so it works with no project yet (D42).
            Button("Go To…") { library.isShowingGoTo.toggle() }
                .keyboardShortcut("k")
            Button("Next Session That Needs You") { library.jumpToWaiting() }
                .keyboardShortcut("j")
            Divider()
            Button("Next Session") { library.selectAdjacent(1) }
                .keyboardShortcut("]", modifiers: [.command, .shift])
                .disabled(library.ideasInScope.count < 2)
            Button("Previous Session") { library.selectAdjacent(-1) }
                .keyboardShortcut("[", modifiers: [.command, .shift])
                .disabled(library.ideasInScope.count < 2)
        }
        CommandMenu("Debug") {
            Button("Gallery") { openWindow(id: "gallery") }
                .keyboardShortcut("g", modifiers: [.command, .option])
        }
    }

    private var selectedSession: IdeaSession? { library.selectedIdea.flatMap { library.sessions[$0.id] } }

    /// Only a copy has an original to keep it over: not a quick session, nor one working in place (D42).
    private var canKeep: Bool {
        guard let idea = library.selectedIdea, let project = library.project(containing: idea.id) else { return false }
        return project.kind != .quick && !idea.isInPlace
    }
}
