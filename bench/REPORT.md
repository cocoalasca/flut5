# Fifth performance pass, 26 December 2026

On top of the memory round (`fb37f1d`, branch `perf/memory`), which itself is on top
of the [fourth pass](../docs/performance-pass-4-2026-12-22.md) in `main`. Everything
is on the branch `perf/fifth-pass`, one change per commit. Nothing is merged or
pushed.

Measured on an Apple M3 Pro with Flutter 3.50.4 and Chrome 159, at 1280 x 713 and a
pixel ratio of 2, without a frame rate cap. The Mac ran on battery. Windows, Linux,
phones and other browsers could not be measured here.

## Result

The goal was three times the fps in the whole library, without a change that anyone can
see. **Four kinds of sketch reach it on CanvasKit: shapes with shadows and glow, blurred
shapes, bent lines, and custom shapes with outlines. The first two reach it in web debug as
well.** Demo 8 does on CanvasKit. **The others gain between 0 and 2.7x, so the goal isn't met everywhere.**

What keeps them from it:

- **Web debug spends most of its time in Dart,** the sketch's own code included. Drawing
  with fewer calls doesn't shorten that.
- **3,000 mixed elements without a trail gain nothing,** and lose 2 % in web debug. Nearly
  every element changes the blend mode, and a canvas call can only draw in one. The way out
  is an architectural change, see "For you to decide".
- **400 texts that get new letters and a new size in every frame stay at 19 fps,** see
  "Tried and left out".
- Text, sprites, tiles, physics and containers are level. They had their gain in earlier
  passes, and most run above 150 fps on CanvasKit.

Below 60 fps in web debug are still: mixed elements, with and without a trail, 5,000 particles that are all different,
20,000 points, 9,000 cells of noise, 800 small figures (just), changing texts with a trail, and Demo 11.

Frames per second, before → now. Median of five rounds in web debug and on CanvasKit, three for the mixed
scene in web debug, for Demo 8 and on macOS. Both versions took turns. A gain in
brackets means that every round of one version was ahead of every round of the other.
Without brackets they are level, or closer together than their rounds.

| | Web debug | CanvasKit | macOS |
| --- | --- | --- | --- |
| Demo 8, arcs with a trail | 153 → 407 (2.7x) | 383 → 2,472 (**6.4x**) |  |
| 500 shapes with shadows, glow and blur, all moving | 30 → 112 (**3.8x**) | 30 → 174 (**5.8x**) | 17.5 → 11.2 ms |
| 8,000 bent lines | 74 → 166 (2.2x) | 91 → 444 (**4.9x**) |  |
| 2,600 custom shapes and outlines in runs | 37 → 83 (2.2x) | 50 → 216 (**4.4x**) |  |
| 900 blurred shapes | 40 → 170 (**4.3x**) | 41 → 175 (**4.3x**) | 6.2 → 6.3 ms |
| 3,000 mixed elements with a trail | 24 → 29 (1.2x) | 29 → 79 (2.7x) |  |
| Outlines of 120 letters | 157 → 232 (1.5x) | 256 → 611 (2.4x) |  |
| 12,000 rects of many colours | 63 → 91 (1.5x) | 153 → 322 (2.1x) |  |
| A tree of 4,000 branches | 124 → 181 (1.5x) | 369 → 676 (1.8x) |  |
| 20,000 points of many colours | 41 → 56 (1.4x) | 110 → 193 (1.8x) |  |
| 800 small figures | 55 → 59 (+6 %) | 110 → 191 (1.7x) |  |
| 9,000 cells of noise | 47 → 55 (1.2x) | 125 → 170 (1.4x) |  |
| 5 lights with rays | 54 → 71 (1.3x) | 131 → 138 | 4.3 → 4.0 ms |
| 6,000 flow lines | 60 → 67 (1.1x) | 182 → 225 (1.2x) |  |
| 3,000 shapes, all different | 59 → 65 (+9 %) | 157 → 192 (1.2x) |  |
| 5,000 particles, all different | 37 → 43 (1.2x) | 120 → 132 (1.1x) |  |
| 3,000 mixed elements | 37 → 36 | 57 → 57 | 8.1 → 8.1 ms |

macOS shows its display's 120 fps at most, so the table has the time that a frame takes
there, in the app and its renderer together.

Demo 8 was measured over 1,200 frames, because 120 are over in a twentieth of a second.
One of its three rounds came to 604 fps, the others to about 2,500.

The other scenes, one round each on CanvasKit, are between 6 % slower and 29 % faster. A
single round scatters that much, so I count them as level.

**Not measured well: `--wasm`.** The Mac went to sleep during the final timings, and an hour
was lost. One round of six scenes is all there is: 500 soft
shapes 30 → 95 fps, 900 blurred shapes 41 → 104, the mixed scene with a trail 46 → 69, and
bent lines, custom shapes and small figures level, held near 100 fps by the browser as in
the last pass. The pictures were compared with `--wasm` in full.

## What changed

| Commit | Change | Where |
| --- | --- | --- |
| `4eec585` | **Arcs, curves, stars, bent lines, small figures and custom shapes share the canvas call of their neighbours,** with outlines, caps and joins. Before, only circles, rects, straight lines and simple polygons did. A path is written down instead of handed to the renderer step by step, and shapes that are too odd for triangles are worked out pixel by pixel | browsers |
| `b2abb91` | **Sketches that mix everything keep their trail on the GPU:** every blend mode in one go, curves, odd shapes and many labels. Before, one such element sent the whole sketch back to the slow way | browsers |
| `ffb6e35` | **Blurred shapes, glows and soft shadows are kept as small images** and used again while they move, turn and slowly change their size | everywhere |
| `41e4552` | **Points, lines and rects that change their colour all the time stay one item,** in the order they are drawn. The queue used to search for ones of the same colour that could be drawn together, for nothing | browsers |
| `3e3b54c` | Repair of `41e4552`: shapes with ever new colours go the way they went before. The final timings had shown a loss of 45 % for 2,000 shapes over a see-through background | browsers |
| `305adab` | **A ray scene looks at every corner once.** Walls share their corners, so half of the work came twice | everywhere |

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

Your twelve demos went through the same 640 frames with the same chance, clock and
mouse, six pictures each. Eleven look the same (at most 3 of 255 off, in Demo 11 13,
which it also differs by from itself). Demo 8 changes, see below.

## What looks different

- **Demo 8, and other trails of arcs and curves.** The arcs now fade away completely,
  and the background reaches the blue the sketch asks for, (5, 53, 247). Before, a
  ghost of every arc stayed for good and the background stopped at (0, 33, 255),
  because 8 bit colours round off a little in every frame. The trail keeps 16 bits now.

  ![Demo 8 after 640 frames, before and now](report/demo8.png)

- **Small blurred shapes and soft shadows in the browser are a little crisper.** Up to
  64 pixels the browser blurred them about 15 % more than asked. They now have the
  softness of `blur()` and `shadow()`, the same as larger ones.
- **Edges of curves and outlines are smoother,** with fewer dark or doubled pixels.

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
- **Mixed sketches with a trail** need one to two seconds until the trail is on the
  GPU. Until then they run as before.
- **Code:** about 5,900 new lines in the library and 1,300 in its tests.

## Tried and left out

- **Changing texts with a trail** (`trail_texts_400`, the slowest scene): each of its
  400 texts has new letters and a new size in every frame. All the time goes into
  Flutter's layout and into drawing new letters. Letters of a similar size could be used
  again, but would be softer. Texts that change and keep their size are quick.
- **Images of blurred shapes from two sizes away:** more hits, but up to 4 levels off in
  quick pulses.
- **Shapes inside clips in the same call:** at most 1.5x in scenes that are quick
  already, and round corners would need a new way of clipping.
- **Simple gradients in the same call:** about 200 fps already.

## For you to decide: whole frames in WebGL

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
trail needs as well. It is an architectural change, so I haven't built it.

## Tests

- `flutter analyze` finds nothing in the library and its tests.
- All 1,842 tests pass on the Dart VM (one is skipped).
- In Chrome, everything that passed before still passes (run before `3e3b54c`). The tests that fail there
  failed before as well, most of them because Chrome's test page has no shaders.
- On Impeller, everything that native apps draw passes as before.
- New tests cover the new shapes, that no outline has gaps or doubled pixels, the images
  of blurred shapes and when they are let go, the drawing order and the ray scene.

## Next steps

- **Whole frames in WebGL** for some sketches, see above.
- **Clips in the same call,** for cards and scroll containers.
- **The mesh for native apps,** as before.

## How to repeat this

See [README.md](README.md). `baseline.json` is `fb37f1d`, `after.json` is `4582176`,
with 2,000 shapes over a see-through background and Demo 8 from `3e3b54c`, both with all
rounds. The random scenes and `contour_kinds` are only for pictures.
