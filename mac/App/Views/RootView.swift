import HarmonicCore
import HarmonicDesign
import SwiftUI

/// First launch shows onboarding; after that, projects and their sessions in the sidebar, and their
/// terminals beside it.
struct RootView: View {
    @Environment(Library.self) private var library
    @State private var columns = NavigationSplitViewVisibility.automatic

    var body: some View {
        Group {
            if library.projects.isEmpty {
                // Search works before there's a project: it brings in Claude conversations from terminals (D42).
                OnboardingView()
                    .searchResults()
                    .toolbar {
                        ToolbarSpacer(.flexible)
                        ToolbarItem { SearchField() }
                    }
            } else {
                NavigationSplitView(columnVisibility: $columns) {
                    Sidebar()
                        .navigationSplitViewColumnWidth(
                            min: Metrics.sidebarWidth.min, ideal: Metrics.sidebarWidth.ideal,
                            max: Metrics.sidebarWidth.max)
                } detail: {
                    MainArea()
                }
            }
        }
        .frame(minWidth: Metrics.windowMinimum.width, minHeight: Metrics.windowMinimum.height)
        // The sidebar shows notices when it's there: anywhere else they'd cover a terminal.
        .overlay(alignment: .bottom) {
            if library.projects.isEmpty || columns == .detailOnly {
                NoticeCard().frame(maxWidth: Metrics.promptWidth).padding(.bottom, Spacing.xl)
            }
        }
        .sheet(isPresented: Binding(get: { library.isAskingTrust }, set: { _ in })) { ClaudeTrustSheet() }
    }
}

/// Search's list over the content, under its field in the toolbar.
private struct SearchOverlay: ViewModifier {
    @Environment(Library.self) private var library

    func body(content: Content) -> some View {
        content.overlay(alignment: .topTrailing) {
            if library.search.isOpen {
                ZStack(alignment: .topTrailing) {
                    // A click anywhere else puts it away.
                    Color.clear.contentShape(.rect).onTapGesture { library.search.close() }
                    SearchResults().padding(Spacing.s)
                }
            }
        }
    }
}

extension View {
    fileprivate func searchResults() -> some View { modifier(SearchOverlay()) }
}

/// The sessions in scope, as tiles, or one of them on its own (D24).
private struct MainArea: View {
    @Environment(Library.self) private var library
    @AppStorage(SettingsKey.showsJobs) private var showsJobs = true

    var body: some View {
        content
            .inspector(
                isPresented: Binding(
                    get: { library.scope == .frontDesk && showsJobs },
                    // Going elsewhere puts it away too, which isn't the user closing it.
                    set: { if library.scope == .frontDesk { showsJobs = $0 } })
            ) {
                JobsPanel()
                    .inspectorColumnWidth(
                        min: Metrics.inspectorWidth.min, ideal: Metrics.inspectorWidth.ideal, max: Metrics.inspectorWidth.max)
            }
            .searchResults()
            .navigationTitle(title)
            .navigationSubtitle(summary)
            .toolbar { MainToolbar() }
    }

    @ViewBuilder private var content: some View {
        let ideas = library.ideasInScope
        if let project = library.selectedProject, ideas.isEmpty {
            EmptyProjectView(project: project)
        } else if ideas.isEmpty, library.draft == nil, library.scope == .pinned {
            ContentUnavailableView(
                "Nothing pinned yet", systemImage: "pin",
                description: Text("Pin sessions from any project to watch them here, side by side."))
        } else if ideas.isEmpty, library.draft == nil {
            ContentUnavailableView(
                "No sessions yet", systemImage: "square.grid.2x2",
                description: Text("Press ⌘T and say what you want. Every session's agent shows up here."))
        } else {
            switch library.layout {
            case .grid:
                SessionGrid(ideas: ideas, showsProject: library.selectedProject == nil)
            case .focus:
                if let idea = library.selectedIdea, let session = library.sessions[idea.id] {
                    SessionTile(idea: idea, session: session, showsProject: library.selectedProject == nil)
                        .padding(Spacing.s)
                        .id(idea.id)
                }
            }
        }
    }

    /// What the sessions in view are doing, at a glance (D36): "2 working · 1 needs you", or nothing.
    private var summary: String {
        // The front desk asks what its jobs ask, and that's one thing, not two.
        let sessions = (library.scope == .frontDesk ? library.openRounds : library.ideasInScope).compactMap { library.sessions[$0.id] }
        let statuses = sessions.map(\.status)
        let working = statuses.filter { $0 == .working }.count
        let waiting = statuses.filter { $0 == .needsYou }.count
        let done = statuses.filter { $0 == .done }.count
        var parts: [String] = []
        if waiting > 0 { parts.append(waiting == 1 ? String(localized: "1 needs you") : String(localized: "\(waiting) need you")) }
        if working > 0 { parts.append(String(localized: "\(working) working")) }
        if done > 0 { parts.append(String(localized: "\(done) done")) }
        let asleep = sessions.filter { $0.isAsleep && $0.status != .needsYou }.count
        if asleep > 0 { parts.append(String(localized: "\(asleep) asleep")) }
        return parts.joined(separator: " · ")
    }

    private var title: String {
        switch library.scope {
        case .frontDesk: Library.frontDeskName
        case .pinned: String(localized: "Pinned")
        case .all, nil: String(localized: "All Sessions")
        case .project: library.selectedProject?.name ?? ""
        }
    }
}

/// The same three things wherever you are: the way back to the tiles, search, and a new session.
private struct MainToolbar: ToolbarContent {
    @Environment(Library.self) private var library
    @AppStorage(SettingsKey.showsJobs) private var showsJobs = true

    var body: some ToolbarContent {
        // One session is on its own: one click brings the rest back (D49).
        if library.layout == .focus, !library.ideasInScope.isEmpty {
            ToolbarItem(placement: .navigation) {
                Button { library.layout = .grid } label: {
                    Label("Grid", systemImage: "square.grid.2x2").labelStyle(.titleAndIcon)
                }
                .help("Back to every session (⌘↩)")
            }
        }
        ToolbarItem(placement: .primaryAction) { SearchField() }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(placement: .primaryAction) {
            Button("New Session", systemImage: "plus") { library.newSession() }
                .help("New session (⌘T)")
        }
        if library.scope == .frontDesk {
            ToolbarItem(placement: .primaryAction) {
                Button("Directions and Jobs", systemImage: "sidebar.trailing") { showsJobs.toggle() }
                    .help(showsJobs ? "Hide directions and jobs" : "Show what it does by itself, and when")
            }
        }
    }
}

/// A short message, with Undo where there's something to undo. Goes away by itself, unless it asks something.
struct NoticeCard: View {
    @Environment(Library.self) private var library

    var body: some View {
        if let notice = library.notice {
            VStack(alignment: .leading, spacing: Spacing.s) {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.m) {
                    // A limit, not `fixedSize`: at no width that asks for one letter a line, and the window's
                    // content grew taller than the window while a long message showed.
                    Text(notice.message).font(TextStyle.detail.font).lineLimit(8).help(notice.message)
                    Spacer(minLength: 0)
                    if let undo = notice.undo {
                        Button("Undo") {
                            undo()
                            library.notice = nil
                        }
                        .buttonStyle(.link)
                        .help("Undo (⌘Z)")
                    }
                }
                if let choice = notice.choice {
                    HStack {
                        Button(choice.title) {
                            library.notice = nil
                            choice.act()
                        }
                        Button("Not Now") { library.notice = nil }
                    }
                    .controlSize(.small)
                }
            }
            .padding(Spacing.m)
            .glassEffect(.regular, in: Shapes.card)
            .transition(.opacity)
            .task(id: notice.id) {
                guard notice.choice == nil else { return }
                // It waits for you to be here: sessions are often filed while you're in another app.
                while !NSApp.isActive, !Task.isCancelled { try? await Task.sleep(for: .seconds(1)) }
                try? await Task.sleep(for: .seconds(8))
                // Cancelled when another message takes its place, which has its own time.
                guard !Task.isCancelled else { return }
                withAnimation(Motion.layout) { library.notice = nil }
            }
        }
    }
}
