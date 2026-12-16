import HarmonicDesign
import SwiftUI

/// The design system's home (D19): every token and primitive, in every state. Check craft here
/// in light, dark, Reduce Motion, Reduce Transparency and Increase Contrast, and record devlog
/// shots from it. Grows with every component added in M1–M7.
struct GalleryView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xxl) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text("ZombieCrew design system").textStyle(.title)
                    Text("Every token and component, in every state.").textStyle(.detail)
                }
                GallerySection("Type") { TypeSamples() }
                GallerySection("Colour") { ColourSamples() }
                GallerySection("Materials") { MaterialSamples() }
                GallerySection("Space and shape") { SpaceAndShapeSamples() }
                GallerySection("Motion") { MotionSamples() }
                GallerySection("Components") { ComponentSamples() }
                GallerySection("Tile edges") { TileEdgeSamples() }
            }
            .padding(Spacing.xxl)
            .frame(maxWidth: 960, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .frame(minWidth: 760, minHeight: 600)
    }
}

private struct GallerySection<Content: View>: View {
    private let title: LocalizedStringKey
    private let content: Content

    init(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            Text(title).textStyle(.heading)
            content
        }
    }
}

/// A caption under a sample: the token's name, and its value in mono.
private struct TokenCaption: View {
    let name: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text(verbatim: name).textStyle(.bodyStrong)
            Text(verbatim: value).textStyle(.mono).foregroundStyle(.secondary)
        }
    }
}

private struct TypeSamples: View {
    private func sample(for style: TextStyle) -> LocalizedStringKey {
        switch style {
        case .display: "What do you want to try?"
        case .title: "Welcome to ZombieCrew"
        case .heading: "Compare ideas"
        case .body: "Punchier hero"
        case .bodyStrong: "Needs you"
        case .detail: "Claude is asking which plan to highlight"
        case .label: "Projects"
        case .mono: "localhost:5173"
        }
    }

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Spacing.xl, verticalSpacing: Spacing.m) {
            ForEach(TextStyle.allCases) { style in
                GridRow {
                    Text(verbatim: style.rawValue).textStyle(.label)
                    Text(sample(for: style)).textStyle(style)
                    Text(verbatim: style.specification).textStyle(.mono).foregroundStyle(.tertiary)
                }
            }
        }
    }
}

private struct ColourSamples: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xl) {
            HStack(spacing: Spacing.xl) {
                ForEach(Status.allCases) { status in
                    HStack(spacing: Spacing.s) {
                        StatusDot(status)
                        TokenCaption(name: String(describing: status), value: status.colorName)
                    }
                }
            }
            HStack(spacing: Spacing.l) {
                ForEach(ProjectHue.allCases) { hue in
                    VStack(spacing: Spacing.xs) {
                        Circle().fill(hue.color).frame(width: 28, height: 28)
                        Text(verbatim: hue.rawValue).textStyle(.detail)
                    }
                }
            }
            HStack(spacing: Spacing.m) {
                Button("Open a folder…") {}.buttonStyle(.glassProminent).controlSize(.large)
                Text("Accent: system blue for Multicolor, the user's accent otherwise (D6)").textStyle(.detail)
            }
        }
    }
}

private struct MaterialSamples: View {
    var body: some View {
        HStack(alignment: .top, spacing: Spacing.l) {
            VStack(alignment: .leading, spacing: Spacing.s) {
                ZStack {
                    LinearGradient(colors: [.red, .orange, .pink], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Text("chrome").textStyle(.bodyStrong)
                        .padding(.horizontal, Spacing.l).padding(.vertical, Spacing.s)
                        .glassEffect(.regular, in: Capsule())
                }
                .frame(height: 120).clipShape(Shapes.card)
                TokenCaption(name: "chrome", value: "Glass.regular")
            }
            VStack(alignment: .leading, spacing: Spacing.s) {
                ZStack {
                    LinearGradient(colors: [.indigo, .black], startPoint: .top, endPoint: .bottom)
                    Text("media").textStyle(.bodyStrong).foregroundStyle(.white)
                        .padding(.horizontal, Spacing.l).padding(.vertical, Spacing.s)
                        .glassEffect(.clear, in: Capsule())
                }
                .frame(height: 120).clipShape(Shapes.card)
                TokenCaption(name: "media", value: "Glass.clear")
            }
            VStack(alignment: .leading, spacing: Spacing.s) {
                Shapes.card.fill(Color(nsColor: .textBackgroundColor))
                    .overlay { Text("content").textStyle(.bodyStrong) }
                    .overlay { Shapes.card.strokeBorder(Color(nsColor: .separatorColor)) }
                    .frame(height: 120)
                TokenCaption(name: "content", value: "opaque, never glass")
            }
        }
    }
}

private struct SpaceAndShapeSamples: View {
    var body: some View {
        HStack(alignment: .top, spacing: Spacing.xxl) {
            Grid(alignment: .leading, horizontalSpacing: Spacing.m, verticalSpacing: Spacing.s) {
                ForEach(Spacing.scale, id: \.name) { step in
                    GridRow {
                        Text(verbatim: step.name).textStyle(.label)
                        Rectangle().fill(.tint).frame(width: step.value * 4, height: 8)
                        Text(verbatim: "\(Int(step.value))").textStyle(.mono).foregroundStyle(.secondary)
                    }
                }
            }
            HStack(alignment: .top, spacing: Spacing.l) {
                VStack(spacing: Spacing.s) {
                    Capsule().strokeBorder(.tint, lineWidth: 1.5).frame(width: 96, height: 32).frame(height: 64)
                    TokenCaption(name: "control", value: "Capsule")
                }
                VStack(spacing: Spacing.s) {
                    Shapes.card.strokeBorder(.tint, lineWidth: 1.5).frame(width: 96, height: 64)
                    TokenCaption(name: "card", value: "16 continuous")
                }
                VStack(spacing: Spacing.s) {
                    Shapes.small.strokeBorder(.tint, lineWidth: 1.5).frame(width: 32, height: 32).frame(height: 64)
                    TokenCaption(name: "small", value: "6 continuous")
                }
                VStack(spacing: Spacing.s) {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(.tertiary, lineWidth: 1)
                        .overlay {
                            ConcentricRectangle().stroke(.tint, lineWidth: 1.5).padding(Spacing.s)
                        }
                        .containerShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .frame(width: 96, height: 64)
                    TokenCaption(name: "nested", value: "Concentric")
                }
            }
        }
    }
}

private struct MotionSamples: View {
    @State private var expanded = false
    @State private var selected = 0

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            HStack(spacing: Spacing.l) {
                Button(expanded ? "Collapse" : "Expand") {
                    withAnimation(Motion.layout) { expanded.toggle() }
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                Shapes.card.fill(.tint.opacity(0.2)).frame(width: expanded ? 320 : 120, height: 36)
                TokenCaption(name: "layout", value: "smooth 0.35 s")
            }
            HStack(spacing: Spacing.l) {
                HStack(spacing: Spacing.xxs) {
                    ForEach(0..<3) { index in
                        Button {
                            withAnimation(Motion.select) { selected = index }
                        } label: {
                            Text(verbatim: ["Punchier hero", "Dark theme", "Pricing table"][index])
                                .padding(.horizontal, Spacing.m).padding(.vertical, Spacing.xs)
                                .background(
                                    selected == index ? AnyShapeStyle(.tint.opacity(0.2)) : AnyShapeStyle(.clear),
                                    in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                TokenCaption(name: "select", value: "snappy 0.22 s")
            }
            HStack(spacing: Spacing.s) {
                StatusDot(.working)
                TokenCaption(name: "pulse", value: "1.2 s, 1 → 0.35; still at 0.6 with Reduce Motion")
            }
        }
    }
}

private struct ComponentSamples: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xl) {
            HStack(spacing: Spacing.l) {
                ForEach(Status.allCases) { status in
                    HStack(spacing: Spacing.s) {
                        StatusDot(status)
                        Text(status.word).textStyle(.bodyStrong)
                    }
                }
            }
            HStack(spacing: Spacing.s) {
                KeyCap("1")
                KeyCap("2")
                KeyCap("3")
                KeyCap("⌘T")
                KeyCap("⌥⌘G")
            }
            Grid(horizontalSpacing: Spacing.m, verticalSpacing: Spacing.m) {
                ForEach(GlyphKind.allCases) { kind in
                    GridRow {
                        Text(verbatim: kind.rawValue).textStyle(.label).gridColumnAlignment(.leading)
                        ForEach(ProjectHue.allCases) { hue in
                            ProjectGlyph(kind, hue: hue)
                        }
                    }
                }
            }
            HStack(spacing: Spacing.m) {
                Button("Keep this one") {}.buttonStyle(.glass).controlSize(.large)
                Button("Kept") {}.buttonStyle(.glassProminent).controlSize(.large)
                Button("Undo") {}.buttonStyle(.borderless)
            }
        }
    }
}

/// Every state a session tile's edge shows (D35), on tiles the size of a small grid tile.
private struct TileEdgeSamples: View {
    @State private var isAsking = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.l) {
            HStack(spacing: Spacing.s) {
                sample("Idle", .idle, isSelected: false, seed: 0)
                sample("Working", .working, isSelected: false, seed: 0.1)
                sample("Needs you", .needsYou, isSelected: false, seed: 0)
            }
            HStack(spacing: Spacing.s) {
                sample("Selected", .done, isSelected: true, seed: 0)
                sample("Selected, working", .working, isSelected: true, seed: 0.6)
                sample(
                    isAsking ? "Asked for input" : "Working, then asks", isAsking ? .needsYou : .working,
                    isSelected: false, seed: 0.35)
            }
            HStack(spacing: Spacing.l) {
                Button(isAsking ? "Back to work" : "Ask for input") { isAsking.toggle() }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                TokenCaption(
                    name: "edge",
                    value: "1 pt hairline, 2 pt selected or needs you; light 400 pt/s; glow 6 pt, 0.9 → 0.45")
            }
        }
    }

    private func sample(_ title: String, _ status: Status, isSelected: Bool, seed: Double) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Spacing.s) {
                StatusDot(status, pulses: false)
                Text(verbatim: title).textStyle(.bodyStrong)
            }
            .padding(.horizontal, Spacing.m)
            .frame(height: Metrics.tileHeaderHeight)
            Divider()
            Color(nsColor: .textBackgroundColor)
        }
        .frame(width: 300, height: 200)
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(Shapes.card)
        .overlay { TileEdge(status, isSelected: isSelected, seed: seed) }
    }
}

#Preview("Gallery") {
    GalleryView().frame(width: 1040, height: 900)
}
