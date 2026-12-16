import SwiftUI

/// The text styles Harmonic uses. There are no other sizes (D7).
/// Sizes come from the system text styles, so they follow the user's text settings.
/// See docs/native/design-system.md › Type.
public enum TextStyle: String, CaseIterable, Identifiable, Sendable {
    /// 26 semibold, SF Pro Expanded. Only for the one headline of an empty screen (onboarding, a new project).
    case display
    /// 22 bold. Sheet titles. At most one per screen.
    case title
    /// 15 semibold. Section headings inside content.
    case heading
    /// 13. The default for everything.
    case body
    /// 13 semibold. Selected idea tab, the status word.
    case bodyStrong
    /// 12, secondary. Status detail, metadata, hints.
    case detail
    /// 11 semibold, secondary. Sidebar section labels.
    case label
    /// 12 monospaced. Paths and addresses.
    case mono

    public var id: String { rawValue }

    public var font: Font {
        switch self {
        case .display: .largeTitle.weight(.semibold).width(.expanded)
        case .title: .title.bold()
        case .heading: .title3.weight(.semibold)
        case .body: .body
        case .bodyStrong: .body.weight(.semibold)
        case .detail: .callout
        case .label: .subheadline.weight(.semibold)
        case .mono: .callout.monospaced()
        }
    }

    /// Detail and label always come in secondary colour; the pairing is part of the style.
    public var isSecondary: Bool { self == .detail || self == .label }

    /// The size and weight on macOS, for the Gallery and the docs.
    public var specification: String {
        switch self {
        case .display: "26 semibold expanded"
        case .title: "22 bold"
        case .heading: "15 semibold"
        case .body: "13 regular"
        case .bodyStrong: "13 semibold"
        case .detail: "12 regular, secondary"
        case .label: "11 semibold, secondary"
        case .mono: "12 monospaced"
        }
    }
}

extension View {
    /// Applies a Harmonic text style: its font, and secondary colour where the style calls for it.
    public func textStyle(_ style: TextStyle) -> some View {
        modifier(TextStyleModifier(style: style))
    }
}

private struct TextStyleModifier: ViewModifier {
    let style: TextStyle

    func body(content: Content) -> some View {
        if style.isSecondary {
            content.font(style.font).foregroundStyle(.secondary)
        } else {
            content.font(style.font)
        }
    }
}
