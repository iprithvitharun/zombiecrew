import AppKit
import HarmonicCore
import HarmonicDesign
import ResultKit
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

/// One session: who's working on what and what it has made so far, over the live terminal.
private struct SessionTile: View {
    @Environment(Library.self) private var library
    let idea: Idea
    let session: IdeaSession
    let showsProject: Bool

    @State private var isHovering = false

    var body: some View {
        // While a new session is being typed, it's the one with the accent border.
        let isSelected = library.selectedIdea?.id == idea.id && library.draft == nil
        let background = session.terminal.backgroundColor
        // One surface (D36): the header sits on the terminal's own colour, in its light or dark.
        VStack(spacing: 0) {
            TileHeader(
                idea: idea, session: session, showsProject: showsProject, showsActions: isHovering || isSelected
            )
            .environment(\.colorScheme, background.isDark ? .dark : .light)
            SessionTerminal(idea: idea, session: session, takesFocus: isSelected)
        }
        .background(Color(nsColor: background))
        .clipShape(Shapes.card)
        .onHover { isHovering = $0 }
        // The edge says what the session is doing (D35). Each tile's light starts somewhere else on its lap.
        .overlay { TileEdge(session.status.display, isSelected: isSelected, seed: Double(idea.id.uuid.0) / 256) }
    }
}

/// Status, title and agent, then the result once there is one, with Pin, Focus and the idea's actions
/// at the end. The actions show on hover and on the selected tile; Remote Control that's on and a pin
/// always show, since they say something about the session (D36). Right-click has the same actions
/// whenever they're hidden. Double-click to focus.
private struct TileHeader: View {
    @Environment(Library.self) private var library
    let idea: Idea
    let session: IdeaSession
    let showsProject: Bool
    let showsActions: Bool

    var body: some View {
        HStack(spacing: Spacing.s) {
            StatusDot(session.status.display, pulses: false)
            // The title keeps its room first; the result chip shrinks to its icon before the title truncates.
            Text(idea.title).textStyle(.bodyStrong).lineLimit(1).layoutPriority(1)
            Text(subtitle).textStyle(.detail).lineLimit(1).layoutPriority(-1)
            Spacer(minLength: Spacing.s)
            if let result = session.result { ResultLink(idea: idea, result: result) }
            if idea.agent == .claude, showsActions || remoteControlIsOn {
                RemoteControlButton(idea: idea, session: session).transition(.opacity)
            }
            if showsActions || idea.pinnedAt != nil {
                Button(
                    idea.pinnedAt == nil ? "Pin" : "Unpin", systemImage: idea.pinnedAt == nil ? "pin" : "pin.fill"
                ) {
                    library.togglePin(idea)
                }
                .foregroundStyle(idea.pinnedAt == nil ? Color.secondary : Color.accentColor)
                .help(idea.pinnedAt == nil ? "Pin to watch it with your other pinned sessions" : "Unpin")
                .transition(.opacity)
            }
            if showsActions {
                Button("Focus", systemImage: "arrow.up.left.and.arrow.down.right") { library.focus(idea) }
                    .help("Focus on this idea (⌘↩)")
                    .transition(.opacity)
                Menu {
                    IdeaActions(idea: idea)
                } label: {
                    Label("More", systemImage: "ellipsis")
                }
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Pin, keep, show in Finder, or close")
                .transition(.opacity)
            }
        }
        .animation(Motion.select, value: showsActions)
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .menuStyle(.button)
        .padding(.leading, Spacing.m)
        .padding(.trailing, Spacing.s)
        .frame(height: Metrics.tileHeaderHeight)
        .contentShape(.rect)
        .onTapGesture(count: 2) { library.focus(idea) }
        .contextMenu { IdeaActions(idea: idea) }
        .help(idea.task)
    }

    /// On, or on its way on: worth seeing without hovering.
    private var remoteControlIsOn: Bool {
        library.usesRemoteControl(idea) || session.runningRemoteControl == true
    }

    private var subtitle: String {
        // "Making a copy…" only when it is: a session in place, or one waiting on Claude's trust question, says "Starting…".
        if session.isPreparing { return session.detail ?? String(localized: "Starting…") }
        guard showsProject, let project = library.project(containing: idea.id), project.kind != .quick else {
            return idea.agent.displayName
        }
        return "\(project.name) · \(idea.agent.displayName)"
    }
}

/// The tile's result as a chip in its header (D36): what it is and its name, or only what it is when
/// the tile is narrow, so the title keeps its room. Clicking it opens the result beside the terminal.
private struct ResultLink: View {
    @Environment(Library.self) private var library
    let idea: Idea
    let result: ResultTarget

    var body: some View {
        Button {
            library.openResult(of: idea)
        } label: {
            ViewThatFits(in: .horizontal) {
                chip(showsLabel: true)
                chip(showsLabel: false)
            }
        }
        .buttonStyle(.plain)
        .help("\(result.openVerb) \(result.label) beside the terminal")
        .accessibilityLabel(Text("\(result.openVerb) \(result.label)"))
    }

    private func chip(showsLabel: Bool) -> some View {
        ResultLabel(result: result, showsName: showsLabel)
        .foregroundStyle(.secondary)
        .padding(.horizontal, Spacing.s)
        .frame(height: Metrics.resultChipHeight)
        .background(Capsule().fill(.primary.opacity(0.06)))
        .contentShape(Capsule())
    }
}

/// What a result is and its name: ▶ and the name for a video, which plays when you open it.
struct ResultLabel: View {
    let result: ResultTarget
    var showsName = true

    var body: some View {
        HStack(spacing: Spacing.xs) {
            Image(systemName: result.kind.symbol)
            if showsName {
                Text(result.label).textStyle(.mono).lineLimit(1).truncationMode(.middle)
                    // Its own width up to the cap, not the cap itself.
                    .frame(maxWidth: Metrics.resultChipLabelMaxWidth, alignment: .leading)
                    .fixedSize()
            }
        }
    }
}

extension ResultTarget {
    var openVerb: String { kind == .video ? String(localized: "Play") : String(localized: "Open") }
}

/// What you can do with an idea, wherever it's shown: tile menu, tab and tile right-click.
struct IdeaActions: View {
    @Environment(Library.self) private var library
    let idea: Idea

    var body: some View {
        Button(idea.pinnedAt == nil ? "Pin" : "Unpin") { library.togglePin(idea) }
        // Only a copy has an original to keep it over (D42).
        if library.project(containing: idea.id)?.kind != .quick, !idea.isInPlace {
            Button("Keep This One") { library.keep(idea) }
        }
        Button("Show in Finder") { NSWorkspace.shared.selectFile(idea.copyPath, inFileViewerRootedAtPath: "") }
        Divider()
        Button("Close Idea") { library.close(idea) }
    }
}

extension ResultKind {
    /// The SF Symbol for each kind of result, in tiles and lists.
    var symbol: String {
        switch self {
        case .web: "globe"
        case .video: "play.fill"
        case .model: "cube"
        case .preview: "doc.richtext"
        }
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
