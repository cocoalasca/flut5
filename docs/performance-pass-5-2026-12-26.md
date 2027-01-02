# Fifth performance pass, 26 December 2026

On top of the memory round (`fb37f1d`, branch `perf/memory`), which itself is on top
of the [fourth pass](performance-pass-4-2026-12-22.md) in `main`. Everything
is on the branch `perf/fifth-pass`, one change per commit. Nothing is merged or
pushed.

Measured on an Apple M3 Pro with Flutter 3.50.4 and Chrome 159, at 1280 x 713 and a
pixel ratio of 2, without a frame rate cap. The Mac ran on battery. Windows, Linux,
phones and other browsers could not be measured here.

## Result

The goal was three times the fps in the whole library, without a change that anyone can
see. **It isn't met everywhere.** Of the 30 scenes below, compared with the version from
before this pass:

| | 3x or more | 2 to 3x | 1.2 to 2x | level |
| --- | --- | --- | --- | --- |
| Web debug | 4 | 9 | 14 | 3 |
| CanvasKit | 9 | 9 | 5 | 7 |

| | Web debug | CanvasKit |
| --- | --- | --- |
| 900 blurred shapes | 41 → 186 (**4.6x**) | 40 → 177 (**4.4x**) |
| 500 shapes with shadows, glow and blur, all moving | 30 → 116 (**3.9x**) | 30 → 185 (**6.1x**) |
| 5,000 particles, all different | 38 → 134 (**3.5x**) | 120 → 446 (**3.7x**) |
| Demo 8, arcs with a trail | 133 → 416 (**3.1x**) | 383 → 2,472 (**6.5x**) |
| 8,000 bent lines | 78 → 220 (2.8x) | 88 → 567 (**6.4x**) |
| 20,000 points of many colours | 41 → 102 (2.5x) | 109 → 320 (2.9x) |
| 12,000 rects of many colours | 64 → 159 (2.5x) | 145 → 576 (**4.0x**) |
| 3,000 turned rects | 92 → 222 (2.4x) | 250 → 813 (**3.3x**) |
| 2,600 custom shapes and outlines in runs | 37 → 85 (2.3x) | 49 → 193 (**3.9x**) |
| 6,000 glowing particles | 78 → 177 (2.3x) | 322 → 663 (2.1x) |
| 800 small figures | 56 → 126 (2.2x) | 109 → 389 (**3.6x**) |
| 3,000 shapes, all different | 59 → 126 (2.2x) | 158 → 327 (2.1x) |
| 3,000 different shapes in `MULTIPLY` | 60 → 119 (2.0x) | 156 → 324 (2.1x) |
| A tree of 4,000 branches | 128 → 248 (1.9x) | 368 → 850 (2.3x) |
| 6,000 flow lines | 60 → 108 (1.8x) | 184 → 381 (2.1x) |
| Constellation, 450 stars and their lines | 221 → 390 (1.8x) | 714 → 1,020 (1.4x) |
| 9,000 cells of noise | 48 → 85 (1.8x) | 120 → 280 (2.3x) |
| 180 cards in containers (new scene) | 122 → 215 (1.8x) | 221 → 538 (2.4x) |
| 4,000 outlined circles | 152 → 253 (1.7x) | 482 → 754 (1.6x) |
| Outlines of 120 letters | 155 → 236 (1.5x) | 259 → 607 (2.3x) |
| 500 texts that change | 116 → 174 (1.5x) | 381 → 580 (1.5x) |
| Physics, 2,000 particles | 143 → 197 (1.4x) | 480 → 697 (1.5x) |
| 800 game units (sprite, bar, name) | 107 → 142 (1.3x) | 264 → 294 (1.1x) |
| 600 texts | 163 → 216 (1.3x) | 420 → 466 (1.1x) |
| Graph of 1,000 nodes with labels | 82 → 106 (1.3x) | 196 → 202 |
| A flock of 300 | 215 → 271 (1.3x) | 743 → 961 (1.3x) |
| 7,000 plain shapes | 95 → 114 (1.2x) | 234 → 264 (1.1x) |
| 300 cards that a clip cuts | 95 → 108 (1.1x) | 178 → 181 |
| Scroll container, 2,000 elements | 101 → 109 | 183 → 188 |
| 3,000 mixed elements | 37 → 38 | 58 → 59 |

Frames per second without a cap, before → now, for the finished version. **One round
each,** so differences below about 10 % say nothing; the scenes at the bottom of the
table were measured twice on CanvasKit. The gains of the larger steps were each measured
in three rounds by turns when they were built, and agree with these. Demo 8 on CanvasKit is from the
first part of the day, over 1,200 frames, because 120 are over in a twentieth of a second.

The other 25 scenes were compared in web debug before the last three steps, one round each.
The mixed scene with a trail gains 1.8x once its trail is on the GPU, glowing circles with a
trail 1.6x, a ray scene 1.4x. Gradients, images, tiles, pixels and physics bodies are level.

What keeps the others from 3x:

- **Web debug spends most of its time in Dart,** the sketch's own code included. Drawing
  with fewer calls doesn't shorten that. Noise, flow lines and the flock mostly compute.
- **3,000 mixed elements without a trail gain nothing.** Nearly every element changes the
  blend mode, and a canvas call can only draw in one. The ways out slow other sketches
  down, see "Tried and left out" and "Decided against".
- **Gradients, sprites that change their picture or blend mode, and shapes that a clip
  really cuts** still take a call each.
- **400 texts that get new letters and a new size in every frame** stay at 17 fps in web
  debug, see "Tried and left out".
- Images, tiles and physics bodies are level. They had their gain in earlier passes.

Below 60 fps in web debug are still: 3,000 mixed elements (38, with a trail 43), changing
texts with a trail (17) and Demo 11 (25, nearly all of it the demo's own code).

**macOS:** a text scene takes 1.8 ms per frame instead of 2.6, 500 changing texts 1.6
instead of 2.0, shapes are level. The shapes of the second part only change in browsers. 500 soft shapes
took 11.2 ms instead of 17.5 after the first part.

**`--wasm`:** one round of eight scenes. 900 blurred shapes 42 → 104 fps, the others level,
most of them near 90 fps. The browser holds them there, as in the last pass.

The Mac was asleep for part of the final timings, twice, because its lid was closed. What
was measured then is left out and was measured again.

## What changed

| Commit | Change | Where |
| --- | --- | --- |
| `4eec585` | **Arcs, curves, stars, bent lines, small figures and custom shapes share the canvas call of their neighbours,** with outlines, caps and joins. Before, only circles, rects, straight lines and simple polygons did. A path is written down instead of handed to the renderer step by step, and shapes that are too odd for triangles are worked out pixel by pixel | browsers |
| `b2abb91` | **Sketches that mix everything keep their trail on the GPU:** every blend mode in one go, curves, odd shapes and many labels. Before, one such element sent the whole sketch back to the slow way | browsers |
| `ffb6e35` | **Blurred shapes, glows and soft shadows are kept as small images** and used again while they move, turn and slowly change their size | everywhere |
| `41e4552` | **Points, lines and rects that change their colour all the time stay one item,** in the order they are drawn. The queue used to search for ones of the same colour that could be drawn together, for nothing | browsers |
| `3e3b54c` | Repair of `41e4552`: shapes with ever new colours go the way they went before. The final timings had shown a loss of 45 % for 2,000 shapes over a see-through background | browsers |
| `305adab` | **A ray scene looks at every corner once.** Walls share their corners, so half of the work came twice | everywhere |

The second part of the day (09:05 to 13:05) was about the Dart code that runs once per
shape, which is where web debug spends its time:

| Commit | Change | Where |
| --- | --- | --- |
| `612527a`, `8a9a91f` | **Plain points, lines, rects, circles and ellipses are a few numbers until they are drawn,** instead of an object with one or two paints each. `fill()` and `stroke()` only make a colour object if someone asks for it | browsers |
| `a003d99` | Ellipses, outlines and triangles take far fewer corners | browsers |
| `cde5098` | Where a line crosses itself is found without going over it each time | browsers |
| `457b316` | **Outlines of narrow ellipses join the others, and are as wide everywhere as they should be** | browsers |
| `7451b75`, `c70f7d8` | Turned rects, rects with round corners and triangles are numbers too | browsers |
| `8d8fe40` | Shapes in `BlendMode.multiply` are numbers too, where the canvas below is opaque | browsers |
| `99c6979` | **Changing texts are found and laid out with far less work:** no type checks on every use of the cache, no words kept that nobody asks for, the raster of each plain character at hand | everywhere |
| `f8dc772` | **A container's clip is left out if nothing in it reaches its edge,** so that cards are drawn together | browsers |

## Compared with exact pictures

307 pictures of 42 scenes and 15 random ones, old against new, on CanvasKit and with
`--wasm`: 230 and 226 are the same to the last bit. For the others I drew the same
scene several times finer and looked which version is closer to that:

| | before | now |
| --- | --- | --- |
| Error of all edges: outlined stars | 9,527 | 2,561 |
| curves | 6,420 | 1,671 |
| hearts | 11,716 | 2,920 |
| zigzag lines | 7,391 | 1,510 |
| open arcs | 4,114 | 1,348 |
| see-through curves with tight bends | 3,529 | 1,093 |
| filled pies | 642 | 704 |
| filled leaves | 608 | 652 |
| Blurred shapes, largest error of 255 | 14.9 | 5.5 |
| Edges of small figures, typical error | 19 | 4 |
| Random scene with everything, typical error | 13 | 5 |

Pies and leaves are a little further off, by about one level of 255 per edge pixel.
The corners and hits of 1,500 random ray scenes, 1.4 million in all, are the same to
the last bit.

After the second part the same 307 pictures were compared with the state before it. On
CanvasKit 273 are the same to the last bit, 20 are off by one of 255 somewhere, and 14 by
more. Most of these hold outlines of narrow ellipses (up to 43), which are closer to the
exact picture now: their error fell from 3,967 to 851, where the plain canvas has 2,783.
The rest are edges of small ellipses and triangles (up to 9) and colours of nearly
transparent pixels (up to 13). With `--wasm` it is 265, 25 and 17, where three have a
larger difference in one to five single pixels.

Your twelve demos went through the same 640 frames with the same chance, clock and
mouse, six pictures each. Eleven look the same (at most 3 of 255 off, in Demo 11 13,
which it also differs by from itself). Demo 8 changes, see below.

## What looks different

- **Demo 8, and other trails of arcs and curves.** The arcs now fade away completely,
  and the background reaches the blue the sketch asks for, (5, 53, 247). Before, a
  ghost of every arc stayed for good and the background stopped at (0, 33, 255),
  because 8 bit colours round off a little in every frame. The trail keeps 16 bits now.

  ![Demo 8 after 640 frames, before and now](../bench/report/demo8.png)

- **Small blurred shapes and soft shadows in the browser are a little crisper.** Up to
  64 pixels the browser blurred them about 15 % more than asked. They now have the
  softness of `blur()` and `shadow()`, the same as larger ones.
- **Edges of curves and outlines are smoother,** with fewer dark or doubled pixels.
  Outlines of narrow ellipses are as wide at their tips as they should be.

## Nothing flickers

60 frames in a row of shapes that stand still, drift, turn, grow and change their blur:

- Shapes that stand still don't change at all.
- Hard edges move as evenly as before.
- Soft shapes jump less than before. A card that grew past 64 pixels changed by 38 of
  255 from one frame to the next, now by 9, and a slow pulse by up to 26, now by 7.

## What it costs

- **Memory** stays level over five minutes. The graphics card holds 650 MB instead of
  830 MB for 500 soft shapes, and 645 MB instead of 520 MB for the mixed scene with a
  trail, for the 16 bit picture. With 12,000 rects of many colours nothing changes.
- **The images of blurred shapes** take 32 MB at most and go away after 240 frames
  without use.
- **A blurred shape that is new in every frame** gains nothing. There is no image to
  use again.
- **Plain shapes as numbers** make less garbage: 1.5 MB per frame instead of 5.6 for 5,000
  particles. Over 2,000 frames the heap stays in the same range as before or below it.
- **Mixed sketches with a trail** need one to two seconds until the trail is on the
  GPU. Until then they run as before.
- **Code:** about 7,500 new lines in the library and 1,900 in its tests.

## Tried and left out

- **Changing texts with a trail** (`trail_texts_400`, the slowest scene): each of its
  400 texts has new letters and a new size in every frame. All the time goes into
  Flutter's layout and into drawing new letters. Letters of a similar size could be used
  again, but would be softer. Texts that change and keep their size are quick.
- **Images of blurred shapes from two sizes away:** more hits, but up to 4 levels off in
  quick pulses.
- **Shapes that a clip really cuts, in the same call:** at most 1.5x in scenes that are
  quick already, and round corners would need a new way of clipping. Clips that cut
  nothing are left out now.
- **Drawing in layers where the blend mode changes all the time:** each layer in one call,
  as long as nothing in it lies on top of something in another. Mixed elements gained 1.19x
  on CanvasKit but lost 11 % in web debug, where finding the layers takes longer than the
  calls they save.
- **Noise with fewer table reads:** 5 % at most in web debug, and one way was half as fast
  in native apps.
- **Simple gradients in the same call:** about 200 fps already.

## Decided against: whole frames in WebGL

Sketches with a trail are drawn by the library's own WebGL renderer, all others by
Flutter's canvas. I tried the WebGL one for frames without a trail, on CanvasKit:

| | canvas | WebGL |
| --- | --- | --- |
| 3,000 mixed elements | 59 | 115 (1.95x) |
| 2,000 sprites in different ways | 234 | 441 (1.9x) |
| 6,000 flow lines | | 1.1x |
| Text, points, particles, noise grid, small figures | | 2 to 12 % slower |
| Tile map | | a third slower |

It only helps sketches that change their blend mode all the time or draw images in
many ways. It would have to be switched on for those alone, needs one more picture of
the canvas's size in memory, and only works in browsers with WebGL 2, which the
trail needs as well.

**It won't be built (26 December 2026):** a sketch could get slower by it, which would
make the library harder to work with.

## Tests

- `flutter analyze` finds nothing in the library and its tests.
- All tests pass on the Dart VM (one is skipped).
- In Chrome, everything that passed before still passes. The tests that fail there
  failed before as well, most of them because Chrome's test page has no shaders.
- On Impeller, everything that native apps draw passes as before.
- New tests cover the new shapes, that no outline has gaps or doubled pixels, the images
  of blurred shapes and when they are let go, the drawing order and the ray scene.

## Next steps

- **The mesh for native apps,** as before.
- **An idea that would change the architecture, not measured:** in web debug, run the
  library's own geometry code as code compiled ahead of time. The same scenes are two to
  four times as fast on CanvasKit in a profile build, so that is the most it could give. It would
  need a build step and a second copy that has to stay in step with the source. Sketches
  that are published don't need it, as they are compiled anyway.

## How to repeat this

See [README.md](../bench/README.md). `baseline.json` is `fb37f1d`, `after.json` is `4582176`, the
state after the first part, both with all rounds. The random scenes and `contour_kinds` are only for pictures.
