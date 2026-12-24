import AgentKit
import AppKit
import HarmonicCore
import HarmonicDesign
import SwiftUI

/// A new session's prompt line, drawn like the terminal it's about to become (D28). Type what you
/// want and press Return; Return on an empty line just opens the agent. Esc puts it away.
struct SessionComposer: View {
    @Environment(Library.self) private var library
    /// In an empty project the line is all there is, so Esc clears it instead of putting it away.
    var escapeClears = false
    /// One line of explanation above the prompt, drawn as a shell comment. Only an empty project's
    /// lone tile has one, to say what a session is before there's any.
    var intro: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        if let draft = library.draft {
            let colors = AgentTerminal.themeColors
            let ink = Color(nsColor: colors.foreground)
            VStack(alignment: .leading, spacing: Spacing.s) {
                if let intro {
                    (Text(verbatim: "# ") + Text(intro))
                        .textStyle(.mono)
                        .foregroundStyle(ink.opacity(0.45))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel(intro)
                }
                HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                    Text(verbatim: "›").textStyle(.mono).foregroundStyle(ink.opacity(0.6))
                    TextField(
                        "New session", text: text,
                        prompt: Text("What do you want to try?").foregroundStyle(ink.opacity(0.45)), axis: .vertical
                    )
                    .textFieldStyle(.plain)
                    .textStyle(.mono)
                    .foregroundStyle(ink)
                    .lineLimit(1...8)
                    .focused($isFocused)
                    .onSubmit { library.startDraft() }
                }
                Spacer(minLength: 0)
                hint(for: draft).foregroundStyle(ink.opacity(0.45))
            }
            .padding(Spacing.m)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Color(nsColor: colors.background))
            .onExitCommand {
                if escapeClears { library.draft?.text = "" } else { library.cancelDraft() }
            }
            // A click anywhere on the line's page puts the cursor in it, not only on the line itself.
            .contentShape(.rect)
            .onTapGesture { takeFocus() }
            .onAppear { takeFocus() }
            .onChange(of: draft.focusRequest) { takeFocus() }
        }
    }

    /// Takes the keyboard from whatever has it, usually the selected session's terminal. It waits a
    /// turn so the field is in the window, lets go first so a stale "focused" can't make it a no-op,
    /// and leaves the cursor after anything already typed.
    private func takeFocus() {
        isFocused = false
        Task { @MainActor in
            await Task.yield()
            isFocused = true
            // AppKit selects a field's text when it takes focus; a key then would wipe a half-typed line.
            await Task.yield()
            for window in NSApp.windows {
                if let editor = window.firstResponder as? NSTextView, editor.isFieldEditor {
                    editor.moveToEndOfDocument(nil)
                }
            }
        }
    }

    private var text: Binding<String> {
        Binding(get: { library.draft?.text ?? "" }, set: { library.draft?.text = $0 })
    }

    /// What Return will do, which changes once there's text.
    private func hint(for draft: SessionDraft) -> some View {
        let agent = (draft.agent ?? library.newIdeaAgent).displayName
        let isEmpty = draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return HStack(spacing: Spacing.xs) {
            KeyCap("↩")
            Text(isEmpty ? "opens \(agent)" : "starts it")
            if !(escapeClears && isEmpty) {
                KeyCap("esc").padding(.leading, Spacing.s)
                Text(escapeClears ? "clears" : "cancels")
            }
        }
        .textStyle(.mono)
    }
}

/// Where the draft will run, and which agent runs it. The project is guessed as you type (D28);
/// click the chip only when the guess is wrong.
struct DraftControls: View {
    @Environment(Library.self) private var library

    var body: some View {
        if let draft = library.draft {
            let destination = library.destination(of: draft)
            let chosen = draft.agent ?? library.newIdeaAgent
            HStack(spacing: Spacing.s) {
                Menu {
                    ForEach(library.openProjects) { project in
                        Button(project.name) { library.draft?.pick = .project(project.id) }
                    }
                    if !library.openProjects.isEmpty { Divider() }
                    Button("No Project") { library.draft?.pick = .none }
                    if destination != nil {
                        Divider()
                        Toggle("Work in a Copy", isOn: inCopy)
                    }
                    if draft.pick != .guess {
                        Divider()
                        Button("Guess From What I Type") { library.draft?.pick = .guess }
                    }
                } label: {
                    HStack(spacing: Spacing.xs) {
                        if let destination {
                            ProjectGlyph(destination.glyph, hue: destination.tint, size: 14)
                        } else {
                            Image(systemName: "tray").foregroundStyle(.secondary)
                        }
                        Text(destination?.name ?? String(localized: "No project")).textStyle(.detail)
                    }
                }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .fixedSize()
                .help("Where it runs: a project you name as you type, else the one in view. Click to choose another.")

                // Where the agent will work (D42), said only when it isn't the project's own folder.
                if let place = place(destination: destination, agent: chosen, inCopy: draft.inCopy) {
                    Text(place.label)
                        .textStyle(.detail)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .help(place.help)
                }

                Spacer(minLength: Spacing.s)

                ForEach(Array(library.startableAgents.enumerated()), id: \.element) { index, kind in
                    let key = Character("\(index + 1)")
                    Button {
                        library.draft?.agent = kind
                    } label: {
                        HStack(spacing: Spacing.xs) {
                            Text(kind.displayName).textStyle(kind == chosen ? .bodyStrong : .body)
                            KeyCap("⌃\(key)")
                        }
                        .padding(.leading, Spacing.s)
                        .padding(.trailing, Spacing.xs)
                        .frame(height: Metrics.chipHeight)
                        .background { if kind == chosen { Capsule().fill(.primary.opacity(0.1)) } }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(KeyEquivalent(key), modifiers: .control)
                    .help("Use \(kind.displayName) for this session")
                }
            }
            .animation(Motion.select, value: chosen)
            .padding(.leading, Spacing.m)
            .padding(.trailing, Spacing.s)
            .frame(height: Metrics.tileHeaderHeight)
        }
    }
}

extension DraftControls {
    fileprivate struct Place {
        let label: String
        let help: String
    }

    fileprivate var inCopy: Binding<Bool> {
        Binding(get: { library.draft?.inCopy ?? false }, set: { library.draft?.inCopy = $0 })
    }

    fileprivate func place(destination: Project?, agent: AgentKind, inCopy: Bool) -> Place? {
        if inCopy, destination != nil {
            return Place(
                label: String(localized: "in a copy"),
                help: String(localized: "It works in its own copy, so the project's folder stays as it is."))
        }
        if library.usesCopy(in: destination, agent: agent) {
            if let destination, let occupant = library.occupant(of: destination), agent != .deepseek {
                return Place(
                    label: String(localized: "in a copy"),
                    help: String(
                        localized:
                            "“\(occupant.title)” is working in \(destination.name)'s folder, so this one gets its own copy."
                    ))
            }
            return Place(
                label: String(localized: "in its own folder"),
                help: String(localized: "DeepSeek sessions work in a folder of their own."))
        }
        guard destination == nil else { return nil }
        return Place(
            label: String(localized: "in ~/\(AppPaths.workspace.lastPathComponent)"),
            help: String(localized: "With no project, the agent works in ~/\(AppPaths.workspace.lastPathComponent), alongside your other sessions with no project, like a new terminal tab."))
    }
}

/// The draft as the grid's last tile, shaped like the session it becomes.
struct DraftTile: View {
    @Environment(Library.self) private var library
    /// Set when it's an empty project's only tile: there's nothing to cancel back to, so it has no
    /// ×, Esc only clears the line, and it takes a quiet border instead of the selection accent.
    var aloneIntro: String?

    private var background: NSColor { AgentTerminal.themeColors.background }

    var body: some View {
        let isAlone = aloneIntro != nil
        VStack(spacing: 0) {
            HStack(spacing: Spacing.s) {
                StatusDot(.idle)
                Text(IdeaNamer.blankTitle).textStyle(.bodyStrong).lineLimit(1)
                Spacer(minLength: Spacing.s)
                if !isAlone {
                    Button("Cancel", systemImage: "xmark") { library.cancelDraft() }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Cancel (Esc)")
                }
            }
            .padding(.leading, Spacing.m)
            .padding(.trailing, Spacing.s)
            .frame(height: Metrics.tileHeaderHeight)
            .contentShape(.rect)
            .onTapGesture { library.draft?.focusRequest += 1 }
            SessionComposer(escapeClears: isAlone, intro: aloneIntro)
            DraftControls()
        }
        // One surface, like a session's tile (D36).
        .environment(\.colorScheme, background.isDark ? .dark : .light)
        .background(Color(nsColor: background))
        .clipShape(Shapes.card)
        .overlay {
            Shapes.card.strokeBorder(
                isAlone ? Color(nsColor: .separatorColor) : Color.accentColor, lineWidth: isAlone ? 1 : 2)
        }
    }
}

/// A project with no sessions yet looks like any project: the grid, with the new session as its
/// only tile, its line ready to type in (D28). It's drawn where one session's tile would be.
struct EmptyProjectView: View {
    @Environment(Library.self) private var library
    let project: Project
    private static let shownEarlier = 5

    var body: some View {
        // Sized exactly, as the grid sizes its tiles: left to size itself, the tile grew past the window.
        VStack(spacing: Spacing.s) {
            GeometryReader { proxy in
                if library.draft != nil {
                    DraftTile(aloneIntro: intro).frame(width: proxy.size.width, height: proxy.size.height)
                }
            }
            let earlier = Array(library.closedSessions(of: project).prefix(Self.shownEarlier))
            if !earlier.isEmpty { EarlierSessions(sessions: earlier) }
        }
        .padding(Spacing.s)
        .onAppear { if library.draft == nil { library.newSession() } }
    }

    private var intro: String {
        project.kind == .quick
            ? String(
                localized:
                    "A session with no project works in ~/\(AppPaths.workspace.lastPathComponent), like a new terminal tab."
            )
            : String(
                localized:
                    "A session works in \(project.name) itself. Start another while it's open and that one gets its own copy, to try ideas side by side."
            )
    }
}

/// What you did in a project before, to carry on with (D55): its last closed sessions.
private struct EarlierSessions: View {
    @Environment(Library.self) private var library
    let sessions: [ClosedIdea]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Pick up where you left off")
                .textStyle(.label)
                .padding(.horizontal, Spacing.s)
                .padding(.bottom, Spacing.xs)
            ForEach(sessions) { EarlierSession(closed: $0) }
        }
        .padding(Spacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct EarlierSession: View {
    @Environment(Library.self) private var library
    @State private var isHovering = false
    let closed: ClosedIdea

    var body: some View {
        Button { library.reopen(closed) } label: {
            HStack(spacing: Spacing.s) {
                Image(systemName: "arrow.uturn.backward").foregroundStyle(.secondary)
                Text(closed.idea.title).textStyle(.body).lineLimit(1)
                Spacer(minLength: Spacing.s)
                Text(closed.closedAt.ago).textStyle(.detail)
            }
            .padding(.horizontal, Spacing.s)
            .padding(.vertical, Spacing.xs)
            .background { if isHovering { Shapes.small.fill(.primary.opacity(0.06)) } }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help("Reopen “\(closed.idea.title)” with its conversation")
    }
}
