import HarmonicCore
import HarmonicDesign
import SwiftUI

/// Projects live here, not in tabs: they're long-lived, and tabs inside tabs confuse people.
struct Sidebar: View {
    @Environment(Library.self) private var library

    var body: some View {
        @Bindable var library = library
        List(selection: $library.scope) {
            ScopeRow("Pinned", symbol: "pin", count: library.pinnedIdeas.count)
                .tag(Scope.pinned)
            ScopeRow(
                "All Sessions", symbol: "square.grid.2x2", count: library.projects.reduce(0) { $0 + $1.ideas.count }
            )
            .tag(Scope.all)
            if let quick = library.quickProject {
                ProjectRow(project: quick)
                    .tag(Scope.project(quick.id))
            }
            Section("Projects") {
                ForEach(library.openProjects) { project in
                    ProjectRow(project: project)
                        .tag(Scope.project(project.id))
                        .contextMenu {
                            Button("Show in Finder") {
                                NSWorkspace.shared.selectFile(project.path, inFileViewerRootedAtPath: "")
                            }
                            Divider()
                            Button("Remove from \(AppInfo.name)") { library.remove(project) }
                        }
                }
            }
        }
        .safeAreaInset(edge: .bottom, alignment: .leading) {
            VStack(alignment: .leading, spacing: Spacing.s) {
                if let opener = library.folderOpener {
                    FolderOpenerCard(opener: opener)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                HStack(spacing: Spacing.s) {
                    Button("Open a folder…", systemImage: "folder.badge.plus") { library.showOpenPanel() }
                    Spacer(minLength: Spacing.s)
                    // Say a folder and it opens (D37).
                    Button("Open by Voice", systemImage: "mic") { library.openByVoice() }
                        .labelStyle(.iconOnly)
                        .help("Say a folder's name to open it (⌥⌘O)")
                }
                .buttonStyle(.borderless)
            }
            .padding(Spacing.l)
            .animation(Motion.layout, value: library.folderOpener == nil)
        }
        .dropDestination(for: URL.self) { urls, _ in
            let folders = urls.filter(\.hasDirectoryPath)
            Task { for folder in folders { await library.open(folder) } }
            return !folders.isEmpty
        }
    }
}

/// A view across projects: Pinned or All Sessions, with how many sessions it holds.
private struct ScopeRow: View {
    let title: LocalizedStringKey
    let symbol: String
    let count: Int

    init(_ title: LocalizedStringKey, symbol: String, count: Int) {
        self.title = title
        self.symbol = symbol
        self.count = count
    }

    var body: some View {
        HStack(spacing: Spacing.s) {
            Image(systemName: symbol)
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .frame(width: 16, height: 16)
            Text(title).lineLimit(1)
            Spacer(minLength: Spacing.s)
            if count > 0 {
                Text("\(count)").textStyle(.detail).monospacedDigit()
            }
        }
    }
}

/// A project's glyph and name, and one small dot per idea, so the sidebar answers "what needs me?".
private struct ProjectRow: View {
    @Environment(Library.self) private var library
    let project: Project

    var body: some View {
        HStack(spacing: Spacing.s) {
            ProjectGlyph(project.glyph, hue: project.tint)
            Text(project.name).lineLimit(1)
            Spacer(minLength: Spacing.s)
            HStack(spacing: 3) {
                ForEach(project.ideas) { idea in
                    StatusDot(library.sessions[idea.id]?.status.display ?? .idle, size: 6)
                }
            }
        }
    }
}

/// The voice line: what you said, which you can correct, and what's happening with it (D37).
private struct FolderOpenerCard: View {
    @Bindable var opener: FolderOpener
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(spacing: Spacing.s) {
                Button {
                    if opener.phase == .listening {
                        opener.stopListening()
                    } else {
                        Task { await opener.listen() }
                    }
                } label: {
                    Label(
                        opener.phase == .listening ? "Stop Listening" : "Listen",
                        systemImage: opener.phase == .listening ? "mic.fill" : "mic"
                    )
                    .pulse(opener.phase == .listening)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(opener.phase == .listening ? Color.accentColor : Color.secondary)
                .help(opener.phase == .listening ? "Stop listening" : "Listen again")
                TextField("Say or type a folder", text: typed)
                    .textFieldStyle(.plain)
                    .focused($isFocused)
                    .onSubmit { opener.submit() }
                    .disabled(isAsking)
            }
            status.textStyle(.detail).fixedSize(horizontal: false, vertical: true)
        }
        .padding(Spacing.m)
        .glassEffect(.regular, in: .rect(cornerRadius: Radius.card))
        .onExitCommand { opener.cancel() }
        // After a turn, so it wins over a new-session line that took the keyboard as it appeared.
        .task {
            await Task.yield()
            isFocused = true
        }
    }

    private var isAsking: Bool {
        if case .asking = opener.phase { true } else { false }
    }

    /// Typing takes over from listening; words heard after that don't overwrite yours.
    private var typed: Binding<String> {
        Binding(
            get: { opener.text },
            set: {
                opener.stopListening()
                opener.text = $0
            })
    }

    @ViewBuilder private var status: some View {
        switch opener.phase {
        case .listening:
            Text("Listening. Pause when you're done.")
        case .asking(let agent):
            HStack(spacing: Spacing.s) {
                ProgressView().controlSize(.small)
                Text("Asking \(agent) which folder…")
            }
        case .typing:
            if let problem = opener.problem {
                Text(problem)
            } else {
                HStack(spacing: Spacing.xs) {
                    KeyCap("↩")
                    Text("opens it")
                    KeyCap("esc").padding(.leading, Spacing.s)
                    Text("cancels")
                }
            }
        }
    }
}
