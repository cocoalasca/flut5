## 0.0.1

* New `Flut5MetaballsField(rows, columns)`: balls that melt into each other
  where they come close. `addBall()` takes a `Flut5Metaball(position, radius)` or
  a class of your own with `Flut5MetaballMixin`, `balls` gives access to each of
  them, and `draw(x, y)` draws the blobs with the current fill and stroke.
  `resolution` sets the size of its blocks, `linearInterpolation: false` makes the
  outline blocky.
* New `beginDithering()` and `endDithering()` show what is drawn between them in
  a few colours, with the 4x4 pixel pattern of a Game Boy for the tones in
  between. By default in four shades of the fill colour; `palette`, `levels`,
  `threshold` and `resolution` change that.
* Faster with the same picture: text, trails, custom shapes, turned ellipses,
  arcs and rounded rects, small blurred or glowing shapes, lines and points,
  separate `beginBlur()` and `beginPixelate()` groups, physics bodies that
  touch, text grids and text outlines, and shapes in `MULTIPLY`. In the
  browser also sketches that never clear their canvas, and plain shapes that
  follow each other in one colour, scattered or as the parts of a small
  figure, in native apps also shapes in `SCREEN`.
* Much faster in the browser: sketches where every shape has a colour, an
  opacity or an outline of its own, or where shapes, images and text take
  turns. They share drawing calls now, still in the order they were drawn. That
  goes for `BLEND`, `ADD` and `SCREEN`, and for `MULTIPLY` over an opaque
  background. The edges of circles, lines and points are smoother than before.
  With `--wasm`, a sketch that is busy computing goes without that where it
  would take the app's thread longer.
* The same goes for arcs, stars, curves, bent lines, small figures and custom
  shapes in the browser. Their edges are closer to the exact ones than before.
  Points, lines and rects that change their colour all the time are much
  quicker to queue.
* Emoji in `ADD` and `SCREEN` have their own colours now, if they have no shadow
  and no outline. They were flat shapes in the fill colour.
* Much faster in the browser, with the same picture: strips and fans of
  triangles, turned, mirrored and stretched shapes, arcs with round ends, wide
  circle outlines, figures from sprite sheets, long runs of turned sprites, and
  curved figures that come back in every frame (not with `--wasm`). They share
  drawing calls with their neighbours now.
* Thousands of letters with shadows that lie over one another take about half
  the time in the browser, where a trail is on the GPU: letters that later ones
  cover are not painted.
* Words that change their size all the time are laid out once instead of in
  every frame, on every platform. Counters, labels measured with `textWidth()`
  and texts in `SCREEN` and `ADD` take less time too.
* Glows that grow and shrink, soft shadows of long lines and of many cards, and
  many `beginDithering()` or palette groups in a frame are faster.
* `separation()`, `cohesion()`, `alignment()`, `visibilityPolygon()`,
  `Flut5Quadtree` and `Flut5MetaballsField` do the same with less work.
* Trails on a screen 4K wide are stored in every pixel of the screen, so they
  are sharp and keep the fast way. That takes about 320 MB more memory of the
  graphics card there. A lower `frameSnapshotMaxResolution` or
  `frameSnapshotMaxPixels` turns it off.
* A `clipRect()` in a sketch with a trail no longer sends the whole trail the
  slow way in the browser.
* A canvas that begins between two pixels of the screen, as in a centred layout
  or with Windows at 125 %, is as sharp and as fast as one that fills the page.
  It moves to the nearest whole pixel for that, half a pixel at most.
* A browser that can't draw a trail with WebGL falls back to Flutter and says so
  in the console, instead of failing in the middle of a frame.
* Fix `clipRect()` with a negative width or height, which let nothing through
  with `--wasm`.
* Fix an arc or a curve with a position, size or angle that is not a number
  ending the frame with an error. It is left out now.
* Fix `rect()` and `square()` with round corners and a negative size stopping with
  an assertion in debug mode when they have a `shadow()` or a `blur()`.
* Fix a single shape with a position or a `strokeWeight()` that is not a number,
  or endless, ending the frame or hiding other shapes in the browser.
* Fix rays of a `Flut5RayScene` that now and then ended right at their start,
  where that is in line with a wall behind it.
* Text drawn before its font was loaded is measured again once the font is there.
* Fix keys without a label having an empty name in release builds.
* A hot restart in the browser no longer leaves a WebGL context of a trail open.
  Browsers allow about 16 in a page, and every restart took one of them.
* Plain points, lines, rects, circles, ellipses and triangles, turned or with
  round corners, are only a few numbers in the browser until they are drawn.
  Sketches with thousands of them, each in a colour of its own, run about twice
  to three times as fast in debug mode.
* Outlines of very flat ellipses are as wide everywhere as they should be, and
  no longer thinner or thicker at their tips.
* Texts that change in every frame, like scores and timers, take less time to
  find and lay out, on every platform.
* Containers that hide what overflows, with content that fits, are drawn
  together in the browser.
* Trails are much faster in the browser and look better. Sketches of simple
  shapes, images and text over a see-through background keep their trail on the
  GPU, at the full resolution of the screen and with 16 bits per colour, so
  hardly anything of it stays behind for good. Sketches that also draw arcs,
  curves, custom shapes, many labels or in other blend modes do so too.
* Blurred shapes, glows and soft shadows are kept as small images and used
  again while they move, turn and slowly change their size, on every platform.
  Small ones are now as soft as `blur()` and `shadow()` ask for. In the browser
  they came out about 15 % too soft and jumped when they grew past 64 pixels.
* `beginPixelate()` is much faster in the browser, with and without a palette:
  the group is drawn small right away instead of being read back as an image. In
  a sketch of 3,000 shapes a frame takes a sixth to a quarter of the time. Blocks
  at the edge of a shape can come out a shade different, and with a palette a few
  of those between two colours pick the other one.
* `beginBlur()` groups with a wide blur are drawn at a lower resolution in the
  browser, where the blur hides it. Groups of the same radius that lie side by
  side are blurred together there. Ten groups in a frame mostly add less than
  half of what they did (with `--wasm` the gain is smaller), and sketches of long
  lines no longer slow down with several groups.
* `beginBlur()` groups of up to eight plain shapes no longer need a layer, on
  every platform: circles, ellipses, rects, cards, dots and lines in one colour
  each that lie apart or on top of each other, but don't cross. In the browser
  such a group mostly costs a third of what it did, or less. Very large shapes
  keep the layer there, which is faster for them.
* `blur()` on many outlined shapes is much faster on every platform. Rects,
  cards, circles and ellipses with an outline are drawn by a shader instead of a
  layer each, and other outlined shapes and labels that look the same from frame
  to frame are kept as small images.
* `visibilityPolygon()` looks at every corner of a ray scene once and no longer
  makes an object for each.
* Less memory for sketches with many letters and for trails, at the same speed.
  Letters lie closer together in the cache, and the browser gives back GPU
  memory it only kept in case it was needed again.
* Glowing trails, drawn in `ADD`, `SCREEN` or `MULTIPLY` over a see-through
  background, are drawn once per frame instead of twice, on every platform.
* Many new letters at once, like words that change their size, no longer
  freeze the browser for a moment. All glyphs that are new in a frame are
  rasterized together.
* A sketch held at a frame rate is rendered once per `draw()`. On a 120 Hz
  display a sketch at 60 fps was rendered twice for each.
* Sketches with a trail no longer crash or fill up the memory with `--wasm`,
  and they keep an even pace at a frame rate. Native apps store most trails at
  the full resolution of the screen, and what `setup()` draws is as sharp as
  what `draw()` draws. In the browser, slow first frames no longer make a trail
  coarser than it has to be.
* Fix blurs and glows in native apps. Single polygons, ellipses, arcs, upright
  rects and cards with uneven corners came out too bright, the glow of a
  moving circle flickered, and blurred text, outlines, images and
  `beginBlur()` groups became streaks while they turned.
* Fix `blur()` on a canvas stretched one way in the browser: filled shapes
  were blurred evenly instead of with the canvas.
* Fix blend modes. Images that overlap now blend with each other in
  `MULTIPLY`, `DARKEST`, `DIFFERENCE` and similar modes, and so do dots of one
  colour in native apps. What `blur()` blurs blends in the active mode instead
  of always normally. A circle in `REPLACE` no longer empties the corners
  around it in native apps.
* Fix sharp corners of outlined shapes in native apps. Their tips went under a
  shape or text drawn before them and were cut off in `beginPixelate()`
  groups, and a shape with only its tip in a scroll area was missing there.
* `beginPixelate()` with blocks below 1 and `beginBlur()` with a radius of 0
  cost no more than `push()` and `pop()`. In the browser one such group slowed
  the whole frame down, in a sketch of 3,000 shapes to a fifth of its speed.
* Fix glyphs that begin left of the canvas missing in the browser.
* Fix a hot restart in the browser now and then filling the console with "Trying
  to render a disposed EngineFlutterView". It came with frame rates below the
  one of the display, like the default 60 on a 120 Hz display, and with trails.
* Fix invalid hex colours like `'#gggggg'` being drawn in white in the browser
  instead of being reported.
* Fix thick outlines of text over several lines: the outline of one line went
  under the letters of the line above it when other text was drawn with it.
* Fix points turning black when `strokeWeight()`, `strokeCap()` or
  `strokeJoin()` follows a gradient stroke.
* Fix pinned physics particles drifting away when others rub on them, and
  `onCollision` now and then missing a collision. It can also create and remove
  bodies now, like sparks at a hit: it is called at the end of the update,
  where this no longer stops the sketch with a `RangeError`.
* Physics takes about half as much time per frame in native apps, about 40 % less
  in the browser and about 30 % less with `--wasm`, in sketches where many
  particles, springs, soft bodies and boxes meet. A dense crowd of balls that
  keeps moving takes about as long as before, with `--wasm` up to 30 % longer.
  More collision passes cost far less: eight take less than twice as long as
  two.
* Fix a polygon whose position or speed is infinite, for example after a
  division by zero, taking everything it touches with it.
* Fix deep piles of physics particles, polygons and soft bodies that never came
  to rest. The ones at the bottom jumped by up to several times their size in
  every frame. Particles now lie still on each other and no longer sink into
  each other, so a pile of them is higher than before: give them a smaller
  `radius` for a flatter one.
* Fix stacks of boxes and other polygons that fell over by themselves. A stack
  of ten now stands still with the default settings. Piles of boxes no longer
  sink into each other, so large ones are higher than before, and they take
  about half as much time per frame.
* Fix soft bodies that crept along the floor and slid down gentle slopes.
  Friction now holds them: one that is pushed comes to a stop, and a soft circle
  rolls. For soft bodies that should keep sliding, set `physicsEngine.friction`
  to `0`.
* Fix particles linked by springs, like ropes or noodles, that kept trembling
  when they lay on each other. A heap of them now lies still, and is higher than
  before for the same reason.
* Fix balls being squeezed through static polygons, like the slanted walls of a
  funnel, by the weight of a pile.
* Fix physics bodies that should lie still: a box on a slope no longer creeps
  down although friction holds it, a bouncy box on the floor stops hopping, a
  ball pressed into a corner stops turning, and one wider than the window no
  longer jumps between its edges.
* Fix `physicsEngine.sleeping`: sleeping bodies wake up when what they lie on
  is removed, moves, turns or wakes up itself, and when gravity, friction,
  `rotationMode` or the window edges change. They used to stay in mid-air.
  Bodies that touch now fall asleep together, so piles and stacks really do.
* The console advice about a low frame rate in the browser only comes for
  sketches that are slow, no longer after a pause, with `noLoop()` or with a
  `frameRate()` above the display's.
* New `beginNeon()`/`endNeon()` turn every stroke in between into a tube of
  light: almost white in the middle, with a glow in its own colour. `blur` sets
  how far the light reaches, `spread` how full it is and `brightness` how white
  the middle is, for the whole group. Each shape keeps its own stroke colour and
  weight. A group takes two blurs at most, however many shapes it holds.
* New `platform`, readable from any `Flut5` subclass, says where the sketch
  runs and how it was built: `platform.target` (a `Flut5Target`: `web`,
  `android`, `iOS`, `macOS`, `windows`, `linux`, `fuchsia`), `isWeb`,
  `isMobile`, `isDesktop`, `isWasm`, `buildMode` (a `Flut5BuildMode`:
  `debug`, `profile`, `release`) and `isDebug`. Every browser's target is
  `web`, and `isMobile` / `isDesktop` still tell a phone's browser from a
  laptop's. Outside a sketch, use `Flut5Platform.current`.
* **Breaking:** `textToPaths()`, `textToPoints()`, `textToContours()`,
  `textToGrid()` and their per-character variants take their overrides as
  optional named parameters instead of an `args` map, and `Flut5TextArg` is
  gone: write `textToPoints('Hi', 0, 0, sampleFactor: 0.8)`.
* **Breaking:** `beginContainer()` takes `id`, `borderRadius` and the pointer
  callbacks as named parameters instead of an `args` map:
  `beginContainer(20, 20, 100, 60, borderRadius: 12)`. Inside `beginLayout()`,
  containers are opened with the new `beginLayoutContainer(w, h)`.
* **Breaking:** `style()`, `hoverStyle()` and `styleFocus()` of buttons,
  labels, sliders, toggles, checkboxes and containers take named parameters
  instead of a map or a key and a value: `button.style(fontSize: 17)`. `null`
  leaves a value as it is. `shadow: const []` removes a shadow, and the new
  `clearStyle()`, `clearHoverStyle()` and `clearStyleFocus()` drop everything.
* **Breaking:** `smoothedFrameRate` and `smoothedFrameTimeMs` are renamed
  `avgFrameRate` and `avgFrameTime`: the average frames per second and
  milliseconds per frame over recent frames, `null` until a frame has been
  timed. Read them to lighten a sketch on a device that can't keep up.
* `text()` now comes out as Flutter draws text. Each glyph is rasterized for
  its quarter-pixel position and placed on whole device pixels, ligatures
  stay together, text under `scale()` stays sharp, and accents and thick
  strokes are no longer cut off. A glyph can keep up to four rasters.
* Arabic, Hebrew, Devanagari, Thai and other scripts whose letters join or
  reorder, combining accents and emoji sequences now draw correctly in the
  default `text()`.
* Fix letters disappearing for a frame when the glyph atlas filled up.
* Fix `textStatic()` with a shadow throwing in profile and release builds.
* Scroll containers measure text by its real size, so wrapped paragraphs can
  be scrolled to the end, and overlapping shadowed text keeps its order.
* A scroll container without an `id` keeps its scroll position when it moves,
  and the scroll states of containers that are gone are released.
* Image shadows now blur the shape of a transparent image.
* Faster without changing the picture: physics with mixed particle sizes and
  tall stacks of polygons, text whose size animates, blurred text on Skia,
  long scroll containers (rows outside the view are skipped), separate
  pixelate scopes, rotated sprites with a transparent border, sketches with
  many distinct rotated images, and shapes labelled with text (now one batch
  of each while they don't overlap).
* **Breaking:** widgets are now created through `flut5Widgets`, callable
  unprefixed from any `Flut5` subclass: `flut5Widgets.createButton('Reset')`,
  `flut5Widgets.createSlider(0, 1)`, and likewise for labels, toggles,
  checkboxes and containers. It replaces `ui` / `flut5.ui`. `Flut5UI` is
  renamed `Flut5Widgets`, the engine field `ui` is now `flut5Widgets`, and
  the files moved from `lib/ui/` to `lib/widgets/`. To migrate, replace
  `flut5.ui.` and `ui.` with `flut5Widgets.`.
* **Breaking:** steering is now global. `seek`, `arrive` and `flee` are
  engine methods callable unprefixed from any `Flut5` subclass, like
  `springForce`. They take the body's `position` and `velocity` as
  `Flut5Vector`s, plus `maxVelocity`/`maxForce` (defaults `4`/`0.1`), and
  return the steering force: `ball.applyForce(seek(ball.position,
  ball.velocity, target))`. The `Flut5Steering` mixin no longer gives a class
  `position`/`velocity`/`acceleration`, `applyForce`, `configSteering`,
  `setDamping` or `updateSteering`. Use a `Flut5PhysicsParticle` or your own
  vectors instead. The unused `Flut5SteeringNavigation` mixin is removed.
  `steeringTurboMode`, `steeringReturnMode` and `resetSteeringMode` now set
  the mode for one engine, not the whole process.
* **Breaking:** physics bodies turn and grip each other by default:
  `physicsEngine.rotationMode` starts as `PhysicsRotationMode.physical`, not
  `none`. Draw them with `rotate(body.angle)` to see it. For bodies that never
  turn and collisions without friction, as before, set
  `physicsEngine.rotationMode = .none`.
* **Breaking:** physics particles with a `radius` bounce off each other by
  default, without `particleCollision()`. Particles without one never touch
  each other, as before. To let all of them pass through each other, call
  `noParticleCollision()`.
* Add `separation(position, velocity, neighbors, {separationRadius})`, the
  flocking rule that steers a body away from crowding neighbors. Each
  neighbor within the radius pushes it away, weighted by `1 / distance`, and
  the result is a steering force like `seek`'s. The body's own position can
  be in `neighbors`; it is skipped.
* Add `cohesion(position, velocity, neighbors, {cohesionRadius})`, the
  flocking rule that steers a body toward the center of its neighbors. It
  averages the neighbors within the radius and seeks that point. Like
  `separation`, it skips the body's own position.
* Add `softmax(values, [temperature])`, which turns a list of numbers into
  probabilities that sum to 1. A temperature below 1 sharpens the result
  toward the largest input, above 1 flattens it, and 0 gives all of it to
  the largest. It subtracts the maximum first, so large inputs don't
  overflow.
* Add `exp(n)`, Euler's number raised to the power `n`, as in p5.js.
* Add `randomWeightedIndex(weights)`, which picks a random index with
  probability proportional to its weight. The weights don't need to sum to
  1, and it follows `randomSeed`. Pair it with `softmax` to pick by score.
* Add `softmaxWeightedSelection(values, [temperature])`, which runs
  `softmax` then `randomWeightedIndex` in one call to pick an index by
  score. The temperature defaults to 1, like `softmax`.
* With a `beginPixelate` palette, every block now comes out solid in an
  exact palette colour, or empty: a block is drawn when what's drawn in it
  covers at least half of it, so edges stay sharp even with no background
  inside the scope. A shape under half opacity with nothing behind it inside
  the scope is left out.
* Release removed container children and transfer ownership when moving them
  between containers. Clear child references during UI teardown.
* Cancel previous event subscriptions when calling `listenEvents()` again.
* Expire unused text-cache entries after 600 Flutter frames, refreshing their
  lifetime on each hit. Add the shared `textCacheTimeout([frames])` setting.
* Require Dart 3.14 and Flutter 3.50 or later.
* Move off the deprecated `package:flutter/material.dart`. Engine files import
  `package:flutter/widgets.dart`; the slider is built on the standalone
  `material_ui` package, which is now a dependency (the toggle and checkbox
  take only colour and icon constants from it).
* UI elements work in any app: one built with `material_ui`, one still on the
  deprecated `package:flutter/material.dart`, or a plain `WidgetsApp`. The
  slider brings its own transparent `Material`, since `material_ui`'s is a
  different type from the framework's and the slider would otherwise throw
  "No Material widget found". It reads the app's theme only from a
  `material_ui` app, so migrating is recommended:
  `dart fix --apply --code=migrate_design_widgets`.
* Adopt primary constructors throughout the package, tests, and bundled example,
  preserving existing constructor names, arguments, and initialization behavior.
  The `use_primary_constructors` lint now enforces them, including an explicit
  `()` on classes and enums that relied on an implicit default constructor.
