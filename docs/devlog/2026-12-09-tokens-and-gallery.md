# Design tokens in Swift, guarded by tests

9 Dec 2026 · M0 · Decisions D7, D9, D19

## The change
The design system now exists as code: `TextStyle`, `Spacing`, `Radius`, `Metrics`, `Status`, `ProjectHue` and `Motion` in the `HarmonicDesign` module, plus the first three components (`StatusDot`, `KeyCap`, `ProjectGlyph`). The app's Gallery window (Debug › Gallery, ⌥⌘G) shows every one of them, with real Liquid Glass.

- Stills: `assets/2026-12-09-gallery-top-dark.png`, `assets/2026-12-09-gallery-bottom-dark.png`
- Recording: not made yet. Suggested: scroll the Gallery top to bottom, press Expand, switch the tabs, 15 s.

## The decision
Chose tests that guard design decisions over review comments. If someone adds orange to the project hues, or a seventh text style, a test fails before it ships.

## Craft detail
Two things only showed up in the running app, not in the code. A `.glass` button at the regular size draws a rounded rectangle, not a capsule, so it now asks for `.buttonBorderShape(.capsule)` to match the rule "controls are capsules". And shape samples of different heights pushed their captions out of line, so each sample now sits in a fixed 64 pt slot.

## The number
11 tests across three suites, each finishing in under 5 ms.

## Snippet
```swift
@Test("Project hues never use a status colour (D9)")
func huesAvoidStatusColours() {
    let statusColours: Set = ["orange", "green", "red"]
    #expect(ProjectHue.allCases.allSatisfy { !statusColours.contains($0.rawValue) })
}
```
