# Designing the system before the app

9 Dec 2026 · M0 · Decisions D6–D11, D19

## The change
Before writing a single screen, Harmonic got a design system: six text styles, semantic colour, three glass tiers, a 4-point space scale, two radii, two springs and one pulse, and the first components. Every value has a written reason in `decisions.md`.

- Stills: `assets/2026-12-09-ds-foundations.png`, `assets/2026-12-09-ds-components.png`
- Recording: not made yet. Suggested: a slow pan across the canvas's "Design system" page, 15 s.

## The decision
Chose to write the rules down first and keep them as Swift tokens, with the app's Gallery window as the source of truth (D19), over designing screens in a separate Figma library and matching them later. A token can't drift from the app when the app is where it lives.

## Craft detail
Status never relies on colour alone. Each status has a colour, a shape and a word, and Idle is a hollow ring rather than a grey dot, so it still reads with colour blindness, Increase Contrast or in a monochrome screenshot. Project colours leave out orange, green and red, so a project's glyph can never be mistaken for a status (D9).

## The number
The whole visual language: 6 text styles plus mono, 7 spacing steps, 2 fixed radii, 2 springs, 1 repeating animation, 0 custom fonts, 0 brand colours in the chrome. 20 numbered decisions behind them.

## Snippet
```swift
/// Two springs and one pulse. Nothing else moves (D10).
public enum Motion {
    public static let select: Animation = .snappy(duration: 0.22)
    public static let layout: Animation = .smooth(duration: 0.35)
    public static let pulsePeriod: Double = 1.2
    public static let pulseLow: Double = 0.35
}
```
