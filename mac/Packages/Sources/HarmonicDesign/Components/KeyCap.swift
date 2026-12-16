import AppKit
import SwiftUI

/// A key hint, like the 1–3 next to agents in New idea. 18 pt square at minimum, widening for
/// longer keys such as ⌘T, with a hairline separator stroke and continuous corners.
public struct KeyCap: View {
    private let key: String

    public init(_ key: String) {
        self.key = key
    }

    public var body: some View {
        Text(verbatim: key)
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(.secondary)
            .padding(.horizontal, key.count > 1 ? Spacing.xs : 0)
            .frame(minWidth: Metrics.keyCap, minHeight: Metrics.keyCap)
            .overlay {
                Shapes.small.strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
            }
            .accessibilityLabel(Text(verbatim: key))
    }
}

#Preview("Keys") {
    HStack(spacing: Spacing.s) {
        KeyCap("1")
        KeyCap("2")
        KeyCap("3")
        KeyCap("⌘T")
        KeyCap("⌥⌘G")
    }
    .padding(Spacing.xl)
}
