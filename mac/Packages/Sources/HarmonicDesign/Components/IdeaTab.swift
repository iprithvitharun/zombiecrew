import SwiftUI

/// One idea in the tab strip: its status dot and title. Selected tabs get a fill and the strong
/// weight; a tab whose agent needs you gets an orange ring, so it's findable without colour alone.
public struct IdeaTab: View {
    private let title: String
    private let status: Status
    private let isSelected: Bool

    public init(_ title: String, status: Status, isSelected: Bool) {
        self.title = title
        self.status = status
        self.isSelected = isSelected
    }

    public var body: some View {
        HStack(spacing: Spacing.s) {
            StatusDot(status)
            Text(title)
                .textStyle(isSelected ? .bodyStrong : .body)
                .lineLimit(1)
        }
        .padding(.horizontal, Spacing.m)
        .frame(height: Metrics.ideaTabHeight)
        .frame(maxWidth: Metrics.ideaTabMaxWidth)
        .background { if isSelected { Capsule().fill(.primary.opacity(0.1)) } }
        .overlay {
            if status == .needsYou { Capsule().strokeBorder(Status.needsYou.color, lineWidth: Metrics.idleRing) }
        }
        .contentShape(Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

#Preview("Tabs") {
    HStack(spacing: Spacing.xxs) {
        IdeaTab("Punchier hero", status: .done, isSelected: true)
        IdeaTab("Pricing table", status: .needsYou, isSelected: false)
        IdeaTab("Dark theme", status: .working, isSelected: false)
    }
    .padding(Spacing.xs)
    .glassEffect(.regular, in: .capsule)
    .padding(Spacing.xl)
}
