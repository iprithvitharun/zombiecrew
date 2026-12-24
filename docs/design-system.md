# Harmonic design system

Every value here was chosen on purpose, and the reason sits next to it. If a value isn't listed, don't use it. To add one, add it here and in `decisions.md` first, then in code (`mac/Packages/Sources/HarmonicDesign`).

Sizes and names were checked on macOS 27.2.1 with Xcode 27.2 (9 Dec 2026).

## Principles

These are the filters for every decision.

1. **Native is the brand.** If macOS has it, use it. Harmonic's identity comes from restraint, motion and detail, not custom chrome.
2. **The terminals are the hero.** The window's pixels go to the agents at work (D49). Chrome recedes.
3. **Calm while agents work.** Nothing moves except the working dot. Attention is earned: only "Needs you" asks for it.
4. **Plain words.** Harmonic's own UI never says commit, branch, worktree or merge. The agent's terminal says whatever it says.
5. **Every token has a user.** No token exists without a component that uses it. If a component stops using one, delete it.

## Type

Harmonic uses SF Pro through system text styles, so sizes follow the system. It uses seven styles and one mono, with no other sizes and no custom fonts in the app.

| Token | SwiftUI | macOS size | Used for |
|---|---|---|---|
| `display` | `.largeTitle.weight(.semibold).width(.expanded)` | 26 semibold, SF Pro Expanded | The one headline of an empty screen ("What do you want to try?", "Harmonic"). Never in chrome (D21). |
| `title` | `.title.bold()` | 22 bold | Sheet titles ("Welcome to Harmonic"). At most one per screen. |
| `heading` | `.title3.weight(.semibold)` | 15 semibold | Section headings inside content |
| `body` | `.body` | 13 | Everything by default: rows, tabs, buttons, terminal header |
| `bodyStrong` | `.body.weight(.semibold)` | 13 semibold | A session's name in its header, projects in the sidebar, the chosen search filter |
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
| Needs you | `.orange` | dot, plus an orange line round the tile | Needs you |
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
| `chrome` | `Glass.regular` (or the standard component) | Sidebar, toolbar items |
| `overlay` | System sheets and popovers (glass automatically) | Onboarding, menus |
| `content` | Opaque, never glass | Terminal, lists, search results |

Rules:
- Never put glass on glass.
- Put neighbouring glass in one `GlassEffectContainer`.
- Never tint glass by hand. The only tinted glass is `.glassProminent`, which the system tints with the accent.
- Let content run under the chrome (`.backgroundExtensionEffect()`, scroll edge effects), so the glass has something to refract.

## Space

A 4-point grid.

| Token | pt | Typical use |
|---|---|---|
| `xxs` | 2 | Rows inside the needs-you list |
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
| Grid tile | fills its cell | 350 wide, 380 high (about 20 terminal lines) | none |
| Tile header | 36 high | | |
| Tile edge | 1 pt hairline; 2 pt selected or needs you | | |
| Working light | 160 pt round gradient; halo 4 pt either side at 60%, dark mode only | | |
| Needs-you glow | 6 pt | | |
| Window | 1280 × 800 | 960 × 600 | none |
| Search field (D49) | 260 × 28 | | |
| Search results | 540 wide; rows 44 high | | 480 high list |

**Control heights:** use system control sizes. Toolbar glass controls are `.controlSize(.large)`.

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
| `layout` | `.smooth(duration: 0.35)` | Sessions and messages coming and going |
| `pulse` | opacity 1 → 0.35, 1.2 s ease-in-out, repeating (`.pulse()`) | The working dot, and a Remote Control switch on its way (D34). |
| `beamSpeed` | 400 pt/s along the edge, linear, repeating, at most 60 fps | A working tile's light (D35) |
| `beamFade` | 0.35 s ease-in-out | The light fading in and out as work starts and ends |
| `bloomRise` / `bloomSettle` | ease-out 0.3 s to 0.9, then ease-in-out 0.6 s to 0.45 | A needs-you glow arriving, once |

- **Reduce Motion:** no pulse (the dot, or the Remote Control symbol, holds still at 60% opacity), no working light (a still working-grey hairline instead), and no bloom.
- **No loaders.** No spinners, progress bars or skeletons in Harmonic's own UI. While something loads, show the last result.

## Icons

SF Symbols only. All of these were checked on this Mac. Use hierarchical rendering in toolbars, monochrome in rows, and the project hue for project glyphs.

| Concept | Symbol |
|---|---|
| Website / Video / 3D / Deck / Other folder | `globe` / `film` / `cube` / `doc.richtext` / `folder` |
| New session | `plus` |
| Back to the grid | `square.grid.2x2` |
| Expand / Collapse | `arrow.up.left.and.arrow.down.right` / `arrow.down.right.and.arrow.up.left` |
| Search / Dictate | `magnifyingglass` / `mic` |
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
- 8 pt.
- States: working, needsYou, done, failed, idle.
- The accessibility label is the status word.

**`KeyCap`** · native base: `Text` in a rounded rect
- 18 × 18, radius 6 continuous, 1 pt separator stroke.
- SF Mono 11, `.secondary`.

**`ProjectGlyph`** · native base: `Image(systemName:)`
- The project kind's symbol in the project hue.
- 16 pt in rows, 20 in headers.

**`ProjectRow`** · native base: a sidebar `List` row
- Glyph · name in `bodyStrong` · on hover, + for a new session in it.
- Its sessions follow, one row each (`SessionRow`): status dot · name, indented 16 pt.
- Context menu: New Session, Show in Finder, Remove from ZombieCrew.

**`SessionGrid` / `SessionTile`** · native base: content cards in a scroll view (D24)
- Tiles fill the window (`Tiling.columns`): up to four side by side as tall columns, then even rows (five are three over two, eight are four over four). If a tile would be narrower than 350 pt, the grid drops a column; if shorter than 380 pt (about 20 terminal lines, room for an agent's output above its input box and status line), it scrolls.
- One surface (D36): the header sits on the terminal's background, in the terminal's light or dark, with no divider. No footer.
- Header: status dot · title (keeps its room first) · what it's doing in words, orange when it needs you, red when it failed ("Wants to use Bash", "5-hour limit, resets 7pm") · project, when several are in view, and any agent but Claude; this gives way first · Remote Control and a pin, only while on (D30, D34) · ⋯ menu (Pin, Remote Control, Keep, Show in Finder, Close) · Expand. Double-click the header to expand or collapse.
- ⋯ and Expand show on hover and on the selected tile, fading in with `select`. Right-click has the same actions.
- Body: the live terminal (`SessionTerminal`).
- States (`TileEdge`, D35): default (1 pt separator hairline), selected (2 pt accent line), working (a soft light travels clockwise round the edge; Reduce Motion: a still working-grey hairline), needs you (2 pt orange line with a 6 pt glow that blooms once, then holds). Orange wins over selected; the working light runs over the blue. The header's dot holds still in a tile.
- Scrolling moves the page, except over the selected tile's terminal; ⌥ always moves the page (`GridScroll`, D46).
- Expanded, the same tile fills the window: collapse in place of expand, and no selection line (D49).
- Clicking into a terminal selects its tile, so ⌘↩ and the Session menu act on the one you're typing in.

**`SessionTerminal`** · native base: SwiftTerm view on the text background
- Nothing covers the agent's text: what it's waiting for is in the header (D49).
- After the agent ends, a glass bar at the bottom: what happened · Start Again (`.glassProminent`), which resumes its conversation.
- There's no Harmonic input box; the agent's own prompt is in the terminal.

**Toolbar** · native base: `ToolbarItem`
- Grid (`square.grid.2x2`, with its label), only while a session is expanded · the view's name, with "1 needs you · 2 working · 1 done" under it · the search field · + (⌘T).

**Sidebar** · native base: `List` with selection
- All Sessions (`square.grid.2x2`, count) · Pinned (`pin`, count), only when something is · Projects, each with its sessions, Quick Sessions last (D26, D49).
- The highlighted row is what's on screen: the session when it's on its own, else the set in view.
- Bottom, in this order: a message (`NoticeCard`), the needs-you list, Open a folder… (`folder.badge.plus`).
- Needs you: orange at 10% on a 16 pt card, up to four sessions, each with its name and what it asked. Click one to open it; ⌘J goes to the next.

**`Backdrop`** · native base: `MeshGradient` and `Canvas`
- The window colour, washed with the project's hue from two corners (22% in dark, 10% in light), plus a 1.5 pt dot grid every 24 pt.
- Static. Only behind empty and waiting screens.

**`SessionComposer` / `DraftControls` / `DraftTile`** · a new session before it starts (D28)
- As the grid's last tile (`DraftTile`: accent border, "New session" header, × to cancel). Like a session's tile, one surface on the terminal's background (D36).
- An empty project shows the same tile alone, where one session's tile would be: a 1 pt separator border instead of the accent, no ×, and one `# …` comment line above the prompt saying what a session is (Quick Sessions has its own). No headline, glyph or backdrop: the first session looks like every later one.
- The line: `›` and a plain field in `mono`, on the terminal theme's own background and text colour, so it reads as the terminal it becomes. Placeholder "What do you want to try?". Under it, keycaps for what Return does now ("↩ opens Claude Code" when empty, "↩ starts it") and "esc cancels".
- `DraftControls`, in the result line's place: the project chip (glyph and name, or `tray` and "No project"; a menu of open projects, No Project, and "Guess From What I Type" after a manual pick), then installed agents as capsules with ⌃1–3 keycaps.
- In an empty project the line is all there is, so Esc clears it instead ("esc clears").
- While a draft or search is open, terminals don't take the keyboard back, and no other tile shows the selection border.

**`ClaudeTrustSheet`** · once, before the first Claude session in an untrusted copy (D28)
- Sheet, 560 pt: `heading` "Let Claude Code work in Harmonic's folders" · one `detail` line · a 260 pt terminal running `claude` in Harmonic's folder · "Ask in Each Session" (Esc).
- Closes by itself when Claude records the answer.

**`SearchField` / `SearchResults`** · native base: `NSTextField` in the toolbar, because SwiftUI can't give the keyboard to a field there (D49)
- Glass · placeholder "Search sessions" · ⌘K at the right, replaced by the microphone while it's open. Clicking the microphone listens; it stops when you pause (D50).
- Results: an opaque card under the field, top right, with a hairline and a shadow. All · Open · Closed (Tab moves between them), then headed sections.
- A row: status dot or symbol · name · where it is and what you last asked · when.
- Empty: what needs you, open sessions by last use, the three closed last. Typed: the section with the closest match first. Closed: everything by day, newest first.
- ↑↓ move, Return opens, Esc or a click anywhere else closes.

**`OnboardingView` / `AgentRow`** · the whole window until a project is open
- Backdrop · "Harmonic" in `display` · one line.
- One glass card of rows: symbol · name · version or sign-in state · Ready, Sign in or Install. Install and sign-in run in a terminal sheet.
- Then "Open a folder…" (`.glassProminent`, extra large). A folder can be dropped anywhere.

**`NoticeCard`** · native base: a glass card at the bottom of the sidebar, or of the window when the sidebar is hidden
- Up to six lines · Undo (⌘Z) when the action can be undone. Leaves after 8 s.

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
- A terminal keeps running and keeps its scrollback as it moves between the grid and the whole window: one view per session, handed to whichever host came on screen last.
- Keeping an idea can be undone with ⌘Z. There are no "Are you sure?" dialogs.
- The terminal's ANSI colours are system colours, so agent output looks native in every appearance.
- Reduce Motion, Reduce Transparency and Increase Contrast are each checked in the Gallery.

## Liquid Glass references

- Apple Human Interface Guidelines: Materials, Sidebars, Toolbars, Windows.
- WWDC25: "Meet Liquid Glass", "Get to know the new design system", "Build a SwiftUI app with the new design".
- Xcode documentation: "Applying Liquid Glass to custom views", "Adopting Liquid Glass".
