import HarmonicCore
import HarmonicDesign
import SwiftUI

/// ⌘K: type a few letters of a session or project and press Return to go there (D28), or of a
/// closed session to reopen it with its conversation (D39). With nothing typed it lists sessions
/// that need you first, then the newest, then projects, then the sessions closed most recently.
struct GoToPalette: View {
    @Environment(Library.self) private var library
    @State private var query = ""
    @State private var highlighted = 0
    @FocusState private var isFocused: Bool

    private enum Item: Identifiable {
        case session(Idea, Project)
        case project(Project)
        case closed(ClosedIdea, Project)

        var id: UUID {
            switch self {
            case .session(let idea, _): idea.id
            case .project(let project): project.id
            case .closed(let closed, _): closed.id
            }
        }

        /// Open sessions, then projects, then closed sessions, when they match equally well.
        var rank: Int {
            switch self {
            case .session: 0
            case .project: 1
            case .closed: 2
            }
        }
    }

    var body: some View {
        let items = matches
        VStack(spacing: 0) {
            TextField("Go to a session or project, or reopen one", text: $query)
                .textFieldStyle(.plain)
                .textStyle(.heading)
                .focused($isFocused)
                .padding(Spacing.m)
                .onSubmit { if items.indices.contains(highlighted) { go(items[highlighted]) } }
                .onKeyPress(.downArrow) {
                    highlighted = min(highlighted + 1, max(items.count - 1, 0))
                    return .handled
                }
                .onKeyPress(.upArrow) {
                    highlighted = max(highlighted - 1, 0)
                    return .handled
                }
            if !items.isEmpty {
                Divider()
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: Spacing.xxs) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                row(item, isHighlighted: index == highlighted)
                                    .id(item.id)
                                    .onTapGesture { go(item) }
                            }
                        }
                        .padding(Spacing.xs)
                    }
                    .frame(maxHeight: Metrics.paletteListMaxHeight)
                    .fixedSize(horizontal: false, vertical: true)
                    .onChange(of: highlighted) {
                        if items.indices.contains(highlighted) { proxy.scrollTo(items[highlighted].id) }
                    }
                }
            }
        }
        .frame(width: Metrics.paletteWidth)
        // Tinted with the window colour: over busy terminals, clear glass let their text show through.
        .glassEffect(.regular.tint(Color(nsColor: .windowBackgroundColor).opacity(0.75)), in: Shapes.card)
        .onAppear { isFocused = true }
        .onChange(of: query) { highlighted = 0 }
        .onExitCommand { library.isShowingGoTo = false }
    }

    private func row(_ item: Item, isHighlighted: Bool) -> some View {
        HStack(spacing: Spacing.s) {
            switch item {
            case .session(let idea, let project):
                StatusDot(library.sessions[idea.id]?.status.display ?? .idle)
                    .frame(width: 16)
                Text(idea.title).textStyle(.body).lineLimit(1)
                Text(project.kind == .quick ? idea.agent.displayName : "\(project.name) · \(idea.agent.displayName)")
                    .textStyle(.detail)
                    .lineLimit(1)
            case .project(let project):
                ProjectGlyph(project.glyph, hue: project.tint)
                Text(project.name).textStyle(.body).lineLimit(1)
                Text("Project").textStyle(.detail)
            case .closed(let closed, let project):
                Image(systemName: "arrow.uturn.backward")
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                Text(closed.idea.title).textStyle(.body).lineLimit(1)
                Text(
                    project.kind == .quick
                        ? "Closed \(closed.closedAt.formatted(.relative(presentation: .named)))"
                        : "\(project.name) · closed \(closed.closedAt.formatted(.relative(presentation: .named)))"
                )
                .textStyle(.detail)
                .lineLimit(1)
            }
            Spacer(minLength: Spacing.s)
        }
        .padding(.horizontal, Spacing.s)
        .frame(height: Metrics.ideaTabHeight)
        .background { if isHighlighted { Shapes.small.fill(.primary.opacity(0.1)) } }
        .contentShape(.rect)
    }

    /// Sessions, then projects. Typed letters match the start of a word first, then anywhere,
    /// then in order with gaps ("mpl" finds meal-planner).
    private var matches: [Item] {
        let sessions = library.projects.flatMap { project in project.ideas.map { Item.session($0, project) } }
        let projects = library.openProjects.map(Item.project)
        let closed = library.reopenable.compactMap { closed in
            library.projects.first { $0.id == closed.projectID }.map { Item.closed(closed, $0) }
        }
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !needle.isEmpty else {
            let waiting = Set(library.waitingIdeas.map(\.id))
            let ordered = sessions.sorted { lhs, rhs in
                guard case .session(let a, _) = lhs, case .session(let b, _) = rhs else { return false }
                if waiting.contains(a.id) != waiting.contains(b.id) { return waiting.contains(a.id) }
                return a.createdAt > b.createdAt
            }
            return ordered + projects + closed.prefix(5)
        }
        return (sessions + projects + closed)
            .compactMap { item in score(item, for: needle).map { (item, $0) } }
            .sorted { ($0.1, $0.0.rank) < ($1.1, $1.0.rank) }
            .map(\.0)
    }

    private func score(_ item: Item, for needle: String) -> Int? {
        let (name, context): (String, String) =
            switch item {
            case .session(let idea, let project): (idea.title.lowercased(), "\(project.name) \(idea.task)".lowercased())
            case .project(let project): (project.name.lowercased(), "")
            case .closed(let closed, let project):
                (closed.idea.title.lowercased(), "\(project.name) \(closed.idea.task)".lowercased())
            }
        let words = name.split { !($0.isLetter || $0.isNumber) }
        if words.contains(where: { $0.hasPrefix(needle) }) { return 0 }
        if name.contains(needle) { return 1 }
        if context.contains(needle) { return 2 }
        var rest = Substring(needle)
        for character in name where character == rest.first { rest = rest.dropFirst() }
        return rest.isEmpty ? 3 : nil
    }

    private func go(_ item: Item) {
        library.isShowingGoTo = false
        switch item {
        case .session(let idea, _): library.go(to: idea)
        case .project(let project): library.scope = .project(project.id)
        case .closed(let closed, _): library.reopen(closed)
        }
    }
}
