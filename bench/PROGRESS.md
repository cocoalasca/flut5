# Performance pass 5: plan and progress

Started 26 December 2026 at 01:22, ends at 07:22 at the latest. Branch `perf/fifth-pass`,
on top of `perf/memory`. Merged into `main` and pushed on 26 December 2026. This file is updated after every
step. It is not committed.

**Finished at 07:18. The report is `bench/REPORT.md`. Since then you decided not to build
whole frames in WebGL.**

## Four more hours: 09:05 to 13:05 (26 December)

You asked for three more hours, to reach 3x or see how close it gets, and later for one
more. **Finished. The report is `bench/REPORT.md`.** The Mac's lid was closed from 12:42 on, so
it slept through the end of the time. The last measurements were repeated at 17:31.

**Where the time goes:** no longer into the graphics card, but into Dart code that runs
once per shape. So the plan is to do less per shape.

| # | Step | State |
| --- | --- | --- |
| 1 | Plain points, lines, rects, circles and ellipses are kept as bare numbers instead of an object with paints each | done, committed |
| 2 | `fill()` and `stroke()` without a colour object per call | done, committed |
| 3 | Fewer corners for ellipses, outlines and triangles | done, committed |
| 4 | Bent lines: find where a line crosses itself without going over it each time | done, committed |
| 5 | Outlines of narrow ellipses join the others, and are as wide everywhere as they should be | done, committed |
| 6 | Turned rects, rects with round corners and triangles as bare numbers too | done, committed |
| 7 | Shapes drawn with `BlendMode.multiply` as bare numbers too | done, committed |
| 8 | Texts that change: finding and laying them out takes less | done, committed |
| 9 | Cards and containers: a clip that nothing reaches is left out, so they are drawn together. New scene for it: 136 to 227 fps | done, committed |
| 10 | Mixed elements: draw in layers where the blend mode changes all the time | tried and dropped: 1.19x in CanvasKit, but 0.89x in web debug |
| 11 | Final checks: timings, all 307 pictures with CanvasKit and `--wasm`, flicker, all 12 demos, tests on the Dart VM, in Chrome and on Impeller, memory, macOS | done |

fps without the cap in **web debug**, and the gain on CanvasKit. One round each, for the
finished version. "Before" is the version from before the whole round.

| Scene | before | now | web debug | CanvasKit |
| --- | --- | --- | --- | --- |
| 900 blurred shapes | 41 | 186 | 4.6x | 4.4x |
| 500 shapes with shadows, glow and blur, all moving | 30 | 116 | 3.9x | 6.1x |
| 5,000 particles, all different | 38 | 134 | 3.5x | 3.7x |
| Demo 8, arcs with a trail | 133 | 416 | 3.1x | 6.5x |
| 8,000 bent lines | 78 | 220 | 2.8x | 6.4x |
| 20,000 points of many colours | 41 | 102 | 2.5x | 2.9x |
| 12,000 rects of many colours | 64 | 159 | 2.5x | 4.0x |
| 3,000 turned rects | 92 | 222 | 2.4x | 3.3x |
| 2,600 custom shapes and outlines in runs | 37 | 85 | 2.3x | 3.9x |
| 6,000 glowing particles | 78 | 177 | 2.3x | 2.1x |
| 800 small figures | 56 | 126 | 2.2x | 3.6x |
| 3,000 shapes, all different | 59 | 126 | 2.2x | 2.1x |
| 3,000 different shapes in `MULTIPLY` | 60 | 119 | 2.0x | 2.1x |
| A tree of 4,000 branches | 128 | 248 | 1.9x | 2.3x |
| 6,000 flow lines | 60 | 108 | 1.8x | 2.1x |
| Constellation, 450 stars and their lines | 221 | 390 | 1.8x | 1.4x |
| 9,000 cells of noise | 48 | 85 | 1.8x | 2.3x |
| 180 cards in containers (new scene) | 122 | 215 | 1.8x | 2.4x |
| 4,000 outlined circles | 152 | 253 | 1.7x | 1.6x |
| Outlines of 120 letters | 155 | 236 | 1.5x | 2.3x |
| 500 texts that change | 116 | 174 | 1.5x | 1.5x |
| Physics, 2,000 particles | 143 | 197 | 1.4x | 1.5x |
| 800 game units (sprite, bar, name) | 107 | 142 | 1.3x | 1.1x |
| 600 texts | 163 | 216 | 1.3x | 1.1x |
| Graph of 1,000 nodes with labels | 82 | 106 | 1.3x | 1.0x |
| A flock of 300 | 215 | 271 | 1.3x | 1.3x |
| 7,000 plain shapes | 95 | 114 | 1.2x | 1.1x |
| 300 cards that a clip cuts | 95 | 108 | 1.1x | 1.0x |
| Scroll container, 2,000 elements | 101 | 109 | 1.1x | 1.0x |
| 3,000 mixed elements | 37 | 38 | 1.0x | 1.0x |

Hardly faster: gradients (114), images and sprites (138), tile map (182), many images (153),
Demo 11 (25, its time goes into the demo's own
code), mixed elements without a trail (38), changing texts with a trail (17). Every one of
them waits for something I can't batch without changing the picture, or for the sketch's
own code.

## The first six hours

Your three rules, in this order: 3x the fps, no visible change, no needless memory.

## Plan

| # | Step | Helps | State |
| --- | --- | --- | --- |
| 0 | Measure all 54 test scenes and all 12 demos, find what still goes to the canvas one by one | | done |
| 1 | Arcs, stars, curves, bent lines and small figures go to the graphics card together | shapes, outlines, trails | done, committed |
| 2 | Shapes inside clips and scroll containers go together too. Moved back: they run at 170 fps already, other scenes need it more | containers, cards | left: at most 1.5x, and round corners would need a new way of clipping |
| 3 | Mixed sketches with a trail stay on the graphics card: every blend mode in one go, tight curves, odd shapes, many labels | mixed sketches with a trail | done, committed |
| 4 | Simple gradients go together | gradients | left, runs at 200 fps already |
| 5 | Blurred shapes and soft shadows are kept as small images and used again | blur, glow, cards with a shadow | done, committed |
| 5b | Changing texts with a trail | text, trails | looked at, left as it is (see below) |
| 5c | Points, lines and rects of many colours stay together, in the order they were drawn | points, lines, grids | done, committed |
| 5d | Raycasting: every corner is looked at once | lights, shadows, visibility | done, committed |
| 6 | Try out drawing a whole opaque frame in WebGL. Only a trial with numbers: building it needs your OK | sketches that mix everything | measured. You decided against it, as some sketches could get slower |
| 7 | Final check, from about 06:10: pictures old and new in the browser, `--wasm` and macOS, flicker, all 12 demos, all tests, memory, 5 runs per scene, report | | done, `--wasm` timings only once |

Images, text, caches and the physics engine were measured in step 0 as well. They get
their own look between steps 5 and 7.

## Results so far

fps without the cap on CanvasKit. One to three runs each, so these are first numbers, not
final ones. `--wasm` and macOS are not measured yet.

| Scene | before | now | |
| --- | --- | --- | --- |
| 2,600 custom shapes and outlines | 49 | 216 | 4.4x |
| 8,000 bent lines | 88 | 382 | 4.3x |
| Rotating arcs with a trail (Demo 8) | 151 | 458 | 3.0x |
| Letter outlines | 252 | 585 | 2.3x |
| Everything mixed, with a trail (3,000 elements) | 29 | 90 | 3.1x, after the first 2 seconds |
| 500 shapes with shadows, glow and blur, all moving | 30 | 174 | 5.8x |
| Blur filter on 900 shapes | 41 | 175 | 4.3x |
| 150 blurred cards that grow and shrink | 92 | 1,400 | 15x |
| 800 small figures | 111 | 192 | 1.7x |
| 12,000 rects of many colours | 165 | 325 | 2.0x |
| 4,000 branches of a tree | 385 | 705 | 1.8x |
| 20,000 points | 112 | 191 | 1.7x |
| 9,000 noise cells | 122 | 170 | 1.4x |
| 6,000 flow lines | 188 | 234 | 1.2x |
| The other scenes | | | level so far |

Slowest scenes left: changing texts with a trail (19 fps), mixed without a trail (56).

- **Changing texts with a trail:** 400 texts that get new letters and a new size in every
  frame. All the time goes into Flutter laying out and drawing new letters. Using letters of
  a similar size again would make them softer, so I leave it. Texts that change but keep
  their size run at 115 fps in web debug.
- **Mixed without a trail:** the blend mode changes at every second element, and one canvas
  call can only draw one. Drawing the whole frame in WebGL gives 2.0x here and 1.9x for
  images, but makes most other scenes slower. So it would only be for some sketches. You
  decided against it for that reason. The numbers are in the report.

Web debug, one run each, fps without the cap:

| Scene | before | now | |
| --- | --- | --- | --- |
| Blur filter on 900 shapes | 39 | 168 | 4.3x |
| 500 shapes with shadows, glow and blur | 29 | 130 | 4.5x |
| 8,000 bent lines | 80 | 194 | 2.4x |
| 2,600 custom shapes and outlines | 37 | 85 | 2.3x |
| 12,000 rects of many colours | 62 | 92 | 1.5x |
| 4,000 branches of a tree | 125 | 180 | 1.4x |
| 20,000 points | 41 | 56 | 1.4x |
| Everything mixed, with a trail | 23 | 30 | 1.3x, 44 after about 2 seconds |
| Rotating arcs with a trail (Demo 8) | 334 | 408 | 1.2x |
| 5,000 varied particles | 37 | 44 | 1.2x |
| 9,000 noise cells | 49 | 54 | 1.1x |
| 800 small figures | 56 | 59 | level |
| Everything mixed, no trail | 37 | 38 | level |
| 5 lights with rays | 56 | 77 | 1.4x |

## Does it still look the same?

Every new kind of shape is compared with an exact picture: the same scene drawn 8 times
larger and scaled down. Total error of all edges, lower is better:

| Kind | before | now |
| --- | --- | --- |
| open arcs | 4,114 | 1,412 |
| outlined stars | 9,527 | 2,561 |
| curves | 6,420 | 1,671 |
| hearts | 11,716 | 2,920 |
| zigzag lines | 7,391 | 1,510 |
| see-through curves with tight bends | 3,529 | 1,093 |
| filled pies | 642 | 704 |
| filled leaves | 608 | 652 |

Pies and leaves are a little further off, by about 1 of 255 per edge pixel. Nobody can see
that.

**One change you can see side by side:** in Demo 8 the background is now exactly the blue
the sketch asks for (5, 53, 247). Before it got stuck at (0, 33, 255), because 8 bit
colours round off a little in every frame, and a faint ghost of old arcs stayed. It comes
with the 16 bit trail from the last round, which Demo 8 now uses too.

The mixed scene with a trail, compared with the exact picture: 27 pixels are far off now,
616 were before.

Blurred shapes, compared with a calculated blur: at most 5.5 of 255 off, 14.9 before.
Edges of the shapes on top, compared with a much finer picture: typically 3 off, 17 before.

**Flicker.** 60 frames in a row of blurred shapes that stand still, drift, turn, grow and
change their blur: the largest sudden change is now smaller than before in nearly every
case. A card that grew past 64 pixels used to jump by 38 of 255, now by 9.

Mistakes this check found:

- a missing pixel at the round end of a line: fixed
- a sharp corner between a curve and a line was cut off: fixed
- an outlined pie of a full turn lost its inner lines: fixed
- flat ends of curved lines painted single pixels twice. This one was in the first commit
  of this round, and is fixed in the second

## Log

- 01:22 Started. Baseline of all scenes and demos.
- 02:05 Step 1 works in the browser. First timings.
- 02:14 Full test suite: 4 tests fail. They used an arc as the example of something that
  can't go together, which is no longer true. Being updated, with new tests for the new
  shapes.
- 02:21 New shapes checked against exact pictures. Two mistakes found and fixed.
- 02:28 New test: 600 outlines with every kind of corner and end have no gaps. Full test
  suite: all 1,760 pass. Step 1 committed.
- 02:37 MULTIPLY and tight curves work in the trail. Odd shapes still keep the mixed scene
  out, so they get a general way: worked out pixel by pixel.
- 02:47 All blend modes in one draw call. No gain yet: the scene has 170 labels, and each
  picture was read back by itself. Now all at once.
- 03:00 Mixed scene with a trail at 90 fps. Pictures compared, full test suite: all 1,798
  pass. Step 3 committed.
- 03:05 Blur went before gradients: 40 fps against 200.
- 03:35 Blurred shapes as images work: 30 -> 200 fps. Three mistakes found in the pictures:
  stamps of cards were 15 % too soft, sizes were off by a quarter pixel, and slowly growing
  shapes flickered between both ways of drawing by up to 20 of 255.
- 04:15 All three fixed. All 1,832 tests pass. Committed.
- 04:25 Changing texts with a trail: nothing to gain without softer letters. Left.
- 04:32 Whole frames in WebGL tried and measured. A proposal, not built.
- 04:38 Points, lines and rects of many colours stay together. 56 of 56 pictures are the
  same to the last bit. All 1,838 tests pass. Committed.
- 04:42 Web debug measured on 25 scenes. Next: the ones still below 60.
- 04:49 Raycasting: 56 -> 77 fps in web debug. 1.29 million corners are the same to the
  last bit. Committed.
- 04:57 Pictures of 42 scenes and 15 random ones, 307 in all, old against new on CanvasKit
  and `--wasm`: about 230 are identical. The others were looked at enlarged and compared
  with finer pictures.
- 05:05 The test suite in Chrome: 36 tests failed that shouldn't. All were the tests' own
  fault (no shaders there, or they read an inner path). Fixed.
- 05:14 All 12 demos, 6 pictures each: 11 look the same. Demo 8 changes as described above.
- 05:16 Shapes that stand still, drift or turn: nothing flickers more than before.
- 05:21 Five minutes each of soft shapes, the mixed trail and many colours: memory stays level.
  All 1,841 tests pass.
- 05:24 Code finished, final timings started.
- 06:30 The Mac went to sleep by itself at 05:29, on battery. That cost an hour. It is kept
  awake now, and the timings go on with fewer rounds for the less important scenes.
- 07:04 The timings show a loss: 2,000 shapes over a see-through background fell from 454 to
  248 fps with the step of 04:38. Repaired at 07:07, back to 450. All 1,842 tests pass, 302
  of 307 pictures are the same as before the repair, the others within 13 of 255.
- 07:18 Report written and committed. The numbers above are first ones, the final ones are in
  `bench/REPORT.md`.

---

# Performance pass 4: progress

Started 21 December 2026, on `main` at `857b6fc`, Flutter 3.50.4.
This file is updated after every step. It is not committed.

**Now: the memory round is built and checked, on the branch `perf/memory`. Merged
into `main` and pushed on 26 December 2026.** The fourth performance pass before it is in `main`
and on GitHub (`a0d826e`), with the report in `bench/REPORT.md`. D (Demo 11's own code)
stays as it is.

## Memory round, 22 and 23 December

Your rule: speed and the picture come first, memory second. MB of the GPU process and
the page, `main` → new, at 60 fps:

| | GPU process | page |
| --- | --- | --- |
| Demo 7, 1,000 letters, CanvasKit | 782 → 525 | 424 → 282 |
| Demo 7, 10,000 letters, CanvasKit | 879 → 601 | 475 → 386 |
| Demo 7, 1,000 letters, `--wasm` | 925 → 657 | 293 → 218 |
| Demo 7, 10,000 letters, `--wasm` | 988 → 834 | level |
| 400 changing texts with a trail, CanvasKit | 634 → 435 | level |
| Glowing trail, `--wasm` | 895 → 599 | level |
| Demo 7, 1,000 letters, macOS (whole app) | 437 → 369 | |

| Step | Result |
| --- | --- |
| Images that new letters are made in are let go (`e159c80`) | done |
| The browser gives back GPU memory nothing uses (`d397de2`, `75d6245`) | done. First version froze `--wasm` pages with a trail outside WebGL, so it leaves those alone |
| Letters lie closer together (`a8b7567`) | done. A page was 39 % full in Demo 7 |
| A lower GPU limit for good | dropped: the photo wall fell from 1,588 to 34 fps |
| Fewer trail pictures in flight with `--wasm` | not possible: Flutter gives no quicker sign that one was drawn |
| All 307 pictures on CanvasKit, `--wasm` and macOS | at most 2 of 255 apart, besides what varies between two runs of `main` |
| All twelve demos, up to frame 640 | no errors. Demo 8 looked different at first: only its random start position had moved, with the same random numbers it is identical |
| Speed, nine scenes on CanvasKit, six with `--wasm` | level |
| Read the whole change again: an image that two canvases draw could be given back too early (`faff1ca`) | fixed, with a test |
| Physics engine's own memory, 23 December | small: a particle 0.5 KB, a spring 0.2, a polygon about 1.7, a soft rect about 40. Nothing grows per frame. Found: after `clear()`, or once all polygons were removed, they stayed in memory until a new one came. **Fixed** (`fb37f1d`), bodies move exactly as before |
| Tests | 1,746 pass. In Chrome everything that passes in `main` passes too, and so do the 22 new ones |
| Control group: the same with a plain Flutter app | table in `bench/REPORT.md`. An empty Flutter page takes about 290 MB |

**The goal of 2x in web debug, final numbers from five rounds.** The goal is about the
median frame. I had only told you average frame rates so far, and the two differ:

| | median frame | average fps |
| --- | --- | --- |
| Demo 7, 1,000 letters | 14.0 → 2.8 ms (5.0x) | 108 → 338 (3.1x) |
| Demo 7, 4,000 | 6.7 → 4.9 ms (1.4x) | 83 → 194 (2.3x) |
| Demo 7, 10,000 | 21.8 → 10.7 ms (2.0x) | 46 → 88 (1.9x) |
| Demo 7, 16,000 | 28.5 → 15.3 ms (1.9x) | 34 → 63 (1.8x) |
| Demo 11, 40,000 molds | 43.5 → 41.3 ms (1.05x) | 23 → 24 |

Demo 11 can't get there through the library.

**Edges that differ by more than 6 of 255:** you decided on 22 December that a
shape is left out of the mesh if the difference affects what a sketch is meant to
show. Checked so far: every kind of shape, and the largest differences in still
pictures, at real size and enlarged. Nothing noticeable, so nothing is left out.
**Flicker counts as a loss of accuracy** (you, same day). The check found some,
and it is fixed, see the steps at 11:20.

## The plan you approved

| | What | Measured in a prototype | Expected in the library | Price |
| --- | --- | --- | --- | --- |
| **A** | One mesh with shader edges for shapes, in browsers | circles: web debug 50 → 327 fps, CanvasKit 68 → 818. Turned rects: 29 → 193, 37 → 587 | about 3x or more for sketches with many shapes of different colours | a new shader; edge pixels differ by up to 6 of 255 |
| **B** | Trails kept in a WebGL texture, in browsers | Demo 7 with 10,000: web debug 47 → 107, CanvasKit 59 → 128, wasm 68 → 120. With 1,000: 132 → 306, 122 → 356 | CanvasKit about 2x; web debug about 1.5x with 10,000, about 2x with 1,000 | the largest piece of work: a second renderer to maintain; the picture is one frame late |
| **C** | Two repairs in today's code: the search for how often a trail is stored, and images, shapes and text that end each other's batches | Demo 7 with 1,000: about 150 → 204 on CanvasKit at the same resolution, with 4 frames per stored picture. The second one isn't measured | as measured | none |
| **D** | Demo 11's own code | last report: 1.26 to 1.33x with a faster `regionAt` | the same | changes your demo, not the library |

The prototypes skip some of the library's own work per call, so they are
faster than the real thing will be. The "expected" column allows for that. It
is an estimate.

**The 2x goal:** Demo 7 can get there or close to it with B. Demo 11 can't
through the library: with all drawing removed it still runs at 26 instead of 24
fps in web debug.

## Results of A

Frames per second, before → after, one run per scene. The final numbers will
come from five runs each.

| Scene | Web debug | CanvasKit |
| --- | --- | --- |
| Outlined circles | 50 → 149 | 68 → 466 |
| Turned rects | 29 → 87 | 37 → 241 |
| Constellation | 105 → 226 | 153 → 649 |
| Tinted sprites | 100 → 274 | 168 → 849 |
| Flow lines | 32 → 61 | 49 → 185 |
| Custom shapes | 50 → 99 | 64 → 171 |
| Game units | 62 → 105 | 100 → 266 |
| Tree branches | 73 → 124 | 109 → 351 |
| Graph nodes | 58 → 83 | 99 → 193 |
| 5,000 varied particles | 28 → 39 | 47 → 121 |
| 7,000 plain fills | 70 → 94 | 105 → 220 |
| 20,000 points | 32 → 41 | 59 → 106 |
| Physics bodies | 123 → 152 | 290 → 534 |
| Demo 11 | 24 → 24 | 91 → 104 |

wasm draws as many frames as before, because it is held at about 100 fps here,
but does each with up to half the work (tree branches: 10.0 → 4.8 ms).
Unchanged, within 4 %: mixed elements, plain images (2 to 8 % slower in web
debug in one run, to be checked), gradients, tile maps, small figures.

## Results of B

Frames per second, before → after, median of 3 runs. The final numbers come from
five runs in which both versions take turns.

| Scene | Web debug | CanvasKit | wasm |
| --- | --- | --- | --- |
| **Demo 7**, 1,000 characters | 132 → 391 (3.0x) | 122 → 366 (3.0x) | 132 → 190 (1.4x) |
| **Demo 7**, 4,000 | 79 → 197 (2.5x) | 89 → 239 (2.7x) | 92 → 147 (1.6x) |
| **Demo 7**, 10,000 | 47 → 93 (2.0x) | 59 → 133 (2.3x) | 68 → 130 (1.9x) |
| **Demo 7**, 16,000 | 33 → 61 (1.9x) | 37 → 92 (2.5x) | 47 → 80 (1.7x) |
| See-through background | 78 → 213 (2.7x) | 95 → 420 (4.4x) | 99 → 160 (1.6x) |

Earlier wasm numbers here (650 for 1,000 characters) were too high: they
counted frames that never reached the screen.

**Memory over five minutes is flat**, before and after, also with 400 texts that
change every frame (that one ran for 12 minutes). Demo 7 takes more GPU memory
than before: about 100 MB more on CanvasKit, 300 to 400 MB more on wasm.

**What stays behind of a trail:** today up to 13 of 255 for good. Now at most 1.

**If the browser takes the GPU away for a moment**, the sketch goes on without an
error. On CanvasKit the trail starts again and is back after about 30 frames.

**The picture gets better:** the trail is kept at the screen's full resolution
with 16 bits per colour. Compared with a 32-bit version of the same frames, on
CanvasKit, mean error and largest error per colour value (of 255):

| | today | B |
| --- | --- | --- |
| Demo 7, 1,000, frame 9 | 0.65, at most 30 | 0.30, at most 4 |
| Demo 7, 1,000, frame 30 | 0.37, at most 12 | 0.27, at most 4 |
| Demo 7, 10,000, frame 9 | 0.42, at most 26 | 0.26, at most 3 |
| Demo 7, 10,000, frame 30 | 0.27, at most 7 | 0.23, at most 3 |
| See-through background, frame 30 | 2.36 | 0.09 |

wasm is equal or better at every frame checked.

**Held at 60 fps on a normal display (CanvasKit):** Demo 7 with 10,000 characters
runs at a steady 60. Before it was 48 to 58.

**One frame late, only where it has to be:** on CanvasKit and in web debug the
newest frame is always on the screen. The wasm renderer gets each picture one
frame later. Sketches with small frames still show the newest one there. Only
sketches with large frames (from about 2,000 letters) at 30 fps or more show the
late one, because drawing twice took them all of the gain. When such a sketch
stops, the last frame appears.

## Results of E: everything else you asked for

| What | Result |
| --- | --- |
| Glowing trails (`ADD`, `SCREEN`, `MULTIPLY` over a see-through background), **all platforms** | they were drawn twice per frame. Now once: CanvasKit 75 → 454 fps, wasm 100 → 214. 3,000 mixed elements with a trail on macOS: 47 → 120 |
| Shapes with different opacities, stroke weights and colours | covered by A: 28 → 39 in web debug, 47 → 121 on CanvasKit (5,000 of them) |
| The same in `MULTIPLY` | web debug 33 → 58, CanvasKit 51 → 148 |
| Vectors, a flock of 300 | web debug 184 → 216, CanvasKit about 480 → 790. The vector code itself was fast already: 90,000 distances in 0.7 ms |
| Rays, 5 lights | web debug 46 → 54, CanvasKit 89 → 132 |
| Text to grid and outlines | web debug 116 → 157, CanvasKit 173 → 357. Working them out was fast already, drawing their points wasn't |
| Many images | tinted sprites 100 → 274 in web debug, 168 → 849 on CanvasKit (from A). Photo walls 810 → 1,366 on CanvasKit. The others about as before |
| Caches | the last 8 text sizes keep their fonts, `push()` reuses its memory. A few percent in web debug, same picture to the pixel |
| iPhone and iPad | measured on macOS, which has the same renderer |
| Android | can't be measured here. It gets the shared changes only |

## What changes in the picture

Text and images differ by at most 4 of 255. Edges of shapes can differ by more
than the 6 of 255 I told you before you approved A: up to about 74 to 99 on
single edge pixels of circles and lines, and more where hundreds of lines lie
over each other. Those are places where Skia itself
draws a softer, less exact edge today. Measured against exact edges, the total
error goes down: filled circles by 72 %, lines by 55 %, points by 59 %, ellipses
by 74 %. Outlined triangles and thick outlined cards get 3 to 14 % worse, by at
most 3 of 255 per pixel for the cards.

## Steps

- [x] 1. Explore the rendering path
- [x] 2. Reference frames (CanvasKit and skwasm, captured twice)
- [x] 3. Baseline in web debug, CanvasKit and skwasm (21 key scenes; the other scenes follow before any library change)
- [x] 4. Profile and rank the hotspots
- [x] 5. Checkpoint: you approved A, B and C
- [x] 6. Optimize, one change at a time: A, B, C and E
- [x] 7. Regression pass: all demos, tests, `flutter analyze`, report

## How I read the brief

- `[LIBRARY NAME]` is Flut5. The two `[PATH]`s are `Demos/Demo 7/demo_7` and
  `Demos/Demo 11/demo_11_slime`.
- The same brief was already carried out three times this month. This pass
  starts from that result, so "baseline" means `main` as it is today.
- The harness, the 60 fps cap with its off switch (`frameRateCap = null`) and
  scenes for text, images, custom shapes, clipping and trails already exist.
  I reuse them.

## Notes

- **The stored baseline is out of date.** It was measured with Flutter 3.50.3
  and Chrome 158. This machine now has 3.50.4 and Chrome 159, so everything is
  measured again.
- **2x is unlikely for demos 7 and 11.** The last report found that about 9 of
  Demo 11's 11 ms per frame are the demo's own code, and that Demo 7's frame is
  its trail. I will measure this again before I call it a limit.
- **One lead from last time was never measured:** an image and a shape or text
  drawn in turn end each other's batches. I will add bench scenes for it.

- **New architectures are open for proposal** (you, 21 December). The current
  queue is not a given. I will try bigger ideas as small prototypes in the bench
  app only and bring the measured numbers to the checkpoint. Your rules still
  hold: same picture, same API, bounded memory, and no new architecture in the
  library without your OK.

## How a draw call reaches the canvas

1. A ticker fires on every display frame. `Flut5FramePacer` lets through the
   ones the 60 fps cap allows and repaints the canvas.
2. `Flut5Painter.paint` runs your `draw()`. Nothing is drawn yet: `circle()`,
   `text()` and the others put work into `Flut5RenderQueue`.
3. The queue joins neighbours that can share one canvas call: shapes, points,
   lines, images and text each have their own open batches. A draw may go back
   into an earlier batch only if it touches nothing drawn since.
4. After `draw()`, the queue is replayed onto the real canvas. An opaque
   background goes straight there. A see-through one goes through
   `Flut5TrailRenderer`, which keeps the earlier frames as a stored picture.

**Where batches end too early:** every `image()` closes the open shapes,
points, lines and text. The first `text()` after them closes points, lines and
images. A sketch that draws a sprite, its health bar and its name in turn
therefore shares nothing.

- **Demo 7 with 1,000 characters became slower:** 122 fps on CanvasKit now, 217
  in the last report, at the same trail resolution (0.75). **Found:** the library
  tries out how many frames share one stored trail picture and now settles too
  low. Fixed at 8 frames it runs at 211 fps, on automatic at about 150. But at 8
  the slow frames get slower (30 ms instead of 19). At 4 it runs at 204 fps with
  slow frames of 17 ms, so 4 is the better aim here.

## Architecture ideas tried so far (scratch copies only, nothing in your repo)

### One mesh with shader edges: very promising in the browser

Today each shape in a colour of its own is one or two canvas calls, and on
CanvasKit every call builds and deletes a native paint. The prototype puts all
shapes of a frame into one triangle mesh, in drawing order and in any colour. A
small shader works out the smooth edges at screen resolution. Pass 3 dropped the
mesh idea because its edges were baked for one resolution. The shader fixes that.

First numbers (median of 3 runs, not the final measurement):

| | CanvasKit now | CanvasKit mesh | wasm now | wasm mesh |
| --- | --- | --- | --- | --- |
| 4,000 outlined circles | 65 fps | 818 fps | 102 fps | 104 fps, build + raster 7.3 → 2.8 ms |
| 3,000 turned rects | 37 fps | 587 fps | 54 fps | 101 fps |

(wasm stops at about 100 fps here, so its times per frame say more.)

**Picture:** circles: 93 % of pixels identical, the rest off by at most 6 of
255. Turned rects: about 1,000 pixels at the corners are off by up to 62 of 255,
which has to be fixed. **Fixed at 21:30:** rects are now off by at most 2 of 255,
circles still by at most 6, on both renderers. Your brief asks for 0 differing
pixels, so using this at all is **your decision** at the checkpoint.

**Limits:** it adds a fragment shader. It is not tested on native apps, which
use another renderer. Sketch authors would see no API change.

**A mistake of mine on the way:** the first CanvasKit numbers (925 fps) came
from a picture without outlines. I freed the shader too early. The table above
is from after the fix.

### How much can demos 7 and 11 gain at most?

I took one cost out of each demo to see what is left (CanvasKit, median of 3):

| | fps |
| --- | --- |
| Demo 7, 10,000 characters, as it is | 59 |
| the same without its trail | 155 |
| Demo 11, 40,000 molds, as it is | 91 |
| the same without drawing anything | 125 |

- **Demo 7:** up to 2.6x is possible, but only if the trail is kept in another
  way. Today CanvasKit reads the stored picture back from the GPU into memory
  and uploads it again.
- **Demo 11:** at most 1.4x on CanvasKit, whatever the library does. The rest is
  the demo's own code.

### Trail in a WebGL texture: reaches 2x on Demo 7

The prototype draws Demo 7's letters with WebGL onto a texture that keeps the
trail and is never read back. It works at **full resolution**; today's trail on
CanvasKit is stored at half.

Error against a 32-bit float version of the same 31 frames, per channel:

| | mean, 150 letters | worst | mean, 1,000 letters | worst |
| --- | --- | --- | --- | --- |
| Today, as sketches show it | 1.55 | 41 | 0.52 | 45 |
| Today, at full resolution | 1.48 | 40 | 0.48 | 41 |
| WebGL, 8 bit | 0.55 | 8 | 0.27 | 8 |
| WebGL, 16 bit | 0.43 | 4 | 0.28 | 4 |

The ideal is drawn by the same WebGL code, which favours the prototype a
little. A check without that: an untouched background pixel should be
250/172/219. Today it is 246/177/216, with WebGL 251/173/220.

**Two corrections on the way:** the first run showed up to 3,000 fps because
nothing waited for the GPU, and its shadows were less exact than today's. The
numbers here are from after both fixes.

## Hotspots (share of the CPU work per frame)

| Scene | Web debug | CanvasKit |
| --- | --- | --- |
| Demo 7, 10,000 | reading the trail back 31 %, library 30 %, renderer 16 % | reading the trail back **58 %**, renderer 22 % |
| Demo 11, 40,000 | demo's code **61 %**, library 15 %, vector package about 14 % | sensing and moving the molds about 66 %, renderer 12 % |
| Outlined circles | canvas calls: renderer 61 %, Dart side 23 % | renderer **79 %** |
| Game units | renderer 48 %, Dart side 29 %, library 17 % | renderer **72 %** |
| Mixed elements | renderer 49 %, Dart side 25 %, library 21 % | renderer **71 %** |
| Turned rects | not listed yet | renderer **82 %** |

## New scenes (bench only)

All earlier scenes draw one kind of element after the other. These alternate:

| Scene | What it does |
| --- | --- |
| `game_units_800` | sprite, health bar, name, next unit |
| `graph_nodes_1000` | line, circle, label, next node |
| `outlined_circles_4000` | circles with a black outline, each its own fill |
| `turned_rects_3000` | push, translate, rotate, rect, pop |
| `constellation_450` | dots joined by lines that fade with distance |
| `clipped_cards_300` | round-cornered clips with shapes in them |
| `pixel_plasma_360` | an image written pixel by pixel each frame |

## Baseline (fps, median of 5 runs, no frame rate cap)

| | Web debug | CanvasKit | wasm |
| --- | --- | --- | --- |
| **Demo 7**, 1,000 characters | 132 | 122 | 133 |
| **Demo 7**, 4,000 | 79 | 89 | 93 |
| **Demo 7**, 10,000 | 47 | 59 | 68 |
| **Demo 7**, 16,000 | 33 | 37 | 47 |
| **Demo 11**, 10,000 molds | 66 | 268 | 95 |
| **Demo 11**, 40,000 | 24 | 91 | 85 |
| **Demo 11**, 80,000 | 13 | 48 | 72 |
| **Demo 11**, 160,000 | 7 | 23 | 49 |
| 3,000 mixed elements | 37 | 58 | 78 |
| the same with a trail | 23 | 28 | 34 |
| 2,000 custom shapes | 50 | 64 | 82 |
| 2,000 images | 138 | 223 | 107 |
| 600 texts | 136 | 277 | 101 |
| Scroll container | 101 | 164 | 106 |
| Game units (new) | 62 | 100 | 105 |
| Graph nodes (new) | 58 | 99 | 102 |
| Outlined circles (new) | 50 | 68 | 103 |
| Turned rects (new) | 29 | 37 | 57 |
| Constellation (new) | 105 | 153 | 106 |
| Clipped cards (new) | 96 | 162 | 105 |
| Pixels (new) | 107 | 180 | 88 |
| 5,000 varied particles | 28 | 47 | 88 |
| 2,000 shapes, see-through background | 78 | 95 | 99 |
| Demo 8, arcs with a trail | 153 | 149 | 104 |
| 900 blurred shapes | 39 | 41 | 43 |
| 1,500 pixelated shapes | 91 | 145 | 99 |
| 2,000 physics particles | 122 | 302 | 95 |
| 200 physics bodies | 123 | 290 | 96 |
| Text outlines | 105 | 182 | 103 |
| 2,600 shapes in runs | 30 | 38 | 77 |
| 7,000 plain fills | 70 | 105 | 99 |
| 800 small figures | 54 | 111 | 93 |
| 6,000 flow lines | 32 | 49 | 79 |
| 20,000 points | 32 | 59 | 86 |
| 12,000 shapes of many hues | 47 | 83 | 92 |
| 4,000 tree branches | 73 | 109 | 101 |
| 8,000 polylines | 77 | 90 | 104 |
| 600 gradient shapes | 117 | 202 | 103 |
| 500 changing texts | 115 | 389 | 150 |
| 9,000 grid cells | 42 | 84 | 88 |
| 1,500 tinted sprites | 100 | 168 | 100 |
| 2,560 tiles | 189 | 551 | 96 |
| 2,000 draws of many images | 156 | 295 | 100 |
| 120 photos | 442 | 1030 | 103 |

The runs of a scene are usually within 5 % of each other. Less steady: the
photos (31 % on CanvasKit), Demo 8 (17 % in web debug) and the changing texts
(13 % on wasm). Small changes there will not count.

wasm is often held at about 100 fps by the display, so small differences there
mean little.

## Log

| Time | What | Result |
| --- | --- | --- |
| 21 Dec, 20:42 | Read the last reports, the runner and the scenes | See the notes above |
| 21 Dec, 20:43 | Added 7 bench scenes, committed on the new branch `perf/fourth-pass` (`8112230`) | `main` is untouched |
| 21 Dec, 20:45 | Built the CanvasKit and wasm bench apps, started capturing reference frames | running |
| 21 Dec, 20:48 | CanvasKit reference frames, captured twice | **301 of 301 identical**, real GPU (Apple M3 Pro, Metal). Safe to compare against |
| 21 Dec, 20:48 | wasm reference frames, captured twice | 276 of 301 identical. This renderer doesn't repeat itself exactly, as the last report found, so wasm changes need several captures to judge |
| 21 Dec, 20:56 | Prototype: one mesh with shader edges | 12 to 16 times as fast on CanvasKit, see above |
| 21 Dec, 20:56 | Baseline: 21 scenes, five runs each, CanvasKit, wasm, then web debug | done, 315 runs, none failed, table below |
| 21 Dec, 20:58 | Wrote the ceiling scenes for demos 7 and 11 | they run after the baseline |
| 21 Dec, 21:27 | Corrected the mesh's corners; measured what demos 7 and 11 can gain at most | see above |
| 21 Dec, 21:27 | Web debug ceilings and CPU profiles | running |
| 21 Dec, 21:44 | Prototype: trail in a WebGL texture | about 2x and closer to the ideal than today, see above |
| 21 Dec, 21:44 | Found why Demo 7 with 1,000 characters got slower | plan C |
| 21 Dec, 21:44 | Baseline of the other 23 scenes | done, 345 runs, none failed |
| 21 Dec, 21:44 | **Checkpoint** | waiting for your OK |
| 21 Dec, 23:00 | You approved A, B and C | started |
| 21 Dec, 23:10 | Native baseline on macOS (40 scenes, 200 runs) | done. It stands in for iPhones, which use the same renderer. Android can't be measured here |
| 21 Dec, 22:30 | A: first version, tests | done. Shapes keep their order, so nothing is drawn above what it was below before |
| 21 Dec, 22:45 | A compared with exact edges, drawn at a much higher resolution | closer to them than today for circles, lines, points and ellipses; about equal for the rest. See "What changes in the picture" |
| 21 Dec, 23:00 | A: found and fixed three of its own faults | thin ellipse outlines were painted twice; a paused sketch could have lost its shader numbers; a sketch that rests from meshes could have flickered |
| 21 Dec, 23:15 | A extended: images and text go into the same mesh | this is the second half of C. Units with a picture, a bar and a name: 3,201 calls → 74 |
| 21 Dec, 23:30 | A extended: ADD and SCREEN blend modes | same picture |
| 21 Dec, 23:51 | Every scene in all three modes with A | CanvasKit and wasm done, web debug running |
| 22 Dec, 00:05 | A: varied particles were slower in web debug | cause: Flutter checks every index of a mesh. The mesh does without indices now: 25 → 39 fps |
| 22 Dec, 00:15 | A committed (`1012de5`) | full test suite and analysis were clean |
| 22 Dec, 00:35 | B: first version | see "Results of B so far" |
| 22 Dec, 00:40 | B in wasm: frames were prepared and drawn twice | the prepared mesh is used for both, and large frames are shown one frame late: 60 → about 125 fps |
| 22 Dec, 00:50 | Counted what reaches the screen in wasm | every frame, exactly once |
| 22 Dec, 00:52 | **B crashed wasm's render thread in about one of six runs** of Demo 7 with 10,000 characters, at the start | not released, being fixed. It goes away when the images aren't copied and kept while they are read |
| 22 Dec, 01:10 | **B: the wasm crash is fixed** | cause: the render thread had to redraw a long chain of old trail pictures and ran out of its 64 KB stack. The chain is cut now. 0 crashes in 40 runs |
| 22 Dec, 01:30 | B: pictures the wasm render thread couldn't free | they leaked and logged an error. The main thread frees them now, once the renderer is done with them: 0 errors in 105 runs |
| 22 Dec, 01:45 | B: 16,000 letters had become slower in wasm (47 → 32) | the trail moves to WebGL only when all its images are read. Now 47 → 79 |
| 22 Dec, 02:24 | B seemed to miss 60 fps with the cap on (27 to 40) | **a fault of my test, not of B.** The browser ran without its own frame limit and filled the gaps. The harness has a `--vsync` switch for this now; with it B holds 60 |
| 22 Dec, 02:26 | New scene: 400 texts whose words and sizes change every frame, over a trail | for the memory check |
| 22 Dec, 02:26 | Memory over five minutes, before and after, on CanvasKit and wasm | flat in all four |
| 22 Dec, 02:45 | B: took the GPU away from the trail in the middle of a sketch | no errors, see above |
| 22 Dec, 02:55 | The full test suite in Chrome, before and after | nothing that worked before fails now |
| 22 Dec, 03:22 | B committed (`44304cd`) | |
| 22 Dec, 03:22 | Small ones for all platforms: `push()` and font sizes (`d81b192`) | all 307 frames identical |
| 22 Dec, 03:15 | Tried: private fields for what every call reads | no gain, taken back |
| 22 Dec, 03:36 | Trails count as opaque once their backgrounds have covered the page (`591f037`) | see "Results of E" |
| 22 Dec, 03:55 | Memory with 400 texts that change every frame, 12 minutes | flat in all four |
| 22 Dec, 04:02 | Shapes in `MULTIPLY` share a mesh (`bdb7c79`) | see "Results of E" |
| 22 Dec, 03:50 | Looked at: 3,000 mixed elements, which gain nothing | six kinds of element and four blend modes in random order. Every change of mode ends a call, so there is nothing to share. Left as it is |
| 22 Dec, 04:20 | All 12 demos, before and after, in every web mode | no errors. Demo 4 reaches its real background colour now, Demo 6 has no ghost bands any more |
| 22 Dec, 04:12 | Fixed: with `--wasm` a trail could crash in a browser that rounds its clock to a millisecond (`bf069aa`) | an old fault, `main` has it too |
| 22 Dec, 04:12 | Fixed: the debug overlay showed old values while WebGL keeps the trail (`dcf9d4d`) | |
| 22 Dec, 04:28 | Every frame of every scene, on CanvasKit, wasm and macOS | macOS: same picture. Browsers: as described under "What changes in the picture" |
| 22 Dec, 04:35 | The full test suite in Chrome | nothing that worked before fails |
| 22 Dec, 04:42 | Last measurement | stopped: the computer had gone to sleep in the middle |
| 22 Dec, 05:00 | First round showed text outlines 12 % slower than `main` | a batch of thousands of points was prepared for the mesh and thrown away in every frame. Now it is drawn as a mesh: 173 → 357 fps on CanvasKit, 116 → 157 in web debug (`e8ef010`) |
| 22 Dec, 05:50 | Demo 8 was 10 % slower in its first seconds | it set up WebGL without being able to use it. Now it doesn't (`29c0d21`), and is level with `main` |
| 22 Dec, 05:51 | Last measurement, again: 51 scenes, 5 rounds, old and new in turns | first round: no CanvasKit scene slower beyond the usual variation. Stopped at 06:04, see the next line |
| 22 Dec, 06:04 | One wasm run of the glowing trail showed no picture at all | not seen again in 396 more starts of the new version and 230 of `main`. **Solved at 09:15**, see below |
| 22 Dec, 08:04 | Last measurement: all five rounds, 1,530 runs of a scene | none failed, the stall didn't come back. CanvasKit and web debug: no scene more than 3 % slower |
| 22 Dec, 08:30 | With `--wasm` the mesh costs the app's own thread up to 3.5 ms more per frame | hidden so far, because I had only looked at both threads together. A sketch that computes a lot lost frames to it, Demo 11 with 160,000 molds too (50.6 → 48.6 fps) |
| 22 Dec, 08:42 | Fixed: such a sketch goes without the mesh now (`f6712b3`) | level with `main` again. 1,718 tests pass |
| 22 Dec, 08:42 | Every frame of every scene again with the final code | CanvasKit: 294 of 307 identical to the check before, wasm: 279. The rest are the text outlines and custom shapes that changed on purpose, and single pixels |
| 22 Dec, 09:15 | **Found and fixed: the empty or frozen page with `--wasm`** (`bee20af`) | `main` has this fault too. Each stored trail picture draws the one before it. Twelve of them waiting while a page starts overflow the 64 KB stack of the render thread, which destroys its memory. Now at most eight wait. Six browsers at once: with twelve, 30 of 125 pages with a see-through background failed, with six to ten 0 of 228. Price: 3,000 mixed elements with a trail run at 41 instead of 49 fps in wasm (`main`: 37) |
| 22 Dec, 09:53 | `--wasm` measured again with the final code, five rounds, 510 runs | none failed. Demo 7: 113 → 176 fps with 1,000 letters, 63 → 111 with 10,000. Demo 11 with 40,000 molds level (85 → 83). Varied shapes, plain fills and text outlines read 10 % lower without a cap, but the browser holds `--wasm` near 100 fps there. On a 120 Hz clock they are level or ahead |
| 22 Dec, 10:08 | Each `--wasm` thread's own time on a 60 Hz clock, all 51 scenes | the app's thread takes more than 1 ms longer in 7 scenes (at most 3.4 ms) and saves more than 1 ms in 3. 3,000 mixed elements with a trail: 37 → 59 fps |
| 22 Dec, 10:35 | Found: one slow frame of about 110 ms when a glowing trail moves to WebGL with `--wasm` | happens once, early in a sketch, then it holds 60. Goes into the report as a cost |
| 22 Dec, 10:37 | macOS, five rounds | disturbed (one round took 478 s instead of 110), so measured again. Demo 11 checked separately: level, 110.6 and 110.3 fps |
| 22 Dec, 10:41 | macOS again, five rounds | running |
| 22 Dec, 10:55 | Looked for differences someone could notice, by kind of shape | the largest single one (184 of 255, flow lines) is one pixel at the edge of a bundle of lines. Triangles, outlined triangles and thick outlined cards, which got 3 to 14 % less exact, look the same enlarged |
| 22 Dec, 11:08 | macOS measured again, five rounds | done. Three of ten runs lost one scene each, old and new alike, while you were using the computer: macOS pauses a window that is covered |
| 22 Dec, 11:20 | **Found and fixed: flicker.** Shapes that stand still changed their edges when something next to them came or went, by up to 60 of 255 | how a shape is drawn doesn't depend on its neighbours any more. 16 kinds of shape checked in Chrome: none changes by more than 1 of 255, in a trail 2. Four new tests, three of which fail with the old rule |
| 22 Dec, 11:20 | Slowly drifting shapes | circles and lines move more evenly than in `main`, ellipses as evenly as exact ones |
| 22 Dec, 11:28 | What the fix costs | nothing measurable on CanvasKit, in the 18 scenes that could have lost |
| 22 Dec, 11:45 | What the limit of eight waiting pictures costs with `--wasm`, compared directly with twelve | only the mixed scene with a trail loses, about 11 % without a cap, and nothing on a 60 Hz clock. The other trails are level. The final rounds had only looked worse, because uncapped `--wasm` rates vary by up to 20 % |
| 22 Dec, 11:36 | Every picture again with the final code, CanvasKit and `--wasm` | fine. In scenes that gain nothing from the mesh, the first frame is now the same as in `main` |
| 22 Dec, 11:45 | The full test suite in Chrome | everything that passes in `main` passes. One new test fails there because it is about a way of drawing CanvasKit doesn't use, like the others in its group |
| 22 Dec, 11:50 | Paused at your request, went on at 16:57 | |
| 22 Dec, 17:02 | All twelve demos with the final code, web debug, CanvasKit and `--wasm` | no errors from the library, and they look as they should |
| 22 Dec, 17:06 | Every picture on macOS | 300 of 301 identical to `main`, the last differs by 1 of 255 in a few pixels (`main` differs from itself in 3) |
| 22 Dec, 17:08 | Trail, blur and snapshot tests on Impeller | 204 pass, 16 are left out there |
| 22 Dec, 19:04 | Last measurement of web debug, CanvasKit and `--wasm`, five rounds each: 1,530 runs of a scene | none failed. Results above |
| 22 Dec, 19:24 | Small losses in it, looked at once the sketch has settled | tile map (3.9 % in web debug) and scroll container (4.4 % on CanvasKit) are level then. 300 clipped cards stay 3 % slower in web debug, about 0.2 ms a frame, and level on CanvasKit |
| 22 Dec, 19:35 | Each `--wasm` thread's own time again, all 51 scenes, two rounds each | as before the flicker fix, except for Demo 11 with 160,000 molds: 20.0 → 20.8 ms. Cause: a busy sketch needed 160 frames instead of 40 to go without the mesh |
| 22 Dec, 19:48 | **Fixed** (`2e83b8b`): it decides after about 45 frames now | Demo 11 level with `main` again in all 8 runs. 1,722 tests pass, still nothing flickers |
| 22 Dec, 20:30 | `--wasm` rounds again with this code, five each, 510 runs | none failed. Demo 11 level or faster: 85 → 85 fps with 40,000 molds, 72 → 87 with 80,000, 50 → 49 with 160,000. Demo 7 1.4x to 1.8x |
| 22 Dec, 20:30 | The glowing trail once it has settled | web debug 57 → 188 fps, CanvasKit 76 → 438, `--wasm` 104 → 196 |
| 22 Dec, 20:35 | The scenes that read up to 10 % slower with `--wasm`, on a 120 Hz clock | all ten run at 120 fps. In `main` three don't (98, 101 and 117) |
| 22 Dec, 20:45 | All twelve demos and all 307 pictures with `--wasm` once more | no errors. 46 of 48 demo pictures and 290 of 307 scene pictures identical to the check before, the rest as `--wasm` varies by itself |
| 22 Dec, 20:50 | The report (`a0d826e`) | `bench/REPORT.md`, with the numbers in `baseline.json` and `after.json` |
