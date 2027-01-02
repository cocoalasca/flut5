# Sixth performance pass, 2 January 2027

On top of `a954f52` in `main` (neon, metaballs, dithering and the faster blurs). Everything
is on the branch `perf/sixth-pass`, one change per commit.

Measured on an Apple M3 Pro with Flutter 3.50.4 and Chrome 159, at 1280 x 713 and a pixel ratio
of 2, without a frame rate cap, on mains power, one test at a time. Windows, Linux, phones
and other browsers could not be measured here.

## Result

The goal was three times the fps, or 1.5 times if that takes too long, without a change
that anyone can see. **It is met for many kinds of sketches and missed for others.** Of all
scenes, compared with the version from before this pass:

| | 3x or more | 2 to 3x | 1.2 to 2x | level | slower |
| --- | --- | --- | --- | --- | --- |
| Web debug, 104 scenes | 9 | 5 | 16 | 72 | 2 |
| CanvasKit, 105 scenes | 13 | 5 | 11 | 73 | 3 |

"Level" is from 5 % slower to 1.2x. The slower ones were measured again, see "Where it is
slower". **Many of the scenes with large gains are new.** They were made for this pass to
look for sketches that still took the slow way, so the table doesn't say how many of all
sketches gain.

The two main sketches:

- **Demo 7** with 10,000 letters makes 131 → 241 fps (**1.8x**) on CanvasKit, with 16,000
  letters 92 → 192 (**2.1x**). At a pixel ratio of 3, a window as wide as a 4K screen, a
  frame takes 42 → 9 ms there and 37 → 11 ms in web debug. In web debug at a pixel ratio of
  2, and with 1,000 letters, it is **level**.
- **Demo 11** is **level** everywhere. Two thirds of its time in web debug are the demo's
  own code and 12 % are the library, so 1.14x is the most the library could give.

| | Web debug | CanvasKit |
| --- | --- | --- |
| Terrain of 5,000 outlined triangles in strips | 10 → 104 (**10.4x**) | 10 → 270 (**26x**) |
| 300 words that grow and shrink | 9 → 74 (**8.5x**) | 9 → 84 (**8.9x**) |
| 400 glows that grow and shrink | 42 → 268 (**6.4x**) | 43 → 675 (**16x**) |
| 1,500 stretched balls | 75 → 437 (**5.8x**) | 152 → 1,323 (**8.7x**) |
| Trail with a list that is cut off | 76 → 421 (**5.6x**) | 83 → 452 (**5.4x**) |
| Trail with a round clip | 75 → 401 (**5.4x**) | 84 → 435 (**5.2x**) |
| 300 words in `SCREEN` and `ADD` | 118 → 610 (**5.2x**) | 167 → 1,399 (**8.4x**) |
| 1,500 turned frames of a sprite sheet | 70 → 309 (**4.4x**) | 104 → 839 (**8.1x**) |
| 400 labels measured with `textWidth()` | 48 → 123 (2.6x) | 74 → 265 (**3.6x**) |
| A flock of 300 with all three rules | 87 → 211 (2.4x) | 453 → 703 (1.6x) |
| 24 dithered planets | 56 → 123 (2.2x) | 76 → 285 (**3.8x**) |
| 800 figures from a sprite sheet | 93 → 190 (2.0x) | 154 → 729 (**4.7x**) |
| The same with a trail | 52 → 78 (1.5x) | 67 → 111 (1.7x) |
| 2,000 turned leaves and cards | 106 → 209 (2.0x) | 342 → 626 (1.8x) |
| 600 gauges of rings and arcs | 64 → 117 (1.8x) | 124 → 330 (2.7x) |
| 1,200 stars, hearts and leaves that turn | 61 → 100 (1.6x) | 151 → 224 (1.5x) |
| 48 long glowing lines and outlines | 162 → 261 (1.6x) | 240 → 665 (2.8x) |
| 800 mirrored figures | 109 → 173 (1.6x) | 407 → 568 (1.4x) |
| 640 neon tubes | 69 → 95 (1.4x) | 142 → 228 (1.6x) |
| 500 counters | 174 → 237 (1.4x) | 585 → 761 (1.3x) |
| 60 large glowing outlines | 25 → 33 (1.4x) | 25 → 39 (1.6x) |
| Metaballs | 172 → 231 (1.3x) | 289 → 585 (2.0x) |
| Light rays among 160 walls | 73 → 97 (1.3x) | 137 → 157 (1.1x) |
| 1,500 dots linked by a quadtree | 119 → 157 (1.3x) | level |
| 800 game units (sprite, bar, name) | 141 → 179 (1.3x) | 302 → 438 (1.5x) |
| 500 shapes with shadows, glow and blur | 114 → 142 (1.3x) | 187 → 326 (1.7x) |

Average frames per second, slow frames included, before → now: the middle of three rounds,
eight for the main scenes. Old and new took turns.

**`--wasm`:** time per frame for building and drawing, one round: terrain 96 → 9 ms, words
that grow and shrink 33 → 11, gauges 17 → 5, measured labels 17 → 6, words in `SCREEN` and
`ADD` 6.8 → 0.9. Most other scenes are level.

**macOS:** words that grow and shrink 54 → 21 ms. Nearly everything else only changes in
browsers and is level, demo 7 included. iOS, Android and Windows weren't measured.

Still below 60 fps in web debug: demo 11, 400 changing texts over a trail (17), 3,000 mixed
elements (37, with a trail 29), 60 large glowing outlines (33), and a trail with an image
that changes all its pixels (52).

## Where it is slower

- **3,000 mixed elements with a trail, web debug: about 1 %** (19.0 → 19.2 ms), and about
  0.1 s once at the start. The drawing programs are made and tried out before a trail moves
  to WebGL, so that a browser that refuses one can fall back.
- **2,000 images from many files, CanvasKit:** the median is level, but one frame near the
  start takes about 10 ms longer. That is where the images are put on a common sheet.
- **Figures from a sprite sheet over a trail, with `--wasm`:** one pause of about 0.19 s near
  the start, where the longest frame was about 0.03 s. It comes once: after the first 300
  frames the longest of 3,000 took 18 ms, at 219 fps instead of 104.
- **200 rigid bodies and 240 boxes, CanvasKit:** up to 0.1 ms per frame, at over 600 fps.
- **Demo 7 at a pixel ratio of 1, CanvasKit:** 10,000 letters 3.1 → 3.3 ms, 16,000 letters
  5.1 → 5.3 ms. Measured on 1 January.

Other scenes that looked slower in the big run were level in four to six more rounds, among
them `hue_wheel_12000`, `outlined_circles_4000`, `physics_fountain_1500` and demo 11.

## What changed

| Commit | Change | Where |
| --- | --- | --- |
| `9563937` | **Letters that later letters cover are not painted,** found with a depth buffer. From about 5,000 letters on | trails in WebGL |
| `5cf3fe4` | A trail on a 4K screen is stored in every pixel, so it is sharp and keeps the fast way | trails in WebGL |
| `5ea91a7` | `clipRect()` no longer sends a trail the slow way | trails in WebGL |
| `f9a3256` | A browser that can't draw a trail with WebGL falls back and says so | trails in WebGL |
| `03fbcc6` | One shader text for trails and everything else, in place of a copy | trails in WebGL |
| `d67bc28` | A canvas between two pixels of the screen is as fast and as sharp as one on whole pixels | everywhere |
| `7ea4305` | **Strips and fans of triangles share a call,** with their outlines | browsers |
| `0c0f7f5`, `7e3108b` | Turned, mirrored and stretched shapes stay in the mesh | browsers |
| `1a78447` | Arcs with round ends and wide circle outlines take a few corners | browsers |
| `b03e0d5` | **Figures that come back every frame keep their corners,** 8 MB at most. Not with `--wasm` | browsers |
| `782d841`, `d298c95`, `3339329` | Large blobs stay in the mesh, metaballs measure only near the outline | browsers, everywhere |
| `bf6e63c`, `3d24f54` | **Figures from sprite sheets and long runs of turned sprites take one call** | browsers |
| `88123de` | Dithered and palette groups of a frame share one image | browsers |
| `ba1da8c`, `cf389b9` | Long soft shadows are blurred on the GPU, glows that change size come from images that are kept | browsers, everywhere |
| `e1787c0` | **Text whose size changes is laid out once,** and drawn through the canvas in other sizes | everywhere |
| `521c53e`, `50e2d5a` | Texts in `SCREEN` and `ADD` in one call, less work for texts that change | everywhere |
| `32c1996`, `d01b8a2`, `f4ed59d` | Flocks, quadtree searches and `visibilityPolygon()` calculate less | everywhere |
| `a678f58`, `fa62ddd`, `f17add2`, `b751053` | Upkeep: Flutter's `Path` may get new members, key names in release builds, one place that knows the renderer, a test for missing short forms | everywhere |

The commits from `b9cec4b` to `3339329` repair what the reviews and checks of the branch
found. `ba62469`, made after the timings, closes the WebGL context of a trail after a hot
restart, in debug builds only. None of it uses generated code or private parts of Flutter.

## What looks different

32 pictures each on CanvasKit and with `--wasm`, old against new, on the finished version,
after 125 scenes at several pixel ratios the day before. Most are the same to the last
bit. The others differ at edges, by nothing I could see even four times enlarged. The most
is a pulsing word that sits one pixel of the screen lower. The 13 demo sketches look the same.

- **Emoji in `ADD` and `SCREEN` have their own colours,** as in p5.js and as in `BLEND`. They
  were flat shapes in the fill colour. With a shadow or an outline they still are.
- **Trails on a 4K screen are sharper.**
- **A canvas between two pixels of the screen** moves by half a pixel at most and is sharper.

## What it costs

- **Memory** stays level over five minutes. In the browser the graphics card holds 404 MB
  instead of 1,127 for the pulsing words, 278 instead of 816 for the terrain and 515
  instead of 1,021 for the glows. Sprite sheets over a trail need 80 to 110 MB more, a few
  other scenes 30 to 45.
- **A trail on a 4K screen** takes about 320 MB more memory of the graphics card.
- **Code:** 4,617 new lines in the library and 827 fewer, 4,946 in its tests.

## Tried and left out

- **Physics as generated JavaScript:** twice as fast in web debug, but a second copy that has
  to be rebuilt after each change. Turned down by the user, and not to be proposed again.
- **Glowing `ADD` shapes between normal ones:** 13.3 → 3.4 ms in web debug, but it needs a
  marker hidden in the coordinates.
- **The mesh for native apps, a faster `updatePixels()`, a larger version of dithering and
  gradients in trails:** they lean on how Flutter happens to work today.
- **Changing texts over a trail, and mixed elements:** nothing tried brought a gain.

## Hot restart in the browser

A page may have about 16 WebGL contexts open. Every hot restart leaves two of Flutter's
open, and left one of this library's as well if a sketch had its trail on the GPU. Past the
limit the browser takes contexts away that are in use, and Flutter makes hundreds of new
ones with "Shader compilation error" in the console. Reloading the page ends that.

| Left open by each restart | before | this pass | with the repair |
| --- | --- | --- | --- |
| Canvas in the corner of the page | 3, limit at the 5th | 3, limit at the 5th | 2, limit at the 6th |
| Canvas half a pixel off | 2, limit at the 7th | 3, limit at the 5th | 2, limit at the 6th |

A trail half a pixel off didn't get onto the GPU before, so this pass had made the limit
come sooner there. A new trail now closes the context from before the restart. What is left
is Flutter's own. One small sketch with a trail in web debug, one to three rounds of 7 or 8
restarts each, and the counts of a version were the same in every round up to the limit.
There is no automated test for it, as it takes a hot restart in a real browser.

Once, on an overloaded Mac, a test build stopped with "memory access out of bounds" in
CanvasKit. It didn't come back in 18 runs of each version, and the cause wasn't found.

## Tests

- `dart analyze` finds nothing in the library and its tests.
- 2,524 tests pass on the Dart VM, one is skipped, none fail.
- **No automated test covers the repair of clips thinner than a pixel** (`3fff547`). It is
  WebGL code, and only the scene `thin_clips_trail` shows it.

## Next steps

- Emoji with a shadow or an outline in `ADD` and `SCREEN` could keep their colours too.
- Two old faults that this pass didn't touch: an opaque `background()` in a second sketch on
  a page covers the first one, and one inside a clip ends the whole trail.

## How to repeat this

See [README.md](README.md). `baseline.json` is `b560d9b`, the old library with the new scenes,
and `after.json` is `3339329`. Each scene is the middle one of its rounds, with the fps of
all rounds beside it. The report before this one is
[docs/performance-pass-5-2026-12-26.md](../docs/performance-pass-5-2026-12-26.md).
