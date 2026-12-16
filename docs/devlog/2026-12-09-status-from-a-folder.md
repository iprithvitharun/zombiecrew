# Agents tell Harmonic what they're doing by dropping a file in a folder

9 Dec 2026 · M3–M7 · Decisions D16, D23

## The change
The app works end to end: open a folder, describe an idea, and it gets its own copy (a git worktree or an instant APFS clone) and its own agent in a terminal. The result shows up as the agent makes it: a web page, a video, a 3D model. Compare ideas side by side and keep one, with Undo.

- Stills: `assets/2026-12-09-compare-dark.png` (two ideas for a meal planner, one with a dark theme), `assets/2026-12-09-3d-result-dark.png` (Codex made a pen tray 10 mm taller; the STL orbits in place)
- Recording: not made yet. Suggested: type an idea, watch the tab go from Working to Done, the result appear, then Compare and Keep, 20 s.

## The decision
Chose a folder over a server for agent status. Claude's and Codex's hooks run a small `harmonic` script that writes one JSON file per event (prompt, stop, notification) into an inbox. The app watches the folder and deletes each file as it reads it. The first plan was a local HTTP server with a port and a token; a folder needs neither, and only the user's own processes can write to it.

## Craft detail
A blank terminal was the worst moment. Agents run as Harmonic, so the first time one reads your Documents folder, macOS asks for access, and the agent waits silently while the app says "Working". Now if an agent sent to work hasn't said anything after 8 seconds, the idea switches to "Needs you" and says why, without reading a single character of terminal text.

## The number
3,167 lines of Swift for the whole app and its design system, with one dependency (SwiftTerm). 36 tests, running against real git worktrees, real clones and a real local server.

## Snippet
```swift
for await files in FolderWatcher.changes(in: inbox) {
    for file in files {
        guard let event = HookEvent.take(file) else { continue }
        sessions[event.ideaID]?.handle(event.kind)
    }
}
```
