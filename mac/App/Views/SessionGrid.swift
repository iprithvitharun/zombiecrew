import AppKit
import HarmonicCore
import HarmonicDesign
import SwiftUI

/// Every session in scope at once, each with its live terminal (D24). Tiles fill the window by
/// `Tiling`: up to four side by side, then even rows; the grid scrolls once tiles would get too short.
struct SessionGrid: View {
    @Environment(Library.self) private var library
    let ideas: [Idea]
    /// The All view names each tile's project.
    let showsProject: Bool
    static let draftID = "draft"

    /// A session's tile, or the new session being typed (D28), which comes last.
    private enum Cell: Identifiable {
        case idea(Idea)
        case draft

        var id: String {
            switch self {
            case .idea(let idea): idea.id.uuidString
            case .draft: SessionGrid.draftID
            }
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let cells = ideas.map(Cell.idea) + (library.draft == nil ? [] : [Cell.draft])
            let columns = Tiling.columns(for: cells.count, width: proxy.size.width - Spacing.s * 2)
            let rows = stride(from: 0, to: cells.count, by: columns).map {
                Array(cells[$0..<min($0 + columns, cells.count)])
            }
            let gap = Spacing.s
            let fit = (proxy.size.height - gap * CGFloat(rows.count + 1)) / CGFloat(max(rows.count, 1))
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: gap) {
                        ForEach(rows, id: \.first?.id) { row in
                            HStack(spacing: gap) {
                                ForEach(row) { cell in
                                    switch cell {
                                    case .idea(let idea):
                                        if let session = library.sessions[idea.id] {
                                            SessionTile(idea: idea, session: session, showsProject: showsProject)
                                        }
                                    case .draft:
                                        DraftTile()
                                    }
                                }
                                // Keeps the last row's tiles the same width as the rest.
                                ForEach(row.count..<columns, id: \.self) { _ in Color.clear }
                            }
                            .frame(height: max(fit, Metrics.tileMinHeight))
                        }
                    }
                    .padding(gap)
                    .background {
                        // While a new session is typed, no tile is selected, so the page scrolls everywhere.
                        GridScroll(
                            selected: library.draft == nil
                                ? library.selectedIdea.flatMap { library.sessions[$0.id]?.terminal.view } : nil)
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .task(id: library.gridReveal) {
                    guard let id = library.gridReveal else { return }
                    // A tile that was just added needs a layout pass before it can be scrolled to.
                    try? await Task.sleep(for: .milliseconds(60))
                    guard !Task.isCancelled else { return }
                    withAnimation(Motion.layout) { reader.scrollTo(id) }
                    library.gridReveal = nil
                }
            }
        }
    }
}

/// One session: what it's called and what it's doing, over its live terminal. In the grid it's one of
/// many; expanded, it's the same tile filling the window.
struct SessionTile: View {
    @Environment(Library.self) private var library
    let idea: Idea
    let session: IdeaSession
    let showsProject: Bool

    @State private var isHovering = false

    var body: some View {
        // While a new session is being typed, it's the one with the accent border.
        let isSelected = library.selectedIdea?.id == idea.id && !library.isDrafting
        let isExpanded = library.layout == .focus
        let background = session.terminal.backgroundColor
        // One surface (D36): the header sits on the terminal's own colour, in its light or dark.
        VStack(spacing: 0) {
            TileHeader(
                idea: idea, session: session, showsProject: showsProject, isExpanded: isExpanded,
                showsActions: isHovering || isSelected
            )
            .environment(\.colorScheme, background.isDark ? .dark : .light)
            SessionTerminal(idea: idea, session: session, takesFocus: isSelected)
        }
        .background(Color(nsColor: background))
        .clipShape(Shapes.card)
        .onHover { isHovering = $0 }
        // The edge says what the session is doing (D35). Each tile's light starts somewhere else on its
        // lap. On its own there's nothing to tell it apart from, so it isn't marked as selected.
        .overlay {
            TileEdge(
                session.status.display, isSelected: isSelected && !isExpanded, seed: Double(idea.id.uuid.0) / 256)
        }
    }
}

/// The session's name and what it's doing in words, then what you can do. Expand turns into collapse in
/// the same spot, so the way back is where you came from. A pin and Remote Control show while they're on;
/// everything else is in the menu. Double-click to expand or collapse.
private struct TileHeader: View {
    @Environment(Library.self) private var library
    let idea: Idea
    let session: IdeaSession
    let showsProject: Bool
    let isExpanded: Bool
    let showsActions: Bool

    var body: some View {
        HStack(spacing: Spacing.s) {
            StatusDot(session.status.display, pulses: false)
            // The name keeps its room first.
            Text(idea.title).textStyle(.bodyStrong).lineLimit(1).layoutPriority(1)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Spacing.s) {
                    SessionNote(session: session, handingOver: library.handovers[idea.id] != nil)
                    if let context { Text(context).textStyle(.detail).lineLimit(1).opacity(0.7) }
                }
                SessionNote(session: session, handingOver: library.handovers[idea.id] != nil)
            }
            Spacer(minLength: Spacing.s)
            ServersButton(ideaID: idea.id)
            if library.isLocked(idea) {
                Image(systemName: "lock")
                    .foregroundStyle(.secondary)
                    .help("It can't send, post or push anything until you say yes")
                    .accessibilityLabel("Can't send anything until you say yes")
            }
            if idea.agent == .claude, library.usesRemoteControl(idea) || session.runningRemoteControl == true {
                RemoteControlButton(idea: idea, session: session)
            }
            if idea.pinnedAt != nil {
                Button("Unpin", systemImage: "pin.fill") { library.togglePin(idea) }
                    .foregroundStyle(Color.accentColor)
                    .help("Unpin")
            }
            if showsActions {
                if library.suggestsFreshStart(idea) {
                    Button("Fresh Start") { library.startFresh(idea) }
                        .labelStyle(.titleOnly)
                        .font(TextStyle.detail.font)
                        .fixedSize()
                        .help(
                            "Claude has shortened this conversation \(session.compactions) times, and forgets details each time. This saves a handover note and carries on in a new conversation."
                        )
                        .transition(.opacity)
                }
                Menu {
                    SessionActions(idea: idea)
                } label: {
                    Label("More", systemImage: "ellipsis")
                }
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Pin, Remote Control, show in Finder, or close")
                .transition(.opacity)
                Button(
                    isExpanded ? "Collapse" : "Expand",
                    systemImage: isExpanded
                        ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
                ) {
                    toggleExpanded()
                }
                .help(isExpanded ? "Back to every session (⌘↩)" : "Fill the window with this session (⌘↩)")
                .transition(.opacity)
            }
        }
        .animation(Motion.select, value: showsActions)
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .menuStyle(.button)
        .padding(.leading, Spacing.m)
        .padding(.trailing, Spacing.m)
        .frame(height: Metrics.tileHeaderHeight)
        .contentShape(.rect)
        .onTapGesture(count: 2) { toggleExpanded() }
        .contextMenu { SessionActions(idea: idea) }
    }

    private func toggleExpanded() {
        if isExpanded { library.layout = .grid } else { library.focus(idea) }
    }

    /// What you couldn't tell otherwise: the project when several are in view, and any agent but Claude.
    /// It gives way first when the tile is narrow: the sidebar says it too.
    private var context: String? {
        var parts: [String] = []
        if showsProject, let project = library.project(containing: idea.id), project.kind != .quick {
            parts.append(project.name)
        }
        if idea.agent != .claude { parts.append(idea.agent.displayName) }
        if let caller = idea.helperOf.flatMap(library.idea) { parts.append(String(localized: "Helper for “\(caller.title)”")) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// What a session is doing, in words, beside its name: orange when it needs you, red when it failed.
private struct SessionNote: View {
    let session: IdeaSession
    let handingOver: Bool

    var body: some View {
        if let words = handingOver && session.status == .working ? String(localized: "Writing a handover note") : session.note {
            Text(words)
                .font(TextStyle.detail.font)
                .foregroundStyle(color)
                .lineLimit(1)
                .help(words)
        }
    }

    private var color: Color {
        switch session.status {
        case .needsYou, .failed: session.status.display.color
        case .working, .done, .idle: .secondary
        }
    }
}

/// What you can do with a session, wherever it's shown: a tile's menu, and a right-click on it or its row.
struct SessionActions: View {
    @Environment(Library.self) private var library
    let idea: Idea

    var body: some View {
        Button(idea.pinnedAt == nil ? "Pin" : "Unpin") { library.togglePin(idea) }
        if idea.agent == .claude {
            Button(library.usesRemoteControl(idea) ? "Turn Off Remote Control" : "Turn On Remote Control") {
                library.toggleRemoteControl(idea)
            }
        }
        let destinations = library.destinations(for: idea)
        if !destinations.isEmpty {
            Menu("Move to") {
                ForEach(destinations) { project in
                    Button(project.name) { library.move(idea, to: project) }
                }
            }
        }
        // Only a copy has an original to keep it over (D42).
        if library.project(containing: idea.id)?.kind != .quick, !idea.isInPlace {
            Button("Keep This One") { library.keep(idea) }
        }
        if let session = library.sessions[idea.id], session.turn.question != nil {
            Button("No Answer Needed") { session.dismissQuestion() }
        }
        if library.canStartFresh(idea) {
            Button("Fresh Start") { library.startFresh(idea) }
        }
        if let session = library.sessions[idea.id], session.canSleep {
            Button("Put to Sleep") { library.putToSleep(idea.id) }
        }
        Button("Show in Finder") { NSWorkspace.shared.selectFile(idea.copyPath, inFileViewerRootedAtPath: "") }
        Divider()
        Button("Close Session") { library.close(idea) }
    }
}

/// Claude's Remote Control for one session: on, it opens from the Claude app on your phone. It's lit in
/// the accent only while Claude really has it on. On its way on or off, the new state's symbol pulses (D34).
private struct RemoteControlButton: View {
    @Environment(Library.self) private var library
    let idea: Idea
    let session: IdeaSession

    var body: some View {
        let wanted = library.usesRemoteControl(idea)
        // What Claude is doing now. A session that isn't running shows what it will start with.
        let isOn = session.runningRemoteControl ?? wanted
        let isChanging = isOn != wanted
        let isLit = isOn && !isChanging
        Button {
            library.toggleRemoteControl(idea)
        } label: {
            Label(
                wanted ? "Turn Off Remote Control" : "Turn On Remote Control",
                systemImage: wanted ? "iphone.radiowaves.left.and.right" : "iphone.slash"
            )
            .pulse(isChanging)
        }
        .foregroundStyle(isLit ? Color.accentColor : Color.secondary)
        .background {
            if isLit {
                Capsule()
                    .fill(Color.accentColor.quaternary)
                    .padding(.horizontal, -Spacing.xs)
                    .padding(.vertical, -Spacing.xxs)
            }
        }
        .animation(Motion.select, value: isLit)
        .help(help(wanted: wanted, isChanging: isChanging))
    }

    private func help(wanted: Bool, isChanging: Bool) -> String {
        let isWaiting = library.remoteControlWaiting.contains(idea.id)
        return switch (wanted, isChanging, isWaiting) {
        case (true, false, _):
            String(
                localized:
                    "Remote Control is on: open this session in the Claude app on your phone. Click to turn it off.")
        case (false, false, _):
            String(localized: "Remote Control is off. Click to open this session from your phone.")
        case (true, true, true):
            String(localized: "Remote Control turns on when Claude finishes and nothing you've typed is waiting.")
        case (false, true, true):
            String(localized: "Remote Control turns off when Claude finishes and nothing you've typed is waiting.")
        case (true, true, false):
            String(localized: "Remote Control is turning on.")
        case (false, true, false):
            String(localized: "Remote Control is turning off.")
        }
    }
}

extension NSColor {
    /// Whether text on this colour should be light.
    var isDark: Bool {
        guard let rgb = usingColorSpace(.sRGB) else { return true }
        return 0.2126 * rgb.redComponent + 0.7152 * rgb.greenComponent + 0.0722 * rgb.blueComponent < 0.5
    }
}
