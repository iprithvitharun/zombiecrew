# Canvas screens: native rebuild

These files are the source of the "Native rebuild (9 Dec)" and "Design system (9 Dec)" pages on the canvas:
https://claude.ai/artifact/CQuTSfiuBatdJXEKoET3ah (private to Prithvi). Open the link to click through them.

They need the canvas runtime, so they won't render on their own. Read them as the UI spec: layout, sizes, glass styling and every string are written out inline.

| File | Screen |
|---|---|
| `Native.dc.html` | The whole window. The `moment` prop picks the state: `site`, `video`, `compare` or `onboarding`. `theme` picks `light` or `dark`. The script at the bottom holds the demo data: projects, ideas, terminal lines, status text. |
| `NativeVideo.dc.html` | 2 · A video idea (wraps `Native` with `moment="video"`) |
| `NativeCompare.dc.html` | 3 · Compare and keep one |
| `NativeOnboarding.dc.html` | 4 · First launch |
| `Why.dc.html` | The one-page summary: why, how it works, kept and gone, how it looks, built with |

The "Design system (9 Dec)" page holds three 1600 × 1000 boards, sized for posting:

| File | Board |
|---|---|
| `DSFoundations.dc.html` | Type, colour, materials, space, shape, motion |
| `DSComponents.dc.html` | StatusDot, IdeaTabStrip, ProjectRow, ResultAccessory, NewIdeaPopover, the same names in Swift |
| `DSArchitecture.dc.html` | Module graph, how status reaches the screen, choices and what lost, performance budgets |

How the HTML maps to SwiftUI:

| In the mock | In SwiftUI |
|---|---|
| Glass (`backdrop-filter`, translucent fill, light top edge) | `.glassEffect()` or the standard component |
| Sidebar | `NavigationSplitView` |
| Idea tab capsule | `GlassEffectContainer` |
| Blue "Open a folder…" / "Kept" buttons | `.buttonStyle(.glassProminent)` |
| Player capsule over the video | `.clear` glass |

Where the mock and [../design-system.md](../design-system.md) disagree, the design system wins.
