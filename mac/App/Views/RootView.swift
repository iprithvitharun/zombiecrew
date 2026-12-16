import HarmonicCore
import HarmonicDesign
import SwiftUI

/// First launch shows onboarding; after that, projects in the sidebar and their sessions beside it.
struct RootView: View {
    @Environment(Library.self) private var library

    var body: some View {
        Group {
            if library.projects.isEmpty {
                OnboardingView()
            } else {
                NavigationSplitView {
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
        .overlay(alignment: .bottom) { NoticeBar() }
        .sheet(isPresented: Binding(get: { library.isAskingTrust }, set: { _ in })) { ClaudeTrustSheet() }
        .overlay(alignment: .top) {
            if library.isShowingGoTo {
                ZStack(alignment: .top) {
                    // A click anywhere else puts the palette away.
                    Color.clear.contentShape(.rect).onTapGesture { library.isShowingGoTo = false }
                    GoToPalette().padding(.top, Spacing.xxl * 2)
                }
            }
        }
    }
}

/// The sessions in scope, as a grid, one in focus, or results compared (D24).
private struct MainArea: View {
    @Environment(Library.self) private var library

    var body: some View {
        content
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
            switch library.shownLayout {
            case .grid:
                SessionGrid(ideas: ideas, showsProject: library.selectedProject == nil)
            case .focus:
                if let idea = library.selectedIdea, let session = library.sessions[idea.id],
                    let project = library.project(containing: idea.id)
                {
                    FocusView(project: project, idea: idea, session: session)
                        .id(idea.id)
                }
            case .compare:
                if let project = library.selectedProject { CompareView(project: project) }
            }
        }
    }
}

extension MainArea {
    /// What the sessions in view are doing, at a glance (D36): "2 working · 1 needs you", or nothing.
    private var summary: String {
        let statuses = library.ideasInScope.compactMap { library.sessions[$0.id]?.status.display }
        let working = statuses.filter { $0 == .working }.count
        let waiting = statuses.filter { $0 == .needsYou }.count
        var parts: [String] = []
        if working > 0 { parts.append(String(localized: "\(working) working")) }
        if waiting > 0 { parts.append(String(localized: "\(waiting) need you")) }
        return parts.joined(separator: " · ")
    }

    private var title: String {
        switch library.scope {
        case .pinned: String(localized: "Pinned")
        case .all, nil: String(localized: "All Sessions")
        case .project: library.selectedProject?.name ?? ""
        }
    }
}

private struct MainToolbar: ToolbarContent {
    @Environment(Library.self) private var library

    var body: some ToolbarContent {
        @Bindable var library = library
        let ideas = library.ideasInScope
        if library.shownLayout == .focus, ideas.count > 1 {
            ToolbarItem(placement: .principal) { IdeaTabs(ideas: ideas) }
        }
        ToolbarItem(placement: .primaryAction) {
            if library.reopenable.isEmpty {
                Button("New Session", systemImage: "plus") { library.newSession() }
                    .help("New session (⌘T)")
            } else {
                // Click for a new session; the arrow lists closed ones to reopen (D39).
                Menu {
                    Section("Reopen") {
                        ForEach(library.reopenable.prefix(5)) { closed in
                            Button(closed.idea.title) { library.reopen(closed) }
                        }
                    }
                    Button("Search Closed Sessions…") { library.isShowingGoTo = true }
                } label: {
                    Label("New Session", systemImage: "plus")
                } primaryAction: {
                    library.newSession()
                }
                .help("New session (⌘T), or reopen a closed one (⇧⌘T)")
            }
        }
        if !ideas.isEmpty {
            ToolbarSpacer(.fixed, placement: .primaryAction)
            ToolbarItem(placement: .primaryAction) {
                Picker("Layout", selection: layout) {
                    Label("Grid", systemImage: "square.grid.2x2").tag(Layout.grid)
                    Label("Focus", systemImage: "rectangle.split.2x1").tag(Layout.focus)
                    if library.canCompare {
                        Label("Compare", systemImage: "rectangle.split.3x1").tag(Layout.compare)
                    }
                }
                .pickerStyle(.segmented)
                .labelStyle(.iconOnly)
                .help("Grid: every session. Focus: one, with its result (⌘↩). Compare: results side by side (⇧⌘C).")
            }
            if library.shownLayout == .focus {
                ToolbarItem(placement: .primaryAction) {
                    Toggle(isOn: $library.isShowingResult) { Label("Result", systemImage: "sidebar.right") }
                        .help("Show or hide the result (⌥⌘I)")
                }
            }
        }
    }

    /// Reads what's on screen, so the picker never shows Compare selected when it fell back to the grid.
    private var layout: Binding<Layout> {
        Binding(get: { library.shownLayout }, set: { library.layout = $0 })
    }
}

/// A short message with Undo, at the bottom of the window. Goes away by itself.
private struct NoticeBar: View {
    @Environment(Library.self) private var library

    var body: some View {
        if let notice = library.notice {
            HStack(spacing: Spacing.m) {
                Text(notice.message).textStyle(.body).lineLimit(2)
                if let undo = notice.undo {
                    Button("Undo") {
                        undo()
                        library.notice = nil
                    }
                    .buttonStyle(.borderless)
                    .help("Undo (⌘Z)")
                }
            }
            .padding(.horizontal, Spacing.l)
            .frame(minHeight: 40)
            .glassEffect(.regular, in: .capsule)
            .padding(.bottom, Spacing.xl)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: notice.id) {
                try? await Task.sleep(for: .seconds(6))
                withAnimation(Motion.layout) { library.notice = nil }
            }
        }
    }
}
