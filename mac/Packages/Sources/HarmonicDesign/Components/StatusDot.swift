import SwiftUI

/// An 8 pt dot showing an idea's status. Idle is a hollow ring; working pulses, and holds still
/// at 60% when Reduce Motion is on. VoiceOver reads the status word.
public struct StatusDot: View {
    private let status: Status
    private let size: CGFloat
    private let pulses: Bool

    /// `size` is 8 everywhere except the sidebar's per-idea dots (6). A tile's dot holds still,
    /// because the light round the tile's edge already shows it's working (D35).
    public init(_ status: Status, size: CGFloat = Metrics.statusDot, pulses: Bool = true) {
        self.status = status
        self.size = size
        self.pulses = pulses
    }

    public var body: some View {
        shape
            .frame(width: size, height: size)
            .accessibilityElement()
            .accessibilityLabel(Text(status.word))
    }

    @ViewBuilder private var shape: some View {
        switch status {
        case .idle:
            Circle().strokeBorder(status.color, lineWidth: Metrics.idleRing)
        case .working:
            Circle().fill(status.color).pulse(pulses)
        case .needsYou, .done, .failed:
            Circle().fill(status.color)
        }
    }
}

#Preview("Every status") {
    HStack(spacing: Spacing.l) {
        ForEach(Status.allCases) { status in
            HStack(spacing: Spacing.s) {
                StatusDot(status)
                Text(status.word).textStyle(.bodyStrong)
            }
        }
    }
    .padding(Spacing.xl)
}
