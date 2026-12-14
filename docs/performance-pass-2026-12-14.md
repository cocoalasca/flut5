# Performance pass, 11 to 14 December 2026

The second pass over the library, on top of the one that ended with `e2f2c5c`.
Everything is on the branch `perf/web-throughput`, one change per commit.
Nothing is merged or pushed. The library grew by about 4,700 lines, the test
suite from 1,042 to 1,518 tests.

Measured on an Apple M3 Pro (120 Hz display) with Flutter 3.50.3 and Chrome
158, at 1280 x 713 and a pixel ratio of 2, without a frame rate cap. Windows,
Linux and phones could not be measured here.

## Result

- **Demo 7** with 10,000 characters: web debug 37 → 53 fps, CanvasKit 58 → 62
  with evener frames (95 % within 16 ms instead of 27), `--wasm` from a crash to
  74, macOS 45 → 90.
- **Demo 11** runs as before. About 70 % of its time is its own code, see "Your
  demos".
- **At least twice as fast in the browser:** plain shapes, mixed elements with a
  trail and physics bodies, and on CanvasKit sketches that never clear their
  canvas.
- **`--wasm` no longer crashes.** Five of the 21 scenes did.
- **Nothing is slower** at the same trail resolution, but for one corner case in
  web debug, see "My own mistakes".

So twice the frame rate is reached for demo 7 on macOS, but not in the browser,
and not for demo 11. Counted from before *both* runs, demo 7 is ten times as
fast in the browser.

Frames per second, at `e2f2c5c` and now:

| | Web debug | CanvasKit | `--wasm` | macOS |
| --- | --- | --- | --- | --- |
| Demo 7, 10,000 characters | 37 → 53 | 58 → 62 | crash → 74 | 45 → 90 |
| Demo 7, 1,000 characters | 218 → 243 | 257 → 219 | 101 → 135 | 119 → 120 |
| Demo 11, 80,000 molds | 14 → 13 | 47 → 46 | 68 → 76 | 102 → 104 |
| Demo 11, 40,000 molds | 25 → 25 | 92 → 92 | 80 → 114 | 120 → 120 |
| 3,000 mixed elements | 36 → 39 | 42 → 59 | crash → 89 | 41 → 120 |
| 3,000 mixed elements with a trail | 9 → 24 | 9 → 29 | crash → 34 | 27 → 48 |
| 5,000 particles, all different | 27 → 28 | 42 → 46 | 78 → 86 | 120 → 120 |
| 2,000 custom shapes | 50 → 50 | 64 → 66 | 87 → 85 | 120 → 120 |
| 2,000 images | 157 → 157 | 241 → 242 | 101 → 101 | 120 → 120 |
| 600 texts | 130 → 145 | 260 → 309 | 95 → 95 | 120 → 120 |
| 2,000 shapes, never cleared | 64 → 91 | 65 → 127 | 99 → 100 | 120 → 120 |
| Demo 8, arcs with a trail | 365 → 363 | 359 → 376 | 101 → 102 | 120 → 120 |
| Scroll container, 2,000 elements | 103 → 112 | 183 → 196 | 99 → 98 | 120 → 120 |
| 900 blurred shapes | 37 → 40 | 36 → 40 | crash → 40 | 120 → 120 |
| 1,500 pixelated shapes | 94 → 99 | 126 → 149 | 100 → 98 | 120 → 120 |
| Physics, 2,000 particles | 88 → 95 | 167 → 190 | 94 → 93 | 120 → 120 |
| Physics, 200 bodies | 71 → 153 | 127 → 287 | 98 → 95 | 120 → 120 |
| Text points and grids | 123 → 120 | 179 → 179 | 99 → 100 | 120 → 120 |
| 2,600 custom shapes in runs | 23 → 30 | 27 → 38 | 46 → 69 | 120 → 120 |
| 7,000 plain shapes | 22 → 73 | 25 → 107 | 32 → 99 | 120 → 120 |
| 800 small figures | 50 → 56 | 78 → 112 | 155 → 91 | 120 → 120 |

How to read it:

- Each number is the median of three rounds (web debug, CanvasKit) or two, with
  the two versions taking turns.
- Demo 11 with 80,000 molds and, in web debug, the text points came out 2 %
  lower. Measured again in five to seven rounds they are even (within 0.6 %).
- On macOS 120 is the display's limit.
- With `--wasm` the invisible test browser holds light scenes at about 100. That
  is also why the 800 small figures seem to drop: in a normal Chrome window both
  versions reach the display's 120, and the work per frame fell from 6.0 to 4.2
  ms.
- Demo 7 with 1,000 characters has fewer frames on CanvasKit because its trail
  is finer: 0.75 instead of 0.5 of the screen's resolution. At the 60 fps cap,
  with 4 ms of other work per frame, it went from 37 to 59 fps.
- No trail got coarser. In web debug the one of demo 7 with 10,000 characters is
  stored at 0.5 instead of 0.375.

Frames per second before both runs, after the first and after this one:

| | Web debug | CanvasKit | macOS |
| --- | --- | --- | --- |
| Demo 7, 10,000 characters | 5 → 37 → 53 | 6 → 58 → 62 | 12 → 45 → 90 |
| Demo 7, 1,000 characters | 43 → 218 → 243 | 50 → 257 → 219 | 118 → 119 → 120 |
| Demo 8, arcs with a trail | 106 → 365 → 363 | 79 → 359 → 376 | 120 → 120 → 120 |
| 3,000 mixed elements with a trail | 14 → 9 → 24 | 17 → 9 → 29 | 27 → 27 → 48 |
| 600 texts | 78 → 130 → 145 | 184 → 260 → 309 | 120 → 120 → 120 |

The cap stays at 60 fps, and `frameRate()` changes it at any time.
`frameRateCap = null` turns it off.

## Your demos

I ran all twelve on copies and changed none of yours.

- **Demos 9 and 10 do not compile** since 25 November, when `color()` became
  part of the library: they have a field of that name. Rename it in
  `Demo 9/demo_9/lib/text_particle.dart:42` and
  `Demo 10/demo_10/lib/sketches/char_dot.dart:26`.
- **Demo 11** spends about 70 % of its time in its own code, so the library can
  hardly speed it up. This version of `regionAt`
  (`Demo 11/demo_11_slime/lib/sketches/grid.dart:49`) returns the same regions
  and takes it from 48 to 60 fps on CanvasKit (80,000 molds) and from 24 to 32
  fps in web debug (40,000):

  ```dart
  int regionAt(double x, double y) {
    final col = (_wrap(x, width) / cellSize).floor();
    final row = (_wrap(y, height) / cellSize).floor();
    return (row < rows ? row : rows - 1) * cols + (col < cols ? col : cols - 1);
  }

  double _wrap(double value, double size) =>
      value >= 0 && value < size ? value : value % size;
  ```

- **Demo 6** flashes when its background changes between opaque and translucent.
  It did so before both runs.

## For you to decide

1. **Native blurs are about 12 % narrower** than in the browser, for text,
   outlines, lines and `beginBlur()` groups. That is Flutter's engine. Asking it
   for 12 % more would make both look alike, but it is a visible change.
2. **`arc()` beyond a full turn:** plain arcs start over, as in p5.js, while
   translucent and blurred ones draw a full circle. I can make them agree.
3. **An opaque `background()` isn't limited to its canvas.** It covers
   everything painted before it, up to the whole window. With two sketches side
   by side only the second one shows, and a margin around a sketch takes its
   colour. It has always been so. I can limit it to the canvas, but a page that
   relies on it would look different.
4. **Native trails on a 4K screen.** `frameSnapshotMaxResolution` (3,600 pixels)
   and `frameSnapshotMaxPixels` (8 million) store a full-screen trail there at
   94 %, and keep it from the fast path: demo 7 with 10,000 characters runs at
   51 fps at that size and at 91 without the limit. Limits that fit 4K would take
   33 instead of 29 MB per stored picture. A sketch can set both to `null`
   already.

## Is the picture still the same?

I compared 238 frames, from 19 scenes and 15 random sketches, pixel by pixel with
the library from before both runs (largest difference, out of 255):

| | CanvasKit | macOS |
| --- | --- | --- |
| Identical | demo 8, demo 11, particles, custom shapes, images, text, canvas never cleared, scroll container, physics particles | the same scenes (8 pixels are off by less than 1), pixelate, physics bodies, text points and grids, custom shapes in runs |
| Not visible | pixelate (1), demo 7 (3), blur (5) | demo 7 (2) |
| Edge pixels | mixed elements with and without a trail, physics bodies, text points and grids, custom shapes in runs | mixed elements with and without a trail |
| Fixed bugs, and edges | random sketches | blur, random sketches |

With `--wasm` the pictures now match those of CanvasKit. The original drew demo 7
with 1,000 characters and one of the random text sketches wrong there.

Of your twelve demos, eleven are identical in every frame I compared on
CanvasKit, and demo 7 differs by 2 at most. In web debug, with `--wasm` and on
macOS all twelve run without errors.

The test suite passes: 1,518 tests on the VM and 1,502 on Impeller, the engine of
native apps, where it had not run as a whole before. The tests for what only the
browser does pass in Chrome and with `--wasm`.

What differs on purpose:

- **Edges of plain shapes in the browser.** Each shape is now smoothed as if it
  were alone. Edge pixels have other values, but I could not see it, not even
  in crops enlarged 8 times.
- **Trails in native apps** are stored at the full resolution of the screen,
  also in heavy sketches and in debug mode (95 % and 80 % before). The exception
  are sketches whose blend modes mix with the page behind the canvas.
- **Fixed bugs**, next section.

## Bugs found and fixed on the way

Sketches that used one of these look different now, because they were wrong
before.

Native apps:

- Blurs and glows of single polygons, ellipses, arcs, upright rects and uneven
  cards gave off up to 5.6 times their light. The cause is a shortcut in
  Flutter's own engine.
- Blurred text, outlines, images and `beginBlur()` groups became streaks while
  they turned.
- The tips of sharp corners were cut off or went under other shapes.
- A circle in `REPLACE` emptied the corners around it.
- Dots of one colour that overlap did not blend with each other in `MULTIPLY`,
  `DARKEST` and similar modes. Images did not either, on any platform.

Browser:

- Letters that begin left of the canvas were missing (since 23 November).
- `--wasm`: 6 of the 21 scenes crashed before both runs and 5 at the start of
  this one, demo 7 among them. None does now.
- CanvasKit ran out of memory within 20 seconds when every frame brought new
  glyphs, such as words that keep changing their size. Now memory stays level,
  over 30,000 frames and more. A native app takes about 1.2 instead of 3 to
  6.5 GB for the same sketch.
- Invalid hex colours like `'#gggggg'` were drawn in white.
- `blur()` on a canvas stretched one way spread evenly.

Everywhere:

- What `blur()` blurs ignored the blend mode.
- What `setup()` draws was stored at half the screen's resolution on CanvasKit,
  and at 95 % elsewhere.
- Outlined text over several lines: the outline of one line lay under the
  letters of the line above it.
- Physics: pinned particles drifted when others rubbed on them, and
  `onCollision` now and then missed a collision.
- The console's advice to use `--wasm` came for sketches that were fast enough.

## What each change gave

Measured when the change was made, so the numbers can differ a little from the
closing measurement above.

| Change | Measured on | Before | After |
| --- | --- | --- | --- |
| One font object and one glyph blitter for all text, cheaper `text()` calls | demo 7, 10,000 characters, web debug | 35 fps | 52 fps |
| All new glyphs of a frame in one image | 200 shadowed words changing size, CanvasKit, longest frame | 261 ms | 27 ms |
| Trails: the number of frames per stored picture is measured, not guessed | 600 elements with a trail at the 60 fps cap, CanvasKit | 32 fps | 56 fps |
| Trails: frames share a stored picture without a fade as well | 2,000 shapes, canvas never cleared, CanvasKit | 65 fps | 127 fps |
| Trails: native apps draw each frame once instead of twice | demo 7, 10,000 characters, macOS | 45 fps | 85 fps |
| Trails: `--wasm` no longer piles up old frames | demo 7, 10,000 characters | crash | 87 fps |
| A capped sketch is rendered once per `draw()`, not once per display frame | any sketch at 60 fps on a 120 Hz display | twice | once |
| Plain shapes of one colour one by one in the browser | 7,000 plain shapes, CanvasKit | 24 fps | 103 fps |
| Runs of squares as square points in the browser | 5,000 squares in rows of 8, CanvasKit | 4.5 ms | 3.8 ms |
| Custom polygons written straight into the batch | 2,000 petals, web debug | 48 fps | 70 fps |
| Custom polygons rejoin the batch of their colour (native) | 2,000 petals in 8 colours, macOS, draw calls | 2,001 | 81 |
| Turned ellipses, cards and arcs written straight into the batch | 300 flowers of 12 pies, CanvasKit | 10.0 ms | 3.9 ms |
| `MULTIPLY` and `SCREEN` without reading back the canvas | 3,000 mixed elements, `--wasm` | 37 fps | 79 fps |
| Small blurred or glowing shapes drawn as blurred rects | 300 glowing lines, CanvasKit | 36.4 ms | 3.6 ms |
| Blur and pixelate groups no larger than their contents | 20 blur groups, CanvasKit | 13.2 ms | 2.2 ms |
| Physics contacts solved on plain numbers | 200 bodies, web debug, one step | 5.9 ms | 3.4 ms |
| Text grids and text points without an object per point | `textToPoints`, 25 letters, CanvasKit | 0.45 ms | 0.17 ms |
| Vectors: `rotate2D` with many angles, `crossProduct` | one call, CanvasKit | 37 / 40 ns | 19 / 20 ns |

The glyph cache still shares its pictures across line heights and letter
spacings, as you asked. A test guards it.

## Review of the previous run

You asked whether its GPU work is sound. It is, with corrections:

- **Shaders:** that run changed none. The pixelate and palette shaders are
  right. Palette colours outside of sRGB are clipped.
- **Kept as they are:** container scopes, shared colours, lazy paints, pooled
  paths, the `--wasm` fix for reused paths.
- **`gpuBatchDraw`**, its mesh batcher, was already removed in `e2f2c5c`. I did
  not bring it back.
- **Corrected:**
  - points that turned black after a gradient stroke
  - a trail planner that guessed a cost 90 times too low, so that capped
    sketches became slower than before that run
  - a `rotate2D` cache that cost more than it saved in the browser
  - natively, edges of pixelated or squeezed text that faded a moment after it
    appeared, and blurred turned text that jumped by up to half a pixel
- Its claim of "0 changed pixels" did not hold everywhere, and its `--wasm`
  numbers counted frames that were never drawn.

The areas you added:

- **Blur and pixelate:** correct in the browser, wrong natively (fixed, see
  above), and both faster for several groups. Large pixelate blocks can swallow
  thin parts of letters; you decided to leave that.
- **Vectors:** every calculation agrees with `Vector3` of the `vector_math`
  package.
- **Physics:** faster with bit-identical motion. One limit is left: boxes creep
  about a pixel per second on a slope of 7 degrees.
- **Text to points and text grids:** 1.6 to 8 times faster, with the same points
  to the last bit and the same grids (but for 60 of 15,912, all with a negative
  text size).

## My own mistakes, found and fixed

- Drawing plain shapes one by one made *small figures* of a few shapes slower in
  the browser (80 to 73 fps). No scene showed it until the last day. They share
  a path again, and `small_figures_800` now watches it.
- The same change made the scene with text points and grids 3 to 5 % slower,
  because short rows of small squares went out as thick lines. They go out as
  square points now, and the scene is as fast as at the start again.
- In the browser, trails were stored coarser than at the start: I had the
  library judge the first seven frames, while everything is still warming up. It
  now gives a sketch 36 stored pictures for that.
- A browser sketch with a trail and much work of its own was slower than at the
  start at the 60 fps cap (51 fps with 8 ms of other work), because every frame
  was stored. Late sketches now store fewer, and it is back at 60.
- Finer trails take longer to store, so a sketch that never clears its canvas
  fell from 60 to 52 fps in web debug at the cap. Its frames now share stored
  pictures too: 60 fps with the finer trail, and without a cap far faster than
  at the start.
- For a while plain arcs of more than a full turn were full circles in the
  browser, and text after gradient text was white. Both were caught by comparing
  random sketches with the original.

One corner is still slower than at the start, in web debug only: 5,000 large
opaque polygons of one colour, 25 to 32 ms per frame. At that number they cover
the canvas three times over. With 3,000 it is even, and CanvasKit is faster.

## Tried and left out

- Pacing by Flutter's frame timings, handing text over word by word, and sharing
  arrays between vectors: no gain.
- A cache object for `rotate2D`: slower in JavaScript.
- Pixelate groups as small as their contents, without keeping their size steady:
  CanvasKit sets up its surface again for each new size.
- `SCREEN` in two steps for images in native apps: left a grey line at edges.
- Hints such as `isComplex` and `willChange`: no measurable effect.
- Blurred dots as single circles in native apps: further from how they look today.

## Next steps, with what they might bring

None of these is built. Each needs your approval.

| Idea | Estimate | Price |
| --- | --- | --- |
| Keep trails on the GPU in the browser (`createImageFromTextureSource`) | demo 7 at about 90 to 110 fps on CanvasKit, at full resolution | leans on a browser canvas next to Flutter's |
| Trails at full resolution in strips on CanvasKit | sharper, not faster: 429 elements at 48 to 56 fps | more memory |
| Reuse the path of a batch whose shapes don't change | about 2.5 times for such batches | has to notice every change |
| One mesh for shapes of any colour, as `gpuBatchDraw` did | CanvasKit 57 to 129 fps for 5,000 varied shapes, `--wasm` 96 to 87 | edges are smoothed differently; you removed it |

`DARKEST`, `LIGHTEST`, `DIFFERENCE`, `OVERLAY` and similar modes stay at 0.04 ms
per shape in the browser. Unlike `MULTIPLY` they have no exact equal that a
graphics card can blend by itself.

## How to repeat this

```sh
node bench/run.mjs --mode=web_profile_canvaskit --repeat=3 --out=bench/after.json
```

Modes: `web_debug`, `web_profile_canvaskit`, `web_profile_skwasm`,
`macos_profile`. `--action=reference` and `--action=diff` store and compare
frames. The results of this pass are in `bench/history/`:
`2026-12-14_second-pass_before.json` is `e2f2c5c`,
`2026-12-14_second-pass_after.json` this version, and
`2026-12-13_before-both-passes.json` the one before both runs. (They were
`bench/baseline.json` and `bench/after.json` until the third pass, which those
two names now belong to.)
