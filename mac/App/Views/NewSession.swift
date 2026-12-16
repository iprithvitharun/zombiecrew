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
                        .frame(height: Metrics.ideaTabHeight)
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

    var body: some View {
        // Sized exactly, as the grid sizes its tiles: left to size itself, the tile grew past the window.
        GeometryReader { proxy in
            if library.draft != nil {
                DraftTile(aloneIntro: intro).frame(width: proxy.size.width, height: proxy.size.height)
            }
        }
        .padding(Spacing.s)
        .onAppear { if library.draft == nil { library.newSession() } }
    }

    private var intro: String {
        project.kind == .quick
            ? String(
                localized:
                    "A session with no project, in its own empty folder. Pages, images or videos it makes show up as its result."
            )
            : String(
                localized:
                    "Each session gets its own copy of \(project.name) and its own agent. Try a few, keep the best.")
    }
}
