import HarmonicCore
import HarmonicDesign
import ResultKit
import SwiftUI

/// Ideas side by side, judged by what they made. "Keep this one" ends the comparison.
struct CompareView: View {
    @Environment(Library.self) private var library
    let project: Project

    var body: some View {
        HStack(spacing: Spacing.l) {
            ForEach(ideas) { idea in
                if let session = library.sessions[idea.id] {
                    CompareCard(idea: idea, session: session)
                }
            }
        }
        .padding(Spacing.l)
        .background { Backdrop(tint: project.tint.color) }
    }

    /// Up to four ideas, newest first, the ones with a result before the ones without.
    private var ideas: [Idea] {
        let newest = project.ideas.reversed()
        let hasResult = { (idea: Idea) in library.sessions[idea.id]?.result != nil }
        return Array((newest.filter(hasResult) + newest.filter { !hasResult($0) }).prefix(4))
    }
}

private struct CompareCard: View {
    @Environment(Library.self) private var library
    let idea: Idea
    let session: IdeaSession

    var body: some View {
        VStack(spacing: 0) {
            Button {
                library.focus(idea)
            } label: {
                HStack(spacing: Spacing.s) {
                    StatusDot(session.status.display)
                    Text(idea.title).textStyle(.bodyStrong).lineLimit(1)
                    Spacer(minLength: Spacing.s)
                    Text(idea.agent.displayName).textStyle(.detail)
                }
                .padding(.horizontal, Spacing.m)
                .frame(height: 40)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Open this idea")

            Group {
                if let result = session.result {
                    ResultView(result, revision: session.revision)
                } else {
                    ContentUnavailableView {
                        Label(session.status.display.word, systemImage: "sparkles.rectangle.stack")
                    } description: {
                        Text("No result yet")
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .textBackgroundColor))

            if session.result != nil, !idea.isInPlace {
                Button("Keep this one") { library.keep(idea) }
                    .buttonStyle(.glass)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity)
                    .padding(Spacing.m)
            }
        }
        .background(Color(nsColor: .controlBackgroundColor), in: Shapes.card)
        .clipShape(Shapes.card)
        .overlay { Shapes.card.strokeBorder(Color(nsColor: .separatorColor)) }
        .shadow(color: .black.opacity(0.08), radius: 12, y: 4)
    }
}
