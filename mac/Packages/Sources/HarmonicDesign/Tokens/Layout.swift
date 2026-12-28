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
    /// The panel beside the front desk (D62).
    public static let inspectorWidth: (ideal: CGFloat, min: CGFloat, max: CGFloat) = (300, 260, 420)
    /// A grid tile never gets shorter than this; past it, the grid scrolls. It leaves the terminal
    /// about 20 lines: an agent's own input box and status line take about 8, and a terminal much
    /// shorter than its live area can't redraw cleanly (17 Dec: at 240, eight tiles got 11 lines).
    public static let tileMinHeight: CGFloat = 380
    /// Narrower than this and an agent's terminal gets too few columns; the grid drops a column instead.
    /// About 42 characters a line, and two tiles side by side in the smallest window.
    public static let tileMinWidth: CGFloat = 350
    /// A tile's header.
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
    /// A chip you can pick, such as an agent on a new session or a filter in search.
    public static let chipHeight: CGFloat = 28
    /// The new-idea field and onboarding column.
    public static let promptWidth: CGFloat = 560
    /// Search (D49): the field in the toolbar, and the list under it, which scrolls past this height.
    public static let searchFieldWidth: CGFloat = 260
    public static let searchFieldHeight: CGFloat = 28
    public static let searchListWidth: CGFloat = 540
    public static let searchListMaxHeight: CGFloat = 480
    public static let searchRowHeight: CGFloat = 44
    public static let searchIconWidth: CGFloat = 16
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
