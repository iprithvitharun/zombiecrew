# Decisions

Every decision that shapes Harmonic, why it was made, what was turned down, and what would make us look again. Each entry is short enough to be its own devlog post.

To add one, use the next number. To reverse one, don't delete it: write a new decision that replaces it, and say so in both.

## Product

**D1 · A native Swift app** (9 Dec 2026)
- **Decision:** SwiftUI, with AppKit where needed.
- **Why:**
  - It's the lightest and fastest option.
  - Pages, video, 3D and file previews come free from the OS.
  - Liquid Glass is first-class.
- **Rejected:**
  - Keeping Tauri: a web view, and less native.
  - A VS Code fork: heavy, built around an editor nobody wants here, and it needs a rebase every release.
  - Forking cmux: copyleft, and a terminal can't show a video.
- **Revisit when:** Windows or Linux matters.

**D2 · Ideas, not branches** (9 Dec 2026)
- **Decision:** the unit is an idea, with its own copy of the project and its own agent.
- **Why:** branches only exist in git, and a video project usually isn't a repo.
- **Rejected:** branch tabs.
- **Revisit when:** never. This is the product.

**D3 · The result is the hero** (9 Dec 2026)
- **Decision:** the result fills the window, and the agent's own terminal sits beside it.
- **Why:**
  - People judge an idea by what it made.
  - A raw terminal as the main view scares designers.
  - A homemade chat falls behind every agent release.
- **Rejected:** a chat view (the old Harmonic), or the terminal as the main view.
- **Revisit when:** testing shows people never look at the result pane.
- **Replaced by D24** (9 Dec 2026): in use, the result took the room people needed for watching several agents at once.

**D4 · No git, build or ship buttons** (9 Dec 2026)
- **Decision:** agents do git when asked. Harmonic shows the state in plain words.
- **Why:**
  - Prithvi never used the buttons.
  - They mean nothing in non-code projects.
- **Rejected:** a button bar per project type.
- **Revisit when:** people keep asking the agent for the same action over and over.

**D5 · Undo instead of confirmation** (9 Dec 2026)
- **Decision:** keeping an idea is undoable with ⌘Z, and replaced copies go to the Trash.
- **Why:**
  - Confirmation dialogs train people to click Yes.
  - Undo is the Mac way.
- **Rejected:** "Are you sure?" dialogs.

**D24 · Sessions in a grid; the result opens beside one** (9 Dec 2026, replaces D3; tile footer changed by D36)
- **Decision:**
  - The main area opens on a grid of every idea's live terminal. Up to four stand side by side as tall columns; more split into even rows (eight are four over four). A narrow window drops columns rather than squeeze a terminal under 320 pt.
  - Each tile shows its result as one line. Clicking that line opens Focus: one idea's terminal on the left, its result on the right in a pane you can resize or hide.
  - Compare stays as the third layout, for judging results side by side.
  - An "All Sessions" row in the sidebar tiles every idea across every project.
- **Why:**
  - Prithvi runs about six agents at once, and wants to see them all.
  - With the result as the hero, the terminal got a thin strip, and only one idea showed at a time.
  - Watching an agent work is how you notice it needs you; a status dot alone isn't enough.
- **Rejected:**
  - Keeping the result as the hero with a grid toggle: the grid is the everyday view, so it's the default.
  - A grid of result-plus-terminal tiles: both halves get too small to use.
- **Revisit when:** people mostly work on one idea at a time.

**D26 · Pinned sessions, and sessions with no project** (9 Dec 2026)
- **Decision:**
  - Any session can be pinned (tile header, ⋯ menu, ⇧⌘P). "Pinned" at the top of the sidebar tiles every pinned session, from any project, in the order they were pinned.
  - A session doesn't need a project. "No Project" in the new-idea form, or File › New Quick Session (⌘N), runs the agent in its own empty folder under Quick Sessions. Quick sessions can be pinned, closed (to the Trash, with Undo) and focused like any other, but not kept or compared.
  - The result bar's "keep showing this result" became a lock, so "pin" means one thing.
- **Why:**
  - Prithvi works across several projects and collaborations at once and wants one board of the sessions that matter right now. All Sessions shows everything; Pinned shows the ones chosen.
  - Some agent work isn't about a project: a question, a script, a one-off file.
- **Rejected:**
  - "Eagle's-eye view": vivid, but it needs explaining; "Pinned" is the Mac's word (Safari, Notes, Finder).
  - Running a quick session in the home folder: the agent would see everything, and its results would mix with personal files.
- **Revisit when:** people want more than one board (say, one per collaboration).
- **Changed by D28** (10 Dec 2026): the + popover and its "No Project" choice are gone. A new session's project is guessed from what you type; ⌘N starts one with no project chosen.

**D28 · + starts a session at once; its project comes from what you type** (10 Dec 2026, changes D26's new-session form)
- **Decision:**
  - + and ⌘T add the new session as the grid's last tile: one prompt line drawn like a terminal, already focused. Return starts it. Return on an empty line just opens the agent, and you type into the agent itself. Esc cancels. No form, no Start button.
  - An empty project shows that same tile alone, where its first session's tile will be, with one `# …` comment line saying what a session is. The earlier empty screen (glyph, display headline, backdrop, a small boxed line) looked like a different app from the grid of terminals; Prithvi called it "so detached". Codex, asked to argue against the change, warned a lone tile with the accent border would make the empty space loud, so it gets a quiet border, and that Quick Sessions needs its own wording.
  - The project is guessed from that line: a project whose name or folder name appears as whole words ("trip video" finds trip-video), longest name first; else the project in view; else none (a quick session). A one-word name is often an ordinary word too, so it counts only when the line points at it: "in web", "to web", "the web repo", but not "make a web page". A chip on the line shows the guess as you type; click it only when it's wrong. ⌘N starts with no project chosen.
  - The project is fixed at Return. A session never moves afterwards, and changes one project only (D2). Agents can read other folders; changing another project is another session.
  - The agent is Settings › Default agent (Claude Code, Codex or DeepSeek). It's launched even when Harmonic thinks you're signed out, because its own CLI signs you in. ⌃1–3 on the line pick another for one session. If no agent is installed, Return looks again, then says so and keeps what you typed.
  - Restarting resumes each agent's own conversation: Claude by its session ID, Codex by the thread ID its turn-complete notification carries. A session opened without a task that never got a reply opens fresh, because there's nothing to resume.
  - A session started without a task is named after the first thing you ask, which its hooks report (Claude's prompt hook, Codex's turn-complete notification), by the on-device namer. That's your own message, delivered by a hook; terminal text is still never read (D16).
  - Getting around: ⌘K Go To (sessions and projects; a few letters, then Return), ⌘J the next session that needs you, ⇧⌘] and ⇧⌘[ the next and previous session, ⌘1–9 as before.
  - Ghostty's own app shortcuts are cleared inside terminals (copy, paste, select all, font size and scrolling stay), so ⌘T, ⌘K, ⌘J, ⌘↩ and ⌘1–9 reach Harmonic's menus while you're typing in a tile.
- **Why:**
  - Prithvi wants the fewest clicks, and to move fast between projects and sessions.
  - Most of the time the task already says which project it's about. The popover's project picker made every session feel like a form.
- **Rejected** (Codex reviewed the first plan as devil's advocate):
  - Letting the agent claim a project mid-conversation and moving it there: that means restarting the agent in another folder and transplanting its transcript, which relies on each CLI's private storage. An agent also shouldn't decide which folders it can write to.
  - Starting the agent in an empty folder before you say anything: its working folder and the project's own instructions (CLAUDE.md, AGENTS.md) would be wrong once the project is known.
  - One session changing several projects: Keep and Undo would stop being one step.
  - Starting an agent when a folder is opened: browsing would create work. The empty project's line waits instead.
- **Claude asks once, not every time:** Claude Code asks "Do you trust this folder?" in every folder it hasn't seen, and every session's copy is new. A trusted folder covers the folders inside it (checked on 10 Dec), and Harmonic's own folder holds every worktree and quick session. So before the first Claude session in an untrusted copy, a sheet runs `claude` in Harmonic's folder and the user answers Claude's own question once. Harmonic watches `~/.claude.json` for the answer and never writes to it. "Ask in Each Session" skips it until the app quits. APFS clones sit next to their original, so they're covered only if that folder is.
- **After review** (Codex, 10 Dec, on the built code): it found that a blank Codex session would restart with `resume --last` and pick up nothing or the wrong conversation, that one-word project names would catch ordinary words, and that Return did nothing silently with no agent installed. All three are fixed above. It also suspected Return would add a new line in the multi-line field instead of starting; tried in the app, Return starts and the line wraps.
- **Revisit when:** people often correct the chip, or ask to move a running session.
- **Changed by D30** (11 Dec 2026): a Claude conversation's ID is saved with its first prompt, so a blank session resumes fresh as this entry intended.

**D30 · Remote Control per session; tabs follow /rename; no working timer** (11 Dec 2026, changes D16, D28 and the tile header)
- **Changed by D33** (15 Dec 2026): the switch types Claude's own `/remote-control` instead of restarting Claude.
- **Changed by D34** (15 Dec 2026): the button is lit in the accent while Remote Control is on, instead of secondary in both states.
- **Decision:**
  - Each Claude session's header has a Remote Control button (`iphone.radiowaves.left.and.right` on, `iphone.slash` off), and the Idea menu has the same switch. Codex and DeepSeek sessions don't show it. New sessions start with the Settings choice (on by default), then keep their own.
  - Claude can't drop Remote Control mid-session. So switching restarts Claude, resuming its conversation, as soon as it's between turns with nothing typed and unsent. Mid-turn, the button flips at once and the restart waits for the turn to end. The status is kept across the restart, so a finished turn still shows done.
  - Remote Control starts unnamed (`claude --remote-control --settings …`). On the phone a session shows its `/rename` name or Claude's own.
  - A tab takes the name given with Claude's `/rename`. Claude saves it in the session's transcript as a `custom-title` record. The app reads the whole transcript once when a session starts or resumes, then, after each Return, only what Claude added since. The app has no rename of its own, so Claude's name wins. A late on-device name never overwrites it.
  - Return in a Claude session no longer marks it working; only Claude's hooks do. A skill run as a slash command still reports its turn through the hooks.
  - A new Claude conversation's ID is saved with the first prompt, not at SessionStart. Until then there's nothing to resume, so a restart opens Claude fresh.
  - The ticking timer in the tile header and the result bar is gone. The app still records when each status began, to order "needs you".
- **Why:**
  - Prithvi asked for a per-session switch, on by default, and chose the restart when asked how a running session should turn off.
  - The timer duplicated Claude's own elapsed time and broke "the working dot is the only motion". After `/rename` it counted up forever.
  - Checked with a throwaway Claude on 11 Dec: `/rename` reaches no hook at all, not even UserPromptSubmit, and no Stop follows. The stuck "working" came from the app's own guess on Return. A custom command fires UserPromptSubmit and Stop like any prompt. A conversation with nothing sent has no transcript, so `--resume` can't find it. A name given to `--remote-control` is saved as a `custom-title`, exactly like `/rename`; an unnamed session saves none, even after a turn.
- **Rejected:**
  - Applying the switch only at the next start (Codex's suggestion): never interrupts, but the session stays on the phone until something restarts it, which isn't what clicking "off" means.
  - Typing `/remote-control` into Claude: turning it off opens Claude's own panel, and typing into a prompt that may hold a draft is risky.
  - Treating every slash command as idle: skills do work, and the real cause was Return.
  - Naming the Remote Control session "project · title": Claude saves that name as the session's `/rename` name, so the tab picked it up and each start added the project again. Names saved that way before D30 lose the "project · " prefix when a tab reads them.
- **Known cost:** a restart stops anything Claude left running in the background, like a dev server in the result pane. Ask Claude to start it again.
- **Codex** (devil's advocate on the plan, 11 Dec) found the Return guess, warned against restarting mid-turn or over a draft, and asked for a format-tolerant transcript reader. All taken.

**D31 · Agents can start and organize sessions with the `harmonic` command** (13 Dec 2026, extends D16)
- **Decision:**
  - The `harmonic` helper already on every session's `PATH` gains commands that work the app:
    - `sessions` lists every session: ID, status, agent, Remote Control, pinned, project, title, and the line under a status (such as Claude's permission question);
    - `projects` lists projects;
    - `new [--project NAME | --quick] [--agent …] [--no-remote-control] [TASK]` starts a session, in the caller's project unless told otherwise;
    - `pin` and `unpin`;
    - `remote-control SESSION on|off`;
    - `add-project FOLDER`.
  - There's no command to close, keep or merge a session, type into one, remove a project or change Settings.
  - The helper writes the request (its folder, then each argument, NUL-separated) into `requests/` and waits up to 15 s for the reply file in `replies/`: an exit status, then the text to print. The app answers through the same `Library` code as its menus.
  - `new` answers once the session's copy is made, so it can say if the start failed. A copy that takes more than 10 s gets a "still making its copy" answer.
  - The app checks every request itself. It knows the caller only from the file name, which any program could fake. It refuses non-Claude Remote Control and agents that aren't installed, and starts at most 5 sessions a minute.
  - A session started this way doesn't move your view or selection, so it never takes the keyboard from the terminal you're typing in. A notice at the bottom names who started it.
  - Every Claude the app starts gets one paragraph through `--append-system-prompt` saying the command exists. `harmonic sessions`, `projects` and `help` only read, so the hooks file lets Claude run them without asking. Starting or changing anything still goes through Claude's own permission check.
  - A new Claude session follows the Remote Control setting (on by default), so one started from the phone shows up on the phone too.
- **Why:**
  - Prithvi asked to run the app from Claude itself, for example from a Remote Control session on the phone: "spin out any sessions … and organize anything". Prithvi chose to leave closing out.
  - Checked on 13 Dec in an isolated copy of the app: a Claude session told only "use the harmonic command" ran `harmonic sessions`, then `harmonic new --agent claude "Reply with only the word pong."`. The new session started with `--remote-control` and replied.
  - The helper already existed and is on every agent's `PATH`, so Codex and DeepSeek sessions can use it too when asked. Only Claude is told about it up front.
- **Rejected:**
  - An MCP server. It would mean a second signed program and JSON-RPC over stdio for what one shell command does. Add it if Claude turns out not to find the command.
  - Closing from an agent (Codex, and then Prithvi). Close moves the copy to the Trash, Undo is only on the Mac, and "idle" doesn't prove the work is disposable.
  - Typing into another session: it could overwrite what's there or redirect an agent mid-turn.
  - A Unix socket instead of files: more lifecycle code, and it trusts the caller no more than files do.
  - Requiring `--project` on every `new` (Codex's suggestion): "start three more" from a session means its own project.
- **Known limits:**
  - Claude keeps the system prompt a conversation began with, so conversations from before this don't know the command until they're compacted.
  - In Claude's auto mode, Claude may run `harmonic new` without asking.
  - A session in a folder Claude hasn't trusted waits for that answer at the Mac. The reply says so.
- **Codex** (devil's advocate on the plan, 12 Dec) warned against taking the caller's ID as authority, against send and close, and for caps and file-name checks. All taken except requiring `--project`.
- **Codex** (review of the finished code, 13 Dec) found three bugs, all fixed:
  - `new` replied "Started" before the session's copy existed, so a failed copy looked like success from the phone. It now waits up to 10 s for the copy and reports a failure with its reason.
  - A command over the size or word limit was dropped without a reply, so the helper waited 15 s. Now the helper refuses it at once, and the app replies if one gets through.
  - A request file swapped for a pipe could have frozen the app. Request and hook files are now opened without following links or waiting, checked to be plain files, and requests are read off the main actor.

**D32 · Local builds are signed with the Developer ID** (13 Dec 2026, changes D18 and D29)
- **Decision:** every build, Debug included, is signed with "Developer ID Application" for team 33P98397J4 and the hardened runtime. The release script still builds ad hoc, then signs with a timestamp and notarizes, as before.
- **Why:**
  - Prithvi was asked for access to Documents and other folders again and again, every day, after granting it many times.
  - macOS keeps folder access per app signature. An ad hoc build is identified by a hash of its exact binary (`designated => cdhash H"…"`), so every rebuild looked like a new app that had never been allowed.
  - Signed with the Developer ID, the app is identified by its bundle id and team (`anchor apple generic and identifier "build.harmonic.next" and … subject.OU = "33P98397J4"`), which stays the same across rebuilds.
  - Notarizing doesn't change this. macOS only checks notarization for apps downloaded from the internet, never for one built on the same Mac.
  - Checked on 13 Dec: a Developer ID-signed copy launched and started Claude through `harmonic new`. Signing needs no password prompt on this Mac.
- **Known cost:**
  - macOS asks once more after the first signed build, because to it the identity is new.
  - It asks once again if the bundle id changes when the app gets its name.

**D33 · Remote Control switches in place with Claude's own `/remote-control`** (15 Dec 2026, changes D30, a narrow exception to D31)
- **Decision:**
  - The Remote Control button no longer restarts Claude. When the session is between turns with nothing typed, the app types `/remote-control` and Return as one write, as if the user had.
    - Turning on, Claude connects at once.
    - Turning off opens Claude's panel with the cursor on Continue. A second later the app presses Down, which wraps round to "Disconnect this session", then Return. At an empty prompt Down and Return do nothing, so a panel that hasn't opened yet costs nothing.
    - The app stops before each key if the user has typed or a turn has started.
  - The app checks the change in Claude's transcript: the "/remote-control is active" status for on, and a bridge-session record with no session for off. A bridge-session record with a session proves nothing, because a resumed run copies the last one.
  - If the change doesn't show within 5 seconds, the app doesn't restart. The button goes back to what Claude is doing, and a notice says to type `/remote-control` in that session.
  - The button follows a `/remote-control` the user types themselves. Each read after a Return now picks up Remote Control as well as `/rename`.
  - Claude's "waiting for your input" reminder, which comes after a minute at the prompt (`notification_type` `idle_prompt`), counts as between turns. Before this, a session left for a minute waited for its next turn to switch.
  - `harmonic remote-control` waits for the switch, at most about 6 seconds, and says whether it happened. For the caller's own session it replies straight away, because that session's turn can't end until the reply comes back. `harmonic sessions` shows "turning on" or "turning off" while a switch waits.
  - A session whose hooks never named its transcript still restarts as before, because there's no way to check.
- **Why:**
  - Prithvi turned Remote Control off from the button, and the chat looked cleared. After a restart, Claude redraws, and a conversation it had compacted while idle shows only its summary. A restart also stops dev servers and anything else Claude left running. Prithvi expected the button to just run the command in the chat.
  - D30 rejected typing the command, because turning off opens a panel. Checked on 14 Dec with Claude Code 2.1.347 in tmux:
    - The panel takes only arrows, Return and Esc, and its list wraps.
    - "Disconnect this session" ends Remote Control and keeps the conversation.
    - With Remote Control off, the command turns it on with no panel.
    - The command and its Return work as one write.
  - In an isolated copy on 15 Dec, the same Claude process stayed through each change:
    - off: 2.7 s; on: 1.7 s;
    - off asked for mid-turn: it switched when the turn ended;
    - off on a session showing the idle reminder;
    - on from the header button.
- **Rejected:**
  - Restarting when the transcript doesn't confirm. That brings back what Prithvi didn't want, and an unconfirmed change may still land.
  - Pressing Down and Return a second time for a panel that opens late (Codex): it could act on whatever is on screen by then.
  - Reading the panel off the screen: status comes from Claude's own records, never terminal output (D16).
- **Known cost:**
  - The keys assume today's panel. If Claude changes it, the switch doesn't confirm and the notice asks the user to do it by hand. If an older Claude has no panel, the notice says the same.
  - Turning Remote Control back on in place starts a new session on the phone. A restart kept the old one.
  - D31 keeps agents from typing into sessions. The app types this one command for the user, only between turns, and only from the button or `harmonic remote-control`.
- **Codex** (devil's advocate on the plan, 14 Dec) found that a second key press was unsafe, that falling back to a restart brought the problem back, and that the button would drift from `/remote-control` typed by hand. It also asked that the caller's own session not wait. All taken.

## Design system

**D6 · No brand colour in the app's chrome** (9 Dec 2026)
- **Decision:** the accent is system blue, and only for people on Multicolor; everyone else sees their own accent. The brand lives in the icon, motion and restraint.
- **Why:**
  - Native apps respect the user's accent.
  - Blue never clashes with status colours.
- **Rejected:** a custom brand accent in the UI.
- **Revisit when:** the app icon is designed.

**D7 · SF Pro in six styles, no custom fonts** (9 Dec 2026)
- **Decision:** system text styles only: title, heading, body, bodyStrong, detail, label, plus mono.
- **Why:**
  - Fewer sizes make a calmer app.
  - Text styles follow system text settings.
- **Rejected:** a custom typeface.
- **Social graphics:** use Inter, because SF Pro's licence covers UI mockups for Apple platforms.

**D8 · Glass only on chrome, never tinted by hand** (9 Dec 2026)
- **Decision:** glass goes on the sidebar, toolbar, tab strip, status bar and sheets. Content is opaque.
- **Why:**
  - Apple's guidance.
  - Glass on content hurts legibility and looks cheap.
- **Rejected:** glass cards and tinted glass for status.

**D9 · Status is colour, shape and word** (9 Dec 2026)
- **Decision:**
  - Five fixed states, each with a colour, a dot shape and a word.
  - Project hues leave out orange, green and red.
- **Why:**
  - Readable with colour blindness.
  - A project hue can't be mistaken for a status.
- **Rejected:** colour-only dots, and free project colours.

**D10 · Two springs and one pulse** (9 Dec 2026)
- **Changed by D34** (15 Dec 2026): the pulse also marks a Remote Control switch on its way.
- **Changed by D35** (15 Dec 2026): a working tile's edge carries a travelling light, and a tile that needs you blooms once. A tile's own dot holds still.
- **Decision:** the motion tokens are `select` (snappy 0.22 s), `layout` (smooth 0.35 s), and the working dot's pulse. Nothing else moves.
- **Why:**
  - Calm while agents work.
  - Motion means something changed.
- **Rejected:** loaders, skeletons and decorative animation.

**D11 · Use the system's components, never imitations** (9 Dec 2026)
- **Decision:** AVKit's player controls, `ContentUnavailableView`, the system button styles, `.inspector`, `NavigationSplitView`.
- **Why:**
  - They get Liquid Glass, accessibility and future macOS updates for free.
- **Rejected:** drawing our own versions.

**D25 · Background extension only under SwiftUI-drawn content** (9 Dec 2026)
- **Decision:** never put `backgroundExtensionEffect()` on a view that hosts an AppKit view (web page, video, 3D, terminal).
- **Why:** on the result, it stopped the result bar's buttons and the toolbar's tabs from taking clicks. The mirrored platform view sat over them.
- **Revisit when:** the effect works with platform views (test the result bar's Pin button).

**D21 · One futuristic note: an expanded display headline and a quiet backdrop** (9 Dec 2026)
- **Decision:**
  - A seventh text style, `display`: 26 pt semibold in SF Pro Expanded, for the single headline of an empty screen.
  - A `Backdrop` behind empty, waiting and compare screens: the window colour washed with the project's hue, and a faint dot grid.
  - Amends D7 (now seven styles).
- **Why:**
  - Asked for "futuristic and clean". Expanded type and a grid do it with the system font and no new colours.
  - Each project's screens feel like its own place without tinting any chrome (D6, D8).
- **Rejected:** custom display fonts, neon accents, animated gradients (D10), glass on the backdrop.
- **Changed by D28** (10 Dec 2026): an empty project no longer has a headline or backdrop; it shows the new-session tile alone. Onboarding, waiting and compare keep them.

**D34 · The Remote Control button is lit while it's on** (15 Dec 2026, changes D10 and D30's tile header)
- **Decision:**
  - On: `iphone.radiowaves.left.and.right` in the accent, on a capsule of the accent at the system's quaternary level, the way a toggled toolbar button looks.
  - Off: `iphone.slash` in secondary, nothing behind it, as before.
  - On its way (waiting for the turn to end, or typed and not yet confirmed): the new state's symbol in secondary, with the working dot's pulse. Reduce Motion holds it at 60%.
  - "On" means what Claude is doing, read from its transcript (D33), not what was last clicked. A session that isn't running shows what it will start with.
- **Why:**
  - Prithvi couldn't tell whether Remote Control was on: both states were the same grey, and only the small slash differed.
  - With D33, a switch can wait for a turn to end. Without a mark, a click to turn it off looked done while the phone could still reach the session.
- **Rejected:**
  - Tint alone, like Pin: the phone symbol is small and the slash is the only other difference.
  - A spinner while switching: D10 rules out loaders. The pulse already means "on its way".
- **Known cost:** the pulse is no longer only the working dot.

**D35 · A tile's edge shows what its session is doing** (15 Dec 2026, changes D10 and D24's tile states)
- **Decision:**
  - The tile's edge is the one place its state shows. Idle, done and failed keep the 1 pt separator hairline; selected keeps the 2 pt accent line.
  - **Working:** a soft light travels clockwise round the edge at 400 pt a second, about 4 s a lap on a 400 pt tile. The light is a 160 pt round gradient in the label colour, seen only through a ring with exactly the edge's shape and width, so it lights the line it rides on (1 pt, or 2 pt over the blue when selected). In dark mode a feathered copy of the ring adds a halo 4 pt either side at 60%; light mode has no halo. Each tile starts at a different point on its lap, so tiles don't move in step. The light fades in and out over 0.35 s.
  - **Needs you:** the 2 pt orange line gets a 6 pt orange glow. It blooms once when the state arrives (0.3 s up to 0.9, then 0.6 s down to 0.45) and then holds still. A tile that already needs you when it appears doesn't bloom. Orange still wins over selected, and the orange line in the terminal stays.
  - A tile's status dot holds still; the light carries the motion. The sidebar's and tabs' dots keep pulsing.
  - Reduce Motion: no light; a working tile's hairline turns the working grey. The glow arrives without blooming.
  - Built in Core Animation over the tile, not inside Ghostty and not with SwiftUI animation: the window server moves the light along the edge's path at an even speed, capped at 60 fps. The view ignores clicks, so the terminal gets every click, scroll and selection.
- **Why:**
  - Prithvi asked for working and needs-you states that look good without distracting, "like ElevenLabs' agent states", with idle left alone and the selected border kept.
  - The edge already carried selected and needs you, so the states stay in one place and never cover the terminal's text.
  - A Ghostty custom shader would make every working terminal redraw its whole surface every frame. SwiftUI's repeating animations run in the app every frame, on the thread that takes your typing. In Core Animation the app does no work per frame: three lights cost the app 0% CPU, and the window server showed no change beyond its normal noise.
- **Rejected:**
  - A wave or gradient inside the terminal: it sits over the text and hides where the agent is printing.
  - A rotating conic gradient: cheaper to set up, but on a tall tile it crawls along the long sides and whips round the corners.
  - A glow that keeps breathing while a session needs you: several waiting tiles would all pulse at once.
  - A halo in light mode: a dark halo reads as a smudge, not light.
- **Known cost:** with D34, repeating motion is no longer only the working dot. Eight working tiles mean eight lights, kept calm by the slow speed, the soft light and the staggered starts.
- **Codex** (devil's advocate on the plan, 15 Dec) warned that moving borders could outshout "needs you", that the glow has little room in an 8 pt gap, that the mask has to stay still while the light moves, and that resizing, clicks and energy needed checking. Taken: the light is soft and only lights the 1 pt line, the glow is 6 pt and settles, the light moves inside a still ring, and resize, live terminals and CPU were checked. Not taken: keeping the tile dot's pulse, because two moving things on one tile is the opposite of calm.

**D36 · Tiles are one quiet surface; the result is a chip in the header** (16 Dec 2026, changes D24's result line and D30's tile header)
- **Decision:**
  - The tile's footer is gone. A result shows as a chip in the header, after the agent's name: kind symbol, its name (up to 180 pt) and ↗, or only the symbol when the tile is narrow. Before there's a result, there's no chip and no "No result yet".
  - The header sits on the terminal's own background, in the terminal's light or dark, with no divider: the tile reads as one card. The new-session tile matches.
  - Remote Control, Pin, Focus and ⋯ show on hover and on the selected tile. Remote Control that's on and a pin show always, since they say something about the session. Right-click has the same actions.
  - The window's title has a subtitle with what the sessions in view are doing, "2 working · 1 need you", or nothing when nothing is.
- **Why:**
  - Prithvi found the bars "2000-ish" and asked whether the footer was needed. It took a 36 pt row from every terminal to say "No result yet" most of the time.
  - Four icons on every tile repeated the same controls across the grid; only the tile you're at needs them.
- **Rejected:**
  - A result chip floating in the terminal's bottom corner: it sits over Claude's status lines, where the effort and mode show.
  - Keeping the hidden buttons' room so the header never shifts: the chip floated mid-header with a gap beside it.

**D37 · Open a folder by saying it** (16 Dec 2026, extends D31)
- **Decision:**
  - A mic beside "Open a folder…" (and File › Open Folder by Voice, ⌥⌘O) opens a voice line and listens. A pause of 1.5 s ends it; the words stay editable, so a misheard name can be fixed and sent with Return.
  - Speech becomes text on the Mac only (`requiresOnDeviceRecognition`), with the names of nearby folders as hints so it spells them. Where on-device recognition isn't available, it says so and you type.
  - A clear name opens at once: the request loses its filler words ("open the … repo"), then spacing, case and punctuation, and must match one folder one level inside ~/Documents/GitHub, ~/Developer, ~/Projects, ~/Code, ~/src, ~/Documents, ~/Desktop or a folder that already holds a project. "meal planner" finds meal-planner.
  - Anything else goes to the default agent (or Claude Code, or Codex, whichever is installed), run once from the home folder: `claude -p --no-session-persistence` or `codex exec --ephemeral -s read-only`. It's told not to change anything and to reply with one absolute path. Harmonic opens that folder if it exists. Two minutes at most.
  - The app asks for the microphone with the hardened-runtime audio-input entitlement, which the release script now signs in.
- **Why:**
  - Prithvi wanted to say "Open meal planner repository" instead of finding it in a panel, and to rely on the agent, which knows where things are.
  - The Mac's recognizer only turns sound into words; understanding them is Harmonic's job. Matching a clear name locally is instant and costs nothing; the agent is worth its few seconds only when the request needs knowing the user's Mac.
- **Rejected:**
  - Sending every request to the agent: a few seconds and some tokens for names a string match settles.
  - Server speech recognition: the audio would leave the Mac.
  - Asking through the `harmonic` command in a visible session: it needs a session to exist and fills the grid with a tile for a one-line answer.
- **Tested:** in a copy of the app with typing in place of speech (debug builds only, `HARMONIC_VOICE_TYPED`): "Open meal planner repository" opened meal-planner at once; a description with no folder name in it went to Claude Code and opened the right folder in a few seconds. The microphone itself is untested.

**D38 · Agents look at a video through saved frames** (16 Dec 2026)
- **Decision:**
  - Under a video result: Ask About This Frame pauses the player, saves that exact frame as a PNG, and types "Look at `.harmonic/frames/intro-0m12s.png`, the frame at 0:12 of intro.mp4." into the agent's prompt line. Ask About the Whole Video saves one contact sheet: 6 to 24 frames, one every 5 s or so, in rows of four, each labelled with its time. Under an image result, Ask About This Image types its path.
  - Nothing is pressed: the line waits for your question, and the keyboard goes to the terminal.
  - Frames go in `.harmonic/frames` inside the session's copy, beside a `.gitignore` of `*`, so the agent reads them without asking for access outside its folder and keeping the session never commits them.
- **Why:**
  - Prithvi asked whether agents could review a video in the app, and whether that would get in the way of switching screens.
  - The agents read images, not video, and can't see Harmonic's window. Saving frames from the file needs no screen capture or screen control, so it works with Harmonic behind other windows or on another display.
- **Rejected:**
  - Screenshots of the result pane: they need screen recording permission, catch whatever covers the window, and give the agent the player's controls instead of the frame.
  - Sending the video file: the agents can't read it.
  - Frames in a temporary folder: outside the copy, the agent has to ask to read them.
- **Tested:** a 40 s test video in a copy of the app. The sheet's labels match the counter in the video (0:02 to 0:37), and Claude Code, asked about the frame and the sheet, read "0" and "2, 7, 12, 17, 22, 27, 32, 37".

**D39 · Closed sessions can be reopened, with their files and conversation** (16 Dec 2026)
- **Decision:**
  - Closing a session still stops its agent and moves its copy to the Trash, with Undo. The session is also kept in Recently Closed (in `library.json`, newest first, up to 50, for 30 days).
  - Reopening puts the copy back from the Trash and starts the agent on its last conversation, as after a relaunch. If the Trash was emptied, a repo session gets a fresh worktree on its own branch (its commits come back), a folder session a fresh copy, and a notice says so.
  - A repo session's worktree is locked (`git worktree lock`) before it goes to the Trash, so the prune at launch keeps git's record of it; reopening unlocks and repairs it. When a closed session is no longer offered, it's unlocked and pruned.
  - Three ways in: ⌘K lists closed sessions after open ones and searches them by title, project and task; ⇧⌘T reopens the last one; the + button gets a menu of the last five and "Search Closed Sessions…" once there are any (File has the same, up to ten).
- **Why:** Prithvi wanted to search for a closed session and resume it in place, instead of starting a new one, typing `/resume` and hunting for it.
- **Rejected:**
  - Resuming from Claude's own history alone: it knows the conversation, not the copy it ran in, and Claude finds a conversation by the folder it ran in.
  - A separate search window or sidebar section: ⌘K already searches sessions, and a closed one is one more kind of result.
- **Tested:** package tests close a repo session, prune as a relaunch would, and reopen it from the Trash (uncommitted work intact) and, with the Trash emptied, from its branch. In a copy of the app, a closed session found with ⌘K after a relaunch came back in its folder with its conversation.

## Architecture

**D12 · Observation, main-actor models, actor services** (9 Dec 2026)
- **Decision:** `@Observable` models on the main actor, services as actors, events as `AsyncStream`.
- **Why:**
  - It's built in and works with Swift 6's strict concurrency.
  - Little ceremony.
- **Rejected:**
  - Combine: being replaced.
  - TCA: too much ceremony for one person.
  - Singletons.

**D13 · One local package, five modules, downward-only dependencies** (9 Dec 2026)
- **Decision:** HarmonicDesign, HarmonicCore, AgentKit, Workspace, ResultKit, plus a thin app target.
- **Why:**
  - Fast incremental builds.
  - Each module is testable alone.
  - The design system renders with no app logic.
- **Rejected:** one big target, or a package per module.

**D14 · JSON files, not SwiftData** (9 Dec 2026)
- **Decision:** Codable JSON with a schema version, written atomically.
- **Why:**
  - The data is tiny.
  - Human-readable and easy to debug.
  - No migration machinery.
- **Rejected:** SwiftData and Core Data.
- **Revisit when:** queries or sync are needed.

**D15 · One dependency: SwiftTerm** (9 Dec 2026)
- **Decision:** SwiftTerm (MIT) for the terminal, pinned to a release. Nothing else.
- **Why:** terminal emulation is a deep problem; everything else, macOS already has.
- **Rejected:**
  - Writing our own terminal.
  - libghostty for now: it would mean drawing the terminal ourselves.
- **Revisit when:** typing latency misses its 16 ms budget.
- **Under review:** D27 proposes Ghostty's engine instead (10 Dec 2026, branch `spike/libghostty`).

**D27 · Ghostty's engine draws the terminals** (10 Dec 2026, proposed on `spike/libghostty`; replaces D15 if merged)
- **Decision:**
  - Terminals are drawn by libghostty through [libghostty-spm](https://github.com/Lakr233/libghostty-spm) (MIT): a prebuilt Ghostty library, a Swift view (`AppTerminalView`) and 485 themes. We use our fork, [iprithvitharun/libghostty-spm](https://github.com/iprithvitharun/libghostty-spm), branch `harmonic`: the upstream release plus one setting (below), tagged `2.2.2026120701-harmonic.1`.
  - We still own the PTY (SwiftTerm's `LocalProcess`, read on its own queue). Its bytes go to a host-managed Ghostty surface, which parses on its own queue and draws with Metal on its own thread. Seeing every byte keeps D16 as it is: liveness and output volume, text never read.
  - Colours come from the theme named in the user's Ghostty config, else Harmonic's Light and Midnight. `defaults write build.harmonic.next TerminalEngine swiftterm` switches back for comparison.
- **Why** (`mac/Bench`, six terminals at 1280 × 800, 60 Hz, release builds, 20 s, two runs each; "keypress wait" is how long the main thread takes to get to a new event):

  | Six terminals | SwiftTerm | Ghostty, as shipped | Ghostty, our fork |
  |---|---|---|---|
  | Agent-like, 16 KB/s each: main thread busy | 18% | 3.7% | 2.7% |
  | Keypress wait, p99 / worst | 7.9 / 13.4 ms | 3.9 / 7.6 ms | 0.2 / 1.4 ms |
  | Long transcript repainting at 30 fps, 110 KB/s each: main thread busy | 26% | 5.5% | 4.0% |
  | Keypress wait, p99 / worst | 8.1 / 10.7 ms | 5.6 / 7.8 ms | 0.1 / 0.8 ms |
  | Dropped frames | 0% | 3.2% | 0% |
  | Whole-app CPU, % of one core | 32% | 37% | 30% |
  | Peak memory | 232 MB | 299 MB | 275 MB |
  | 20 MB flood each: keypress wait, worst | 22 ms | 9.5 ms | 0.1 ms |
  | Dropped frames | 1.2% | 30% | 0% |

  - The main thread is what SwiftUI animates with. SwiftTerm spends a quarter of it drawing six busy terminals; Ghostty leaves it nearly free for the chrome, status changes and any pixel states.
  - Themes, Ghostty's font rendering and the kitty keyboard protocol come with it.
- **The patch:** as shipped, libghostty-spm's `AppTerminalView` draws every surface synchronously on the main thread at each output wakeup, waiting for the renderer thread. That is where its dropped frames come from. Our fork adds `drawsOutputOnRendererThread` (off by default, so upstream behaviour and all 513 of its tests are unchanged; one test added). Harmonic turns it on: output-only frames are left to the renderer thread, as Ghostty's own Mac app does, while size, focus and selection changes still draw on the main thread.
- **Costs:**
  - The embedding API isn't stable upstream, so the package is pinned to an exact tag of our fork.
  - About 45 MB more for six terminals. Total CPU is about the same.
  - A flood queues in memory (543 MB at the peak for 6 × 20 MB) because the PTY reader never pauses. Needs back-pressure before shipping: `setOutputBacklogHandler` plus a reader that can stop.
  - The binary is a third party's build. Before shipping, build the XCFramework ourselves with its `build.sh` (needs Zig 0.17.1).
  - Two dependencies (SwiftTerm stays for its PTY only) until a small `forkpty` reader replaces it.
- **Rejected:**
  - libghostty-vt alone: parsing only, so drawing would be ours (D15's objection, which applies to libghostty-vt, not to the full library).
  - Keeping SwiftTerm: it never missed the 16 ms budget with agent-like output, so this is about headroom and themes, not a failure. It did miss it under a flood (22 ms).
- **Carrying the fork:** to take a new upstream release, rebase `harmonic` onto its tag and tag it `<release>-harmonic.1`. The setting is self-contained, so it could also go upstream as a pull request, after which we'd go back to Lakr233's package.
- **Open:** back-pressure; an end-to-end keystroke-to-glyph measurement on screen.

**D16 · Status from hooks, through an inbox folder** (9 Dec 2026, amended the same day)
- **Decision:**
  - Hooks run a small helper script that writes one JSON file per event into an inbox folder. The app watches it with FSEvents.
  - Harmonic never reads terminal text. Servers an agent starts are found by their listening ports. Agents without hooks (DeepSeek) are judged by output going quiet, by volume only.
- **Why:**
  - Parsing TUIs breaks on every agent release.
  - A folder needs no server, port or token, and only the user's own processes can write to it.
- **Rejected:**
  - Output parsing (the old Harmonic's stream-json).
  - A local `NWListener` server: a port and a token to manage, and one more thing that can fail.
  - Spotting a printed localhost address: ports find the server whatever it prints. A localhost link clicked in the terminal still opens in the result pane.
- **Changed by D30** (11 Dec 2026): Return no longer marks a Claude session working; only its hooks do. Claude's transcript is read for `/rename` names, never its messages.
- **Changed by D31** (13 Dec 2026): the helper also takes commands that control the app, through a `requests` folder and a `replies` folder beside the inbox.

**D17 · The Xcode project is generated** (9 Dec 2026)
- **Decision:** `mac/project.yml` with XcodeGen. `Harmonic.xcodeproj` isn't committed.
- **Why:**
  - No project-file merge conflicts.
  - The whole build setup is readable in one short file.
- **Rejected:** a committed `.xcodeproj`.

**D18 · No App Sandbox** (9 Dec 2026)
- **Decision:** hardened runtime, Developer ID later, no sandbox.
- **Changed by D32** (13 Dec 2026): local builds are signed with the Developer ID too, so macOS keeps folder access across rebuilds.
- **Why:** Harmonic launches the user's own CLIs with their environment and edits any project folder.
- **Rejected:** the sandbox and the Mac App Store.

**D19 · The Gallery is the design system's home** (9 Dec 2026)
- **Decision:** a Gallery window in the app shows every token and component in every state, in light and dark, with accessibility settings.
- **Why:**
  - It's one place to check craft.
  - It doubles as the camera for devlog posts.
- **Rejected:** a separate Figma library as the source of truth.

**D20 · Performance budgets, measured** (9 Dec 2026)
- **Decision:** budgets for launch, new idea, clone, typing, idle CPU and memory, measured with signposts.
- **Why:** "snappy" means nothing until it's a number.
- **Rejected:** judging speed by feel.

**D22 · Result viewers: AVPlayerView, SceneKit, Quick Look** (9 Dec 2026)
- **Decision:**
  - Video: AppKit's `AVPlayerView` with floating controls.
  - 3D (STL, OBJ, PLY, USD): SceneKit through Model I/O, with a three-quarter camera and orbit.
  - A stylesheet or script change in a plain site (an `index.html`, no `package.json`) shows the site.
  - Everything else: `QLPreviewView`.
- **Why:**
  - SwiftUI's `VideoPlayer` crashes on macOS 27.2.
  - `Model3D` isn't on macOS, and Quick Look shows print files flat, with no shading or orbit.
  - Most edits to a plain site touch its CSS, not its HTML.
- **Rejected:** RealityKit (heavier, wants USD), Quick Look for 3D.
- **Revisit when:** `VideoPlayer` is fixed, or `Model3D` comes to macOS.

**D23 · An agent that's silent at startup needs you** (9 Dec 2026)
- **Decision:** if an agent sent to work hasn't sent a hook or printed anything 8 s after launch, the idea says it needs you, with a hint.
- **Why:**
  - Agents run as Harmonic, so macOS privacy prompts ("would like to access files in your Documents folder") and the agents' own trust questions stop them before they start.
  - "Working" over a blank terminal would be a lie.
- **Rejected:** reading the terminal to recognise each prompt (D16).

## Distribution

**D29 · Its own app, released and updated the way Token Receipt is** (11 Dec 2026, changes the "Harmonic Next" plan)
- **Decision:**
  - The native app ships as a new product with its own name, repo, site and identity, not as an update to Harmonic. Harmonic stays as it is.
  - The name isn't chosen yet. Until it is, the app stays "Harmonic Next". The name, bundle id, data folder, updates site, Netlify site names and analytics key live in `mac/Config/Brand.xcconfig`; Swift code reads them through `AppInfo`. Debug builds read it through `Debug.xcconfig`, which blanks the updates site and the analytics key, so local builds never update themselves or send counts.
  - Releases follow Token Receipt's `scripts/release.sh`, run on this Mac with the logins already saved there:
    1. Build, then sign with the Developer ID and the hardened runtime. The packages link in statically, so the app is the only code to sign.
    2. Notarize and staple the app with the notary profile `token-receipt`.
    3. Make the DMG, then sign, notarize and staple it.
    4. Zip the app for the updater.
    5. Upload the DMG, the zip and `latest.json` to a Netlify updates site, then deploy the website.
    6. Commit `VERSION`, tag, push, and attach both files to a GitHub release as a record.
  - Updates: no framework. The app reads `latest.json` from the updates site at launch and every 4 hours. If it names a newer version, it downloads the zip and keeps it only when the app inside is newer and passes a code-signing requirement pinned to the bundle id and the team (33P98397J4), not the certificate.
  - Updates are silent, like Harmonic's. A checked update waits and replaces the app's Contents when you quit, so running sessions are never cut off. The app menu shows Check for Updates…, or Restart to Update once one is ready.
  - Analytics: PostHog's capture API (US cloud, like Token Receipt), posted to directly with no SDK, as Token Receipt does. On from first launch, with one line in onboarding and a Settings switch.
    - Each event carries a random install id, the app and macOS versions and the chip.
    - The events: `app_first_open`, `app_updated`, a daily `app_active` (which agents are installed), `session_started` (agent, in a project, with a task), `session_kept` (repo or folder), `compare_opened` (count) and `update_failed`.
    - No person profiles. Never prompts, paths, files or project names.
    - Nothing is queued: an event is sent when it happens or not at all, so the switch stops everything at once.
- **Why:**
  - Prithvi decided on 11 Dec to make it a completely new app, and chose Token Receipt's approach as "the easiest one and best one". It has already shipped from this Mac, and the notary profile works without anyone typing a password.
  - Prithvi: Harmonic doesn't ask permission to update, so this app doesn't either. Installing on quit keeps live sessions safe without asking.
  - Prithvi chose analytics on with a notice.
  - No dependencies: the updater is about 230 lines and the analytics about 120, with nothing to keep up to date.
  - Codex's review of the updater found four problems, all fixed:
    - A failed swap could delete the only copy of the app's Contents. Now the swap only renames within one volume, and the old Contents go only once the new ones are in place.
    - Two running copies could delete each other's staged update. Each run now stages in its own folder, and skips the install if another copy already did it.
    - The release script could publish a stale app after a failed build.
    - Restart to Update reopened after a fixed second instead of waiting for the old process to exit.
  - Checked on 11 Dec: a test build signed and notarized with `token-receipt` (Accepted, Gatekeeper: Notarized Developer ID). A throwaway copy updated itself from 0.0.2 to 0.0.3 on quit through a local feed, and refused a 0.0.4 with a broken signature.
  - From Codex's devil's-advocate pass: notarize the DMG people download, not only the app; don't move the prototype's data automatically; do one verified manual release before CI; leave out Homebrew and comparison pages for now.
- **Rejected:**
  - Shipping it as an update to Harmonic. Codex, 10 Dec: handing Harmonic's updater a different app is untested, and Harmonic's users are on macOS 11+.
  - Sparkle and the PostHog SDK, built first on 11 Dec. They work, but they add two dependencies, an EdDSA key to guard and an update window that asks. The SDK's opt-out also still sent events it had already queued.
  - Swapping the update in while the app runs, as Token Receipt does just before relaunching. This app stays open for hours, and would keep running old code against new files.
  - The Mac App Store (D18), and asking for analytics consent on first launch.
  - These names, because Mac or AI-agent apps already use them: Takes, Overtone, Tenfold, Winnow, Tutti, Manyhands.

**D40 · The app is ZombieCrew, in its own repo** (16 Dec 2026, fills in D29)
- **Decision:**
  - The name is ZombieCrew, a sibling of ZombieMac. Bundle id `app.zombiecrew.mac`, data folder `ZombieCrew`, updates from `zombiecrew-updates.netlify.app`, website on the Netlify site `zombiecrew`, domain zombiecrew.app.
  - The app moved out of the Harmonic repo into `iprithvitharun/zombiecrew` (`mac/`, `docs/`, later `site/`), with a fresh history, so the repo can be opened up without the old one's.
  - A Mac that already has the "Harmonic Next" data folder keeps using it (`AppPaths.dataFolder`), and ZombieCrew won't start while Harmonic Next is open: both would write the same library.
  - The Swift modules keep their working names (HarmonicCore, HarmonicDesign…) for now, and so does the `harmonic` command agents use.
- **Why:**
  - Prithvi picked ZombieCrew on 16 Dec after rounds of names. "Crew" makes the zombies a team that works for you; Zombie Agents was dropped because "zombie agents" is an AI-security term for hijacked or forgotten agents.
  - Moving the data folder would break every existing session: worktrees, Claude's conversations (stored by folder path) and Claude's folder-trust answer all point into it.
- **Rejected:**
  - Moving the old data folder on first launch (see Why), and copying the old app's settings (they were only window sizes).

**D41 · Icon B1 and the ZombieMac-sibling website** (16 Dec 2026, follows D40)
- **Decision:**
  - The icon is ZombieMac's night sky and moon with a lime terminal window. Its face has ZombieMac's X eye and round eye, and the prompt `>_` is the mouth. `mac/scripts/make-icon.swift` draws it as an Icon Composer file (`App/Resources/AppIcon.icon`) in three layers, face, glass window and sky, plus a flat PNG for the website.
  - The website (`site/`) looks like ZombieMac's: lime, ink, purple and cream, Bricolage Grotesque and JetBrains Mono, hard offset shadows. It has a home page, docs and a changelog. Download goes to the DMG on the updates site.
  - `CHANGELOG.md` is the one place releases are written. `scripts/build-site.py` makes the changelog page and the home page's latest release from it, and the GitHub release uses the same notes. `release.sh` refuses a version with no section there.
  - `scripts/deploy-site.sh` publishes the site between releases; `release.sh` runs it on every release.
- **Why:**
  - Prithvi picked icon B1 and site direction 2 from the options canvas (Codex concepts, 16 Dec). B1 came from Prithvi's own tweak of B: drop the stitched mouth and let the prompt be the mouth.
  - Drawn in code, the icon stays crisp at every size and can be changed in one place. As layers, macOS lights it as Liquid Glass and draws the dark, clear and tinted looks itself.
  - A changelog kept by hand drifts. One file feeding the site and GitHub can't.
- **Rejected:**
  - Shipping Codex's raster concept as the icon: it has the squircle and background baked in, and blurs at 16 px.
  - Generating the changelog from git commits: commit messages are for developers, not for people deciding whether to update.
- **Since (16 Dec):** the repo is public (MIT) and the site links it. The domain zombiecrew.app is bought at Namecheap and stays on Namecheap DNS, like tokenreceipt.app: `@` A 75.2.60.5 and `www` CNAME zombiecrew.netlify.app for the site, `updates` CNAME zombiecrew-updates.netlify.app for the feed, with Netlify certificates. Builds from 0.2.1 on check `https://updates.zombiecrew.app`; 0.2.0 and earlier keep checking zombiecrew-updates.netlify.app, which serves the same files, so never delete that Netlify site or its default name.

**D42 · Sessions work in the real folder; a copy only when it's needed** (16 Dec 2026, changes D2, D26 and D28)
- **Decision:**
  - A session in a project works in the project's own folder ("in place"). A session with no project works in the home folder, any number at once, like terminal tabs.
  - A copy (D2's worktree or clone) is made only when another session already works in the project's folder or a folder inside it, or when asked: Work in a Copy on the new-session line's project menu, or `crew new --copy`. The new-session line says "in a copy" or "in your home folder" before you press Return, and a notice says when a session got a copy and why.
  - `Idea.inPlace` marks a session in a real folder. Nil means a copy, so every session and closed session from before keeps working as it did; nothing is migrated.
  - Every operation that moves a folder or puts one in the Trash (close, lock, forget, reopen, keep, undo keep) goes through `Copies.isDisposable`, which fails closed: never an in-place session, the home folder, the project's own folder or a folder that holds either, compared after resolving symlinks, and only a folder where the app makes copies (`Worktrees/<project>/<slug>`, `Quick Sessions/<slug>`, `<project>.ideas/<slug>`).
  - Closing an in-place session stops its agent and leaves the folder alone. Reopening resumes it in the same folder, or says the folder is gone; it never makes a new one.
  - Keep is for copies only, and waits while a session works in the project's own folder, since keeping replaces or merges into it. Compare needs two sessions with folders of their own.
  - ⌘K also lists recent Claude conversations from anywhere, such as ones started in Ghostty or Terminal, read from Claude's prompt history (`~/.claude/history.jsonl`), its running sessions (`~/.claude/sessions/*.json`) and at most the last 1 MB of each transcript for its `/rename` name. Choosing one resumes it in the folder it was started in, in the project holding that folder, a new project for it, or no project for the home folder. One that's open in a terminal right now is refused, checked again at the moment it's chosen, so two processes never write one conversation. Bringing in or reopening an in-place session waits while another session works in that project folder, since it can't take a copy; the home folder is shared, like terminal tabs.
  - The other way round needs nothing: a conversation started here lives under the real folder, so `/resume` in a terminal there finds it once its tile is closed.
  - Codex resumes in place only by its own thread ID, never `--last`. DeepSeek always gets a folder of its own, because it can only pick up "its last conversation in this folder".
  - Sessions in the home folder don't watch it for results: every file saved anywhere would count.
- **Why:**
  - Prithvi typed `/resume AlexHong` in a session and Claude found nothing: the conversation was started in Ghostty in the home folder, and the session ran in its own empty folder. Claude files conversations by folder and resumes them only there, so copies cut every session off from the terminal.
  - Prithvi wants to move conversations between Ghostty, Terminal and ZombieCrew both ways, and for sessions to behave "however Ghostty works". Copies are still right for trying ideas side by side, which is what a second session in a busy folder usually is.
- **Rejected:**
  - Keeping copies by default and adding an "open in place" switch: the everyday case would need a click, and the terminal still couldn't see conversations started here.
  - Several in-place sessions in one project folder by default: two agents editing one checkout trip over each other.
  - Reading every transcript to name conversations: Claude's store is 11 GB on this Mac.
- **Codex** (review of the built code, 16 Dec) found five more, all fixed: Keep only checked the project's exact folder, so a conversation brought in from a subfolder could have its folder trashed; "open elsewhere" was read when ⌘K opened, not when a conversation was chosen; bringing in and reopening ignored a busy folder; there was no way in the app to ask for a copy; and a saved copy path was trusted wherever it pointed.
- **Codex** (devil's advocate on the plan, 16 Dec) pointed out that `copyPath` meant "disposable" everywhere, so a real folder could reach the Trash through close, a failed start, keep or reopen; that the copy decision had to be made atomically; that Codex's `--last` and DeepSeek's resume would pick up a terminal's conversation in a shared folder; that the home folder widens what an agent can touch; and that the index had to be bounded and validated. All taken.

**D43 · The agents' command is `crew`** (16 Dec 2026, renames D31's `harmonic`)
- **Decision:** the helper on every session's `PATH` is `crew` (`crew sessions`, `crew new`…). `harmonic` stays as a link to it, so conversations that learned the old name still work, and the read-only commands are pre-allowed under both names. Frames for agents (D38) go in `.zombiecrew/frames`, since they now land in real project folders; the folder keeps its own `*` .gitignore. Internal names (the `HARMONIC_*` variables, Swift modules) stay.
- **Why:** Prithvi chose the name. "harmonic" was the working name, and meant nothing to someone who only knows ZombieCrew.

**D44 · Sessions with no project work in `~/ZombieCrew`** (18 Dec 2026, changes D42)

- D42 put sessions with no project in the home folder, like terminal tabs. Claude Code never remembers a trust answer for the home folder ("Yes lasts for this session only"), so every one of them stopped on "Do you trust this folder?".
- They now share one visible folder, `~/<app name>`, made on first use. The trust sheet asks about it once; Claude remembers. Like the home folder, it isn't watched for results (every other quick session's files would count) and is never trashed (`Copies.isDisposable`).
- Sessions saved before this keep their folder: the folder is stored per session, so nothing running moves. ⌘K still resumes a home-folder conversation in the home folder, and one from `~/ZombieCrew` in Quick Sessions.
- `/resume` inside a new session lists only `~/ZombieCrew`'s conversations. On Prithvi's Mac, `~/.claude/projects/-Users-ptharun-ZombieCrew` is a link to the home folder's, so both lists are one. Not built into the app: it relies on Claude's private folder layout.

**D45 · The result opens when you ask, and finds what the agent made** (21 Dec 2026, changes D3 and D24)
- **Decision:**
  - Expanding a session gives its terminal the whole window. The result opens beside it only from its button (the tile's chip, or the toolbar when expanded), a ⌘-clicked link or path, or ⌥⌘I. It closes with its X, and never carries over to the next session. The placeholder for "no result yet" is gone.
  - A video plays when you open it. One that arrives while the pane is open waits.
  - When a turn ends, the app reads the agent's closing message from its hook (`last_assistant_message` from Claude, `last-assistant-message` from Codex) and shows the file it names (`ResultTarget.announced`). The file must exist, be a kind the app shows, and have changed since the last turn ended. A bare name is looked for only in the session's folder and in folders the message mentions. `crew show` in the same turn wins.
  - A saved or shown localhost page is dropped once nothing answers there. A running page gives way to a finished video or model, or to a file saved outside the session's folder, not to its own images. A server is offered once, so one left running doesn't push out a newer video.
- **Why:**
  - Prithvi found the pane useless and cluttering: half the window was an empty placeholder. Prithvi had also made several videos in a session and couldn't play any. Claude saved them to Downloads, which isn't watched, and the session was stuck on a localhost page from a server that had stopped.
- **Rejected:**
  - Relying on the agent to run `crew show`: Claude's instructions never mentioned it, conversations keep the instructions they began with, and it would ask permission each time. The closing message works in every conversation.
  - Watching Downloads and the Desktop: every file you save there would count.
  - Removing the pane: playing what the agent made is the reason to have it.
- **Known limit:** ⌘-click needs the path in one piece. A path the agent itself broke over two lines can't be followed.

**D46 · The page scrolls; only the selected terminal keeps its own scroll** (22 Dec 2026, changes D24)
- **Decision:**
  - When the grid is taller than the window, a scroll moves the page unless the pointer is over the selected session's terminal. ⌥ always scrolls the page. When everything fits, each terminal scrolls under the pointer, as before.
  - A scroll finishes where it began (`ScrollRouting`): a trackpad gesture with its momentum, or wheel clicks less than 0.3 s apart. So the selected terminal doesn't catch the page as it slides under the pointer.
  - Selecting a session from the keyboard or ⌘K, starting one, and leaving Focus scroll the grid to it. Clicking a tile doesn't move it.
  - `GridScroll` watches the app's own scroll events and passes them on, so it works the same with both terminal engines.
- **Why:** Prithvi runs 15 to 18 sessions. Terminals cover the grid and each took every scroll, so there was nowhere to scroll the page from.
- **Rejected:** wide margins or an always-visible scrollbar, which take room from the terminals and make you aim for a strip.
- **Known cost:** with many sessions, reading back in a terminal takes a click on it first.

**D47 · macOS may not pause the app** (24 Dec 2026)
- **Decision:** while an agent's terminal is running, the app holds a `ProcessInfo` activity (`.userInitiatedAllowingIdleSystemSleep`), so App Nap leaves it alone. The Mac itself can still sleep.
- **Why:** on 24 Dec, sessions left overnight stood still for about two hours. When every window is hidden or covered, macOS slows the app down; on a busy Mac it stopped reading its agents' output, the pipes filled, and every agent stopped with it. Measured with the window hidden and 18 busy processes: agents stuck for 35 s of a 40 s test without the activity, never longer than 3 ms with it.
- **Not proven:** the system log doesn't say whether App Nap was on that night. The freeze it causes was reproduced, and matches.

**D48 · Orange means a question, and only that** (24 Dec 2026, changes D16)
- **Decision:**
  - A session needs you when its agent asks something: a permission, a choice, a question. Claude's reminder that it's idle isn't one, and neither is its other news.
  - `/clear` makes the session new again: idle, no old task, and named by the next request unless you named it.
  - Stopping a turn yourself is idle. A usage limit is calm text ("5-hour limit, resets 7pm"): Claude carries on by itself. An error that ends a turn is red, with the reason.
  - When Claude stops but its own background agents are still going, the session is still working. Teammates don't count: they stay on with nothing to do.
  - Orange stays until the question is answered, with Return or a number. Typing half a reply doesn't clear it, a second question keeps it, and neither do Claude's own agents while they work.
  - Finished sessions stay green until you look at them.
- **How:** `Notification` is read by its type, and the `StopFailure` and `Interrupt` hooks are added. Claude Code before 2.1.335 warns about hooks it doesn't know, so those two are written only for a version that has them.
- **Why:** 60 seconds after any turn, and after `/clear`, Claude sends "Claude is waiting for your input". Every session ended up orange, so orange meant nothing.

**D49 · Two views, one search, no result pane** (24 Dec 2026, reverses D3, D22, D38 and D45; changes D7, D24, D26, D28, D36 and D39)
- **Decision:**
  - There's the grid, and one session on its own. The same tile fills the window, its collapse button is where its expand button was, and a labelled Grid button sits at the left of the toolbar. ⌘↩ and a double-click on the header do both.
  - The result pane, the result button on tiles, Compare, the layout picker and the tab strip are gone, and `ResultKit` with them. ⌘-click a file's path and it opens in its own app. Anything that could run, such as an app, a script or an Office file with macros, is only shown in Finder (`LinkedFile`). A web page does open: the browser contains it, and pages are what agents make most.
  - The sidebar lists every session under its project. Click a project for its tiles, a session for that one alone. What needs you is listed at the bottom, where coming and going moves nothing else. Messages show there too, so they never cover a terminal.
  - Search is a field in the toolbar, always there (⌘K). It opens on what needs you, then sessions by last use. Closed is one list by the day it happened, sessions and conversations from other terminals together. Every row says where it was and what you last asked.
  - Closing a session selects the one that moves into its place. It used to jump to the last.
  - Search works on the first screen too, before there's a project.
  - The window opens as you left it.
- **Why:** Prithvi: no one-click way back to the tiles (the toolbar folded into a » menu with 8 sessions), the pane "is not useful enough", search was "embedded", and the order of closed sessions couldn't be worked out.
- **Rejected:**
  - Three layouts were drawn: a rail of projects, "needs you" first, and a board by status. The rail won, with the needs-you list borrowed from the second. The board moved sessions around by itself, so you lost your place.
  - The needs-you list at the top of the sidebar: every row under the pointer moved when it came or went.
  - Codex's advice to cap how tall tiles get, and to drop the collapse button: a real session fills the height, and the way back belongs where you came from.
- **Search never asks for permission.** It looks for folders as you type, so Documents, Desktop and Downloads are read only when a project already lives there. In testing, macOS's prompt took the keyboard mid-word.

**D50 · Dictation: Claude's own in a session, the Mac's in search** (24 Dec 2026, reverses D37)
- **Decision:**
  - Claude sessions start with Claude Code's dictation on: hold Space in its prompt and talk. It can be turned off in Settings.
  - Search has a microphone. It uses the Mac's newer recognizer in your own language and region, helped with your folders' names, and never leaves the Mac. It stops when you pause, and never opens anything by itself.
  - The search field has the keyboard as soon as it opens, so another dictation app works there too.
  - Opening a folder by voice is now search: say or type its name.
- **Why:** Prithvi found the old microphone, on the older recognizer, got the words wrong. On 160 clips of Indian English, the new one got 3% of them wrong; the old one wasn't measured.
- **What it costs:** Claude's dictation sends what you say to Anthropic, as typing does. D37 ruled that out; here it's the agent's own feature, going where the prompt goes.
- **Rejected:** Claude's desktop dictation (it leaves terminals out, and has no API), and starting Wispr Flow through its undocumented link.

**D51 · Needs you reads the question** (24 Dec 2026, extends D48, changes D16)
- **Decision:**
  - When an agent ends its turn with a question it needs answered, such as "Should I ship the wide one or the compact one?", the session is orange and shows the question. It stays orange through typing, looking and a relaunch, until you send a prompt, clear the session, or pick **No Answer Needed** from its menu.
  - An offer after the work is done, such as "Want me to commit it?", is green, with the offer in the header. When it isn't clear which it is, it's a question: a false orange costs a glance, a missed question costs the night.
  - A permission says what it's for: "Wants to run npm test", "Wants to edit Table.tsx". Each request ends by itself, so an answer to one never hides another, including those from Claude's own agents.
  - Codex tells us when it's stuck too, by its own notifications.
- **How:**
  - `ClosingQuestion` reads the last lines of the final message that Claude's `Stop` hook and Codex's `notify` carry. It's rules, not a model. Code, quotes and drafts for someone else are skipped. This reads the agent's message, still never the terminal's text.
  - `PermissionRequest` says what's wanted at once; the `Notification` came 6 seconds later and didn't. `TurnState` holds every rule about status, with no app in it, so all of it is tested.
  - Codex gets `tui.notifications` in its launch command, and Ghostty passes them on. It writes many times a second while it works and says when a turn ends, so 3 quiet seconds mean it was stopped, or it's asking something before it starts.
- **Why:** Prithvi asked whether "needs you" was intelligent or just said so. It followed signals only: about 1 in 4 of Claude's replies end with a question, and all of those showed as done.
- **Tested against real endings:** the rules sorted 124 of 131 clearly labelled ones correctly, and 54 of the 56 that needed an answer. Apple's on-device model was tried first and was worse: it called 13 of 51 real questions optional, and took up to 2.3 seconds.
- **Also fixed:** Codex names each task in a hidden turn of its own. Its end showed the session as done while Codex was still working, and saved the wrong conversation to resume.
- **What it can't do:** DeepSeek has no signals, so its questions still look finished. The rules know English only.

**D52 · A tab is called what its agent calls the session** (24 Dec 2026, replaces D28's naming)
- **Decision:** a session takes the title Claude writes for it, the one `/resume` and the phone show, or Codex's own title. A name given with `/rename` always wins. Until the title arrives, about a second after the first message, the tab has the first words of what you asked. Open and closed sessions from before get their names when the app opens.
- **How:** Claude writes an `ai-title` record in the transcript, next to the `custom-title` one the app already read for `/rename`. Codex names a task in a hidden turn, whose result reaches `notify`.
- **Why:** Prithvi's list had sessions called "Unable to process that request" and "Not a task": Apple's on-device model had refused, and its refusal became the name. In 52 sessions Claude wrote one title each, always before its first reply, and never changed it.
- **Removed:** the on-device model for names (FoundationModels). A session in its own copy also starts sooner, since it no longer waits for a name.

**D53 · A notification when a session needs you, answered where you are** (24 Dec 2026)
- **Decision:**
  - When a session turns orange and ZombieCrew isn't in front, macOS shows a notification with the session's name and what it wants. Finished sessions stay quiet.
  - A question in text can be answered in the notification. A permission can't: clicking it opens the session, so nothing is allowed without seeing it.
  - It goes when the question is answered anywhere, when ZombieCrew comes to the front, and when it quits. An answer to a question that has moved on isn't sent; the app opens and says so.
  - macOS keeps the on and off switch. Settings only links to it.
- **Why:** in nine days of Prithvi's sessions, a third of the replies waited over 10 minutes, and 23 of 75 sessions ended on a question that never got an answer. The app only had a Dock badge and one bounce. D51 made orange reliable enough to interrupt for.
- **When macOS asks:** when you send something while you're in the app. The first build asked at the first question, while you're in another app: the prompt went unseen, and macOS took that as no.

**D54 · A finished session gives up the computer** (24 Dec 2026)
- **Decision:** when Claude is refused computer use because another session has it, ZombieCrew frees it.
  - The session that has it has finished: it restarts in place, its conversation intact, and the refused one is told to try again.
  - It's still working, or has something typed: the refused one waits, up to 10 minutes, and its tile says for whom.
  - A restart would stop something, like a dev server, a scheduled wake-up or a task paused by a usage limit: a notice asks the user.
  - It isn't one of ZombieCrew's: Claude tells the user where to run `/exit`.
- **Why:** Claude gives the computer to one session until that session exits, however long ago it finished. In 12 of Prithvi's 14 blocks since 16 Nov, the session in the way had finished, often hours before. Its own `app_release` and `release_full_control` don't help: on 15 and 16 Dec sessions that had called them still blocked others.
- **How:** a `PostToolUse` hook on the computer use tools looks for the refusal, which names the holder's conversation. It asks the app through the same folder as `crew`, and Claude reads the answer beside the refusal (`additionalContext`). Any other result costs nothing. Claude's lock file is never touched.
- **Never in circles:** the same session isn't restarted twice for the same one within two minutes.
- **Depends on** the wording of Claude's refusal. If it changes, sessions are refused as before and nothing else breaks.


**D55 · A session with no project files itself** (25 Dec 2026)
- **Decision:**
  - A quick session that turns out to work in one folder is listed under that project, added to the sidebar if it's new. A notice says so, with Undo. If you're looking at it, it moves when you look away.
  - "Works in" means at least 3 things done, 70% of them in one folder, and at least one file changed there; or 8 without a change. A folder is the project it's inside, else the nearest git repo, else a folder right under Documents, Desktop, Downloads or GitHub.
  - Claude moves too, with its own `/cd`, when it already trusts the folder, no other session works there, and nothing is typed. Otherwise the session is only listed there.
  - **Move to** in a session's menu puts it anywhere by hand, and then it stays. An empty project lists the sessions that worked in it, and a project's menu can reopen them.
  - The first message starts a session in a folder that isn't in the sidebar yet, when it names the folder or its path.
- **Why:** of Prithvi's 188 conversations, 66 worked in folders while listed under none, and at least five times they asked where a session was. On those 66 the rule files 53, half of them by the third message.
- **Evidence:** the files that Claude's `PostToolUse` hook names, never the terminal (D16).
- **Rejected:** guessing the project from the names of earlier sessions. On real first messages it was right twice and wrong 12 times.
- **What it can't do:** Codex doesn't say which files it changes, so its sessions stay where they are.

**D56 · Idle sessions sleep, and servers are listed** (25 Dec 2026)
- **Decision:**
  - A session idle for 3 hours stops its agent. Its tile says Asleep and what you last asked. A click or a key brings the conversation back. Settings has 1, 3, 8 or 24 hours, or Never. (From 28 Dec until D68 it was a day, because a sleeping session was out of the phone's reach.)
  - It stays awake if it's pinned, has a question, a draft, a server or anything else running, waits for a usage limit, or is the one you have open.
  - Sessions you haven't used for that long open asleep.
  - A session that has a wake-up scheduled never sleeps, and starts when the app opens, on screen or not. Claude brings its wake-ups back with a conversation, but fires them only while it runs. The app saves until when each session has one, as soon as it's set, so a crash in the middle of a turn doesn't lose it. A self-paced `/loop` doesn't come back: Claude drops it when it stops.
  - What sessions left listening on a port shows on their tile, and all of it at the bottom of the sidebar with its memory, to open or stop. Servers of closed sessions are listed too.
- **Why:** memory. A Claude session holds 130 to 370 MB for as long as it's open. One session's dev servers held 1.4 GB, 20 hours after anyone looked at them.
- **How:** everything an agent starts inherits its session's ID in the environment, so `Servers` finds a server even after its agent has gone, and can't touch anything else on the Mac. A look takes about 10 ms. Stopping sends SIGTERM to the server and what only started it, then SIGKILL after 3 seconds.
- **What it costs:** a sleeping session can't be opened from the phone. The front desk can wake it from there (D60), or pin it to keep it there.
- **Rejected:** stopping servers automatically. Only the user knows whether one is still looked at.

**D57 · Helpers** (25 Dec 2026, extends D31)
- **Decision:**
  - `crew helper TASK` starts a session for a piece of the caller's work, waits, and prints its last message. Then the helper closes, with Undo. Claude may use it without being asked, for long separate work only.
  - In a project it works in its own copy, from the caller's last commit. If it changed files, it stays, asleep, and the answer says where they are. The caller brings them over and runs `crew close`, which only closes its own helpers.
  - `--here` is for work that only reads. With no project, it shares `~/ZombieCrew`.
  - At most 3 work at once (Settings: none, 1, 3 or 5), and a helper can't start helpers.
  - Ask one something yourself, and it's your session from then on: nothing closes it but you. One that's pinned or open in front of you doesn't close either.
  - Close the session that asked, and its helpers stay open with their results.
- **How:** Claude runs the command in the background, which has no time limit, and hears when it ends. It asks the app every 3 seconds. The answer is `last_assistant_message` from the `Stop` hook. The caller's `Stop` lists the command, so its tile shows it's still waiting.
- **Why:** agents opened sessions for each other nine times in a week, and nothing came back: the user carried the result over.
- **Rejected:** typing the answer into the caller. It could land in the middle of the user's own typing.

**D58 · Fresh start** (25 Dec 2026)
- **Decision:** **Fresh Start** asks Claude for a handover note, then starts a new conversation that reads it, in the same session, with the same name. It's in the session's menu, and on the selected tile once Claude has compacted the conversation three times. Undo goes back to the old conversation.
- **The note** is in `.zombiecrew/` in the project, listed in `.git/info/exclude`, so git doesn't see it and `.gitignore` isn't touched. The new conversation also gets the path of the whole old one, to search.
- **It asks first** when something is running, because that stops, and when you've typed something, because that would be lost. If you carry on in the old conversation meanwhile, it stays.
- **Why:** 8 of Prithvi's 36 open conversations had been compacted five times or more, one 34 times. Each time Claude keeps a summary of about 2% of it.
- **How:** Claude restarts with the note as its task, rather than `/clear`. That frees its memory, and it learns what this version of the app can do.
- **Rejected:** letting the new conversation start on the next steps by itself. It says where things stand, and you say go.

**D59 · A permission in plain words** (25 Dec 2026, extends D51)
- **Decision:** a permission for a command shows Claude's own description of it: "Wants to write the guide and tidy test files". Without one, a short command shows as it is, and a long one says only which folder it runs in: "Wants to run a long command in site". The same words are on the tile, in the sidebar and in the notification.
- **Why:** Prithvi got a notification that began `cd ~/Documents/…; python3 - <<'P' p='notes/…`. It came with a description, which the app ignored.
- **What it costs:** the description is Claude's word for what the command does. So a notification still can't allow anything. It opens the session, where the whole command is.
- **Rejected:** asking Claude for descriptions in its instructions. In a test it gave one for all five commands with or without that.

**D60 · Front desk** (28 Dec 2026, extends D31)
- **Decision:**
  - One Claude session knows all the others. Ask it what needs you, answer several sessions in one message, give it new work, or have it wake a session. It has its own row at the top of the sidebar and ⌘0, and it's on the phone like any session with Remote Control.
  - It never sleeps, starts first when the app opens, and starts again if its agent closes. So its reminders fire, and there's always one session the phone can reach.
  - Only the front desk can say something to another session (`crew tell`) or wait for what one says (`crew hear`). Any session can see what waits, wake one or reopen a closed one.
  - What it passes on is marked "From the user, through the front desk", and a notice in the app says what went where.
  - It passes on what you said and nothing else. It can't answer a permission or a choice Claude Code shows: those stay in the session.
  - A session that's asleep starts with the message. One that's working, has a draft typed or waits for a usage limit gets it as soon as it can take it. The message is saved, so it survives closing the app. (A draft left alone no longer holds it up: D66.)
  - When the app opens, sessions used in the last day that have Remote Control start too, on screen or not. (Since D68, only those that wouldn't be asleep by now.)
- **Why:** in two weeks, sessions stopped on a question about 375 times. A quarter waited over half an hour, and 103 needed six words or fewer. New work was typed into whichever session was at hand, which filled that conversation with something else.
- **How:** nothing polls. The app hears from each session the moment something changes (D16), and the front desk asks the app only when you ask it. `crew hear` waits in the background, and Claude Code tells the front desk when it ends.
- **What it costs:** one more session's memory, 130 to 370 MB. A message can't be taken back once a session has it. If the app closes while the front desk waits to hear, it has to be asked again.
- **Rejected:** a separate app or a web address for giving out tasks. Claude's phone app is one already, and an address would be a way into the Mac for others. A front desk that looks at every session every few minutes: it costs usage and memory to find out what the app knows already. Letting every session talk to the others: one that misreads a web page could give orders to the rest.

**D61 · Opens again by itself** (28 Dec 2026)
- **Decision:** when the app closes without being quit, it opens again within a few seconds, in the background, and says so. On by default, with a switch in Settings. Not when it closed within a minute of opening, so a crash at launch can't go round for ever.
- **Why:** sessions, wake-ups, the front desk and the phone all need the app open, and you may not be at the Mac.
- **How:** a file holds the app's process ID while it runs, and quitting removes it. A small script outside the app looks every 5 seconds whether that process is there, and opens the app if it isn't but the file is.
- **What it doesn't cover:** a restart of the Mac.
- **Rejected:** a launch agent. It would show up in Login Items and need its own approval and removal.

**D62 · Directions and jobs** (28 Dec 2026, extends D60)
- **Decision:**
  - Beside the front desk there's one box for directions: what you want done without asking each time, in your own words. When you save it, the front desk makes a job of each thing in it. You can also just ask it for something regular.
  - Every job is in a list, with its times, what it's doing or has for you, and a menu to run, pause or remove it.
  - The app keeps the times, not the conversation. One that passed while the Mac slept is made up for once.
  - Each time a job runs is a round: a new session, listed under Front Desk, which reads the job's notes and your directions, works, saves its notes and closes. It either brings you a report or says that nothing needs you.
  - A job goes on looking while a report waits for you. Each report stays in the session that wrote it, and the next round is told what waits, so nothing comes twice. With three unanswered it looks no further until you've answered one, so nothing piles up. (Since D66, one you've left twice makes way.)
  - One round of a job looks at a time, and two rounds at most work at once.
  - A report comes through the front desk, on the phone too. Your answer goes back to the round that wrote it. The report stays until then: neither news in that session nor a question you type about it takes it away.
  - An error that ends a round is told, once if it keeps coming back, and the next round takes its place. That one covers everything since the last round that got to its end. If it was doing what you had said yes to, it comes back as a report, because some of it may be done. A round you stop with Esc stays stopped, and makes way for the next one.
  - A round you asked for tells you how it went, also when there's nothing for you to do. One that ran at its time only speaks up when there is.
- **Why:** answering is quick, but someone has to notice there's something to answer. Prithvi asked for a front desk that looks for work, gets it ready and waits for a yes, for any team and any kind of work.
- **How:** `Job` and its schedule are in `library.json`. `crew job`, `crew jobs` and `crew remind` are the front desk's, `crew ready` and `crew finished` a round's. A round's last message is its report, so nothing is written twice. A job's folder is `~/ZombieCrew/Front Desk/<job>`, with its `Notes.md`.
- **Reaching the phone:** Claude holds a notification back for a minute after anything was typed in its session, and for as long as its terminal has the keyboard. What the app types counts too (tested 28 Dec). So the front desk runs `crew notify` first, which waits for that, and stays quiet if you're there.
- **What you read:** Claude Code cuts what's written before a command down to a line (seen 29 Dec), so a report told that way was lost. The front desk runs its commands first, then says everything in its last message.
- **What it costs:** every round uses your limit, whether or not it finds something. The app has to be open, and the Mac awake.
- **Changed 29 Dec 2026:** at first there was no next round while a report waited. With an hourly job, one report left open would have stopped the checks for the rest of the day.
- **Rejected:** having the round that waits look again itself. Its whole conversation would be read again every hour, and its new report would take the place of the one you were about to answer. Claude's own scheduled tasks: they're gone after a quit and a cleared conversation (tested 28 Dec). One long session per job: it fills up, and keeps its memory all day. Ready-made jobs for Slack, GitHub and so on: everyone's work is different, and a sentence does it.

**D63 · Nothing goes out without a yes** (28 Dec 2026)
- **Decision:** a round can read anything and prepare anything on the Mac. Sending, posting, pushing, publishing, and clicking or typing in the browser wait for your yes. The app holds the lock, not the instructions.
  - A yes counts when you say it to the front desk, which passes it on with `crew approve`, or type it in the round yourself. It has to come after the report has been shown: one you gave to something else doesn't count.
  - It holds for that turn, and for what the turn starts, such as a deploy that goes on by itself. The next report ends it.
  - A helper of a round has the same lock. A lock on the tile shows it.
  - The front desk can only look until you speak: news from the app or from a session never lets it say yes, pass something on or start anything.
- **How:** a round starts with a settings file whose `PreToolUse` hook asks the app about every tool that isn't known to only read. `RoundGuard` answers, and no answer counts as a no, running out of time too (`onFailure`, Claude Code 2.1.295).
  - A program has to be known to stay on this Mac (`ShellGuard`), because a list of those that send would always miss some. It goes by what a command does, wherever the word is that says so: `npx wrangler@latest deploy` and `npm --prefix site run deploy` wait, and `vercel logs` doesn't. The project's own scripts are read before they run. A database migration waits unless it only plans.
  - Off limits are the files that say what a round may do, and what runs later without one: the app's own, Claude's settings, Git hooks, login items and hidden files in your home folder.
  - A prompt is yours if you typed in that terminal since the last one, answered from a notification, or can type to it from your phone (`AgentLauncher.voice(of:isTyped:)`). The app marks its own. Claude is prompted by other things too, and they don't sign: a background command that ended, a timer, another session, a usage limit that reset (tested 28 Dec). That's also why rounds and the front desk can't set timers of their own.
  - `TurnVoice` follows whose words each turn acts on. What you type while Claude works counts once Claude has read it, which is after its next tool. If there's none, it begins a turn that no hook announces. An agent Claude started goes by the turn that started it: its tools carry the ID of whatever turn is on (both tested 29 Dec, 2.1.358).
- **What it doesn't cover:** code can send something in ways that reading it doesn't show. The round is told the rule, and Claude's own permissions still apply. Links it opens are requests too.
- **What it costs:** some harmless commands wait too, such as `git push --dry-run`. Of 34,000 real ones, 6% would: mostly pushes, requests that send, other agents, and commands that open or stop other apps.
- **Exceptions:** two, which you give one job at a time (D67).
- **Rejected:** instructions alone. A list of commands that send. Claude's sandbox, for now: it would hold scripts too, but `gh`, Swift and Xcode builds, a hidden Chrome and Docker don't work in it.

**D64 · The front desk starts afresh every day** (28 Dec 2026)
- **Decision:** once a day, when it has been quiet for 3 hours and nothing waits, the front desk begins a new conversation. What it knows is in the app, your directions and its `Notes.md`.
- **Why:** a conversation that goes on for weeks gets summed up again and again, and forgets (D58).
- **How:** the app types `/clear`, which keeps its place on the phone (tested 28 Dec).

**D65 · Jobs have no icons of their own** (29 Dec 2026)
- **Decision:** the front desk has one standard symbol, like the rows around it. A job is its name, its times and its status dot, the same as any session.
- **Why:** jobs are whatever someone asks for. An icon would only mean something for the few apps we had thought of, and be decoration for everyone else's "Backups" or "Invoices". The name already says what the job is, and the dot and its words what it's doing.
- **Rejected:** little zombie faces in the colours of the app a job is about (drawn 29 Dec, never released). They were noisy, and needed a list of known apps.

**D66 · A front desk you can keep up with** (31 Dec 2026, extends D60, D62)
- **Decision:**
  - **Five things at most** wait for you at the front desk, numbered 1 to 5. A number is free again once its thing is settled. When a sixth comes, the one that matters least goes, and it says so once.
  - What you've left twice isn't brought up again. A job with three reports waiting goes on by itself: the oldest one you've seen and left on two visits makes way. Its session can be reopened for 30 days. Going back and forth about it is one visit.
  - **A draft you've left doesn't stop its messages.** After two minutes without a key, the draft is set aside, the message goes in, and the draft comes back.
  - **A message is checked.** If Claude says nothing at all for three minutes after one, the app presses Esc, which closes a tip or a question on screen, and says it again. After that it asks for you.
  - **One session does a thing.** A new round is told what other sessions offer or are working on, and leaves that alone.
  - `crew hear` waits for what a session left running, such as a build, for up to an hour. What it says before that isn't its last word.
  - The front desk can close a session when you ask it to: not one that works, runs something, waits for you, is pinned or is in front of you.
  - Removing a job asks first, and Undo brings it back with its times, its permissions and what it had waiting for you.
- **Why:** two real days with it. One half-typed line in its box kept three messages from it for a day, and nothing said so. The numbers reached 31, and most were never answered. A job was removed by a slip, and Undo only brought back its session. A round did a review that another session had offered to do.
- **How:** Claude Code's own Control-S sets a draft aside, and puts it back after the next thing that's sent. On an empty box it does nothing (tested 31 Dec, 2.1.358). Codex has no such key, so there a draft still holds messages up.
- **Rejected:** clearing the draft: it may be something you still want. Counting keys to know whether the box is empty: an arrow or a paste makes that wrong. Dropping reports by age: an hourly job would drop what you haven't seen.

**D67 · Two things a job may do without asking** (31 Dec 2026, extends D63)
- **Decision:** you can let one job do either of these without a yes each time. Say it to the front desk or in your directions, and the job's card shows it, with a way to take it back. Everything else still waits.
  - **Leave drafts on a website:** a message typed into an empty box there, unsent. You send it.
  - **Update your own pull requests:** push commits to your open ones, and answer review bots. It never merges, forces, or says a word to a person.
- **Why:** the user had to find each conversation, paste the draft and send it, and gave the same yes to every conflict and every note from a review bot.
- **How:** the round can't do either by itself. The app does, after checking.
  - The round calls the browser's JavaScript tool with `draft("TEXT")` and nothing else. The app reads the text and hands Claude its own script instead (`updatedInput` of the `PreToolUse` hook). The script checks the website, finds the box, stops if anything is written there, types, and presses nothing. No other script runs.
  - `crew pr push` and `crew pr reply` ask GitHub first. The pull request has to be open and yours, its branch neither the main one nor protected, and what's pushed has to follow what's there. A change to what runs on GitHub (`.github`) waits for a yes, and so does a pull request that merges by itself, a branch that another one goes into, and a project with its own check before a push. A reply goes only where nobody but bots and you has written. It can't have an @ in it, or read as an order to merge.
  - It pushes from a repository the app makes for the moment, which only borrows the folder's commits. The folder's settings, remotes, hooks and replaced commits don't count: the round could have changed those.
  - You hear what went out, also when there's nothing for you to do.
  - Only the front desk can give a permission, in a turn you began, before it has read what any session says. A round can't, and neither can news.
- **What it doesn't cover:** other places for pull requests than GitHub, and websites whose message box isn't an ordinary one. Scripts that a workflow on GitHub calls, such as those in `package.json`, aren't held back the way `.github` is. Nor does the app know a website that shows others what's typed before it's sent, so it only stays out of boxes that fill half the page.
- **Rejected:** letting a round click and type on the website itself: a page can put a Send button anywhere. Allowing `git push` for the job: it could push anywhere. One switch that allows everything: nobody could say what it covers.

**D68 · Sessions sleep sooner, and the front desk tidies up** (1 Jan 2027, changes D56, extends D60, D66)
- **Decision:**
  - Sessions sleep after 3 hours again. When the app opens, those used in that time start, and the rest stay asleep.
  - `crew sleep` puts one to sleep when you ask the front desk to. What keeps a session awake is the same as before (D56).
  - The front desk may close finished sessions by its own choice, if you say so in your directions or to it. It looks once a day, when you first write to it, and says which ones it closed. Each can be reopened for 30 days.
  - For those the app is stricter than when you ask: not one you had open in the last day, one with a question, a helper's, or one that works in its own copy, because that may hold work that's nowhere else.
- **Why:** sleep was stretched to a day because a sleeping session couldn't be opened on the phone. Now the front desk is always there, and wakes any session with what you tell it. So the memory can come back.
- **What belongs in the app, and what in the directions:** the app has what can be done and its limits. What someone prefers goes in their directions, and they win over what the app tells the front desk, such as five things at most.
- **Rejected:** closing old sessions by default: a session that's gone without your having said so is a fright, even if it can come back. Closing at night, when nobody has written: the front desk only looks until you speak (D63).

**D69 · The sidebar's list ends above what's under it** (1 Jan 2027)
- **Decision:** what needs you, the servers and the notices are under the list, not on top of it.
- **Why:** they had no background of their own, so with many sessions the rows showed through the words.
- **Rejected:** a solid or blurred background behind them: it hides rows just the same, and adds a surface.
