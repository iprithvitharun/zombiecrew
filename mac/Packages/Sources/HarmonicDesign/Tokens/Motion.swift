import SwiftUI

/// Two springs, one pulse, and the tile edge's light and glow (D10, D35). See design-system.md › Motion.
public enum Motion {
    /// Selection, hover, pin.
    public static let select: Animation = .snappy(duration: 0.22)
    /// Showing or hiding the agent panel, entering or leaving Compare. Also drives glass morphs.
    public static let layout: Animation = .smooth(duration: 0.35)
    /// What morphs become when Reduce Motion is on.
    public static let reducedCrossfade: Animation = .easeInOut(duration: 0.15)

    /// The working dot's full cycle, in seconds.
    public static let pulsePeriod: Double = 1.2
    /// The working dot's lowest opacity.
    public static let pulseLow: Double = 0.35
    /// The working dot's fixed opacity when Reduce Motion is on.
    public static let reducedMotionDotOpacity: Double = 0.6

    /// How fast the working light travels round a tile's edge, in points a second: a lap of a
    /// 400 pt square tile takes 4 s. The same speed on every size, so a big tile isn't frantic.
    public static let beamSpeed: Double = 400
    /// The working light's frame rate cap. It's soft and slow, so 60 is smooth and saves energy.
    public static let beamFrameRate: Float = 60
    /// How strong the working light's halo is, against the light itself.
    public static let beamHaloOpacity: Double = 0.6
    /// The light fading in when work starts and out when it ends.
    public static let beamFade: Double = 0.35
    /// The needs-you glow blooming once when it arrives, then settling and holding still.
    public static let bloomRise: Animation = .easeOut(duration: 0.3)
    public static let bloomSettle: Animation = .easeInOut(duration: 0.6)
    /// The glow's opacity at the top of the bloom, and where it settles.
    public static let glowPeak: Double = 0.9
    public static let glowRest: Double = 0.45
}
