# Harmonic design system

Every value here was chosen on purpose, and the reason sits next to it. If a value isn't listed, don't use it. To add one, add it here and in `decisions.md` first, then in code (`mac/Packages/Sources/HarmonicDesign`).

Sizes and names were checked on macOS 27.2.1 with Xcode 27.2 (9 Dec 2026).

## Principles

These are the filters for every decision.

1. **Native is the brand.** If macOS has it, use it. Harmonic's identity comes from restraint, motion and detail, not custom chrome.
2. **The result is the hero.** The window's pixels go to what the idea made. Chrome recedes.
3. **Calm while agents work.** Nothing moves except the working dot. Attention is earned: only "Needs you" asks for it.
4. **Plain words.** Harmonic's own UI never says commit, branch, worktree or merge. The agent's terminal says whatever it says.
5. **Every token has a user.** No token exists without a component that uses it. If a component stops using one, delete it.

## Type

Harmonic uses SF Pro through system text styles, so sizes follow the system. It uses seven styles and one mono, with no other sizes and no custom fonts in the app.

| Token | SwiftUI | macOS size | Used for |
|---|---|---|---|
| `display` | `.largeTitle.weight(.semibold).width(.expanded)` | 26 semibold, SF Pro Expanded | The one headline of an empty screen ("What do you want to try?", "Harmonic"). Never in chrome (D21). |
| `title` | `.title.bold()` | 22 bold | Sheet titles ("Welcome to Harmonic"). At most one per screen. |
| `heading` | `.title3.weight(.semibold)` | 15 semibold | Section headings inside content ("Compare ideas") |
| `body` | `.body` | 13 | Everything by default: rows, tabs, buttons, terminal header |
| `bodyStrong` | `.body.weight(.semibold)` | 13 semibold | Selected idea tab, the status word, project name in headers |
| `detail` | `.callout` + `.secondary` | 12 | Status detail, metadata, hints |
| `label` | `.subheadline.weight(.semibold)` + `.secondary` | 11 semibold | Sidebar section labels ("Projects") |
| `mono` | `.callout.monospaced()` | 12 | Paths and addresses in the status bar |

- **Numbers that change** (timers, counts, render %) use `.monospacedDigit()` so they don't jitter.
- **The terminal** uses SF Mono 12 (`NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)`) with a line height of about 1.25.
- **Social graphics and the website** (not the app) use Inter for headings. SF Pro's licence covers UI mockups for Apple platforms, so screenshots of the app are fine, but marketing headlines set in SF Pro are not.

## Colour

All colour is semantic. There are no hex values in components.

**Text and fills:** `.primary`, `.secondary`, `.tertiary`, `.quaternary`. Separators use `Color(nsColor: .separatorColor)`.

**Accent:** the `AccentColor` asset is system blue (#007AFF light, #0A84FF dark).
- It shows for people whose accent is set to Multicolor. Everyone else sees their own accent.
- It's used for the one prominent action, focus and selection. It is never used for status.

**Status:** colour, shape and word always come together, never colour alone.

| Status | Colour | Shape | Word |
|---|---|---|---|
| Working | `.secondary` | dot, pulsing | Working |
| Needs you | `.orange` | dot, plus an orange ring on the idea tab | Needs you |
| Done | `.green` | dot | Done |
| Failed | `.red` | dot | Failed |
| Idle | `.tertiary` | hollow ring, 1.5 pt | Idle |

**Project hues:** blue, indigo, purple, pink, teal, cyan, mint, brown.
- They're assigned in creation order, and you can change one from the project's context menu.
- Orange, green and red are left out on purpose, because they mean status.

**Terminal:** the background is `textBackgroundColor` and the text is `textColor`. The ANSI palette maps to system colours (ANSI red is `systemRed`, and so on), so agent output matches the app in light, dark and Increase Contrast.

## Materials

| Tier | API | Where |
|---|---|---|
| `chrome` | `Glass.regular` (or the standard component) | Sidebar, toolbar items, idea tab strip, result status bar |
| `media` | `Glass.clear`, with a dimming layer under any text | Controls floating over video or images |
| `overlay` | System sheets and popovers (glass automatically) | Onboarding, Go To palette, menus |
| `content` | Opaque, never glass | Result, terminal, compare cards, lists |

Rules:
- Never put glass on glass.
- Put neighbouring glass in one `GlassEffectContainer`.
- Never tint glass by hand. The only tinted glass is `.glassProminent`, which the system tints with the accent.
- Let content run under the chrome (`.backgroundExtensionEffect()`, scroll edge effects), so the glass has something to refract.

## Space

A 4-point grid.

| Token | pt | Typical use |
|---|---|---|
| `xxs` | 2 | Between idea tabs inside the strip |
| `xs` | 4 | Icon to text in tight rows, strip inner padding |
| `s` | 8 | Default gap, glass inset from the window edge |
| `m` | 12 | Padding inside rows and cards |
| `l` | 16 | Between cards, section padding |
| `xl` | 24 | Between sections, sheet padding |
| `xxl` | 32 | Sheet top padding, empty-state spacing |

**Fixed metrics:**

| Element | Default | Min | Max |
|---|---|---|---|
| Sidebar | 236 | 200 | 320 |
| Focus: terminal | 720 | 420 | none |
| Focus: result pane | 480 | 320 | none |
| Grid tile | fills its cell | 320 wide, 380 high (about 20 terminal lines) | none |
| Tile header | 36 high | | |
| Result chip | 22 high; name up to 180 | | |
| Tile edge | 1 pt hairline; 2 pt selected or needs you | | |
| Working light | 160 pt round gradient; halo 4 pt either side at 60%, dark mode only | | |
| Needs-you glow | 6 pt | | |
| Window | 1280 × 800 | 960 × 600 | none |
| Go To palette (D28) | 520 wide | | 360 high list |

**Control heights:** use system control sizes. Toolbar glass controls are `.controlSize(.large)`, and the idea tab strip matches that height.

## Shape

- **Controls** are capsules. That's the Liquid Glass control shape.
- **Containers nested in the window** use `ConcentricRectangle` so their corners follow the window's.
- **Content cards and previews** use `RoundedRectangle(cornerRadius: 16, style: .continuous)`.
- **Small parts** (keycaps, chips) use `RoundedRectangle(cornerRadius: 6, style: .continuous)`.
- **Corners are always `.continuous`.** Squircle corners are the detail that separates native from almost-native.

## Motion

| Token | Value | Used for |
|---|---|---|
| `select` | `.snappy(duration: 0.22)` | Selection, hover, pin |
| `layout` | `.smooth(duration: 0.35)` | Tabs added or closed |
| `morph` | `glassEffectID` + `layout` | Idea tabs appearing and closing |
| `pulse` | opacity 1 → 0.35, 1.2 s ease-in-out, repeating (`.pulse()`) | The working dot, and a Remote Control switch on its way (D34). |
| `beamSpeed` | 400 pt/s along the edge, linear, repeating, at most 60 fps | A working tile's light (D35) |
| `beamFade` | 0.35 s ease-in-out | The light fading in and out as work starts and ends |
| `bloomRise` / `bloomSettle` | ease-out 0.3 s to 0.9, then ease-in-out 0.6 s to 0.45 | A needs-you glow arriving, once |

- **Reduce Motion:** no pulse (the dot, or the Remote Control symbol, holds still at 60% opacity), no working light (a still working-grey hairline instead), no bloom, and morphs become a 0.15 s crossfade.
- **No loaders.** No spinners, progress bars or skeletons in Harmonic's own UI. While something loads, show the last result.

## Icons

SF Symbols only. All of these were checked on this Mac. Use hierarchical rendering in toolbars, monochrome in rows, and the project hue for project glyphs.

| Concept | Symbol |
|---|---|
| Website / Video / 3D / Deck / Other folder | `globe` / `film` / `cube` / `doc.richtext` / `folder` |
| New session | `plus` |
| Compare | `rectangle.split.3x1` |
| Show or hide the agent | `sidebar.right` |
| Pin / Pinned | `pin` / `pin.fill` |
| Open in browser / Show in Finder | `safari` / `folder` |
| Remote Control | `iphone` |
| Done / Failed | `checkmark.circle.fill` / `exclamationmark.triangle.fill` |
| Undo | `arrow.uturn.backward` |
| Open a folder | `folder.badge.plus` |

## Sound and haptics

- **Sound:** no custom sounds. Notifications use the system sound.
- **Haptics** (Force Touch trackpads):
  - `.levelChange` when an idea is kept.

## Words

- Sentence case everywhere. Buttons are verbs ("Keep this one", "Open a folder…").
- Use an ellipsis when a command needs more input.
- Status words are a fixed set: Working, Needs you, Done, Failed, Idle.
- No git words in Harmonic's UI. Say "Not on GitHub yet", not "unpushed".
- All strings go through `Localizable.xcstrings` from day one (English only for now).

## Components

Every component is built on a native piece. Each one has a `#Preview` showing every state in light and dark, and appears in the Gallery window.

**`StatusDot`** · native base: `Circle`
- 8 pt; 6 pt for the per-idea dots in sidebar rows.
- States: working, needsYou, done, failed, idle.
- The accessibility label is the status word.

**`KeyCap`** · native base: `Text` in a rounded rect
- 18 × 18, radius 6 continuous, 1 pt separator stroke.
- SF Mono 11, `.secondary`.

**`ProjectGlyph`** · native base: `Image(systemName:)`
- The project kind's symbol in the project hue.
- 16 pt in rows, 20 in headers.

**`ProjectRow`** · native base: a sidebar `List` row
- Glyph · name · idea dots (up to 4, then "+n").
- States: default, hover, selected (system), dragging.
- Context menu: Reveal in Finder, Change colour, Remove from Harmonic.

**`SessionGrid` / `SessionTile`** · native base: content cards in a scroll view (D24)
- Tiles fill the window (`Tiling.columns`): up to four side by side as tall columns, then even rows (five are three over two, eight are four over four). If a tile would be narrower than 320 pt, the grid drops a column; if shorter than 380 pt (about 20 terminal lines, room for an agent's output above its input box and status line), it scrolls.
- One surface (D36): the header sits on the terminal's background, in the terminal's light or dark, with no divider. No footer.
- Header: status dot · title (keeps its room first) · agent (and project, in Pinned and All Sessions; "Making a copy…" while the copy is made) · result chip · Remote Control on Claude sessions (on: `iphone.radiowaves.left.and.right` in the accent on an accent-quaternary capsule; off: `iphone.slash`, secondary; on its way: the new symbol, secondary, pulsing. D30, D34) · Pin (`pin`, accent `pin.fill` when pinned) · Focus (`arrow.up.left.and.arrow.down.right`) · ⋯ menu (Pin, Keep, Show in Finder, Close). Double-click the header to focus.
- The buttons show on hover and on the selected tile, fading in with `select`; Remote Control that's on and a pin show always. Right-click has the same actions.
- Result chip (`ResultLink`, D36, D45): kind symbol (▶ for a video) · source (mono, up to 180 pt, middle-truncated) on a 6% primary capsule, 22 high; only the symbol when the header is narrow; nothing until there's a result. Click to open the result beside the terminal.
- Body: the live terminal (`SessionTerminal`).
- States (`TileEdge`, D35): default (1 pt separator hairline), selected (2 pt accent line), working (a soft light travels clockwise round the edge; Reduce Motion: a still working-grey hairline), needs you (2 pt orange line with a 6 pt glow that blooms once, then holds). Orange wins over selected; the working light runs over the blue. The header's dot holds still in a tile.
- Scrolling moves the page, except over the selected tile's terminal; ⌥ always moves the page (`GridScroll`, D46).
- Clicking into a terminal selects its tile, so ⌘↩, ⌘R and the Idea menu act on the one you're typing in.

**`SessionTerminal`** · native base: SwiftTerm view on the text background
- When the agent needs you, one orange line says what it's waiting for, right above where you answer.
- After the agent ends, a glass bar at the bottom: what happened · Start Again (`.glassProminent`), which resumes its conversation.
- There's no Harmonic input box; the agent's own prompt is in the terminal.

**`FocusView`** · native base: `HSplitView`
- The terminal fills the window. The result pane (`ResultView` + `ResultBar`) opens on the right when asked for, can be dragged wider, and closes with the bar's X or ⌥⌘I (D45). While it's closed, a result shows as a button in the toolbar (`ResultLabel`).

**Layout picker** · native base: segmented `Picker` in the toolbar
- Grid (`square.grid.2x2`) · Focus (`rectangle`, ⌘↩) · Compare (`rectangle.split.3x1`, ⇧⌘C, only for a project with two or more ideas).

**Sidebar** · native base: `List` with selection
- Pinned (`pin`, count) · All Sessions (`square.grid.2x2`, count) · Quick Sessions (`terminal` glyph, idea dots; once one exists) · then the Projects section (D26).
- Pinned shows "Nothing pinned yet" until something is.
- Bottom: Open a folder… (`folder.badge.plus`) and, at the trailing edge, Open by Voice (`mic`, ⌥⌘O; D37).
- Voice line (`FolderOpenerCard`, D37): a glass card above them, 16 pt corners, 12 pt padding. Mic (accent `mic.fill`, pulsing, while listening; tap to stop or listen again) · "Say or type a folder" field, which fills as you speak and which you can correct. Below it: "Listening. Pause when you're done.", or a small spinner with "Asking Claude Code which folder…", or why nothing opened, or ↩ opens it · esc cancels.

**`IdeaTabs` / `IdeaTab`** · native base: plain buttons in the toolbar's principal slot, which macOS puts on glass. Shown in Focus.
- Status dot · title, in a capsule 28 pt high, at most 200 pt wide.
- States: default, selected (fill, semibold), needs you (orange ring, so it reads without colour alone).
- Context menu: Keep This One, Show in Finder, Close Idea.
- Keys: ⌘1–9.

**`ResultView`** · native base: `WebView`, AppKit `AVPlayerView`, SceneKit `SCNView`, `QLPreviewView`
- Picks a viewer by result kind (D22).
- 3D models sit on a turntable: three-quarter view, soft studio light, drag to orbit. Print files (STL, OBJ, PLY) are turned Z-up and given one matte light-grey material.
- Never shows a spinner.

**`ResultBar`** · native base: a glass capsule in the result's bottom safe-area inset
- Status dot · status word · source (mono, middle-truncated) · ask the agent (D38) · Lock (`lock.open` / `lock.fill`: keep showing this result) · Reload · Show in Finder or Open in Safari.
- Ask the agent: on a video, Ask About This Frame (`camera.viewfinder`) and Ask About the Whole Video (`square.grid.3x3`); on an image file, Ask About This Image (`text.bubble`). Each types a line with the image's path into the agent's prompt, without Return, and puts the keyboard there.

**`Backdrop`** · native base: `MeshGradient` and `Canvas`
- The window colour, washed with the project's hue from two corners (22% in dark, 10% in light), plus a 1.5 pt dot grid every 24 pt.
- Static. Only behind empty and waiting screens and compare, never behind a result.

**`CompareCard`** · native base: content card
- Header (status dot · name · agent; click to focus the idea) · the result · "Keep this one" (`.glass`), only when there's a result.
- Up to four cards, ideas with a result first, newest first.
- Keeping shows a notice with Undo (⌘Z).

**`SessionComposer` / `DraftControls` / `DraftTile`** · a new session before it starts (D28)
- As the grid's last tile (`DraftTile`: accent border, "New session" header, × to cancel). Like a session's tile, one surface on the terminal's background (D36).
- An empty project shows the same tile alone, where one session's tile would be: a 1 pt separator border instead of the accent, no ×, and one `# …` comment line above the prompt saying what a session is (Quick Sessions has its own). No headline, glyph or backdrop: the first session looks like every later one.
- The line: `›` and a plain field in `mono`, on the terminal theme's own background and text colour, so it reads as the terminal it becomes. Placeholder "What do you want to try?". Under it, keycaps for what Return does now ("↩ opens Claude Code" when empty, "↩ starts it") and "esc cancels".
- `DraftControls`, in the result line's place: the project chip (glyph and name, or `tray` and "No project"; a menu of open projects, No Project, and "Guess From What I Type" after a manual pick), then installed agents as capsules with ⌃1–3 keycaps.
- In an empty project the line is all there is, so Esc clears it instead ("esc clears").
- While a draft or the Go To palette is open, terminals don't take the keyboard back, and no other tile shows the selection border.

**`ClaudeTrustSheet`** · once, before the first Claude session in an untrusted copy (D28)
- Sheet, 560 pt: `heading` "Let Claude Code work in Harmonic's folders" · one `detail` line · a 260 pt terminal running `claude` in Harmonic's folder · "Ask in Each Session" (Esc).
- Closes by itself when Claude records the answer.

**`GoToPalette`** · ⌘K, floating glass at the top of the window (D28)
- 520 pt wide · a `heading` field ("Go to a session or project, or reopen one") · rows of status dot, title, project · agent; then projects; then closed sessions (`arrow.uturn.backward`, title, "project · closed 2 hours ago"; D39). The list scrolls past 360 pt.
- Empty: sessions that need you first, then newest, then projects, then the five closed most recently. Typed: word starts, then anywhere, then letters in order; on a tie, open sessions before projects before closed ones.
- Return on a closed session reopens it.
- ↑↓ move, Return goes, Esc or a click outside closes.

**`OnboardingView` / `AgentRow`** · the whole window until a project is open
- Backdrop · "Harmonic" in `display` · one line.
- One glass card of rows: symbol · name · version or sign-in state · Ready, Sign in or Install. Install and sign-in run in a terminal sheet.
- Then "Open a folder…" (`.glassProminent`, extra large). A folder can be dropped anywhere.

**`NoticeBar`** · native base: a glass capsule at the bottom of the window
- One line · Undo (⌘Z) when the action can be undone. Leaves after 6 s.

**Empty states** · native base: `ContentUnavailableView`
- Symbol, one heading, one line.

**Buttons:** only system styles.
- `.glassProminent`: at most one per screen.
- `.glass`: secondary actions on chrome.
- `.borderless`: inline in rows.
- There are no custom button styles.

## Craft details

These are the small things that make it feel made. Each one gets built, checked in the Gallery, and is worth a devlog post.

- Continuous corners everywhere, and concentric corners for anything nested in the window.
- The working dot is the only motion while agents work.
- The idea tab strip morphs when a tab is added or closed. Tabs never jump.
- A terminal keeps running and keeps its scrollback as it moves between grid, Focus and tabs: one view per idea, handed to whichever host came on screen last.
- Keeping an idea can be undone with ⌘Z. There are no "Are you sure?" dialogs.
- The terminal's ANSI colours are system colours, so agent output looks native in every appearance.
- A path in the status bar truncates in the middle (`/Users/…/out/final.mp4`), never at the end.
- Reduce Motion, Reduce Transparency and Increase Contrast are each checked in the Gallery.

## Liquid Glass references

- Apple Human Interface Guidelines: Materials, Sidebars, Toolbars, Windows.
- WWDC25: "Meet Liquid Glass", "Get to know the new design system", "Build a SwiftUI app with the new design".
- Xcode documentation: "Applying Liquid Glass to custom views", "Adopting Liquid Glass".
