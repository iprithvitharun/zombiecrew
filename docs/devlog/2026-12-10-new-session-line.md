# The project picker that wasn't

10 Dec 2026 · New sessions · Decision D28

## The change
Pressing + used to open a small form: a text field, a project picker, agent buttons and Start. Now it adds the new session straight to the grid as one prompt line, drawn like the terminal it's about to become. You type what you want and press Return. Press Return on an empty line and the agent simply opens, and you type into the agent itself. The project is worked out from what you type, and shown on a chip as you type.

- Stills: `assets/2026-12-10-new-session-line.png` ("trim the intro of trip video" typed while looking at meal-planner; the chip has already moved to trip-video), `assets/2026-12-10-empty-project-line.png` (an empty project is the same tile, alone, with one `#` comment line saying what a session is)
- Recording: not made yet. Suggested: ⌘T, type a sentence naming another project, watch the chip change, Return, 10 s.

## The decision
Chose to guess the project from the line you type in Harmonic, before the agent starts. The first plan let the agent claim a project halfway through the conversation and then moved it there. Codex, asked to argue against it, took that apart: moving a running agent means restarting it in another folder and transplanting its transcript through each CLI's private storage, and an agent shouldn't decide which folders it gets to write in. Guessing from your own words, then fixing it at Return, gives the same "it just knows" feeling with none of that. A second Codex pass on the finished code found three real bugs before anyone else hit them: a blank Codex session restarting into the wrong conversation, one-word project names catching ordinary words, and Return doing nothing at all with no agent installed.

## Craft detail
The line uses the terminal theme's own background and text colour, so in Midnight it's navy with pale text, and when it turns into a real terminal nothing jumps. And while you type, the selected terminal stops grabbing the keyboard back. Without that, the grid's re-layout handed focus to the terminal mid-sentence.

## The number
From two clicks and a menu (+, pick a project, type, Start) to one key and a sentence: ⌘T, type, Return. Opening an agent with nothing typed is two keys: ⌘T, Return.

## Snippet
```swift
/// "make a web page" isn't about the project "web"; "fix the header in web" is.
static func mentions(_ name: String, in haystack: String) -> Bool {
    guard !name.isEmpty, haystack.contains(" \(name) ") else { return false }
    if name.contains(" ") { return true }   // "meal planner" counts anywhere
    return pointers.contains { haystack.contains(" \($0) \(name) ") }      // in / to / for web
        || containers.contains { haystack.contains(" \(name) \($0) ") }    // web repo / project
}
```
