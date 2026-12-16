# Ask a session to start more sessions

13 Dec 2026 · Agents · Decision D31

## The change
A Claude session can now work the app it runs in. Ask it "start three sessions to try a dark header, a bigger logo and a shorter tagline" and it runs `harmonic new` three times. Three new tiles appear in the grid, each with its own agent and its own copy of the project. Because new Claude sessions start with Remote Control, this works from the phone too: ask one session, and the new ones show up on the phone beside it. It can also list sessions with their status, pin them, switch Remote Control and add a folder as a project. It can't close a session or type into one: you do that.

- Stills: none yet. Suggested: the grid with one session's terminal showing `harmonic new …` and the new tile appearing beside it.
- Recording: not made yet. Suggested: on the phone, ask one session for two more, then cut to the Mac grid, 15 s.

## The decision
Chose a plain shell command over an MCP server. The `harmonic` command was already on every agent's `PATH` for `harmonic show`, so the agent gets new commands with nothing new to install, sign or start. Codex, asked to argue against the plan, pointed out that the caller's ID in a request is just a claim any program could make. So the app checks every request itself. It caps starts at five a minute, and it left out the commands that can lose work: close, keep, and typing into another session. Prithvi kept closing out of it.

## Craft detail
A session started this way doesn't move your view or your selection. The grid's selected tile is the one whose terminal has the keyboard, so selecting the new one would take the keyboard away from whatever you were typing. The new tile just appears, and a notice at the bottom says which session started it.

## The number
Under half a second from pressing Return on `harmonic sessions` to the answer (0.28–0.47 s measured). Most of it is the folder watcher's 0.3 s latency.

## Snippet
```swift
// Unselected scopes show their newest session, so hold on to the one in view.
if !showing, let scope, selectedIdeaIDs[scope] == nil, let shown = selectedIdea {
    selectedIdeaIDs[scope] = shown.id
}
update(project.id) { $0.ideas.append(idea) }
```
