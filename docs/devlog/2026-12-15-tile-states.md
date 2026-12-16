# A light runs round the edge while an agent works

15 Dec 2026 · Tile states · Decision D35

## The change
Each tile's edge now says what its session is doing. While the agent works, a soft light travels round the tile's hairline. When it needs you, the edge turns orange and its glow blooms once, then holds still. Idle stays quiet, and the selected tile keeps its blue line, with the light running over it when it works.

- Still: `assets/2026-12-15-tile-states.png`, every state on six tiles.
- Recording: not made yet. Suggested: two tiles working, one turning orange as it asks a question, 10 s.

## The decision
The obvious way to animate a terminal is a shader inside it, and Ghostty can run one. But an animated shader redraws the whole terminal every frame, for every working tile. Instead, the light is a Core Animation layer over the tile. The window server moves it along the edge's path, so the app does nothing per frame and Ghostty only draws when the text changes. A wave inside the terminal was turned down too: it sits over the text you're reading.

## Craft detail
The light is a round gradient, but you only ever see it through a ring cut to exactly the shape SwiftUI draws the border with: inset by half the line, with the corner radius shrunk by the same amount. So it lights the 1 pt line and nothing else, and it follows the squircle corners without a seam. It moves at the same 400 pt a second on any tile size, so a big tile isn't frantic, and each tile starts at a different point so a full grid doesn't pulse in step. In dark mode a feathered copy of the ring adds a faint halo; in light mode the halo looked like a smudge, so it's off.

## Number
0% CPU in the app with three lights running. The window server showed no change beyond its normal noise.

## Snippet
```swift
let lap = CAKeyframeAnimation(keyPath: "position")
lap.path = edgePath                 // the border's own centre line
lap.calculationMode = .paced        // even speed, corners included
lap.duration = perimeter / Motion.beamSpeed
lap.repeatCount = .infinity
lap.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
light.add(lap, forKey: "lap")       // light sits in a layer masked by the ring
```
