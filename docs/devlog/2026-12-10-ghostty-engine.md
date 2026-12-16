# Six terminals, and the main thread stays free

10 Dec 2026 · Spike · Decision D27 (proposed)

## The change
Harmonic's terminals can now be drawn by Ghostty's engine instead of SwiftTerm, behind a setting, with Ghostty as the default on the spike branch. Colours follow your Ghostty theme (485 come with it), or Harmonic's own Light and Midnight.

- Stills: `assets/2026-12-10-ghostty-six-terminals.png` (the benchmark: six terminals repainting at 30 fps), `assets/2026-12-10-ghostty-tokyonight.png` (the app in TokyoNight)
- Recording: not made yet. Suggested: the benchmark window in both engines, side by side, with the main-thread number on screen, 15 s.

## The decision
Chose Ghostty's full library over SwiftTerm, and over libghostty-vt. The earlier decision (D15) turned Ghostty down because "drawing would be ours", which is only true of libghostty-vt; the full library draws with Metal on its own thread. Harmonic still owns the PTY, so it sees every byte for liveness without reading a word of it.

## Craft detail
The first Ghostty numbers were worse than SwiftTerm's on dropped frames, while the main thread sat almost idle. The cause was a synchronous draw: the Swift wrapper asked every surface to draw on the main thread at each burst of output, then waited for the renderer thread. One setting, added in our fork of the wrapper, leaves those frames to the renderer, as Ghostty's own app does, and the dropped frames went from 3.2% to zero.

## The number
Six terminals each repainting a long transcript 30 times a second: SwiftTerm keeps the main thread 26% busy and a keypress waits up to 10.7 ms; Ghostty, on our fork, 4.0% and 0.8 ms, with no dropped frames. Measured with `mac/Bench` (a probe asks the main queue for a turn every 10 ms), release builds, two 20 s runs each.

## Snippet
```swift
func dataReceived(slice: ArraySlice<UInt8>) {      // on the PTY's own queue
    session?.receive(Data(slice))                   // Ghostty parses on its queue, draws on its thread
    let notify = lock.withLock {
        guard _reportsOutput, !outputInFlight else { return false }
        outputInFlight = true                       // one hop to the main thread at a time
        return true
    }
    if notify { onEvent?(.output) }
}
```
