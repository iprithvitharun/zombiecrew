import AppKit
import GhosttyTerminal
import GhosttyTheme

/// Fonts and colours for every Ghostty terminal. One controller is shared by all surfaces.
///
/// The theme is, in order: `defaults write build.harmonic.next TerminalTheme "<name>"`, the `theme`
/// line of the user's own Ghostty config, then Harmonic's pair: Light, and Midnight for dark mode.
/// Names are Ghostty's (485 bundled themes, from iTerm2-Color-Schemes).
@MainActor
public enum GhosttyTheming {
    static let controller = TerminalController(configuration: base, theme: resolved.theme)

    /// The theme's background, following light and dark mode.
    static let backgroundColor = dynamic(light: resolved.lightBackground, dark: resolved.darkBackground)

    /// The theme's text colour, following light and dark mode.
    static let foregroundColor = dynamic(light: resolved.lightForeground, dark: resolved.darkForeground)

    private static func dynamic(light: String, dark: String) -> NSColor {
        let light = NSColor(hex: light)
        let dark = NSColor(hex: dark)
        return NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        }
    }

    /// The name of the theme in use, or nil for Harmonic's own pair.
    public static var themeName: String? { resolved.name }

    private static let base = TerminalConfiguration { config in
        config.withFontFamily("SF Mono")
        config.withFontSize(12)
        config.withWindowPaddingX(6)
        config.withWindowPaddingY(4)
        config.withCursorStyle(.block)
        config.withCursorStyleBlink(true)
        config.withCustom("macos-option-as-alt", "true")
        // Ghostty's own app shortcuts (⌘T, ⌘N, ⌘K, ⌘J, ⌘↩, ⌘1–9, ⇧⌘[ and ]) are Harmonic's menus here,
        // and a terminal takes its bindings before the menu bar sees them. Start from none and keep
        // only what belongs to one terminal.
        config.withCustom("keybind", "clear")
        for binding in [
            "super+c=copy_to_clipboard", "super+v=paste_from_clipboard", "super+a=select_all",
            "super+equal=increase_font_size:1", "super+minus=decrease_font_size:1", "super+zero=reset_font_size",
            "shift+page_up=scroll_page_up", "shift+page_down=scroll_page_down",
            "super+home=scroll_to_top", "super+end=scroll_to_bottom",
        ] {
            config.withCustom("keybind", binding)
        }
    }

    private struct Resolved {
        let name: String?
        let theme: TerminalTheme
        let lightBackground: String
        let darkBackground: String
        let lightForeground: String
        let darkForeground: String
    }

    private static let resolved: Resolved = {
        let requested = UserDefaults.standard.string(forKey: "TerminalTheme") ?? userGhosttyTheme()
        if let requested, let definition = GhosttyThemeCatalog.theme(named: requested) {
            return Resolved(
                name: definition.name, theme: definition.toTerminalTheme(),
                lightBackground: definition.background, darkBackground: definition.background,
                lightForeground: definition.foreground, darkForeground: definition.foreground)
        }
        return Resolved(
            name: nil, theme: TerminalTheme(light: light, dark: midnight),
            lightBackground: "FFFFFF", darkBackground: "0A0F24", lightForeground: "1A1A1A", darkForeground: "CDD5F5")
    }()

    /// `theme = X` from Ghostty's config, when it names a single theme (not `light:…,dark:…`).
    private static func userGhosttyTheme() -> String? {
        let home = URL.homeDirectory
        let candidates = [
            home.appending(path: ".config/ghostty/config.ghostty"),
            home.appending(path: ".config/ghostty/config"),
            home.appending(path: "Library/Application Support/com.mitchellh.ghostty/config.ghostty"),
            home.appending(path: "Library/Application Support/com.mitchellh.ghostty/config"),
        ]
        for url in candidates {
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            for line in text.split(separator: "\n") {
                let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                guard parts.count == 2, parts[0] == "theme", !parts[1].contains(":") else { continue }
                return parts[1].trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            }
        }
        return nil
    }

    /// Midnight: the dark look from the 10 Dec explorations. Navy, near-white text.
    private static let midnight = TerminalConfiguration { config in
        config.withBackground("0A0F24")
        config.withForeground("CDD5F5")
        config.withCursorColor("E8EDFF")
        config.withCursorText("0A0F24")
        config.withSelectionBackground("27305A")
        config.withSelectionForeground("E8EDFF")
        let palette = [
            "1B2140", "FF4060", "2EE88A", "FFC857", "5C8CFF", "C77DFF", "5CD3F5", "CDD5F5",
            "4A5580", "FF6F86", "6FF2AE", "FFD983", "8AABFF", "DDA6FF", "8FE3FA", "FFFFFF",
        ]
        for (index, color) in palette.enumerated() { config.withPalette(index, color: "#" + color) }
    }

    private static let light = TerminalConfiguration { config in
        config.withBackground("FFFFFF")
        config.withForeground("1A1A1A")
        config.withCursorColor("1A1A1A")
        config.withCursorText("FFFFFF")
        config.withSelectionBackground("B4D5FE")
        let palette = [
            "1A1A1A", "C4122E", "1A7F37", "9A6700", "0550AE", "8250DF", "1B7C83", "6E7781",
            "57606A", "A40E26", "2DA44E", "BF8700", "218BFF", "A475F9", "3192AA", "8C959F",
        ]
        for (index, color) in palette.enumerated() { config.withPalette(index, color: "#" + color) }
    }
}

extension NSColor {
    convenience init(hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        let value = UInt32(digits.prefix(6), radix: 16) ?? 0
        self.init(
            srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }
}
