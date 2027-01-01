import HarmonicCore
import HarmonicDesign
import SwiftUI

/// Every project, and every session in it by name (D49). Pick a project and its sessions fill the
/// window as tiles; pick a session and it's there on its own.
struct Sidebar: View {
    @Environment(Library.self) private var library

    /// A place to go: a set of sessions, or one.
    private enum Row: Hashable {
        case scope(Scope)
        case session(UUID)
    }

    var body: some View {
        // The list ends where the rest begins: on top of it, its rows would show through.
        VStack(alignment: .leading, spacing: 0) {
            List(selection: selection) {
                if library.frontDesk != nil || library.startableAgents.contains(.claude) {
                    ScopeRow("Front Desk", symbol: "headset", count: 0)
                        .tag(Row.scope(.frontDesk))
                        .help("One session that knows all the others. Ask it what needs you, answer them, or give it something new, also from your phone.")
                    // Its jobs, while they're at work or wait for you (D62).
                    ForEach(library.openRounds) { idea in
                        SessionRow(idea: idea)
                            .tag(Row.session(idea.id))
                    }
                }
                ScopeRow(
                    "All Sessions", symbol: "square.grid.2x2",
                    count: library.projects.reduce(0) { $0 + $1.ideas.count { !$0.isFrontDesks } }
                )
                .tag(Row.scope(.all))
                if !library.pinnedIdeas.isEmpty || library.scope == .pinned {
                    ScopeRow("Pinned", symbol: "pin", count: library.pinnedIdeas.count)
                        .tag(Row.scope(.pinned))
                }
                Section("Projects") {
                    ForEach(library.openProjects) { rows(for: $0) }
                    if let quick = library.quickProject { rows(for: quick) }
                }
            }
            VStack(alignment: .leading, spacing: Spacing.m) {
                NoticeCard()
                NeedsYouList()
                ServersRow()
                Button("Open a folder…", systemImage: "folder.badge.plus") { library.showOpenPanel() }
                    .buttonStyle(.borderless)
                    .padding(.horizontal, Spacing.s)
            }
            .padding(Spacing.s)
            .padding(.bottom, Spacing.xs)
            .animation(Motion.layout, value: library.notice?.id)
            .animation(Motion.layout, value: library.waitingIdeas.map(\.id))
        }
        .dropDestination(for: URL.self) { urls, _ in
            let folders = urls.filter(\.hasDirectoryPath)
            Task { for folder in folders { await library.open(folder) } }
            return !folders.isEmpty
        }
    }

    /// A project, then its sessions.
    @ViewBuilder private func rows(for project: Project) -> some View {
        ProjectRow(project: project)
            .tag(Row.scope(.project(project.id)))
        ForEach(project.ideas.filter { !$0.isFrontDesks }) { idea in
            SessionRow(idea: idea)
                .tag(Row.session(idea.id))
        }
    }

    /// The row for what's on screen: the session when it's on its own, else the set in view.
    private var selection: Binding<Row?> {
        Binding(
            get: {
                if library.layout == .focus, let idea = library.selectedIdea, idea.isFrontDesk != true {
                    return .session(idea.id)
                }
                return library.scope.map(Row.scope)
            },
            set: { row in
                switch row {
                case .scope(.frontDesk): library.openFrontDesk()
                case .scope(let scope): library.showAll(in: scope)
                case .session(let id):
                    if let idea = library.idea(id) { library.open(idea) }
                case nil: break
                }
            })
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

/// A project's glyph and name. Hover to start a session in it.
private struct ProjectRow: View {
    @Environment(Library.self) private var library
    @State private var isHovering = false
    let project: Project

    var body: some View {
        HStack(spacing: Spacing.s) {
            ProjectGlyph(project.glyph, hue: project.tint)
            Text(project.name).textStyle(.bodyStrong).lineLimit(1)
            Spacer(minLength: Spacing.s)
            if isHovering {
                Button("New Session in \(project.name)", systemImage: "plus") { startSession() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("New session in \(project.name)")
            }
        }
        .contentShape(.rect)
        .onHover { isHovering = $0 }
        .contextMenu {
            Button("New Session") { startSession() }
            let closed = library.closedSessions(of: project).prefix(10)
            if !closed.isEmpty {
                Menu("Reopen") {
                    ForEach(closed) { one in Button(one.idea.title) { library.reopen(one) } }
                }
            }
            if project.kind != .quick {
                Button("Show in Finder") {
                    NSWorkspace.shared.selectFile(project.path, inFileViewerRootedAtPath: "")
                }
                Divider()
                Button("Remove from \(AppInfo.name)") { library.remove(project) }
            }
        }
    }

    private func startSession() {
        library.scope = .project(project.id)
        library.newSession(withoutProject: project.kind == .quick)
    }
}

/// A session under its project: what it's doing, and its name.
private struct SessionRow: View {
    @Environment(Library.self) private var library
    let idea: Idea

    var body: some View {
        let session = library.sessions[idea.id]
        HStack(spacing: Spacing.s) {
            if let session, session.isAsleep, session.status == .idle {
                Image(systemName: "moon.zzz").font(.system(size: 9)).foregroundStyle(.secondary).frame(width: 16)
            } else {
                StatusDot(session?.status.display ?? .idle).frame(width: 16)
            }
            if idea.helperOf != nil {
                Image(systemName: "arrow.turn.down.right").font(.system(size: 9)).foregroundStyle(.secondary)
            }
            Text(idea.title).lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.leading, Spacing.l)
        .help([idea.title, caller.map { String(localized: "helper for “\($0)”") }, session?.note].compactMap(\.self).joined(separator: ": "))
        .contextMenu { SessionActions(idea: idea) }
    }

    /// The session this one helps.
    private var caller: String? { idea.helperOf.flatMap(library.idea)?.title }
}

/// The sessions waiting for you, from every project, the longest wait first. It keeps to the bottom of
/// the sidebar: coming and going at the top, it would move every row under the pointer.
private struct NeedsYouList: View {
    @Environment(Library.self) private var library
    private static let limit = 4

    var body: some View {
        let waiting = library.waitingIdeas
        if !waiting.isEmpty {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                HStack {
                    Text("Needs you").font(TextStyle.label.font).foregroundStyle(Status.needsYou.color)
                    Spacer()
                    KeyCap("⌘J")
                }
                .padding(.horizontal, Spacing.s)
                .padding(.bottom, Spacing.xxs)
                ForEach(waiting.prefix(Self.limit)) { idea in
                    Button { library.open(idea) } label: { row(idea) }
                        .buttonStyle(.plain)
                }
                if waiting.count > Self.limit {
                    Button("\(waiting.count - Self.limit) more") { library.search.open(.open) }
                        .buttonStyle(.link)
                        .textStyle(.detail)
                        .padding(.horizontal, Spacing.s)
                }
            }
            .padding(.vertical, Spacing.s)
            .background(Status.needsYou.color.opacity(0.1), in: Shapes.card)
            .transition(.opacity)
        }
    }

    private func row(_ idea: Idea) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(idea.title).textStyle(.body).lineLimit(1)
            Text(library.sessions[idea.id]?.note ?? "").textStyle(.detail).lineLimit(2)
        }
        .padding(.horizontal, Spacing.s)
        .padding(.vertical, Spacing.xxs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }
}
