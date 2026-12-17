import CoreGraphics
import SwiftUI

/// The 4-point spacing scale. See docs/native/design-system.md › Space.
public enum Spacing {
    /// 2. Between idea tabs inside the strip.
    public static let xxs: CGFloat = 2
    /// 4. Icon to text in tight rows, strip inner padding.
    public static let xs: CGFloat = 4
    /// 8. Default gap, glass inset from the window edge.
    public static let s: CGFloat = 8
    /// 12. Padding inside rows and cards.
    public static let m: CGFloat = 12
    /// 16. Between cards, section padding.
    public static let l: CGFloat = 16
    /// 24. Between sections, sheet padding.
    public static let xl: CGFloat = 24
    /// 32. Sheet top padding, empty-state spacing.
    public static let xxl: CGFloat = 32

    /// Every step, smallest first, for the Gallery and tests.
    public static let scale: [(name: String, value: CGFloat)] = [
        ("xxs", xxs), ("xs", xs), ("s", s), ("m", m), ("l", l), ("xl", xl), ("xxl", xxl),
    ]
}

/// Corner radii. Controls are capsules and window-nested containers use `ConcentricRectangle`,
/// so only two fixed radii exist. Corners are always continuous. See design-system.md › Shape.
public enum Radius {
    /// 6. Keycaps and chips.
    public static let small: CGFloat = 6
    /// 16. Content cards and previews.
    public static let card: CGFloat = 16
}

/// Shapes with the radii above, always with continuous (squircle) corners.
public enum Shapes {
    public static let card = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
    public static let small = RoundedRectangle(cornerRadius: Radius.small, style: .continuous)
}

/// Fixed sizes of Harmonic's parts. See design-system.md › Space › Fixed metrics.
public enum Metrics {
    public static let sidebarWidth: (ideal: CGFloat, min: CGFloat, max: CGFloat) = (236, 200, 320)
    /// Focus: the terminal gets the larger share; the result pane can be dragged wider or hidden.
    public static let focusTerminalWidth: (ideal: CGFloat, min: CGFloat) = (720, 420)
    public static let focusResultWidth: (ideal: CGFloat, min: CGFloat) = (480, 320)
    /// A grid tile never gets shorter than this; past it, the grid scrolls. It leaves the terminal
    /// about 20 lines: an agent's own input box and status line take about 8, and a terminal much
    /// shorter than its live area can't redraw cleanly (17 Dec: at 240, eight tiles got 11 lines).
    public static let tileMinHeight: CGFloat = 380
    /// Narrower than this and an agent's terminal gets too few columns; the grid drops a column instead.
    public static let tileMinWidth: CGFloat = 320
    /// A tile's header and result line.
    public static let tileHeaderHeight: CGFloat = 36
    public static let windowDefault = CGSize(width: 1280, height: 800)
    public static let windowMinimum = CGSize(width: 960, height: 600)
    /// The status dot's diameter.
    public static let statusDot: CGFloat = 8
    /// The idle status ring's stroke.
    public static let idleRing: CGFloat = 1.5
    /// A tile's edge (D35): a hairline at rest, and twice that when it's selected or needs you.
    public static let tileEdge: CGFloat = 1
    public static let tileEdgeStrong: CGFloat = 2
    /// The working light's diameter. Only the part over the tile's edge shows.
    public static let beamLength: CGFloat = 160
    /// How far the working light's soft halo spreads either side of the edge.
    public static let beamHalo: CGFloat = 4
    /// How far the orange glow round a tile that needs you spreads. The grid's gap is 8 pt.
    public static let needsYouGlow: CGFloat = 6
    /// A keycap's minimum side.
    public static let keyCap: CGFloat = 18
    /// How far the result's status bar sits from the result's bottom edge.
    public static let accessoryInset: CGFloat = 12
    public static let ideaTabHeight: CGFloat = 28
    /// The result chip in a tile's header (D36), and the most of its name it shows before eliding.
    public static let resultChipHeight: CGFloat = 22
    public static let resultChipLabelMaxWidth: CGFloat = 180
    /// Long idea titles truncate rather than push other tabs away.
    public static let ideaTabMaxWidth: CGFloat = 200
    /// The new-idea field and onboarding column.
    public static let promptWidth: CGFloat = 560
    /// The Go To palette (D28): its width, and how tall its list grows before scrolling.
    public static let paletteWidth: CGFloat = 520
    public static let paletteListMaxHeight: CGFloat = 360
}

/// How the session grids tile (D24). Up to four sessions stand side by side as tall columns; more
/// split into even rows (eight are four over four). A narrow window drops columns instead of
/// squeezing terminals below a usable width.
public enum Tiling {
    public static let maxColumns = 4

    public static func columns(for count: Int, width: CGFloat, gap: CGFloat = Spacing.s) -> Int {
        let fits = Int((width + gap) / (Metrics.tileMinWidth + gap))
        let limit = max(1, min(maxColumns, fits))
        let rows = max(1, (count + limit - 1) / limit)
        return max(1, (count + rows - 1) / rows)
    }
}
