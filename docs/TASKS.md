# Native Harmonic: tasks

Milestones are defined in [architecture.md](architecture.md#milestones). Every milestone ends with a devlog entry ([devlog/](devlog/)). Tick items off as you finish them.

## Optional, before code
- [ ] A few days running one real video project and one website in cmux. Note every time you wish it did something.

## M0 · Foundations
- [x] Design system, architecture, decisions and devlog docs
- [x] `mac/project.yml` (XcodeGen), `mac/.swift-format`, `mac/.gitignore`
- [x] Package with five modules; `swift build` and `swift test` pass
- [x] `HarmonicDesign` tokens: Typography, Spacing, Radius, Palette (status and project hues), Motion, Metrics
- [x] Primitives: `StatusDot`, `KeyCap`, `ProjectGlyph`, with previews
- [x] Gallery window that shows every token and primitive
- [x] App shell builds and launches as "Harmonic Next"
- [ ] Look over the Gallery in light, dark, Reduce Motion, Reduce Transparency and Increase Contrast; fix anything off
- [x] Demo kit: `~/HarmonicDemo/` with `meal-planner`, `trip-video`, `desk-organizer`
- [x] Devlog entries 0–2 (written with stills; screen recordings still to make)

## M1 · Window, with sample data
- [x] `HarmonicCore.Samples`: projects and ideas matching the canvas
- [x] `NavigationSplitView` sidebar with `ProjectRow`s
- [x] Idea tabs in the toolbar: capsules that animate on add and close, ⌘1–9
- [x] Result area with `.backgroundExtensionEffect()` under the sidebar
- [x] `ResultBar` status bar
- [x] `AgentPanel` inspector (replaced by the session grid in M8)
- [x] Menu commands: ⌘O, ⌘T, ⇧⌘W, ⌘1–9, ⇧⌘C, ⌘R, ⌥⌘I; a `Settings` scene
- [ ] Compare with each canvas board, side by side

## M2 · Onboarding
- [x] `AgentDetector`: claude, codex, deepseek (path, version, signed in)
- [x] Onboarding with `AgentRow`s: install and sign-in run in a terminal sheet
- [x] Open a folder (`NSOpenPanel`), drop a folder, open from the Dock or `open -a`; save to `library.json`
- [x] Devlog entry (5)

## M3 · Ideas
- [x] New idea: popover and empty-project card, installed agents with ⌃1–3 (replaced by the prompt line, D28)
- [x] Copies: git worktree on `idea/<slug>`; APFS clone to `<folder>.ideas/<slug>`; say so on `EXDEV`/`ENOTSUP`
- [x] Idea names from the task at once, then from FoundationModels (from the agent itself since D52)
- [x] Close an idea: its copy goes to the Trash, undoable
- [ ] Signposts: new idea under 50 ms, clone under 200 ms

## M4 · Agents
- [x] Add SwiftTerm (pinned) and write its decision entry
- [x] Agent in `LocalProcessTerminalView` via `$SHELL -l -c 'exec …'`
- [x] Claude with `--remote-control "<project> · <idea>"`, resume by session id
- [x] Codex starts and resumes
- [ ] DeepSeek starts and resumes (written like Codex; not installed here, so untested)
- [x] Terminal ANSI palette mapped to system colours
- [ ] Keystroke latency under 16 ms, measured

## M5 · Status
- [x] Hook inbox (D16, replaces the planned `HookServer`); PTY environment
- [x] Claude `--settings` hooks: `UserPromptSubmit`, `Stop`, `Notification`, `SessionStart`, `PostToolUse`
- [x] Codex `notify`, chained to the user's own notify command
- [x] DeepSeek idle detection (untested, see M4)
- [x] Status dots, needs-you ring, Dock badge and bounce
- [x] Liveness check: an agent silent 8 s after launch needs you (D23)
- [x] System notifications with the agent's message, answered in place (D53)

## M6 · Results
- [x] Servers the agent starts, by listening port; localhost links clicked in the terminal
- [x] File watcher (FSEvents): newest video, image, PDF, 3D model or HTML file; plain sites on CSS/JS changes
- [x] `harmonic show <path|url>` script on the PTY's `PATH`
- [x] Pin (saved); middle truncation of paths
- [x] Viewers: `WebView`, `AVPlayerView`, SceneKit for 3D, Quick Look (D22)

## M7 · Compare and keep
- [x] Compare up to four ideas, those with a result first
- [x] Keep: the agent merges (git) or the folder is swapped in (clone); ⌘Z undoes; `.levelChange` haptic
- [x] Devlog entry (5)

## M8 · Session grid (D24)
- [x] Grid of every idea's live terminal, tiled 1 → 3×3, then four across and scrolling
- [x] Focus: terminal with the result beside it in a resizable, hideable pane; tabs in the toolbar
- [x] Layout picker (Grid · Focus · Compare), ⌘↩, ⇧⌘C, ⌥⌘I
- [x] All Sessions in the sidebar; the new-idea form picks a project there
- [x] Start Again once an agent ends; leaving and coming back doesn't restart it
- [x] Clicking into a terminal selects its idea
- [x] Result bar and tabs take clicks again: no background extension under platform views (D25)
- [ ] Try it with six real agents at once on a 1280 × 800 window; check tile headers don't crowd
- [ ] Devlog entry (6)

## M9 · Pinned and quick sessions (D26)
- [x] Pin any session (tile, ⋯ menu, ⇧⌘P); Pinned board in pin order, across projects
- [x] Tiling: up to four side by side, then even rows; 320 pt minimum width drops a column
- [x] Result bar's pin is now a lock
- [x] Quick sessions: "No Project" in the + popover, ⌘N, onboarding link; empty folder per session
- [ ] Reorder pins by dragging tiles
- [ ] Show text files a quick session writes (today only pages, media, PDFs, decks and 3D are results)

## Spike · Ghostty's engine (D27, branch `spike/libghostty`)
- [x] Ghostty draws the terminals through libghostty-spm; SwiftTerm keeps the PTY; `TerminalEngine` default switches between them
- [x] Themes: the user's Ghostty `theme`, else Light and Midnight; `TerminalTheme` default for testing
- [x] Return detected in the kitty keyboard form too (tests)
- [x] `mac/Bench`: six terminals, agent-like, busy and flood workloads, both engines
- [x] Typing, Esc and click-to-focus checked in the app with Codex
- [x] Carry the draw patch: fork iprithvitharun/libghostty-spm, branch `harmonic`, setting `drawsOutputOnRendererThread`, tag `2.2.2026120701-harmonic.1`; measured through Harmonic's own backend
- [ ] Back-pressure: pause the PTY reader when the Ghostty session's backlog passes a high-water mark
- [ ] Keystroke-to-glyph latency measured on screen, both engines
- [ ] Check selection, copy, paste, drag and drop, links, resize and scrollback in Ghostty tiles
- [ ] Build the XCFramework ourselves before shipping (Zig 0.17.1)
- [ ] Replace SwiftTerm's `LocalProcess` with a small `forkpty` reader, back to one dependency

## M10 · New sessions in one step (D28, branch `feat/instant-sessions`)
- [x] + and ⌘T add a prompt-line tile; Return starts, Return on an empty line opens the agent, Esc cancels
- [x] Project guessed from the typed line (`ProjectMatcher`, tests; one-word names need pointing at), shown live on a chip; ⌘N starts with no project
- [x] Codex resumes by its own thread ID; a blank session with no reply opens fresh (tests; checked in the app)
- [x] No agent installed: Return looks again, then says so and keeps the line
- [x] Default agent in Settings, launched even when signed out; ⌃1–3 per session; not-installed agents marked
- [x] Sessions started without a task named from the first prompt their hooks report (tests for both hooks)
- [x] ⌘K Go To, ⌘J next session that needs you, ⇧⌘] / ⇧⌘[
- [x] Ghostty's own app shortcuts cleared in terminals so Harmonic's menus get ⌘T, ⌘K, ⌘J, ⌘↩, ⌘1–9
- [x] One-time Claude trust for Harmonic's folders (`ClaudeTrust`, read-only, tests; `ClaudeTrustSheet`), so new copies don't each ask "trust this folder?"
- [ ] Watch someone answer the trust sheet for real (blocked on 10 Dec by the Documents privacy prompt)
- [ ] Check the Go To palette and draft tile with VoiceOver

## Session details (D30)

- [x] Remove the working timer from the tile header and the result bar
- [x] Claude sessions turn "working" from hooks only, not Return (fixes the stuck timer after `/rename`)
- [x] Tabs follow Claude's `/rename`, read from the transcript
- [x] Remote Control switch per Claude session, in the header and the Idea menu; restarts Claude between turns (now typed in place, D33)
- [x] Save a Claude conversation's ID with its first prompt, so blank sessions restart fresh
- [ ] Check the header button and a real `/rename` in the app by hand (tested through the menu and a seeded library; computer use was off)

## Agents work the app (D31)

- [x] `harmonic sessions`, `projects`, `new`, `pin`/`unpin`, `remote-control`, `add-project`, `help`; no close, keep or typing into sessions
- [x] Requests and replies as files beside the inbox; the app checks each one, caps starts at 5 a minute, and doesn't move your view
- [x] Claude is told about the command with `--append-system-prompt`; the read-only commands run without asking
- [x] Checked in an isolated copy: a real Claude session listed sessions and started one, with Remote Control on
- [ ] Try it from the phone for real: one Remote Control session asked to start two more
- [ ] Later, if Claude doesn't find the command on its own: an MCP server with the same commands

## Remote Control in place (D33)

- [x] The button types `/remote-control` into Claude between turns instead of restarting it; Down and Return pick "Disconnect this session"
- [x] The change is checked in Claude's transcript; unconfirmed, the button goes back and a notice says to do it by hand
- [x] The button follows a `/remote-control` typed by hand; Claude's idle reminder counts as between turns
- [x] Checked in an isolated copy: off, on, off asked for mid-turn, and off after the idle reminder, all with the same Claude process
- [x] The button is lit in the accent while Remote Control is on, and pulses while a switch is on its way (D34)
- [ ] Turn it off and on from the real app's button and watch the phone

## Tile states (D35)

- [x] `TileEdge` in HarmonicDesign: hairline, selected, working light, needs-you glow; the tile's dot holds still
- [x] The working light in Core Animation: even speed round the exact edge, halo in dark mode, staggered starts, 60 fps cap, ignores clicks
- [x] Gallery section with every state; checked in dark and light, over live Ghostty terminals, through a continuous resize, and for CPU
- [ ] Click, scroll and select text in a working tile in the real app
- [ ] Check Reduce Motion and Increase Contrast in the Gallery
- [ ] Later, if wanted: the same states round the terminal in Focus view

## Quieter window, voice, frames, reopen (D36–D39)
- [x] Tiles are one surface; the result is a chip in the header; no footer; buttons on hover and on the selected tile; "2 working · 1 need you" under the title (D36)
- [x] Open a folder by saying it: on-device speech, name match, the default agent for vague requests; microphone entitlement signed in by the release script (D37)
- [x] Ask About This Frame / the Whole Video / This Image: frames saved into the copy's ignored `.harmonic/frames`, path typed into the agent's prompt (D38)
- [x] Recently Closed: ⌘K, ⇧⌘T and the + menu; copies back from the Trash or rebuilt from the branch; conversations resume (D39)
- [ ] Speak into the mic in the real app (needs Prithvi to allow the microphone and speech recognition)
- [ ] Hover over tiles in the real app: the buttons fade in and the chip shifts once, without jitter
- [x] Tiles in light mode
- [ ] VoiceOver: the hidden tile buttons are only in the right-click menu; check that's enough

## M11 · Its own app (D29)
- [x] Name, bundle id, data folder, updates site and analytics key in one file (`mac/Config/Brand.xcconfig`, read through `AppInfo`); Debug builds get neither site nor key
- [x] Updater the Token Receipt way (`Updater`, `UpdateFeed` with tests): silent, checked against our team's signature, installs on quit; Check for Updates… / Restart to Update
- [x] Analytics straight to PostHog's capture API (US): seven events, onboarding line, Settings switch
- [x] `mac/scripts/release.sh` like Token Receipt's; dry run passes; a test build signed and notarized with the `token-receipt` profile
- [ ] Choose the name (Prithvi), then rename: Brand.xcconfig, the `harmonic` helper and `HARMONIC_INBOX`, docs
- [ ] PostHog project (US cloud) and its key in Brand.xcconfig, "Discard client IP data" on
- [ ] Netlify sites `<name>` and `<name>-updates`, filled into Brand.xcconfig; domain at Namecheap like tokenreceipt.app
- [ ] Private source repo with `main` (mac/ and docs/native/ with history; check the history for secrets and work names first)
- [ ] One real update from one release to the next, on a Mac account that's never seen the app
- [ ] Website: download, real recording, privacy page, support contact, SEO (titles, OG image, JSON-LD, sitemap, `index.md` for agents and `llms.txt` like Token Receipt), PostHog
- [ ] App icon (Icon Composer) and wordmark
- [ ] Before the beta says "any kind of project": copy, compare, keep and recover real video, 3D and deck projects (Codex)
- [ ] Import from Harmonic Next's folder, when asked, not automatically
- [ ] `docs/releasing.md` in the new repo, like Token Receipt's
- [ ] Devlog entry once the first release is out
- [ ] Later: Homebrew cask, releases from GitHub Actions

## Rethink: one click back, one search, honest orange (D47–D54)
- [x] App Nap froze every agent while the window was hidden: held off, and measured before and after (D47)
- [x] Orange only for a question, until it's answered; `/clear`, usage limits and stopped turns are quiet (D48)
- [x] Grid and one session, a click each way; result pane, Compare, layout picker and tab strip removed (D49)
- [x] Search in the toolbar; Closed is one list by day (D49)
- [x] Claude Code's own dictation in sessions; the Mac's newer recognizer in search (D50)
- [x] Needs you reads the question: plain-text questions, offers, what a permission is for, Codex's approvals (D51)
- [x] Tabs take Claude's or Codex's own session title (D52)
- [x] A finished session gives up the computer when another needs it (D54)
- [ ] Codex: quitting before its first turn ends loses the task, because it gives its conversation's id only then
- [ ] Speak into search's microphone, and hold Space in a real Claude session (needs Prithvi's voice and the macOS prompt)
- [ ] Live with it for a day at 15 or more sessions

## Projects, memory, helpers, long conversations (D55–D58)
- [x] Quick sessions file themselves under the project they work on (D55)
- [x] Idle sessions sleep; servers are listed, with their memory, and can be stopped (D56)
- [x] `crew helper`: a session that reports back and closes (D57)
- [x] Fresh start from a handover note (D58)
- [x] Sessions with a wake-up scheduled stay awake, and start with the app after a relaunch (D56)
- [x] Permissions say what a command does, not the command (D59)
- [ ] A helper in its own copy with real Claude: tested with a stand-in. Prithvi's own app won't ask about trust, because the folder that holds the copies is trusted already
- [ ] Live with it: are sessions filed right, and does Claude start helpers at the right moments?

## Front desk (D60–D68)
- [x] `crew waiting`, `read`, `wake`, `tell`, `hear`, `closed` and `reopen`, tested with real Claude in auto mode
- [x] Messages wait for a busy session, and wake a sleeping one
- [x] Sessions sleep after 3 hours, and those used since start with the app (D68)
- [x] The app opens again after a crash
- [ ] On the phone: does a session that was woken come back in the same place?
- [ ] Live with it for a week: does it pass things on in the right words, to the right session?
- [x] After two real days: five things at most, a draft doesn't hold up messages, Undo for a removed job (D66)
- [x] A job may leave drafts and update your own pull requests, when you say so (D67)
- [x] The front desk puts sessions to sleep, and closes old ones by itself if your directions say so (D68)
- [ ] D67 in real use: do the drafts stay in Slack, and does it push only what it should?
- [x] Directions, jobs and their rounds, with a lock on sending until a yes (D62, D63), tested with real Claude in auto mode
- [x] A notification that gets through: `crew notify`
- [x] A new conversation every day (D64)
- [ ] The push on a real phone, with Remote Control on
- [ ] Look again at Claude's sandbox for rounds: it would hold scripts too

## Checks before calling v1 done
- [ ] Remote Control shows "<project> / <idea>" in claude.ai/code
- [ ] Our hooks add to `~/.claude/settings.json` hooks rather than replacing them
- [ ] Codex Computer Use still receives `notify`
- [ ] Every budget in architecture.md is met and logged
- [ ] VoiceOver can reach and name every control
