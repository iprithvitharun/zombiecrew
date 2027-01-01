# Changelog

Every release of ZombieCrew. The website's changelog and each GitHub release are made from this file, so a release needs its section here first.

## 0.5.0 · 1 Jan 2027

### Front Desk

- At most five things wait for you, numbered 1 to 5. What you've left twice isn't brought up again.
- Something half typed in its box no longer keeps messages from it. Your draft is set aside, and comes back.
- If a message doesn't arrive, because Claude had something else on screen, it's sent again.
- "Close the finished ones" works. Each has Undo, and can be reopened for 30 days.
- It can close finished sessions without being asked, if your directions say so: "Close sessions that are finished and that I haven't used for 3 days."
- What you write in your directions wins over how it works by default, such as five things at most.
- When you ask it to tell you once a session is done, it now waits for that session's builds and checks too.

### Jobs

- You can let a job do two things without asking each time: leave drafts on a website for you to send, and keep your own pull requests up to date. Say it to the front desk or in your directions. The job's card shows it, and takes it back.
- It never merges, sends a message or writes to a person without your yes.
- A job leaves alone what another session is doing or has offered.
- A report you've seen and left twice makes way for new ones.
- Removing a job asks first, and Undo brings it back as it was.

### Sessions

- Sessions sleep after 3 hours again, which frees their memory. The front desk wakes them, also from your phone. Change the time in Settings.
- The sidebar's list no longer runs behind "Needs you".

## 0.4.0 · 29 Dec 2026

### Front Desk

- One session that knows all the others. Ask it what needs you, answer several sessions in one message, or give it something new to start. Find it at the top of the sidebar, or press **⌘0**.
- It never sleeps, so it's always on your phone. From there it can wake a sleeping session or reopen a closed one.
- Ask it to tell you when a session is done, or to remind you of something.
- It only passes on what you say. Permissions still need you, in the session itself.

### Directions and jobs

- Tell the front desk what you want done without asking each time, in your own words: "Support inbox: weekdays at 9:00 and 15:00. Find questions nobody has answered, and draft the replies." It makes a job of each thing.
- Each job runs at its times, every hour if you like, in a session of its own. It gets things ready, and brings you at most a few of them. Its notes carry over to the next time.
- It goes on looking while something waits for your answer, until three do.
- Nothing is sent, posted or published until you say yes. The app holds that lock.
- Run, pause or remove a job from the list beside the front desk.
- The front desk starts a new conversation every day, so it stays quick.

### Always there

- Sessions now sleep after a day, not 3 hours. You can change that in Settings.
- Sessions you used in the last day start when ZombieCrew opens, so they're on your phone without a click on each.
- If ZombieCrew closes unexpectedly, it opens again by itself.

## 0.3.0 · 27 Dec 2026

### Sessions file themselves

- Start a quick session, and once it's clear which folder it works in, it moves under that project in the sidebar. The project is added if it wasn't there. Undo puts it back, and **Move to** in a session's menu puts it anywhere you like.
- Name a folder in your first message and the session starts there, even if it isn't in the sidebar yet.
- An empty project lists the sessions that worked in it, so you can pick up where you left off.

### Idle sessions sleep

- A session that has been idle for 3 hours sleeps, which frees its memory. Click it and the conversation carries on. Change the time in Settings, or pin a session to keep it awake.
- While it sleeps, it can't be opened from your phone.
- A session that has scheduled a wake-up stays awake, and starts again by itself when ZombieCrew reopens.

### Servers you forgot about

- Dev servers and anything else your sessions left running are listed at the bottom of the sidebar, with the memory they use. Open one, or stop it.

### Helpers

- Claude can start a helper for a long, separate piece of work. It opens as its own session, sends its answer back, and closes. If it changed files, it stays until they've been brought over.
- Choose how many can work at once in Settings, or none.

### Fresh start

- Long conversations lose detail every time Claude shortens them. **Fresh Start** saves a handover note and carries on in a new conversation, in the same session. It's offered once a conversation has been shortened three times. Undo takes you back.

### Notifications you can read

- When a session asks to run something, it says what that does, like "Wants to write the guide and tidy test files", instead of showing the code. Click it to see the whole command.

### Also

- Long pastes, such as dictation, show as what you said in search instead of "[Pasted text #1]".
- In a repository, a session with the same name as one you closed starts again instead of failing.

## 0.2.5 · 24 Dec 2026

### Sessions don't stall any more

- Sessions keep working when ZombieCrew is hidden or covered. macOS could put the app to sleep, and every agent stopped until you came back.

### One click back

- An expanded session has a **Grid** button at the top left, and its collapse button is right where you clicked expand. **⌘↩** and a double-click on its header work too.
- The sidebar lists every session under its project. Click a project to see its sessions side by side, or a session to see it alone.
- ZombieCrew opens the way you left it.

### Search

- Search is always at the top of the window (**⌘K**). It finds sessions by name or by what you last asked, and projects and folders too.
- **Closed** is one list, newest first and grouped by day. Each row says which project it was in and what you last asked there.

### Orange means a question

- A session turns orange only when its agent can't go on without you. "Claude is waiting for your input" no longer counts, and neither does a session you cleared. It stays orange until you answer.
- That includes a question in plain text, like "Should I ship the wide one or the compact one?". The question shows on the session. If it needs no answer, choose **No Answer Needed** from the session's menu.
- When the work is done and the agent only offers more, like "Want me to commit it?", the session is green and shows the offer.
- A permission says what it's for, like "Wants to run npm test". This works for Codex too.
- What needs you is listed at the bottom of the sidebar, with what each one wants.
- After **/clear**, a session is new again: no old name, and it doesn't start its old task when ZombieCrew reopens.
- A usage limit says when it resets, like "5-hour limit, resets 7pm", instead of asking for you.

### Answer from anywhere

- When a session needs you and you're in another app, a notification says which one and what it wants. You can answer a question right there. A permission opens the session, so you see what you're allowing.
- macOS asks once whether ZombieCrew may notify you. You can change it in Settings.

### One computer, many sessions

- Only one Claude session at a time can use the computer, and it used to keep it long after it had finished. Now, when another session needs it, ZombieCrew restarts the finished one and the other carries on. Its conversation stays as it was.
- If the first session is still working, the other waits for it. If a restart would stop something, like a dev server, ZombieCrew asks you first.

### Names that fit

- A session is called what Claude or Codex calls it, the same name you see on your phone and in **/resume**. Your own **/rename** always wins.
- Older sessions get their proper names too, including closed ones, so nothing is called "Not a task" any more.

### Talk to it

- Hold **Space** in Claude's prompt to dictate, with Claude Code's own dictation. What you say goes to Anthropic, like what you type. Turn it off in Settings.
- The microphone is now in search. It uses the Mac's newer speech recognition, in your own accent's version of the language, and knows your folders' names. It stays on your Mac.

### Tidier

- The result pane, Compare and the row of tabs are gone. **⌘-click** a file's path to open it in its own app.
- Messages show in the sidebar instead of over a terminal.
- Closing a session selects the one next to it, not the last one.
- **View › Hide Sidebar** (**⌃⌘S**).
- **⌘** with a number no longer types that number into an agent when there's no session at that number.

### Fixed

- Codex sessions no longer say they're done while Codex is still working, and reopen in the right conversation.
- Pressing **Esc** to stop Codex no longer leaves its session "Working".
- Older closed sessions that worked in a real folder reopen again. Some had lost their record of that, so ZombieCrew said it couldn't reopen them.
- Reopening a closed session whose conversation is already open takes you to it.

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
