import CoreGraphics
import Testing

@testable import HarmonicDesign

/// These tests guard design decisions, so a token can't drift without a failing test.
@Suite("Design decisions")
struct DesignDecisionTests {
    @Test("Spacing sits on the 2/4-point grid and only grows")
    func spacingGrid() {
        let values = Spacing.scale.map(\.value)
        #expect(values == values.sorted())
        #expect(values.allSatisfy { $0 == 2 || $0.truncatingRemainder(dividingBy: 4) == 0 })
    }

    @Test("Project hues never use a status colour (D9)")
    func huesAvoidStatusColours() {
        let statusColours: Set = ["orange", "green", "red"]
        #expect(ProjectHue.allCases.allSatisfy { !statusColours.contains($0.rawValue) })
        #expect(ProjectHue.allCases.count == 8)
    }

    @Test("New projects cycle through the hues")
    func hueCycling() {
        #expect(ProjectHue.forNewProject(at: 0) == .blue)
        #expect(ProjectHue.forNewProject(at: 8) == .blue)
        #expect(ProjectHue.forNewProject(at: 9) == .indigo)
    }

    @Test("Seven text styles plus mono, no more (D7)")
    func textStyleCount() {
        #expect(TextStyle.allCases.count == 8)
        #expect(TextStyle.allCases.filter(\.isSecondary) == [.detail, .label])
    }

    @Test("Five statuses, each with its own colour name")
    func statuses() {
        #expect(Status.allCases.count == 5)
        #expect(Set(Status.allCases.map(\.colorName)).count == 5)
    }

    @Test("The pulse is the only repeating motion, and it is slow")
    func pulse() {
        #expect(Motion.pulsePeriod >= 1)
        #expect(Motion.pulseLow > 0 && Motion.pulseLow < Motion.reducedMotionDotOpacity)
    }

    @Test("Up to four stand side by side; eight are four over four; a narrow window drops columns (D24)")
    func tiling() {
        let wide: CGFloat = 1800
        #expect(
            [1, 2, 3, 4, 5, 6, 7, 8, 9, 12].map { Tiling.columns(for: $0, width: wide) }
                == [1, 2, 3, 4, 3, 3, 4, 4, 3, 4])
        // 1,200 pt fits three tiles: four become 2×2 rather than three and one.
        #expect([3, 4, 6, 8].map { Tiling.columns(for: $0, width: 1200) } == [3, 2, 3, 3])
        #expect([3, 4, 6, 8].map { Tiling.columns(for: $0, width: 1000) } == [2, 2, 2, 2])
        #expect(Tiling.columns(for: 3, width: 200) == 1)
    }
}
