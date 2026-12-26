# Fourth performance pass, 22 December 2026

On top of the [third pass](performance-pass-3-2026-12-14.md) (`857b6fc`,
`main`). Everything is on the branch `perf/fourth-pass`, one change per commit.
Nothing is merged or pushed.

Measured on an Apple M3 Pro with Flutter 3.50.4 and Chrome 159, at 1280 x 713
and a pixel ratio of 2, without a frame rate cap. Windows, Linux, phones and
other browsers could not be measured here.

## Result

The goal was half the median frame time in web debug on demos 7 and 11, without a
cap. **Demo 7 reaches it with 1,000 and 10,000 letters, just misses it with 16,000,
and misses it with 4,000. Demo 11 doesn't, and can't through the library.**

Web debug, median of five rounds:

| | median frame | slowest 5 % of the frames from | average fps |
| --- | --- | --- | --- |
| **Demo 7**, 1,000 letters | 14.0 → 2.8 ms (5.0x) | 16.3 → 3.5 ms | 108 → 338 (3.1x) |
| **Demo 7**, 4,000 | 6.7 → 4.9 ms (1.4x) | 21.1 → 7.6 ms | 83 → 194 (2.3x) |
| **Demo 7**, 10,000 | 21.8 → 10.7 ms (2.0x) | 43.4 → 14.6 ms | 46 → 88 (1.9x) |
| **Demo 7**, 16,000 | 28.5 → 15.3 ms (1.9x) | 65.3 → 17.7 ms | 34 → 63 (1.8x) |
| **Demo 11**, 10,000 molds | 13.1 → 12.8 ms | 14.9 → 14.9 ms | 74 → 77 |
| **Demo 11**, 40,000 | 43.5 → 41.3 ms (1.05x) | 45.2 → 42.9 ms | 23 → 24 |
| **Demo 11**, 80,000 | 77.2 → 74.8 ms (1.03x) | 79.5 → 79.7 ms | 13 → 13 |
| **Demo 11**, 160,000 | 149 → 141 ms (1.05x) | 156 → 149 ms | 7 → 7 |

The median and the average differ in Demo 7 because `main` alternates between quick
frames and slow ones, in which it reads the trail back from the GPU. With 4,000
letters more than half of its frames are quick, so the median hardly shows the slow
ones. The average counts every frame. Now the slowest frames are close to the others.

The gain doesn't come from a lower resolution, on the contrary. In these runs `main`
kept the trail at three quarters of the screen's resolution with 1,000 letters, half
with 10,000 and three eighths with 16,000. The new trail always has the full one.

Frames per second, `main` → now, median of five rounds in which both versions
took turns:

| | Web debug | CanvasKit | `--wasm` | macOS |
| --- | --- | --- | --- | --- |
| **Demo 7**, 1,000 characters | 108 → 338 (3.1x) | 117 → 351 (3.0x) | 127 → 182 (1.4x) | 120 → 120 |
| **Demo 7**, 4,000 | 83 → 194 (2.3x) | 91 → 238 (2.6x) | 98 → 137 (1.4x) | 118 → 118 |
| **Demo 7**, 10,000 | 46 → 88 (1.9x) | 59 → 133 (2.2x) | 68 → 125 (1.8x) | 91 → 91 |
| **Demo 7**, 16,000 | 34 → 63 (1.8x) | 41 → 92 (2.3x) | 45 → 81 (1.8x) | 55 → 54 |
| **Demo 11**, 10,000 molds | 74 → 77 | 281 → 304 | 95 → 131 (1.4x) | 120 → 120 |
| **Demo 11**, 40,000 | 23 → 24 | 86 → 102 (1.2x) | 85 → 85 | 120 → 120 |
| **Demo 11**, 80,000 | 13 → 13 | 48 → 53 | 72 → 87 (1.2x) | 106 → 109 |
| **Demo 11**, 160,000 | 7 → 7 | 25 → 28 | 50 → 49 | 55 → 56 |
| 2,000 shapes, see-through background | 70 → 214 (3.1x) | 95 → 411 (4.3x) | 104 → 164 (1.6x) | 120 → 120 |
| 2,000 glowing circles with a trail | 51 → 67 (1.3x) | 66 → 93 (1.4x) | 100 → 179 (1.8x) | 120 → 120 |
| Demo 8, arcs with a trail | 148 → 151 | 148 → 149 | 108 → 108 | 120 → 120 |
| 3,000 mixed elements with a trail | 23 → 23 | 29 → 28 | 37 → 47 (1.3x) | 47 → 64 (1.4x) |
| 3,000 mixed elements | 37 → 37 | 58 → 56 | 79 → 80 | 120 → 120 |
| Scroll container, 2,000 elements | 97 → 99 | 179 → 171 | 105 → 105 | 120 → 120 |
| 300 clipped cards | 97 → 95 | 168 → 170 | 104 → 104 | 120 → 120 |
| 3,000 shapes, each its own opacity, colours and stroke weight | 38 → 57 (1.5x) | 57 → 153 (2.7x) | 100 → 90 (-10 %) | 120 → 120 |
| The same in `MULTIPLY` | 34 → 58 (1.7x) | 51 → 154 (3.0x) | 93 → 90 | 90 → 90 |
| 5,000 particles, all different | 27 → 37 (1.4x) | 46 → 116 (2.5x) | 87 → 81 (-6 %) | 120 → 120 |
| 4,000 outlined circles | 50 → 145 (2.9x) | 67 → 467 (7.0x) | 103 → 99 | 120 → 120 |
| 3,000 turned rects | 29 → 88 (3.0x) | 37 → 241 (6.5x) | 58 → 95 (1.7x) | 120 → 120 |
| 2,000 custom shapes | 49 → 101 (2.0x) | 65 → 194 (3.0x) | 88 → 100 | 120 → 120 |
| 2,600 custom shapes in runs | 30 → 36 (1.2x) | 38 → 48 (1.3x) | 74 → 93 (1.3x) | 120 → 120 |
| 7,000 plain shapes | 70 → 94 (1.3x) | 104 → 214 (2.1x) | 104 → 94 (-9 %) | 120 → 120 |
| 12,000 shapes coloured by index | 46 → 62 (1.3x) | 80 → 153 (1.9x) | 96 → 91 (-5 %) | 120 → 120 |
| 6,000 glowing particles | 44 → 78 (1.8x) | 79 → 309 (3.9x) | 100 → 97 | 120 → 120 |
| 600 gradient shapes | 117 → 116 | 196 → 198 | 107 → 107 | 120 → 120 |
| 800 small figures | 55 → 54 | 108 → 105 | 96 → 96 | 120 → 120 |
| 900 blurred shapes | 39 → 39 | 40 → 41 | 43 → 43 | 120 → 120 |
| 1,500 pixelated shapes | 91 → 91 | 143 → 142 | 103 → 103 | 120 → 120 |
| 800 game units (sprite, bar, name) | 61 → 106 (1.7x) | 96 → 264 (2.8x) | 104 → 101 | 120 → 120 |
| Graph of 1,000 nodes | 59 → 83 (1.4x) | 98 → 195 (2.0x) | 103 → 97 (-6 %) | 120 → 120 |
| Constellation, 450 dots | 107 → 220 (2.1x) | 159 → 699 (4.4x) | 106 → 101 | 120 → 120 |
| Flow field, 6,000 lines | 31 → 58 (1.9x) | 48 → 183 (3.8x) | 81 → 89 | 120 → 120 |
| 20,000 points | 31 → 41 (1.3x) | 58 → 107 (1.8x) | 88 → 85 | 120 → 120 |
| Tree, 4,000 branches | 72 → 125 (1.7x) | 107 → 366 (3.4x) | 102 → 98 | 120 → 120 |
| Polylines, 8,000 segments | 77 → 77 | 90 → 90 | 106 → 109 | 120 → 120 |
| Noise grid, 9,000 cells | 42 → 48 | 83 → 115 (1.4x) | 91 → 89 | 120 → 120 |
| 2,000 images | 138 → 136 | 235 → 233 | 106 → 106 | 120 → 120 |
| 2,000 draws of 100 images | 157 → 155 | 296 → 290 | 103 → 103 | 120 → 120 |
| Tile map, 80 images | 189 → 182 | 538 → 528 | 100 → 100 | 120 → 120 |
| 120 photos | 441 → 486 | 972 → 1494 (1.5x) | 107 → 107 | 120 → 120 |
| 1,500 tinted images | 103 → 274 (2.7x) | 169 → 792 (4.7x) | 104 → 103 | 120 → 120 |
| Image written pixel by pixel | 107 → 105 | 182 → 181 | 87 → 87 | 120 → 120 |
| 600 texts | 136 → 167 (1.2x) | 294 → 440 (1.5x) | 101 → 101 | 120 → 120 |
| 500 changing texts | 113 → 115 | 376 → 371 | 156 → 159 | 120 → 120 |
| Text points and grids | 103 → 139 (1.3x) | 177 → 361 (2.0x) | 107 → 96 (-10 %) | 120 → 120 |
| Letter outlines and grids | 156 → 155 | 261 → 254 | 105 → 105 | 120 → 120 |
| Physics, 2,000 particles | 124 → 139 | 273 → 403 (1.5x) | 99 → 99 | 120 → 120 |
| Physics, 200 bodies | 125 → 155 (1.2x) | 279 → 532 (1.9x) | 101 → 98 | 120 → 120 |
| Flock of 300 (vectors) | 178 → 205 | 425 → 756 (1.8x) | 103 → 103 | 120 → 120 |
| 5 lights (rays) | 45 → 53 (1.2x) | 85 → 126 (1.5x) | 96 → 100 | 120 → 120 |

How to read it:

- A number in brackets stands where the rate rose by at least 15 % or fell by at least 5 %.
- **Web debug and CanvasKit:** the rounds of a scene lie within about 3 to 4 % of
  their median, in the worst scenes within 27 %.
- **`--wasm`:** the browser used here holds it at about 100 fps, however little there
  is to draw, and lets go of that in some rounds. The same scene then reads 97 in one
  round and 499 in the next. So these rates say little about the work. See
  "With `--wasm`, two threads share the work".
- **macOS:** the display's 120 Hz are the ceiling. Only what is below that can gain.
- **Each run starts early,** after 30 frames, and measures 120. Three things look
  different once a sketch has settled:
  - *The glowing circles with a trail* move to WebGL only after a second or two. Then they
    run at 57 → 188 fps in web debug (3.3x), 76 → 438 on CanvasKit (5.8x) and 104 → 196
    with `--wasm` (1.9x).
  - *The 3,000 mixed elements with a trail* reach 120 fps on macOS then, instead of 47.
  - *Sketches that gain nothing from the mesh* try now and then whether it would pay, less
    and less often. That costs the scroll container on CanvasKit and the tile map in web
    debug about 4 % at first, and 0.4 to 0.6 % later, which is within the spread.
- **One small loss stays:** 300 clipped cards take about 0.2 ms longer per frame in web
  debug (3 %). On CanvasKit they are level.

## What changed

| Commit | Change | Where | Measured when it was made |
| --- | --- | --- | --- |
| `1012de5` | **One mesh for a whole stretch of shapes, images and text.** A small shader works out the soft edges at the resolution of the screen, so shapes of any colour, opacity and stroke weight share one canvas call, in the order they were drawn | browsers | outlined circles 50 → 149 fps in web debug, 68 → 466 on CanvasKit; turned rects 29 → 87 and 37 → 241 |
| `44304cd` | **Trails stay on the GPU.** WebGL draws them into a texture with 16 bits per colour at the full resolution of the screen. Before, each frame was read back from the GPU and uploaded again. With 10,000 letters, that reading took 57 % of Demo 7's time on CanvasKit and 31 % in web debug | browsers | Demo 7 with 10,000 characters 47 → 93 in web debug, 59 → 133 on CanvasKit |
| `591f037` | **Trails count as opaque once their backgrounds have covered the page.** Before, `ADD`, `SCREEN` and `MULTIPLY` over a see-through background had every frame drawn twice, on the screen and for the trail | everywhere | glowing circles with a trail 75 → 454 on CanvasKit; 3,000 mixed elements with a trail 47 → 120 on macOS. Both once settled |
| `bdb7c79` | **Shapes in `MULTIPLY` go into the mesh too** | browsers | 3,000 shapes 33 → 58 in web debug, 51 → 148 on CanvasKit |
| `d81b192` | `push()` saves into objects it keeps, text remembers the fonts of its last 8 sizes | everywhere | 2 to 4 % in web debug |
| `e8ef010` | **Large batches of points go into the mesh, long runs of images stay out.** Skia smooths every point by itself, but draws a run of images as fast as a mesh | browsers | text outlines 173 → 357 on CanvasKit, 116 → 157 in web debug |
| `29c0d21` | WebGL is only set up for a trail it could draw | browsers | Demo 8 had lost 10 % in its first seconds |
| `f6712b3`, `2e83b8b` | **With `--wasm`, a sketch that is busy computing goes without the mesh** where that takes the app's thread longer. It knows after about 45 frames | `--wasm` | 3,000 shapes in a sketch that computes for 12 ms: 16.4 → 14.2 ms on the app's thread, as in `main` |
| `59483b8` | **How a shape is drawn no longer depends on what is next to it,** so that nothing flickers, see below | browsers | no measurable cost in 18 scenes with short runs of shapes |
| `bee20af` | Repair: **with `--wasm` a sketch with a trail could stay empty or freeze while it started,** see below | `--wasm` | failed pages on a busy computer: 30 of 125 before, 0 of 228 after |
| `bf069aa` | Repair: with `--wasm` a trail could crash in a browser that rounds its clock to a millisecond | browsers | found by the check of the demos; `main` has it too |
| `dcf9d4d` | Repair: the debug overlay says when WebGL keeps the trail | browsers | |

Native apps get `591f037` and `d81b192`. The mesh and the WebGL trail are
switched off there, so nothing else changes for iOS, Android and desktop.

## The trail compared with an exact one

"Exact" is the same sketch with 32 bits per colour and at full resolution. Mean
and largest error per colour value, of 255, on CanvasKit:

| | before | now |
| --- | --- | --- |
| Demo 7, 1,000 letters, frame 9 | 0.65, at most 30 | 0.30, at most 4 |
| Demo 7, 1,000 letters, frame 30 | 0.37, at most 12 | 0.27, at most 4 |
| Demo 7, 10,000 letters, frame 9 | 0.42, at most 26 | 0.26, at most 3 |
| Demo 7, 10,000 letters, frame 30 | 0.27, at most 7 | 0.23, at most 3 |
| See-through background, frame 30 | 2.36 | 0.09 |

With `--wasm` the new trail is equal or better in every frame checked.

![Old, new and exact trail, enlarged](../bench/report/trail.png)

- **What stays behind for good** where nothing is drawn any more: before, up to
  13 of 255. Now at most 1.
- **Late by one frame:** only with `--wasm`, and only in sketches with large
  frames (from about 2,000 letters) at 30 fps or more. Everywhere else the
  newest frame is on the screen. When such a sketch stops, its last frame
  appears.
- **Which trails go to WebGL:** those of plain shapes, images and text in
  `BLEND`, `ADD` and `SCREEN`. Arcs, curves, custom shapes, clips, gradients
  and blurs keep the trail of the last version.

## What looks different

Nothing is drawn at a lower resolution, left out or drawn in another order. The
mesh holds the elements in the order the sketch drew them, and ends wherever
something needs another blend mode, a clip or a layer.

The pictures are not identical to the pixel, though. Of 301 pictures that can be
compared with `main` in CanvasKit, 212 are. In the others:

- **Edges of shapes,** in browsers. You accepted up to 6 of 255 before I built the
  mesh. **Single edge pixels differ by more:**
  about 100 for circles and lines, up to 184 where thousands of lines lie over
  each other. There, Skia draws a softer edge than the exact one. Summed over all
  edge pixels, the error against an exact edge is smaller than before by 72 %
  for filled circles, 74 % for ellipses, 59 % for points and 55 % for lines. It
  is 3 to 14 % larger for outlined triangles and thick outlined cards.
- **See-through colours** differ by 1 of 255 in places, from rounding.
- **Text and images** differ by at most 4 of 255.
- **Trails** are closer to the exact picture, see above.

You decided that a shape is left out of the mesh if the difference affects what a
sketch is meant to show. I looked at every kind of shape, and at the largest
differences, at real size and enlarged, and found none that does. So all of them
stay in.

macOS draws the same pictures as `main`: 300 of 301 are identical, and in the last
one a few pixels differ by 1 of 255.

## Nothing flickers

An edge that looks right in one frame can still flicker if it is drawn in another
way in the next. The mesh did that at first: a shape went into it only if enough
others were next to it. When one of those came or went, the edges of a shape that
stood still changed by up to 60 of 255. This is repaired (`59483b8`), and tests
guard it. In Chrome, with 16 kinds of shape:

| | `main` | now |
| --- | --- | --- |
| Shapes that stand still while other things come and go, largest change | 0 | 1 of 255 |
| The same in a trail that has to change between WebGL and the canvas | 40 of 255, one pixel | 2 of 255, two pixels |
| Lines that drift by a fraction of a pixel, jumps of more than 24 of 255 | 37,234 | 7,521 |
| Filled circles, the same | 9,193 | 4,364 |

Ellipses that drift are less even than in `main`, but exactly as even as exact
ones: `main` draws their edges too soft.

**What can still change once:** a sketch that loses time to the mesh goes without
it, and the edges of all its shapes change in that moment. That takes a clear
gain or loss, and the time between two such changes doubles each time. With
`--wasm` it happens at most four times on a page.

## With `--wasm`, two threads share the work

There, Flutter draws on a second thread, and the slower of the two sets the
frame rate. The mesh takes work off the second thread, but the app's own thread
has to put the mesh together, and Flutter copies it number by number. On a
display's clock of 60 Hz, in milliseconds per frame:

| | fps | app's thread | drawing thread |
| --- | --- | --- | --- |
| 5,000 varied particles | 60 → 60 | 3.2 → 6.7 | 8.1 → 6.8 |
| 3,000 varied shapes | 60 → 60 | 2.1 → 4.4 | 8.4 → 4.3 |
| 7,000 plain shapes | 59 → 60 | 1.6 → 3.7 | 5.6 → 3.7 |
| Text points and grids | 60 → 60 | 0.8 → 2.4 | 3.6 → 1.5 |
| 20,000 points | 60 → 60 | 4.7 → 5.8 | 5.5 → 2.0 |
| 4,000 branches | 60 → 60 | 1.4 → 2.1 | 6.0 → 0.9 |
| 6,000 flow lines | 60 → 60 | 4.3 → 3.8 | 9.8 → 1.1 |
| 2,000 custom shapes | 60 → 60 | 2.1 → 1.9 | 9.0 → 3.0 |
| 3,000 turned rects | 60 → 60 | 10.1 → 2.7 | 16.6 → 2.0 |
| 3,000 mixed elements with a trail | 32 → 59 | 11.1 → 3.8 | 26.2 → 9.4 |
| Demo 7, 16,000 letters | 50 → 60 | 3.9 → 3.8 | 0.6 → 0.2 |
| Demo 11, 160,000 molds | 50 → 50 | 20.0 → 19.9 | 20.0 → 20.0 |

Of 51 scenes, 7 take more than 1 ms longer on the app's thread, the largest 3.5 ms,
and 3 save about 1 ms or more. None holds the display's clock worse, apart from one
slow frame when a trail moves to WebGL (see "What it costs").

**Without a cap, some `--wasm` scenes read 2 to 10 % slower than `main`:** varied
shapes and text points 10 %, plain shapes 9 %, others less. In that mode the browser
used here lets `--wasm` through at about 100 fps, however little there is to
draw, so the rate says little about the work. On a clock of 120 Hz I measured ten of
them, those with the largest losses included. All ten run at 120 fps. In `main` three
of them don't: varied particles run at 98, the shapes in `MULTIPLY` at 101 and the
varied shapes at 117. By the letter
of the brief ("no regression in web profile on either renderer") this is still a
point against the mesh.

A sketch that is busy computing would lose frames to the longer time on its
thread. The library notices this now and draws such a sketch without the mesh,
as in `main`.

## The empty or frozen page with `--wasm`

One run of an earlier measurement showed no picture at all. `main` has the same
fault. Each stored picture of a trail draws the one before it, until the
renderer's thread has drawn that one. That thread has a stack of 64 KB. Twelve
waiting pictures fit, unless the page is just starting: then the GPU's programs
are compiled on top of them, and the stack overflows into the renderer's memory.
The picture stays empty, or the page freezes for good.

It is rare on an idle computer. With six browsers at once, a sketch with a
see-through background failed in 30 of 125 starts, and 3,000 mixed elements with
a trail in every one of 9 (4 of the new version, 5 of `main`). Now at most eight
pictures wait. With that limit or one close to it (six to ten), none of 264
starts failed. The price: the renderer is asked more often, so 3,000 mixed
elements with a trail lose 11 % without a cap (56 → 50 fps, `main` 37),
and nothing on a 60 Hz clock. The other trails are as fast as before.

## Your demos

All twelve were built into one test app (copies, your folder is untouched) and
stepped through the same 260 frames with the same mouse, in web debug,
CanvasKit and `--wasm`, with both versions. No errors, and 288 pictures looked
at. Two demos change visibly:

- **Demo 4:** the background reaches its own dark grey. Before, it stopped at a
  lighter one, because 8 bits are too few for so faint a fade.
- **Demo 6:** no pale bands stay behind the moving letters.

Demos 9 and 10 still don't compile as they are: their classes have a field
`color`, which the library also has since 25 November. For the check I renamed
the field in the copies.

## What it costs

- **Memory:** flat over five minutes in every mode, also with 400 texts that
  change every frame (12 minutes). A sketch with a WebGL trail takes more GPU
  memory than before: Demo 7 about 100 MB more on CanvasKit, 300 to 400 MB more
  with `--wasm`. The page itself takes about 50 MB more. With 1,000 letters most
  of the GPU memory is won back since, see "Memory, the round after".
- **One slow frame when a trail moves to WebGL,** early in a sketch, because the
  browser compiles its programs then. With `--wasm` it takes up to about 50 ms
  longer than the slowest starting frame of `main` in Demo 7, and about 110 ms
  in the scene with glowing circles, which moves after one or two seconds.
- **A lost GPU context** (the browser can take it away at any time): no error,
  and the sketch goes on. On CanvasKit the trail starts again and is back after
  about 30 frames. With `--wasm` it stays.
- **Code:** about 5,400 new lines in the library and 2,100 in its tests. Trails in
  browsers now have two renderers to maintain, WebGL and the one from before.

## Why Demo 11 doesn't get to 2x

With everything it draws taken out, Demo 11 with 40,000 molds still runs at only
26 fps in web debug (24 with drawing) and 125 on CanvasKit (102). The rest is the
demo's own code: moving the molds and reading the grid. The library can't reach
that without changing what the demo asks for. The CPU profile of the new version says
the same: in web debug 61 % of the time is the demo's own classes, 15 % vector
arithmetic they call, and 0.5 % the renderer. The options:

1. **Change the demo:** a faster `regionAt` and typed lists instead of a vector
   per mold. The last report measured 1.26 to 1.33x for `regionAt` alone. You
   left this out of this pass.
2. **Give the library a class for swarms** that keeps positions, directions and
   the trail grid in typed lists and moves them all in one call. Demo 11 would
   have to use it. Not measured.
3. **Run it with `--wasm`,** where the same code is 1.6 to 1.8 times as fast as on
   CanvasKit: 87 instead of 53 fps with 80,000 molds, 49 instead of 28 with 160,000.
   That takes no change to the demo.

## Tried and left out

- **One canvas call for shapes in several blend modes:** the scenes with 3,000
  mixed elements change the mode with nearly every element, and each change ends
  a call. They gain nothing. Only a renderer of its own for everything would
  help there.
- **Reading the engine through private fields:** 3 % in one scene, nothing in the
  others. Within the spread.
- **A mesh with an index per corner:** slower in web debug, because Flutter
  checks every index there.
- **Sending each frame to the GPU at once** (`gl.flush`): no difference.
- **Showing the newest frame at once in large sketches with `--wasm`:** draws
  everything twice, which takes all of the gain.

## Tests

- `flutter analyze` finds nothing in the library, its tests and the harness.
- All 1,722 tests pass on the Dart VM (one is skipped).
- In Chrome, everything that passes in `main` still passes. 89 tests fail there in
  `main` as well. One new test joins them: like the rest of its group, it checks a
  way of drawing that CanvasKit doesn't use.
- On Impeller, the tests of trails, snapshots and blurs pass (204, 16 skipped).
- New tests cover what ends a mesh, the drawing order, the flicker, when paints
  and images are let go, and the moves of a trail between its two renderers.

## Memory, the round after

Measured on 22 December 2026 against `main` at `a0d826e`, each scene held at 60 fps
in a page of 1280 x 713 (2x display), 16 seconds after its start. MB of Chrome's GPU
process and of the page, on the Mac of the whole app.

| | GPU process | page |
| --- | --- | --- |
| Demo 7, 1,000 letters, CanvasKit | 782 → 525 | 424 → 282 |
| Demo 7, 10,000 letters, CanvasKit | 879 → 601 | 475 → 386 |
| 400 texts that change every frame, with a trail, CanvasKit | 634 → 435 | level |
| Demo 7, 1,000 letters, `--wasm` | 925 → 657 | 293 → 218 |
| Demo 7, 10,000 letters, `--wasm` | 988 → 834 | level |
| Glowing trail, `--wasm` | 895 → 599 | level |
| Demo 7, 1,000 letters, macOS | 437 → 369 | |
| Demo 7, 10,000 letters, macOS | 545 → 505 | |

What changed:

- **Letters lie closer together.** The page they share was 39 % full in Demo 7. Now it
  is packed anew when it is more than half empty: 1920 x 2048 pixels instead of
  4096 x 2048.
- **The images new letters are made in** go once all letters are on such pages.
- **The browser gives back what is no longer drawn.** Skia keeps up to 256 MB per
  WebGL context in case it is needed again. When a sketch has settled, its limit is
  lowered for a moment and restored (`Flut5SkiaCache`), so only what was unused goes.

Speed is level in the nine scenes measured on CanvasKit (0.99x to 1.04x) and per thread
with `--wasm`. Pictures differ by 2 of 255 at most, apart from what varies between two
runs of the same version.

**How much is Flutter itself?** The same measurement with a plain Flutter app:

| GPU process / page | CanvasKit | `--wasm` | macOS |
| --- | --- | --- | --- |
| Chrome with an empty page | 37 / 29 | 37 / 29 | |
| Plain Flutter, empty | 226 / 62 | 234 / 63 | 234 |
| Plain Flutter, Demo 7's 1,000 letters, no trail | 339 / 140 | | 454 |
| The same with the simplest trail | 447 / 216 | | 475 |
| Flut5, Demo 7 with 1,000 letters | 525 / 282 | 657 / 218 | 369 |
| Plain Flutter, 400 new texts per frame | 322 / 697 | 335 / 447 | 882 to 954 |

Tried and dropped: a lower limit for good (photo wall 1,588 → 34 fps). Not safe:
giving memory back while a `--wasm` trail runs outside WebGL. Its pictures are drawn
from each other, and the page hangs if one in the chain is gone.

## Next steps

- **The mesh for native apps.** Not built, because it is only proven in
  browsers. 3,000 shapes in `MULTIPLY` take 10 ms per frame on macOS, so there
  is something to gain.
- **Arcs, curves and custom shapes in WebGL trails.** They would let more
  sketches leave the old path, such as Demo 8.
- **No slow frame when a trail moves to WebGL.** Browsers can compile the
  programs in the background (`KHR_parallel_shader_compile`), and the old path
  could go on until they are ready.
- **Less GPU memory for trails with `--wasm`.** Six to eight pictures of 14 MB each are
  in flight. Flutter offers no quicker sign that one has been drawn.
- **Handing Demo 7's letters to WebGL.** With 10,000 of them on CanvasKit this is now
  half of the time (`bufferData`). Perhaps it waits for the GPU there; I haven't
  examined it.
- **WebGPU for swarms like Demo 11.** It could move the molds on the graphics card. Flutter
  doesn't offer it, so it would need a part of its own, a way back for browsers without
  it, and the demo's rules written as a shader. Not measured.
- **Demo 11,** see above.

## How to repeat this

See [README.md](../bench/README.md). In [bench/history](../bench/history), `2026-12-22_fourth-pass_before.json`
is `857b6fc` and `2026-12-22_fourth-pass_after.json` this version, both with all five rounds. On macOS three scenes have only four, because
the system pauses a window that something else covers. Web debug, CanvasKit and macOS were measured at
`afd6cd1`. The one change after it (`2e83b8b`) only concerns `--wasm`, which was
measured again.
