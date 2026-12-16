# Quieter tiles, folders by voice, frames for agents, and closed sessions that come back

16 Dec 2026 · Window, voice, results, sessions · Decisions D36–D39

## The change
- **Tiles (D36):** each tile is one dark card. The footer is gone; a result shows as a small chip next to the title. The buttons appear when you hover or select the tile. The title bar says what's going on: "2 working · 1 need you".
- **Voice (D37):** a mic next to "Open a folder…". Say "Open meal planner repository" and it's in the sidebar. A clear name is matched on the Mac at once; a vague request ("the repo for my desk organizer prints") goes to your agent, which found it in a few seconds.
- **Frames (D38):** under a video, Ask About This Frame and Ask About the Whole Video save a PNG into the session's copy and type its path into the agent's prompt line.
- **Reopen (D39):** closed sessions stay in ⌘K, ⇧⌘T and the + menu for 30 days, and come back with their files and their conversation.

## The decision
Speech stays on the Mac; understanding it is Harmonic's job, then the agent's. A string match settles "meal planner" for free, so the agent only runs when it has to know the user's Mac, once, headless, with `--no-session-persistence` so lookups never clutter `/resume`.

## Craft detail
A closed repo session's worktree is locked before its folder goes to the Trash. Without that, the `git worktree prune` Harmonic runs at launch would forget it, and a folder put back days later would no longer be a working checkout.

## Number
The contact sheet for a 40 s test video: 8 frames, labelled 0:02 to 0:37. Asked about it, Claude Code read "2, 7, 12, 17, 22, 27, 32, 37", matching the counter burned into each frame.
