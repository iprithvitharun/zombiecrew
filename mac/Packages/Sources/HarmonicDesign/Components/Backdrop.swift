import AppKit
import SwiftUI

/// The calm surface behind empty screens: the window colour, washed with a project's hue from two
/// corners, and a faint dot grid. Static, because nothing but status moves (D10).
public struct Backdrop: View {
    private let tint: Color
    @Environment(\.colorScheme) private var colorScheme

    public init(tint: Color) {
        self.tint = tint
    }

    public var body: some View {
        let base = Color(nsColor: .windowBackgroundColor)
        let strength = colorScheme == .dark ? 0.22 : 0.1
        MeshGradient(
            width: 3, height: 3,
            points: [[0, 0], [0.5, 0], [1, 0], [0, 0.5], [0.6, 0.45], [1, 0.5], [0, 1], [0.5, 1], [1, 1]],
            colors: [
                base.mix(with: tint, by: strength), base, base,
                base, base, base.mix(with: tint, by: strength * 0.4),
                base, base.mix(with: tint, by: strength * 0.5), base.mix(with: tint, by: strength * 0.8),
            ]
        )
        .overlay { DotGrid().foregroundStyle(.primary.opacity(colorScheme == .dark ? 0.07 : 0.06)) }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// Dots every 24 pt, like graph paper for ideas.
private struct DotGrid: View {
    var body: some View {
        Canvas { context, size in
            let step = Spacing.xl
            var dots = Path()
            for x in stride(from: step / 2, to: size.width, by: step) {
                for y in stride(from: step / 2, to: size.height, by: step) {
                    dots.addEllipse(in: CGRect(x: x - 0.75, y: y - 0.75, width: 1.5, height: 1.5))
                }
            }
            context.fill(dots, with: .foreground)
        }
    }
}

#Preview("Backdrop") {
    Backdrop(tint: .indigo)
        .overlay { Text("What do you want to try?").textStyle(.display) }
        .frame(width: 720, height: 420)
}
