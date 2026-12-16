# Devlog: building Harmonic in public

Every milestone, and every decision worth explaining, becomes a short entry here. Each entry then becomes a post written from a design engineer's point of view: the design and the code behind it, not just a pretty screen.

## What every entry has

1. **The change.** A 10–20 second screen recording, or a before/after pair.
2. **The decision.** What we chose, what we turned down and why. Link the `decisions.md` entry.
3. **One craft detail.** The thing nobody notices but everyone feels: a curve, a timing, a corner, an edge case.
4. **One number.** Milliseconds, megabytes, lines deleted, tokens in the system.
5. **One snippet.** At most 10 lines of Swift that show how it's built.

Leave out anything that isn't one of these. One clear point per post.

## Files

- **Entries:** `devlog/YYYY-MM-DD-short-slug.md`, using the template below.
- **Stills:** `devlog/assets/` as PNG, each under 500 KB.
- **Recordings:** `~/Movies/Harmonic devlog/`. Not committed.

## Capture kit

So every post looks like the same product:

- **Demo projects:** keep them in `~/HarmonicDemo/` (`meal-planner`, `trip-video`, `desk-organizer`), so paths in recordings are short and tidy.
- **Window:** 1280 × 800. Record light and dark when the change touches colour or glass.
- **Desktop:** default wallpaper, Do Not Disturb on, no other windows.
- **Design system:** use the Gallery window (Debug menu) for token and component shots.

## Never show

- Real work repo names, company names or customer data.
- Tokens, keys, emails, or a real home folder path. Use `~/HarmonicDemo`.
- Anything from the old Tauri app's private data in `~/Harmonic`.

## Turning an entry into posts

Ask for the `personal-brand` skill with the entry's file. It writes the LinkedIn post, the X post or thread, and a Reel script from it.

## Template

```markdown
# <What changed, in plain words>

Date · Milestone (M0–M7) · Decision D<n>

## The change
<one or two sentences> · recording: <file name in ~/Movies/Harmonic devlog/>

## The decision
Chose <x> over <y> because <reason>.

## Craft detail
<the thing nobody notices>

## The number
<metric and how it was measured>

## Snippet
<≤10 lines of Swift>
```

## Planned entries

| | Entry | Shows |
|---|---|---|
| 0 | [Designing the system before the app](2026-12-09-system-before-the-app.md) (written) | The design system canvas page: type, colour, glass tiers, motion, components |
| 1 | [The whole Xcode project is a 59-line YAML file](2026-12-09-project-as-yaml.md) (written) | `project.yml`, the module graph, the downward-only dependency rule |
| 2 | [Design tokens in Swift, guarded by tests](2026-12-09-tokens-and-gallery.md) (written) | `HarmonicDesign` tokens and the Gallery window |
| 3 | Why there's no brand colour | D6: the system accent, status colours, project hues that avoid them |
| 4 | Glass only where it floats | D8: chrome versus content, with a side-by-side of doing it wrong |
| 5 | [Agents tell Harmonic what they're doing by dropping a file in a folder](2026-12-09-status-from-a-folder.md) (written) | The working app; D16 inbox instead of a server; the 8 s liveness check |
| 6 | A 3D print file, orbiting in place | D22: SceneKit through Model I/O, and why print files need their normals recomputed |
