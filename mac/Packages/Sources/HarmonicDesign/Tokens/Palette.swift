import AppKit
import SwiftUI

/// What an idea is doing, as shown on screen. Colour, shape and word always come together (D9).
/// The App maps `HarmonicCore.IdeaStatus` to this, so the design system needs no app logic.
public enum Status: String, CaseIterable, Identifiable, Sendable {
    case working, needsYou, done, failed, idle

    public var id: String { rawValue }

    /// The fixed status words. See design-system.md › Words.
    public var word: LocalizedStringKey {
        switch self {
        case .working: "Working"
        case .needsYou: "Needs you"
        case .done: "Done"
        case .failed: "Failed"
        case .idle: "Idle"
        }
    }

    public var color: Color {
        switch self {
        case .working: Color(nsColor: .secondaryLabelColor)
        case .needsYou: .orange
        case .done: .green
        case .failed: .red
        case .idle: Color(nsColor: .tertiaryLabelColor)
        }
    }

    /// The system colour name, for the Gallery and the docs.
    public var colorName: String {
        switch self {
        case .working: "secondaryLabel"
        case .needsYou: "orange"
        case .done: "green"
        case .failed: "red"
        case .idle: "tertiaryLabel"
        }
    }
}

/// A project's colour, used for its glyph and nothing else. Orange, green and red are left out
/// on purpose because they mean status (D9). Assigned in creation order; users can change it.
public enum ProjectHue: String, CaseIterable, Identifiable, Codable, Sendable {
    case blue, indigo, purple, pink, teal, cyan, mint, brown

    public var id: String { rawValue }

    public var color: Color {
        switch self {
        case .blue: .blue
        case .indigo: .indigo
        case .purple: .purple
        case .pink: .pink
        case .teal: .teal
        case .cyan: .cyan
        case .mint: .mint
        case .brown: .brown
        }
    }

    /// The hue for the project created `index`-th, cycling through the set.
    public static func forNewProject(at index: Int) -> ProjectHue {
        allCases[((index % allCases.count) + allCases.count) % allCases.count]
    }
}
