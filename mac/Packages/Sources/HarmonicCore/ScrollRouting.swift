import Foundation

/// Decides whether a scroll over the grid moves the page or the terminal under the pointer (D46).
/// Terminals cover the grid, so if each took the scroll, there'd be nowhere to scroll the page from.
/// Only the selected one does; ⌥ always scrolls the page. A scroll keeps going where it began, so the
/// page doesn't stop when the selected terminal slides under the pointer.
public struct ScrollRouting: Sendable {
    public enum Target: Sendable { case page, terminal }
    public enum Step: Sendable {
        /// Fingers touched the trackpad: a new scroll.
        case began
        /// The same scroll moving on, or its momentum.
        case continued
        /// A mouse wheel, whose clicks don't say which scroll they belong to.
        case wheel
    }

    /// Wheel clicks closer together than this are one scroll.
    public static let wheelPause: TimeInterval = 0.3

    private var current: Target?
    private var last: TimeInterval = -.infinity
    private var wasHoldingOption = false

    public init() {}

    /// `overSelected`: the pointer is over the selected session's terminal.
    public mutating func target(for step: Step, at time: TimeInterval, overSelected: Bool, option: Bool) -> Target {
        let isSameScroll =
            switch step {
            case .began: false
            case .continued: true
            case .wheel: time - last < Self.wheelPause && option == wasHoldingOption
            }
        last = time
        wasHoldingOption = option
        if isSameScroll, let current { return current }
        let target: Target = overSelected && !option ? .terminal : .page
        current = target
        return target
    }
}
