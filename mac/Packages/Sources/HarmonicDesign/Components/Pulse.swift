import SwiftUI

extension View {
    /// Harmonic's only repeating animation: opacity 1 → 0.35 and back every 1.2 s. It marks the working
    /// dot and a Remote Control switch on its way (D10, D34). With Reduce Motion it holds still at 60%.
    public func pulse(_ isActive: Bool = true) -> some View {
        modifier(Pulse(isActive: isActive))
    }
}

private struct Pulse: ViewModifier {
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if !isActive {
            content
        } else if reduceMotion {
            content.opacity(Motion.reducedMotionDotOpacity)
        } else {
            content.phaseAnimator([1.0, Motion.pulseLow]) { view, opacity in
                view.opacity(opacity)
            } animation: { _ in
                .easeInOut(duration: Motion.pulsePeriod / 2)
            }
        }
    }
}
