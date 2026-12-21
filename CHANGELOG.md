# Changelog

Every release of ZombieCrew. The website's changelog and each GitHub release are made from this file, so a release needs its section here first.

## 0.2.4 · 22 Dec 2026

- With more sessions than fit, you can scroll the page from anywhere. Scrolling moves the page unless the pointer is over the session you clicked into, which scrolls its own terminal. Hold **⌥** to scroll the page even there.
- Jumping to a session with **⌘1–9** or **⌘K**, starting a new one, or coming back from an expanded one scrolls the page to it.
- Play what your agent makes, wherever it's saved. When Claude or Codex ends a turn by naming a video, image, PDF, 3D model or page it made, a button with its name appears on the session, like **▶ reel.mp4**. Click it to play the video beside the terminal. Before, only files saved inside the session's own folder showed up.
- ⌘-click a file's path in the terminal to open it beside the terminal too.
- Expanding a session gives its terminal the whole window. The result opens only when you ask for it, and closes with its X or ⌥⌘I.
- A local page whose server has stopped no longer leaves a blank result or keeps new files from showing.
- A message at the bottom of the window no longer disappears at once when it takes the place of another.
- An update that's waiting no longer goes stale. ZombieCrew keeps checking every 4 hours, and if a newer version comes out, it downloads that one in its place. Before, an app left open across several releases installed the first one it saw, so it took two restarts to reach the latest.

## 0.2.3 · 18 Dec 2026

- Sessions with no project now work in their own folder, `~/ZombieCrew`, instead of your home folder. Claude Code asks once whether to trust it and remembers, so new sessions start straight away. It never remembers a Yes for the home folder, so it asked every time.
- Sessions you already have keep working where they are, and ⌘K still brings in conversations started in your home folder.
- A session waiting to start says "Starting…" unless it really is making a copy.

## 0.2.2 · 17 Dec 2026

- With six or more sessions, a new tile no longer garbles: no stray letters at the edge, no repeated status lines. Each agent now starts once its tile has its real size, instead of drawing its first screen for a placeholder size and redrawing over it.
- Tiles stay tall enough for an agent's work: about 20 lines. With more sessions than fit, the grid scrolls instead of squeezing every terminal.
- "Claude Code is asking something" now floats over the top of the tile instead of pushing the terminal down, so the terminal doesn't change size every time an agent asks and answers.

## 0.2.1 · 16 Dec 2026

- Only one copy of ZombieCrew runs at a time. Opening a second one, from another folder or after granting a permission in System Settings, brings the open one forward instead of starting every session twice.
- Updates now come from updates.zombiecrew.app, and the website lives at [zombiecrew.app](https://zombiecrew.app).

## 0.2.0 · 16 Dec 2026

### Works like your terminal
- Sessions now work in the real folder, like a terminal tab: a session in a project works in the project itself, and a session with no project works in your home folder.
- A second session in a project while the first is still open gets its own copy, as before, so ideas tried side by side never collide. The new-session line says so before you start, and its project menu has Work in a Copy for when you want one anyway.
- **⌘K** now also lists your recent Claude conversations from anywhere, including ones started in Ghostty or Terminal. Pick one and it carries on in a tile, in the folder it was started in. One that's still open in a terminal waits until you quit it there.
- It works the other way too: close a tile and `/resume` in a terminal in the same folder finds the conversation.
- Closing a session that works in a real folder only stops its agent: the folder stays exactly where it is.

### The crew command
- The command agents use to start and organize sessions is now `crew`. `harmonic` still works for older conversations.
- `crew new --copy` starts a session in its own copy even when the project's folder is free.

### Also
- Frames saved for agents from a video go in `.zombiecrew/frames`, ignored by git.
- Keep This One is for sessions in a copy, and waits until no session is working in the original folder.

## 0.1.1 · 16 Dec 2026

- A new app icon: the zombie's mouth is now the terminal prompt, `>_`. It's drawn in layers, so macOS lights the window as Liquid Glass and shows the icon properly in the dark, clear and tinted looks.
- The website, with docs and this changelog.

## 0.1.0 · 16 Dec 2026

The first release under the name ZombieCrew. Until now the app was called Harmonic Next.

### Sessions
- A grid of live agent terminals, built on Ghostty's terminal engine. Up to four stand side by side; more split into even rows.
- Every session works in its own copy of the project: a git worktree on its own branch for a repository, an APFS clone for any other folder.
- **⌘T** adds a session as a new tile, already focused. Type the task and press Return; the project is guessed from what you type.
- **⌘N** starts a session with no project, in its own empty folder.
- Claude Code, Codex and DeepSeek. Pick the default in Settings, or press **⌃1–3** on a new session's line to pick another for that one.
- Restarting the app resumes every agent's own conversation.

### Watching the crew
- A soft light runs round a tile's edge while its agent works. The edge turns orange when an agent needs you.
- **⌘J** jumps to the next session that needs you. **⌘K** goes to any session or project by name.
- The window's subtitle says what the sessions in view are doing, like "2 working · 1 need you".
- **Pinned** gathers the sessions you pin (**⇧⌘P**) from any project into one board. **All Sessions** shows every one.

### Results
- A session's result shows as a chip in its tile. **⌘↩** focuses on one session, with its result beside the terminal.
- **⇧⌘C** compares results side by side, and Keep This One keeps the one you like.
- Under a video, Ask About This Frame and Ask About the Whole Video save frames into the session's copy and point the agent at them. Images get Ask About This Image.

### Agents and your phone
- Remote Control per Claude session, on by default: carry on the same conversation from your phone.
- Tabs take the name you give a Claude session with `/rename`.
- Agents can start, list and pin sessions with the `harmonic` command on their `PATH`, so a Claude session on your phone can start more.

### Coming back
- Closed sessions come back for 30 days, with their files and their conversation. **⇧⌘T** reopens the last one; **⌘K** searches them.
- **⌥⌘O** opens a folder by saying its name. Speech is recognised on the Mac, and anything unclear is handed to your agent to find.

### Updates
- ZombieCrew checks for updates and installs a new version when you quit, or straight away from Restart to Update. It only accepts a download signed by the same Developer ID.
