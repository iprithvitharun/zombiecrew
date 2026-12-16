import SwiftUI

/// What kind of folder a project is, as drawn. The App maps `HarmonicCore.ProjectKind` to this.
public enum GlyphKind: String, CaseIterable, Identifiable, Sendable {
    case website, video, model3D, deck, folder, terminal

    public var id: String { rawValue }

    /// SF Symbol names, checked on macOS 27.2. See design-system.md › Icons.
    public var symbol: String {
        switch self {
        case .website: "globe"
        case .video: "film"
        case .model3D: "cube"
        case .deck: "doc.richtext"
        case .folder: "folder"
        case .terminal: "terminal"
        }
    }
}

/// A project's kind symbol in its hue. 16 pt in rows, 20 pt in headers.
public struct ProjectGlyph: View {
    private let kind: GlyphKind
    private let hue: ProjectHue
    private let size: CGFloat

    public init(_ kind: GlyphKind, hue: ProjectHue, size: CGFloat = 16) {
        self.kind = kind
        self.hue = hue
        self.size = size
    }

    public var body: some View {
        Image(systemName: kind.symbol)
            .font(.system(size: size * 0.875))
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(hue.color)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

#Preview("Kinds and hues") {
    Grid(horizontalSpacing: Spacing.m, verticalSpacing: Spacing.m) {
        ForEach(GlyphKind.allCases) { kind in
            GridRow {
                ForEach(ProjectHue.allCases) { hue in
                    ProjectGlyph(kind, hue: hue)
                }
            }
        }
    }
    .padding(Spacing.xl)
}
