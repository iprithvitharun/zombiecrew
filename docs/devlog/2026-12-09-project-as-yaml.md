# The whole Xcode project is a 59-line YAML file

9 Dec 2026 · M0 · Decisions D13, D17

## The change
The Mac app's Xcode project isn't committed. `mac/project.yml` describes it, XcodeGen generates `Harmonic.xcodeproj` from it, and the code lives in one local Swift package split into five modules.

- Still: `assets/2026-12-09-ds-architecture.png`
- Recording: not made yet. Suggested: `cat project.yml`, run `xcodegen`, open the generated project, 15 s.

## The decision
Chose a generated project over a committed `.xcodeproj` (D17), because the project file is hundreds of lines of IDs nobody can review and every new file is a merge conflict waiting to happen. Chose one package with five modules over one big target or a package per module (D13): fast incremental builds, each part testable alone.

## Craft detail
Dependencies only point down. `HarmonicDesign` imports nothing of ours, not even the data models, so every component renders in the Gallery with sample data and no app logic. To make that work the design system has its own display types (`Status`, `GlyphKind`) and the app maps the domain types (`IdeaStatus`, `ProjectKind`) onto them.

## The number
59 lines of YAML generate a 424-line `project.pbxproj`. The package builds in 8.3 s from clean and 0.3 s with nothing changed.

## Snippet
```swift
targets: [
    .target(name: "HarmonicDesign"),
    .target(name: "HarmonicCore"),
    .target(name: "AgentKit", dependencies: ["HarmonicCore"]),
    .target(name: "Workspace", dependencies: ["HarmonicCore"]),
    .target(name: "ResultKit", dependencies: ["HarmonicCore", "HarmonicDesign"]),
]
```
