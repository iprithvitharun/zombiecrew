import HarmonicCore
import HarmonicDesign
import SwiftUI

// The design system has its own display types so it never imports app logic (D13).
// These map domain values onto them.

extension IdeaStatus {
    var display: Status {
        switch self {
        case .working: .working
        case .needsYou: .needsYou
        case .done: .done
        case .failed: .failed
        case .idle: .idle
        }
    }
}

extension Project {
    var glyph: GlyphKind {
        switch kind {
        case .website: .website
        case .video: .video
        case .model3D: .model3D
        case .deck: .deck
        case .folder: .folder
        case .quick: .terminal
        }
    }

    var tint: ProjectHue { ProjectHue(rawValue: hue) ?? .blue }
}
