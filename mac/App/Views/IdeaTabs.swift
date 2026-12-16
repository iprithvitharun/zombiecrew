import HarmonicCore
import HarmonicDesign
import SwiftUI

/// The ideas in scope, in the toolbar while one is in focus. ⌘1–9 picks one; right-click for its actions.
struct IdeaTabs: View {
    @Environment(Library.self) private var library
    let ideas: [Idea]

    var body: some View {
        let selected = library.selectedIdea?.id
        HStack(spacing: Spacing.xxs) {
            ForEach(ideas) { idea in
                Button {
                    library.select(idea)
                } label: {
                    IdeaTab(
                        idea.title, status: library.sessions[idea.id]?.status.display ?? .idle,
                        isSelected: idea.id == selected)
                }
                .buttonStyle(.plain)
                .help(idea.task)
                .contextMenu { IdeaActions(idea: idea) }
            }
        }
        .padding(Spacing.xs)
        .animation(Motion.select, value: selected)
        .animation(Motion.layout, value: ideas.map(\.id))
    }
}
