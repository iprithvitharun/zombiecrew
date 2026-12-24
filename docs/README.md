# Harmonic, rebuilt: a native Mac app

Direction set on 9 Dec 2026. It replaces the earlier plan to put terminal tabs into the Tauri app, which is in commit a4de509 if you need it.

- **Design system:** [design-system.md](design-system.md) has the principles, type, colour, glass, space, motion, icons and components.
- **Architecture:** [architecture.md](architecture.md) has the modules, state, concurrency, persistence, performance budgets and milestones.
- **Decisions:** [decisions.md](decisions.md) logs every decision with why, what was turned down and when to revisit.
- **Devlog:** [devlog/](devlog/) explains how each milestone becomes a design engineer post.
- **Task list:** [TASKS.md](TASKS.md).
- **Canvas:** https://claude.ai/artifact/CQuTSfiuBatdJXEKoET3ah (private to Prithvi). The "Native rebuild (9 Dec)" page has clickable screens for a website idea, a video idea, compare-and-keep and first launch. Their source is in [screens/](screens/).

## Why this should exist

Several tools already run several coding agents side by side:

- cmux (a native Ghostty-based terminal with vertical tabs, attention rings and a scriptable browser);
- the agent makers' own desktop apps;
- T3 Code and Conductor.

All of them are built around code.

**The gap:** not every project is code. Videos, 3D prints, websites and decks get made with agents too, and no tool lets you try three ideas for something, see each result and keep one.

**Harmonic is the Mac app for that:**

1. Open a project of any kind.
2. Start ideas side by side, each with its own agent and its own copy of the project.
3. Judge them by what they produce, and keep the one you like.

## The product

| Part | What it is |
|---|---|
| **Project** | Any folder: a code repo, a video project, a 3D print, a deck. Projects live in the sidebar and in ⌘O and recent projects, not in tabs. |
| **Idea** | A tab inside a project. Each idea has its own copy of the project and its own agent session. One goal per idea ("Make the intro punchier", "Try a dark hero"). |
| **Quick session** | A session with no project. The agent runs in its own empty folder (D26). |
| **New session** | + or ⌘T: a prompt line in the grid. Its project is guessed from what you type, else the one in view (D28). Return on an empty line just opens the agent. |
| **Helper** | A session another session started for a piece of its work. It reports back and closes (D57). |
| **Pinned** | A board of the sessions you pinned, from any project, side by side (D26). |
| **Agent** | The agent's own CLI (Claude Code, Codex, DeepSeek) running in a terminal. The main view is a grid of every idea's terminal; one can fill the window (D24, D49). ⌘-click a file it made to open it. |
| **Status** | One plain line per idea, such as "Working", "Needs you", "Done · not on GitHub yet" or "Saved 2 min ago". Orange only when its agent asks you something (D48). |
| **Search** | A field in the toolbar (⌘K) for every session, open or closed, project and folder (D49). |
| **Onboarding** | Find installed agents, install and sign in to any that are missing, then open a folder. This is the one part carried over from today's Harmonic. |

**Not in the app:**
- Commit, push, PR and merge buttons. The agent does git when you ask it to.
- Build or ship buttons.
- A code editor.
- Harmonic's own chat view.
- Anything specific to one kind of project.

## Decisions, and the case against each

These were argued both ways on 8–9 Dec. Each one keeps only what survived.

**1. Onboarding auto-detects agents.**
- Detecting agents alone saves a few seconds, once.
- The value is taking someone with nothing installed to a working, signed-in agent. Detection is the first step of that.

**2. Projects in the sidebar, ideas as tabs.**
- Tabs inside tabs confuse people, and projects are long-lived. So a project is not a tab.

**3. "Idea", not "branch".**
- A branch only exists in git, and a video project usually isn't a repo.
- The app makes the right kind of copy underneath (see Ideas and copies, below).
- Ending an idea is "Keep this one", not "merge". You can't merge two videos.

**4. No git buttons.**
- Agents do git when asked.
- The button was never the value; knowing the state was. That's why each idea keeps a status line.
- The app still does the one thing a single agent can't, because it can't see the other tabs: combining two finished ideas. It hands that job to an agent.

**5. Nothing project-specific.**
- Fixed buttons stop meaning anything once a project isn't a website.
- The app knows one thing about every project: what it produced.

**6. The result pane, not browser tabs.**
- Removed on 24 Dec 2026 (D49). Kept here for the reasoning.
- A built-in browser is a worse Chrome, so it isn't a goal.
- The result pane shows web pages only because some ideas produce them.
- It earns its place once the agent can see it too (task 6).

**7. Native Swift, not a fork of a terminal or of VS Code.**
- A terminal can't show a video, so it's a component, not the base.
- cmux is copyleft, so forking it means publishing this app's source under the same licence.
- A VS Code fork is the heaviest option, built around an editor that isn't wanted, and it has to be rebased every release.

**8. The agents' own terminals, in a grid; the result beside one.**
- A homemade chat falls behind every agent release. Today's `ChatPanel.tsx` is about 2,000 lines.
- The first build made the result the main view, with the terminal in a side column. In use, the result took the room, and only one agent showed at a time (D24).
- So the main view tiles every idea's terminal, up to 3×3 before it scrolls. Each tile shows its result in one line; clicking it opens Focus, the terminal with the result beside it.

## Tech

These were checked against this Mac on 9 Dec 2026: macOS 27.2.1, Xcode 27.2, Swift 6.4.2, MacOSX27.2 SDK.

**Platform:**
- **App:** SwiftUI, with AppKit where SwiftUI falls short.
- **Deployment target:** macOS 26, the first version with Liquid Glass. Put 27-only APIs behind `if #available(macOS 27, *)`.
- **Code location:** a new Xcode project in `mac/` on this branch. Move it to its own repo if the direction holds.
- **Identity:** bundle id `build.harmonic.next`, display name "Harmonic Next" while prototyping. Data lives in `~/Library/Application Support/Harmonic Next/`. Never touch `~/Harmonic` or the installed app's keychain items (`build.harmonic.app`).

**Terminal:**
- Start with [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) (MIT). Its `LocalProcessTerminalView` runs a process in a PTY and draws it.
- Move to Ghostty's engine later only if typing or redraws feel slow. libghostty-vt reached 1.0 (MIT) in November 2026, but it only covers terminal state, so drawing is ours.
- **Spike, 10 Dec (D27, branch `spike/libghostty`):** the full libghostty, through libghostty-spm, does draw (Metal, on its own thread) and ships 485 themes. Ghostty is the default engine on that branch; `mac/Bench` measures both engines with six streaming terminals.

**Result pane:**

| Result | Framework |
|---|---|
| Web pages | SwiftUI `WebView` and `WebPage` (WebKit) |
| Video | AppKit's `AVPlayerView` (AVKit). SwiftUI's `VideoPlayer` crashes on macOS 27.2 (D22). |
| 3D models | SceneKit through Model I/O, with orbit. `Model3D` isn't on macOS (D22). |
| Images, PDFs and most other files | Quick Look's `QLPreviewView`, wrapped in `NSViewRepresentable`. SwiftUI's `.quickLookPreview` is a modal panel, so it doesn't work inline. |

**Liquid Glass and everything visual:** see [design-system.md](design-system.md). Modules and data flow: see [architecture.md](architecture.md).

**Names:** each tab takes the title its own agent gives the session (D52).

## How ideas work

### Ideas and copies

**Git repo:**
- `git worktree add` on a new branch `idea/<slug>`, in `Application Support/Harmonic Next/Worktrees/<project>/<slug>`.
- "Keep this one" asks an agent to merge the branch into the base branch, and it resolves any conflicts.

**Any other folder:**
- An APFS clone, using `clonefile(2)` or `cp -c -R`. It's instant and uses no extra disk until files change.
- Clones only work within the same APFS volume, so put the copy next to the original: `<folder>.ideas/<slug>`.
- "Keep this one" moves the original to the Trash, where it can be recovered, and renames the copy in its place.

**Open question:** video projects often live on exFAT external drives, which can't clone. The fallback is probably ideas sharing the folder while the agent works on a copy of the project file. Decide when we hit it.

### Agents

**Starting a session:**
- Each idea runs the agent CLI in a PTY in the idea's folder, through `$SHELL -l -c 'exec …'` so the user's `PATH` (nvm, Homebrew) loads.
- **Claude:** `claude --remote-control`, so a Claude session can be opened from the phone through Claude's Remote Control. Each session has its own switch (D30), which types Claude's own `/remote-control` between turns, so the conversation stays as it is (D33).
- **Codex:** `codex`; reopen with `codex resume <thread id>` from its turn-complete notification. Older ideas without one use `codex resume --last`, which Codex limits to the current folder (`--all` lifts that).
- **DeepSeek:** `deepseek "<task>"`; reopen with `deepseek resume --last` (its CLI is a Codex fork).

**Resuming:** store Claude's session id from its `SessionStart` hook. Reopen with `claude --resume <id>`. With no id, Claude never started, so it starts the task again.

**Status from hooks, never by parsing the agent's output:**
- Put `HARMONIC_IDEA_ID`, `HARMONIC_HOOK_URL` and `HARMONIC_HOOK_TOKEN` in the PTY's environment.
- The hook endpoint listens on 127.0.0.1 on a random port, with a token made fresh at each launch.
- **Claude:** `--settings <file>` with these hooks:
  - `UserPromptSubmit` → working;
  - `Stop` → done;
  - `Notification` → needs you, and its message becomes the notification text;
  - `SessionStart` → stores the session id.
- **Codex:** `-c notify=[…]`. Prithvi's `~/.codex/config.toml` already sets `notify` for Codex Computer Use, so our helper must call that command too.
- **DeepSeek:** treat about 3 seconds without output after input as idle.
- Check that our `--settings` hooks add to the user's own hooks rather than replacing them.

**Detecting agents:** port the logic from the Tauri app:
- `claude_bin()` and `detect()` in `src-tauri/src/claude.rs`;
- `codex_bin()` in `codex.rs`;
- `deepseek_bin()` in `deepseek.rs`.

They check fixed install paths (`/opt/homebrew/bin`, `/usr/local/bin`, `~/.local/bin`, `~/.npm-global/bin`), then the version and sign-in state.

### What the result pane shows

> Removed on 24 Dec 2026 (D49). Kept here for the reasoning.

1. **A local web address** the idea's terminal printed (`http://localhost:<port>` or `127.0.0.1`) opens as a web page. This is the only place we read terminal output.
2. **Files:** the app watches the idea's folder with FSEvents and shows the newest output of a known type: `.mp4`/`.mov`, images, `.pdf`, `.usdz`/`.obj`/`.stl`, `.html`.
3. **The agent decides:** a tiny `harmonic` command on the PTY's `PATH` lets the agent pick what to show, e.g. `harmonic show out/final.mp4` or `harmonic show http://localhost:5173`.
4. **Pinning:** the user can pin a result so it stops switching.

**Later:** an MCP server so the agent can see the result pane (screenshot) and click in web results, to check its own work.

### Agents working the app

The same `harmonic` command lets an agent list, start and organize sessions (D31), so you can ask a Claude session, even one open on your phone, to "start three sessions to try X, Y and Z":

- `harmonic sessions` and `harmonic projects` list what's there, with each session's status.
- `harmonic new [--project NAME | --quick] [--agent claude|codex|deepseek] [--no-remote-control] "TASK"` starts a session, in the caller's project unless told otherwise. New Claude sessions open from the phone, like any other.
- `harmonic pin`, `unpin`, `remote-control SESSION on|off` and `add-project FOLDER`.
- No command closes, keeps or types into a session: you do that in the app.

Claude is told about the command when it starts; other agents can use it when you ask. `harmonic help` lists everything.

## Out of scope for the first build

- A background service that keeps agents alive across app restarts.
- Harmonic-drawn permission buttons; agents handle permissions in their own UI.
- Windows and Linux.
- Licensing and payments.
- An auto-updater.

## Open questions

- Which permission mode do agents start in? Today's app runs Claude with `--dangerously-skip-permissions`.
- When ideas live on exFAT drives (see Ideas and copies), what's the fallback?
- When you compare video ideas, should playback stay in sync?
- Should the name stay "Harmonic", with this replacing the Tauri app when ready?
