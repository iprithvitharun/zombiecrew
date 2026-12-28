# Harmonic architecture

**Stack:** Swift 6 language mode on Swift 6.4, Xcode 27.2, macOS 26 deployment target.

Why each choice was made is in [decisions.md](decisions.md).

## Layout

```
mac/
  project.yml              XcodeGen spec. Harmonic.xcodeproj is generated from it and not committed.
  .swift-format            Formatting rules (swift format ships with the toolchain)
  App/                     The "Harmonic Next" app target: composition only
    HarmonicApp.swift      @main: scenes, windows, menu commands
    Gallery/               The design system's home: every token and component, every state
    Resources/             Assets.xcassets (AccentColor, AppIcon), Localizable.xcstrings
  Packages/                One local Swift package, several modules
    Package.swift
    Sources/
      HarmonicDesign/      Tokens and components. No app logic. Depends on nothing.
      HarmonicCore/        Domain models and persistence. No UI.
      AgentKit/            Find agents, launch them, receive hook events, report status
      Workspace/           Make copies for ideas (worktree or APFS clone), keep one, watch files
    Tests/                 Swift Testing suites, one per module
```

## Dependency rule

Arrows point down only. Nothing imports upward or sideways.

```
                 App (Harmonic Next)
        ┌──────────┬──────────┐
     AgentKit   Workspace   HarmonicDesign
        └──────────┴──┐
                 HarmonicCore
```

- `HarmonicDesign` imports nothing of ours, so the Gallery and previews render with no app logic.
- It defines display types such as `StatusDot.Status`. `HarmonicCore` defines domain types such as `IdeaStatus`. The App maps one to the other.
- `HarmonicCore` imports only Foundation.

## State and data flow

**Models:** Observation (`@Observable`). No Combine, and no third-party state libraries.

**`Library`** (`@MainActor @Observable`):
- holds projects and ideas;
- holds what's on screen: `scope` (Pinned, All Sessions or one project), `layout` (the grid, or one session on its own, D49), and the selected idea per scope;
- keeps sessions with no project in a project of kind `quick`, made the first time one starts; each of its ideas gets an empty folder in `Quick Sessions/` (D26);
- loaded from and saved to disk;
- one per app, passed down with `.environment(library)`.

**`IdeaSession`** (`@MainActor @Observable`), one per open idea, holds the runtime state:
- status, and how long it's been in it;
- what it's waiting for, or why it stopped, in a few words;
- the terminal process;
- the Claude session id.

**Terminals:** one SwiftTerm view per idea, owned by its session. Views host it with `TerminalHost`; the host that came on screen last takes it, so the agent keeps running and keeps its scrollback between the grid and the whole window. Clicking into a terminal selects its idea (the host watches the window's first responder).

**Services** live in the packages as small value types and enums:
- `Agents` finds installed agents and whether they're signed in.
- `Launch` builds each agent's command; `Hooks` installs the helper script and reads the inbox.
- `Copies` makes, discards and keeps copies.
- `FolderWatcher` turns FSEvents into an `AsyncStream`.

Sessions consume their streams on the main actor.

**Views:**
- Views read models and call methods on them. No logic in views.
- Every view is previewable with sample data from `HarmonicCore.Samples`.

## Concurrency

- Swift 6 language mode with complete strict concurrency, in every target.
- The app target uses default main-actor isolation (`SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`) with approachable concurrency on.
- The packages keep the default (nonisolated). Types are `Sendable`, and actors are explicit.
- No `DispatchQueue` in new code. Slow work (git, cloning, `lsof`, agent detection) runs off the main actor through `Shell`, which has a timeout.

## Persistence

**Format:** Codable JSON in `~/Library/Application Support/Harmonic Next/`:
- `library.json`: projects, ideas, hues, each idea's agent and session id, and a `schemaVersion`.
- `bin/harmonic`: the helper script hooks call.
- `hooks/claude-settings.json`: the hooks file passed to Claude with `--settings`.
- `inbox/`: one JSON file per hook event, read and deleted as it arrives.

**Writing:**
- Writes are atomic and batched 300 ms after the last change.
- No SwiftData or Core Data.

**Where copies live:**
- Git worktrees: `Application Support/Harmonic Next/Worktrees/<project>-<id>/<idea>`.
- APFS clones: `<folder>.ideas/<idea>`, next to the original.

## Agents

**Launching:**
- Each idea runs its agent in a SwiftTerm `LocalProcessTerminalView`, inside the idea's folder.
- It runs through `$SHELL -l -c 'exec <agent> …'`, so the user's `PATH` loads.
- Harmonic owns the process tree. In v1, agents stop when the app quits.

**Status from hooks, through an inbox folder (D16):**
- Each idea's terminal gets `HARMONIC_IDEA_ID` and `HARMONIC_INBOX` in its environment, and the helper's folder on its `PATH`.
- A hook runs `harmonic <event>`, which writes one JSON file into the inbox. `Library` watches the inbox with FSEvents, reads each file, deletes it, and hands the event to the matching `IdeaSession`.
- No server, port or token: only the user's own processes can write there.
- Claude gets hooks through `--settings` (D48, D51): `UserPromptSubmit`, `PostToolUse` and `PostToolUseFailure` (working), `PermissionRequest` (needs you, and what for), `Stop` (done, a question, or still working while its own agents run), `StopFailure` (a limit or an error), `Interrupt` (idle), `Notification` (needs you, for a Claude without `PermissionRequest`), `SessionStart` (session id, and `/clear`).
- `HookEvent` turns each file into one plain event. `TurnState` turns events and keys into a status; nothing else decides one. `ClosingQuestion` finds the question a message ends with.
- Codex gets `-c notify=[harmonic, "codex-notify", …]`. The helper records the event, then runs the user's own notify command with the same payload. Its approvals come as desktop notifications (OSC 9), which Ghostty passes on. Going quiet for 3 s while working means it was stopped.
- After each use of the computer, a second hook runs `crew computer`. If another session has it, the app frees it (D54, `Library+ComputerUse.swift`).
- `PostToolUse` also names the files Claude changes, which `WorkTally` counts to file a session under its project (D55, `Library+Filing.swift`). `Stop` carries Claude's last message, which is a helper's answer (D57, `Library+Helpers.swift`).
- DeepSeek has no hooks. Its status comes from the terminal going quiet for 3 s after work starts (output volume only, never the text).

**Asleep:** an idle session's agent is stopped and its `IdeaSession` kept, so the tile stays. Opening it resumes the conversation (D56, `Library+Sleep.swift`).

**Servers:** `Servers` reads each process's environment, parent and listening ports from macOS, and goes only by the session ID it finds there (D56).

**Fresh start:** `Handover` holds both prompts and keeps the note out of git. The agent restarts with the note as its task (D58, `Library+FreshStart.swift`).

**Front desk and jobs:** `Library+FrontDesk.swift` passes messages on. `Library+Jobs.swift` keeps the times and looks after rounds: a round's `Stop` carries its report. `AgentLauncher.Voice` says who a prompt comes from: by the words the app puts before its own, and otherwise by whether you've typed in that session. `TurnVoice` keeps that for each turn and what it started (D60, D62, D63).

**The lock:** a round's settings add a `PreToolUse` hook that runs `crew guard`. The app answers from `RoundGuard`. For the shell, `ShellCommands` takes a script apart and `ShellGuard` judges each command in it (D63).

**Liveness check:** if an agent that should have started work hasn't sent a hook or printed anything 8 s after launch, the idea says it needs you. The usual cause is a macOS privacy prompt or the agent's own trust question.

**App Nap:** while a terminal runs, the app holds a `ProcessInfo` activity, or macOS slows the hidden app until every agent stalls on its output (D47).

**Links:** ⌘-click in a terminal goes through `LinkedFile`, which finds the file and opens it in its own app. Anything that could run is only shown in Finder (D49).

## Copies

**Git repos:**
- Use the `git` CLI through `Process`, not libgit2, so the user's git config, credentials and hooks apply.
- Commands: `git worktree add -b idea/<slug> <path>`. "Keep" asks the idea's agent to merge.

**Other folders:**
- `clonefile(2)` from Darwin.
- If cloning fails with `EXDEV`/`ENOTSUP` (another volume, or exFAT), stop and ask. Never copy 20 GB silently.

## Search

`Search` (in the App, D49) lists open sessions, closed ones, Claude conversations from other terminals (`ClaudeConversationIndex`), projects and folders. `SearchMatch` scores a name; `FolderMatcher` finds folders, and never looks where macOS would ask for permission. `Dictation` turns speech into its text on the Mac (D50).

## Dependencies

| Dependency | Why | Added in |
|---|---|---|
| SwiftTerm (MIT), pinned to a release | Terminal emulation and PTY | M4 |

M0 to M3 have no dependencies. Every new dependency needs an entry in `decisions.md`.

## Tooling

- **Project:** `cd mac && xcodegen` generates `Harmonic.xcodeproj`. Open that, run "HarmonicNext".
- **Packages:** `cd mac/Packages && swift build && swift test`.
- **Format:** `xcrun swift-format format -i -r mac` with `mac/.swift-format`.
- **Logging:** `Logger(subsystem: "build.harmonic.next", category: "<Module>")`.
- **Signposts** (`OSSignposter`) around launch, idea creation, and copy, so budgets are measured in Instruments, not guessed.
- **Tests:** Swift Testing (`import Testing`) for HarmonicCore, Workspace, and AgentKit. UI is checked in previews and the Gallery.
- **Signing:**
  - Every build is signed with the Developer ID and the hardened runtime, so macOS keeps the folder access you gave it across rebuilds (D32).
  - No App Sandbox, because Harmonic launches the user's own CLIs and edits their project folders.
  - Notarization comes at release (`mac/scripts/release.sh`, D29).

## Performance budgets

Measured with signposts and posted in the devlog when they move.

| Moment | Budget |
|---|---|
| Cold launch to an interactive window | < 500 ms |
| Warm launch | < 200 ms |
| Return on a new session's line → tile visible | < 50 ms. The copy finishes in the background. |
| APFS clone of any size | < 200 ms |
| Keystroke → glyph in the terminal | < 16 ms |
| Idle CPU with no agent working | ~0% |
| Harmonic's own memory with 5 ideas open (agents not counted) | < 150 MB |

## Milestones

Each milestone ends with a devlog entry (see [devlog/](devlog/)).

| | Milestone | Done when |
|---|---|---|
| M0 | Foundations | Design tokens and primitives in code, Gallery window, app shell, package builds and tests pass |
| M1 | Window | Sidebar, idea tabs, agent panel and status bar, all with sample data, matching the canvas |
| M2 | Onboarding | Real agent detection, install and sign-in rows, open a folder |
| M3 | Ideas | New idea makes a real copy (worktree or clone) and a tab |
| M4 | Agents | Agent CLIs run in SwiftTerm, Remote Control for Claude, resume |
| M5 | Status | Hook server, status dots, rings, notifications, Dock badge |
| M6 | Results | Localhost, file watching, `harmonic show`, pin (removed in D49) |
| M7 | Compare and keep | Compare grid (removed in D49), keep with merge or folder swap, undo |
