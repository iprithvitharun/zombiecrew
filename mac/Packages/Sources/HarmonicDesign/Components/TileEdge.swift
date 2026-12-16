import AppKit
import QuartzCore
import SwiftUI

/// A session tile's edge, which says what the session is doing (D35). Put it over the tile.
/// - At rest (idle, done, failed): a separator hairline. Selected: a 2 pt accent line.
/// - Working: a soft light travels round the edge at an even speed. Core Animation runs it in the
///   window server, so the app does no work per frame and the terminal underneath never redraws for it.
/// - Needs you: a 2 pt orange line, with a glow that blooms once when it arrives, then holds still.
/// With Reduce Motion, working is a still secondary line and the glow arrives without blooming.
public struct TileEdge: View {
    private let status: Status
    private let isSelected: Bool
    private let seed: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var glow = 0.0

    /// `seed`, from 0 to 1, is where on its lap the light starts, so tiles working side by side
    /// don't move in step.
    public init(_ status: Status, isSelected: Bool, seed: Double = 0) {
        self.status = status
        self.isSelected = isSelected
        self.seed = seed
    }

    public var body: some View {
        let needsYou = status == .needsYou
        let isWorking = status == .working
        let width = needsYou || isSelected ? Metrics.tileEdgeStrong : Metrics.tileEdge
        ZStack {
            Shapes.card
                .strokeBorder(lineColor(needsYou: needsYou, isWorking: isWorking), lineWidth: width)
                .shadow(color: Status.needsYou.color.opacity(glow), radius: Metrics.needsYouGlow)
            if isWorking && !reduceMotion {
                EdgeBeam(lineWidth: width, seed: seed)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: Motion.beamFade), value: isWorking)
        .animation(Motion.select, value: isSelected)
        .animation(Motion.select, value: needsYou)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { glow = needsYou ? Motion.glowRest : 0 }
        .onChange(of: needsYou) { _, needsYou in
            guard needsYou else {
                withAnimation(Motion.select) { glow = 0 }
                return
            }
            guard !reduceMotion else {
                withAnimation(Motion.select) { glow = Motion.glowRest }
                return
            }
            withAnimation(Motion.bloomRise) {
                glow = Motion.glowPeak
            } completion: {
                withAnimation(Motion.bloomSettle) { glow = Motion.glowRest }
            }
        }
    }

    private func lineColor(needsYou: Bool, isWorking: Bool) -> Color {
        if needsYou { return Status.needsYou.color }
        if isSelected { return .accentColor }
        if isWorking && reduceMotion { return Status.working.color }
        return Color(nsColor: .separatorColor)
    }
}

/// The working light, in Core Animation so it costs the app nothing per frame.
private struct EdgeBeam: NSViewRepresentable {
    let lineWidth: CGFloat
    let seed: Double

    func makeNSView(context: Context) -> EdgeBeamView { EdgeBeamView(seed: seed) }

    func updateNSView(_ view: EdgeBeamView, context: Context) { view.lineWidth = lineWidth }
}

/// A soft round light moving along the centre line of the tile's border at an even speed, seen only
/// through a ring with exactly the border's shape and width, so it lights the border and nothing else.
private final class EdgeBeamView: NSView {
    var lineWidth = Metrics.tileEdge {
        didSet { if lineWidth != oldValue { needsLayout = true } }
    }

    private let beam = CALayer()
    private let ring = CAShapeLayer()
    private let light = CAGradientLayer()
    /// A soft halo round the light: the same light seen through a feathered copy of the ring.
    private let halo = CALayer()
    private let haloRing = CAShapeLayer()
    private let haloLight = CAGradientLayer()
    private var path: CGPath?
    private var laidOut: (size: CGSize, lineWidth: CGFloat)?
    /// Where the light was at `anchorTime`, as a fraction of a lap, so a resize doesn't make it jump.
    private var anchorFraction: Double
    private var anchorTime = CACurrentMediaTime()
    private var lapDuration = 0.0

    init(seed: Double) {
        anchorFraction = seed
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(halo)
        layer?.addSublayer(beam)
        beam.mask = ring
        beam.addSublayer(light)
        halo.mask = haloRing
        halo.addSublayer(haloLight)
        halo.opacity = Float(Motion.beamHaloOpacity)
        for ring in [ring, haloRing] {
            ring.fillColor = nil
            ring.strokeColor = NSColor.black.cgColor
        }
        // The halo's ring is feathered by its own shadow, drawn once and kept as a bitmap.
        haloRing.shadowColor = NSColor.black.cgColor
        haloRing.shadowOpacity = 1
        haloRing.shadowOffset = .zero
        haloRing.shadowRadius = Metrics.beamHalo
        haloRing.shouldRasterize = true
        for light in [light, haloLight] {
            light.type = .radial
            light.startPoint = CGPoint(x: 0.5, y: 0.5)
            light.endPoint = CGPoint(x: 1, y: 1)
            light.locations = [0, 0.3, 1]
            light.bounds = CGRect(x: 0, y: 0, width: Metrics.beamLength, height: Metrics.beamLength)
        }
        updateColors()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }

    /// Clicks, scrolls and the cursor all go to the terminal underneath.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        guard laidOut?.size != bounds.size || laidOut?.lineWidth != lineWidth else { return }
        laidOut = (bounds.size, lineWidth)
        // The same geometry as SwiftUI's strokeBorder: inset by half the line, corners by the same.
        let inset = lineWidth / 2
        let path = RoundedRectangle(cornerRadius: Radius.card - inset, style: .continuous)
            .path(in: bounds.insetBy(dx: inset, dy: inset))
            .cgPath
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for layer in [beam, ring, halo, haloRing] { layer.frame = bounds }
        for ring in [ring, haloRing] {
            ring.lineWidth = lineWidth
            ring.path = path
        }
        CATransaction.commit()
        self.path = path
        run()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil, light.animation(forKey: "lap") == nil { run() }
        if let scale = window?.backingScaleFactor { haloRing.rasterizationScale = scale }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        let scale = window?.backingScaleFactor ?? 2
        for layer in [beam, ring, light, halo, haloRing, haloLight] { layer.contentsScale = scale }
        haloRing.rasterizationScale = scale
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    /// Starts the lap from wherever the light is now, at the speed for the current size.
    private func run() {
        guard let path, bounds.width > 0, bounds.height > 0 else { return }
        let now = CACurrentMediaTime()
        if lapDuration > 0 {
            anchorFraction = (anchorFraction + (now - anchorTime) / lapDuration).truncatingRemainder(dividingBy: 1)
        }
        anchorTime = now
        let radius = Radius.card - lineWidth / 2
        let perimeter = 2 * (bounds.width + bounds.height) - (8 - 2 * .pi) * radius
        lapDuration = Double(perimeter) / Motion.beamSpeed

        let lap = CAKeyframeAnimation(keyPath: "position")
        lap.path = path
        lap.calculationMode = .paced
        lap.duration = lapDuration
        lap.timeOffset = anchorFraction * lapDuration
        lap.repeatCount = .infinity
        lap.isRemovedOnCompletion = false
        lap.preferredFrameRateRange = CAFrameRateRange(
            minimum: 30, maximum: Motion.beamFrameRate, preferred: Motion.beamFrameRate)
        light.add(lap, forKey: "lap")
        haloLight.add(lap, forKey: "lap")
    }

    /// The light is the label colour, so it's white in dark mode and near black in light mode. Only dark
    /// mode gets the halo: in light mode a dark halo reads as a smudge, not light.
    private func updateColors() {
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let label = NSColor.labelColor.usingColorSpace(.extendedSRGB) ?? .white
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            halo.isHidden = !isDark
            let colors = [
                label.cgColor,
                label.withAlphaComponent(label.alphaComponent * 0.35).cgColor,
                label.withAlphaComponent(0).cgColor,
            ]
            light.colors = colors
            haloLight.colors = colors
            CATransaction.commit()
        }
    }
}
