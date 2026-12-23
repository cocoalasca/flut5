# Third performance pass, 14 December 2026

A third pass over the library, on top of the second one (`bec6cd8`, in `main`
since 14 December). Everything is on the branch `perf/third-pass`, one change
per commit. Nothing is merged or pushed. The library grew by about 1,180
lines, the test suite from 1,518 to 1,610 tests.

Measured on an Apple M3 Pro (120 Hz display) with Flutter 3.50.3 and Chrome
158, at 1280 x 713 and a pixel ratio of 2, without a frame rate cap. Windows,
Linux and phones could not be measured here.

## Result

- **Sketches of many points, lines, circles or grid cells in changing colours
  run 1.1 to 2 times as fast in the browser.** These are the scenes this pass
  added, because the earlier ones did not cover what such sketches do: points
  coloured by index 40 → 80 fps on CanvasKit and 28 → 48 in web debug, 20,000
  points in many styles 29 → 57 and 19 → 32, a noise grid 50 → 83 and 28 → 42,
  a particle system 182 → 269 and 96 → 123, a recursive tree 94 → 111 and
  65 → 73.
- **The scenes of the earlier passes are level.** Nothing in them was left to
  share a call, and none got slower beyond the spread between rounds.
- **Demo 11 draws with far fewer calls and gains little from it.** 647 → 256
  calls with 40,000 molds and 1,133 → 549 with 80,000, for 87 → 90 and
  44 → 45 fps on CanvasKit. About 9 of its 11 ms per frame are the demo's own
  code.
- **Demo 7 is level.** Its frame is the trail, which this pass did not change.
- **With `--wasm` and on macOS little moves.** Calls cost less there, and on
  macOS all but four scenes already run at the display's 120 fps. The 20,000
  points go from 81 to 89 fps with `--wasm` and from 112 to 120 on macOS.
- **The 2x of the goal is reached for the first kind of sketch only.** For
  demos 7 and 11 this pass adds a few percent to what the earlier passes
  gave.

Frames per second, at `bec6cd8` and now:

| | Web debug | CanvasKit | `--wasm` | macOS |
| --- | --- | --- | --- | --- |
| Demo 7, 10,000 characters | 53 → 53 | 59 → 62 | 83 → 84 | 91 → 91 |
| Demo 7, 1,000 characters | 207 → 244 | 225 → 217 | 117 → 124 | 120 → 120 |
| Demo 11, 80,000 molds | 13 → 14 | 44 → 45 | 81 → 93 ¹ | 106 → 109 |
| Demo 11, 40,000 molds | 25 → 26 | 87 → 90 | 125 → 86 ¹ | 120 → 120 |
| 3,000 mixed elements | 38 → 38 | 57 → 59 | 94 → 92 | 120 → 120 |
| 3,000 mixed elements with a trail | 24 → 24 | 28 → 29 | 33 → 34 | 47 → 47 |
| 5,000 particles, all different | 28 → 28 | 44 → 44 | 85 → 84 | 120 → 120 |
| 2,000 custom shapes | 50 → 50 | 64 → 65 | 86 → 84 | 120 → 120 |
| 2,000 images | 157 → 156 | 238 → 240 | 106 → 106 | 120 → 120 |
| 600 texts | 144 → 147 | 304 → 303 | 100 → 101 | 120 → 120 |
| 2,000 shapes, never cleared | 92 → 93 | 128 → 129 | 103 → 103 | 120 → 120 |
| Demo 8, arcs with a trail | 369 → 364 | 375 → 382 | 107 → 106 | 120 → 120 |
| Scroll container, 2,000 elements | 111 → 110 | 191 → 196 | 104 → 103 | 120 → 120 |
| 900 blurred shapes | 39 → 39 | 40 → 40 | 41 → 42 | 120 → 120 |
| 1,500 pixelated shapes | 98 → 99 | 144 → 147 | 102 → 102 | 120 → 120 |
| Physics, 2,000 particles | 96 → 123 | 182 → 269 | 99 → 99 | 120 → 120 |
| Physics, 200 bodies | 152 → 151 | 286 → 284 | 100 → 102 | 120 → 120 |
| Text points and grids | 122 → 124 | 176 → 178 | 106 → 106 | 120 → 120 |
| 2,600 custom shapes in runs | 30 → 30 | 37 → 38 | 71 → 73 | 120 → 120 |
| 7,000 plain shapes | 74 → 73 | 99 → 106 | 104 → 104 | 120 → 120 |
| 800 small figures | 56 → 56 | 112 → 111 | 95 → 97 | 120 → 120 |
| Flow field, 6,000 lines | 32 → 33 | 48 → 50 | 80 → 83 | 120 → 120 |
| 20,000 points in many styles | 19 → 32 | 29 → 57 | 81 → 89 | 112 → 120 |
| 12,000 points coloured by index | 28 → 48 | 40 → 80 | 93 → 96 | 120 → 120 |
| Tree, 4,000 branches | 65 → 73 | 94 → 111 | 102 → 104 | 120 → 120 |
| Polylines, 8,000 segments | 82 → 81 | 90 → 91 | 106 → 108 | 120 → 120 |
| 600 gradient shapes | 120 → 121 | 206 → 190 ² | 104 → 106 | 120 → 120 |
| 500 changing texts | 123 → 125 | 380 → 349 ² | 94 → 96 | 120 → 120 |
| Noise grid, 9,000 cells | 28 → 42 | 50 → 83 | 89 → 90 | 120 → 120 |
| 1,500 tinted images | 110 → 110 | 172 → 165 ² | 102 → 104 | 120 → 120 |

How to read it:

- Both versions took turns in the same session: three rounds each on
  CanvasKit, two in the other modes. A cell is the median round. The files
  keep every round.
- Rounds of one version differ by 3 to 5 %, scenes with a trail by more. A
  smaller change than that is not a result. Demo 7 with 1,000 characters is
  such a scene: 207 → 244 in web debug and 225 → 217 on CanvasKit are both
  spread.
- macOS stops at the display's 120 fps.
- ¹ With `--wasm` a round runs either locked to the display or free, whatever
  the version, and the frame rate jumps between two values. Demo 11 with
  40,000 molds shows it most: the old library measured 85 and 166 fps in its
  two rounds, the new one 86 and 85. Six more rounds for each version gave
  82 → 82 fps, and 69 → 69 with 80,000 molds, with the same time per frame in
  both. So Demo 11 is level there.
- ² Three small scenes read 4 to 8 % lower on CanvasKit, about 0.14 ms a
  frame. They come last in a run of 30 scenes in one page. On their own, four
  rounds for each version, they are level: 353 → 357, 176 → 176 and 202 → 206
  fps. The library keeps nothing from one sketch to the next, so the
  difference comes from the browser's state after the scenes before them, not
  from how these scenes draw.
- Chrome updated itself from 158 to 159 at 17:57, after the closing
  measurement had ended. The table is all Chrome 158. The extra rounds of ¹
  and ² ran on Chrome 159, both versions alike.

The cap stays at 60 fps, and `frameRate()` changes it at any time.
`frameRateCap = null` turns it off.

## What changed

Measured when the change was made, on CanvasKit, so the numbers can differ a
little from the closing measurement above.

| Change | Measured on | Before | After |
| --- | --- | --- | --- |
| Points and lines of many colours and weights keep a batch open for each | 20,000 points in 96 styles | 31 fps, 12,272 canvas calls | 59 fps, 2,232 calls |
| Lines are compared by how far apart they really are, not by their bounding boxes | recursive tree, 4,095 branches in 12 styles | 95 fps, 2,116 calls | 108 fps, 1,384 calls |
| A long cycle of colours batches too (hue by index) | 12,000 points in 360 hues in turn | 40 fps, 12,001 calls | 77 fps, 2,217 calls |
| Plain circles that change colour or size from one to the next share calls, as points do (browser) | physics, 2,000 particles in four colours | 192 fps, 2,001 calls | 287 fps, 430 calls |
| Round points are measured by their radius, not by a square around them | the same particles; the 12,000 points | 430 calls; 77 fps | 295 calls; 82 fps |
| Plain rects that change colour from one to the next share calls, as lines do (browser) | noise grid, 9,000 cells | 52 fps, 8,718 calls | 86 fps, 186 calls |
| Every opacity of a colour keeps its paint, so a fading colour finds its open batch again | Demo 11, 40,000 molds; 80,000 molds | 95 fps, 647 calls; 47 fps, 1,133 calls | 102 fps, 256 calls; 52 fps, 549 calls |
| Batching rests longer the longer no shape goes back into a batch | queueing a frame of 800 rects and 600 circles, each a colour of its own (VM) | 23 % over not trying | 6 % |
| The merger of grid walls finds a line by its coordinate | merging the 120,000 edges of a 200 x 150 grid half a pixel off: VM; wasm | 14 ms; 11.7 ms | 0.9 ms; 1.1 ms |
| A closest hit in a ray scene no longer walks the parts the ray misses | 2,000 short walls: one ray; a fan of 360; `visibilityPolygon` | 6.0 µs; 2.2 ms; 73 ms | 0.57 µs; 0.2 ms; 8 ms |
| `rgb(...)` and `rgba(...)` strings are read without making strings | `color('rgb(10, 20, 30)')`, one call | 250 ns | 58 ns |
| Noise reads its gradient table once per octave | `noise(x, y)`; `noise(x, y, z)`, one call | 140 ns; 182 ns | 128 ns; 164 ns |

Why the batching changes matter: every canvas call in the browser crosses from
Dart into the renderer, and that crossing costs more than the drawing itself
for small things. The library already let a point or a line go back into the
latest batch of its colour when it touches nothing drawn since, which keeps the
picture's order. Three rules cut that short for common sketches:

- Only 64 batches stayed open. A sketch with more styles than that closed all
  of them over and over.
- Batching gave up after 64 new colours in a row. A wheel of 360 hues never
  got to its second round.
- Two slanted lines next to each other counted as touching because their
  bounding boxes overlap.

Circles were left out altogether: each change of colour or size ended the run,
so particle systems drew one call per circle. On Skia (the browser's renderer) a
filled circle and a round point of the same size give the same pixels, bit for
bit, on CanvasKit and with `--wasm` (160 cases compared: five pixel ratios,
whole and fractional sizes, opaque and see-through, upright, turned, stretched
and skewed). So circles now take part in the point batches there. Native apps
keep their own, different rule, because Impeller draws a round point
differently from a circle.

Grids of coloured cells (a noise map, pixel art, a game of life) had the same
problem: every change of colour ended a run, so each cell was a call of its
own. You approved this change on 14 December. A rect that is not turned is a
thick line with flat ends, so in the browser such rects now take part in the
line batches. The cells of a grid touch, though, and the usual distance
between shapes of different batches (three pixels) would keep nearly all of
them apart. So a rect is measured by the screen pixels it touches: two rects
with no pixel in common look the same in either order. That holds only where
the frame is shown on whole screen pixels and nowhere else. On a canvas that
is scaled or turned, and in a frame that goes into a trail stored coarser than
the screen, rects keep the usual distance, so no seam blends differently
there.

One finding decided a detail. Chrome draws a thick line that is alone in its
canvas call by another route than several lines in one call. Alone, it is up
to 60 of 255 off the same rect at the corners and edges. Together they match
the rect exactly at every size (checked up to 1,900 px long, on CanvasKit and
with `--wasm`). So a rect that ends up alone in its batch is still drawn as
the plain rect it always was.

The last batching change is a repair, and it reaches the most sketches. The
library keeps one paint per plain colour in a fixed table, so that a colour
that comes round again gets the very same paint and the queue finds the batch
that is open for it. The table picked a colour's place from bits of the packed
colour that its opacity never reaches. So all opacities of one colour looked
for room in the same four places, a fifth one pushed the first out, and from
then on every change of opacity made a new paint that no batch knew. Fills
had this since 9 November, lines and points since 23 November.

Demo 11 fades its points through 31 opacities of white. In one frame they
arrived as 754 different paints. The closing measurement of this pass showed
it: Demo 11 had become 6 % slower on CanvasKit, because the first batching
change above keeps a batch open per paint, and there were hundreds of paints
for 31 colours. With the place taken from bits that every part of the colour
reaches, the 31 opacities are 31 paints, and Demo 11 queues about 290 draws a
frame instead of 700 (40,000 molds; 570 instead of 1,100 with 80,000). Any
sketch that fades a colour through more than four opacities gains the same
way.

Looking into Demo 11 turned up two more things.

The sharing rules above cost something where nothing can share a call: a
sketch that gives every shape a colour of its own and draws them on top of
each other. There the queue tried for a stretch, rested, and tried again, one
paint change in 17. A try costs several times what queueing the shape does, so
such a frame took 23 % longer to queue, and the scene with a transparent
background (800 rects and 600 circles like that) had become 4 % slower in this
pass. The rest now doubles each time a stretch of tries brings nothing, up to
eight times as long, and starts short again as soon as shapes share calls. A
sketch that changes from the one kind to the other waits 131,072 paint changes
at most for its first shared call, a second or two of frames.

A stroked grid is drawn as the long lines its cells' walls form. The table
that collects them looked a line up by the hash a number gives of itself,
which ends in zeros for anything that is not a whole number. On a grid half
a pixel off (a common way to get crisp one-pixel lines) every line started at
the same place in the table and walked past all the others: 14 ms for a
200 x 150 grid instead of 0.85 ms. It is 0.9 ms now wherever the grid sits.
This is paid when the grid changes, so every frame for one that moves.

Ray scenes, noise and colour strings return what they did before, to the last
bit: 236,303 rays against the old search with 0 different hits, 1.2 million
noise values on the VM and in JavaScript, and 40,000 generated colour strings
plus every channel value and every alpha of up to three decimals.

## Reviewed, nothing to change

You asked for these parts in particular. I measured each on the current code.

- **Physics engine:** a step of 2,000 colliding particles takes about 1.0 ms,
  one of 200 bodies 1.2 ms. What cost time was drawing 2,000 circles one call
  each, see above.
- **Text to points, grids and contours:** points of a sentence (555 points)
  33 µs, by character 32 µs, contours 28 µs, paths 10 µs; a grid of "HELLO" at
  200 px with cells of 4 px takes 330 µs once and 0.4 µs from then on. A new
  text size every frame costs 180 µs.
- **Vectors:** 5 to 40 ns per operation.
- **Colours:** hex strings 40 ns, numbers less; `rgb()` strings were the slow
  ones (fixed). The percent form (`rgb(10%, 20%, 30%)`) still takes 308 ns; it
  is rare.
- **Noise and random:** the same numbers on the VM, in JavaScript and in wasm.
- **Quadtree:** rebuilding 10,000 points takes 1.75 ms, a query about 1.1 µs.
- **Text drawing and the glyph cache, trails, images and pixels, containers
  with scroll and clip, events and the frame loop:** nothing new found. The
  glyph cache still shares its pictures across line heights and letter
  spacings. For images this held for a few different ones only, see
  "Added on 15 December".
- **A ray scene whose walls cross the whole canvas** stays at about 1 µs per
  ray: every box covers everything there, so there is nothing to skip.

## Your demos

All twelve demos were built against the final library (CanvasKit) and replayed
with the same scripted input as before the pass. All 108 stored frames, nine
per demo, are identical to those of `bec6cd8`: 0 pixels differ.

## Decided on the way

- **Grids of coloured cells in one call per colour:** approved by you on
  14 December and built, see above. It is the careful form of the proposal:
  where the first draft would have let seams between cells blend differently
  at scales such as 1.25, this one keeps the usual distance wherever the cells
  do not sit on whole screen pixels.
- **One mesh for a run of rects:** left out. A mesh is a list of triangles the
  GPU fills in one go, which is 6 times faster to record. But a mesh has no
  smoothed edges of its own. They would have to be built in for one screen
  resolution, and a stored trail, a scaled canvas or a zoom would show them
  coarser. Not worth it for pictures that have to stay exact.

The open points of the last report stand as they were (trails on the GPU in the
browser, native blur width, `arc()` beyond a full turn, an opaque
`background()` beyond its canvas, native trails on 4K).

## Is the picture still the same?

Yes, apart from the stray pixels listed here. None of them can be seen.

- **CanvasKit:** 271 frames of all scenes compared with `bec6cd8`: 267 are
  identical. Four frames differ in one to four pixels: the flow field (1 pixel
  by 17 of 255), the 20,000 points (1 pixel by 3 of 255) and two frames of the
  shapes on a canvas that is never cleared (4 pixels each, by 1 of 255). Every
  pair of shapes that share a pixel is still drawn in the sketch's order; the
  tests check that pair by pair. The stray pixel comes from Chrome's renderer,
  which smooths the edges of dots and round-capped lines a little differently
  depending on what shares a call. Web debug draws with the same renderer.
- **`--wasm`:** this renderer does not repeat itself to the pixel. The
  unchanged library compared with its own stored frames differs in 21 of 271
  frames: a few pixels by 1 of 255 in text and trail scenes, and 1 to 8 pixels
  by up to 51 of 255 in the random shape sketches. Which frames differ changes
  from run to run. So the scenes in question ran again, at least twice more
  for each version. Two frames differ every time in the final library and
  never in the old one: the flow field (1 pixel by 17 of 255) and the 20,000
  points (3 pixels by 6 of 255), the same two scenes as on CanvasKit.
- **macOS:** 270 of 271 frames are identical. One pixel of the tree differs by
  half a shade.
- **Chrome 159:** Chrome updated itself after the closing measurement, so the
  CanvasKit comparison ran once more on the new one, both versions afresh:
  the same 267 of 271 frames are identical and the same four differ by the
  same amounts. The browser tests pass there as well.
- **Your demos:** 108 frames, 0 pixels differ, see above.
- **Tests:** 1,610 pass on the VM, 1,594 on Impeller, 240 in Chrome and 236
  with `--wasm` (the browser list of 16 files), on Chrome 158 and on 159.
  None fail.

## Bugs found and fixed on the way

- **Ray scene:** a ray that passes the very end of a wall longer than about
  100 px, closer than a billionth of the wall's length, could miss it when
  another wall lay behind. The boxes that sort the walls were a fixed hair
  wider than the walls, and the tolerance at a wall's end grows with its
  length. Their margin grows with the wall now. A test holds a 3,000 px wall to
  it.
- **A crash in this pass's own code:** the index that tells which lines touch
  lost its place when plain boxes and lines were filed in turn. Nothing did
  that before the grid change. Its tests found it, and it is fixed in the same
  commit.
- **Paints of a fading colour:** see above. Not a wrong picture, but a rule
  of the library ("the same colour gets the same paint") that did not hold for
  more than four opacities of one colour.
- **Tests in the browser:** seven tests failed in Chrome's test runner, before
  this pass as well, for reasons outside of what they test (two pin the native
  rule for circles, one needs a shader that a browser test is not served, four
  need a running sketch, which never starts in a widget test under wasm). They
  are skipped there with the reason written next to each. Real wasm apps are
  not affected: the harness runs and compares them.

## Tried and left out

- **"Clip to the rect and fill" for grids of coloured rects:** faster to
  record, slower to draw. The scenes came out level.
- **Room for 256 open batches for every sketch:** the recursive tree got
  slower. The room now grows with the number of styles in use.
- **Giving up on batching after 1,024 misses in a row:** the flow field got
  13 % slower. A share of hits decides now.
- **Handing every single circle to the point batches:** mixed scenes got up to
  8 % slower. Only circles that follow circles go there.

## Added on 15 December: many different images

The scenes of this pass draw thousands of images, but from 4 files. Three new
scenes draw from many: a map of 2,560 touching tiles from 80 images, 2,000
moving sprites from 100 images, and a wall of 120 large pictures, each drawn
once. Measured on Chrome 159, three rounds per version in turn, frames per
second before (`d89c1c7`) and after:

| | Web debug | CanvasKit | `--wasm` | macOS |
| --- | --- | --- | --- | --- |
| Tile map, 80 images | 20 → 194 | 22 → 459 | 30 → 100 | 120 → 120 |
| 2,000 sprites, 100 images | 90 → 148 | 129 → 287 | 108 → 103 ¹ | 120 → 120 |
| 120 large pictures | 429 → 436 | 1,012 → 972 ² | 107 → 107 | 120 → 120 |

- ¹ The display sets the pace here. The work per frame fell from 7.4 to
  4.0 ms, and the longest gap between two frames is the same.
- ² Spread between rounds: 927 to 1,024 before, 740 to 984 after, for the same
  calls and the same build and raster times.

**What was slow:**

- Only 32 images could have a batch open, and batching rested after 33 misses
  in a row. So a sketch that takes more images than that in turn drew every
  one in a call of its own.
- Images had to keep 1.5 px apart to share a call. The tiles of a map touch.
- Chrome's renderer (Skia) chains images that are drawn one by one when they
  lie on whole pixels and are not scaled down, and walks the chain for each
  one that follows (`TextureOp::onCombineIfPossible`, 92 % of the profile). The
  cost grows with the square of their number: 320 tiles took 1.1 ms to render,
  640 took 3.1, 1,280 took 9.2 and 2,560 took 42.

**What changed:**

- Room for four batches per image in use, at least 32, and the same tally of
  joins that points and lines have decides when to rest. The sprites go from
  2,001 to 593 calls.
- Upright images are measured by the screen pixels they touch, by the rule the
  cells of a grid have. The map goes from 2,561 to 66 calls. Where tiles do
  not meet on whole pixels, the ones that share a pixel keep their order; such
  a map goes from 66 to 129 fps on CanvasKit.

**What it costs:** about 0.1 ms per frame for 2,000 images from 4 files.
Images that can share nothing (2,000 different ones, or all on top of each
other) are level.

**Is the picture the same?** The order is. With every image drawn singly in
both versions, so that only the order could differ, 87 frames on CanvasKit
match to 2 of 255. As the library draws them, 262 of 280 frames are identical.
The others differ in the edges of images that now share a call: an image alone
in its call gets a soft edge where it ends between two pixels, one in a batch a
crisp one. It has always been so, and which image gets which edge shifts with
what shares a call. The lines are one pixel wide and don't show in crops
enlarged six times. Such edges aren't new in motion either, but a slowly
moving image with opaque edges is where they would show first. On macOS 68 of
74 frames are identical, and only one of the others differs by more than 1.5 of
255.

**Tests:** `test/many_images_batching_test.dart` checks which images share a
call and, pair by pair, that all others keep their order. 1,621 tests pass on
the VM and 1,605 on Impeller.

**Left as it is:** an image and a shape or a text drawn in turn still end each
other's batches.

## Next steps

One idea of the last report is still open. It is not built and needs your
approval: keeping trails on the GPU in the browser
(`createImageFromTextureSource`). Estimate: Demo 7 at about 90 to 110 fps on
CanvasKit, at full resolution. Price: it leans on a browser canvas next to
Flutter's.

Demo 11 spends most of its frame in its own code (about 9 of 11 ms with
40,000 molds). The faster `regionAt` of the last report is the way to speed
it up further.

With `--wasm` one build does not repeat its own pictures to the pixel, see
"Is the picture still the same?". It was so before this pass. Whether the
renderer does that by itself or something in the library depends on timing
there is open, and worth a look, because it makes exact comparisons with
`--wasm` slow.

A next round should again start from new scenes of what sketches do. This
pass found its gains there, and the flaw in the paint tables only because a
scene of the first pass got slower.

## How to repeat this

```sh
node bench/run.mjs --mode=web_profile_canvaskit --repeat=3 --out=bench/after.json
```

Modes: `web_debug`, `web_profile_canvaskit`, `web_profile_skwasm`,
`macos_profile`. `--action=reference` and `--action=diff` store and compare
frames. `--pixel-ratio=<n>` runs the browser at another pixel ratio.
The results of this pass and the earlier ones are in `bench/history/`. This one
is `2026-12-14_third-pass_before.json` (`bec6cd8`) and
`2026-12-14_third-pass_after.json` (this version). The next pass is described in
`bench/REPORT.md`.
