# Turning off Remote Control no longer clears the chat

15 Dec 2026 · Agents · Decisions D33 and D34

## The change
The phone button on a Claude tile used to restart Claude to switch Remote Control. Claude then redrew the conversation, and one it had compacted while idle came back as just a summary, so the chat looked wiped. Now the button types Claude's own `/remote-control` into the session, as you would. The chat gets one line, "Remote Control disconnected.", and everything else stays: the conversation, the scrollback, and any dev server Claude started.

- Stills: none yet. Suggested: a tile before and after, with the `/remote-control` line under the last reply.
- Recording: not made yet. Suggested: click the phone button, then cut to the phone with the session gone from the list, 10 s.

The same day the button itself got a clear state (D34). It used to be the same grey on or off, so you couldn't tell. Now it's lit in the accent on a soft capsule while Claude has Remote Control on, and grey with a slash when it's off. While a switch waits for Claude's turn to end, or hasn't been confirmed yet, the new symbol pulses like the working dot.

## The decision
The restart came from a rejected idea (D30): turning Remote Control off opens Claude's own panel, and the app shouldn't drive a menu it can't see. Testing it showed the panel opens on Continue and its list wraps, so one Down lands on "Disconnect this session". At an empty prompt Down and Return do nothing, so if the panel is slow to open, nothing happens. Codex, asked to argue against the plan, warned off the obvious safety net: if the switch doesn't confirm, restarting brings back exactly what was wrong. So the app doesn't restart. The button goes back to the true state, and a notice says to type the command yourself.

## Craft detail
The app types the command and its Return in one write, so nothing you type can land between them. Before each key that follows, it checks whether you've typed anything, and stops if you have. Claude's "waiting for your input" reminder, which turned a quiet session orange after a minute, now also counts as between turns. Before, it held a switch back until the next turn.

## Number
Off took 2.7 s and on 1.7 s in an isolated copy, with the same Claude process before and after.

## Snippet
```swift
func typeRemoteControl(_ on: Bool) async -> Typed {
    guard isBetweenTurns else { return .notYet }
    terminal.type("/remote-control\r")        // one write: nothing lands in between
    guard !on else { return .sent }
    try? await Task.sleep(for: .seconds(1))   // Claude's panel opens on Continue
    guard isBetweenTurns else { return .interrupted }
    terminal.press(.down)                     // wraps round to "Disconnect this session"
    // …then, if you still haven't typed anything, Return.
}
```
