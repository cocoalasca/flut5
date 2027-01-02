# Benchmarks

Measures whole sketches in a real browser or a real macOS app, compares their
pictures pixel by pixel, and records CPU profiles. The scenes are in
`harness/lib/`, the runner is `run.mjs`. It needs Node.js 24 and Chrome, and
nothing from npm.

## Measure

```sh
# Web debug, web profile with CanvasKit, web profile with skwasm, macOS profile
node bench/run.mjs --mode=web_debug              --headless --repeat=5 --out=bench/after.json
node bench/run.mjs --mode=web_profile_canvaskit  --headless --repeat=5 --out=bench/after.json
node bench/run.mjs --mode=web_profile_skwasm     --headless --repeat=5 --out=bench/after.json
node bench/run.mjs --mode=macos_profile                     --repeat=5 --out=bench/after.json
```

Each command adds its mode to the file. Without `--scenarios=` all scenes run.

```sh
# Some scenes only
--scenarios=demo7_chars_1000,demo11_slime_40000
# Demos 7 and 11 in other sizes
--scenarios=demo7_chars_4000,demo7_chars_16000,demo11_slime_10000,demo11_slime_160000
```

What a run does:

- **No frame rate cap.** The sketch runs with `frameRateCap = null`, and Chrome
  without vsync and without its own frame limit.
- **Real GPU only.** The WebGL renderer is printed, and the run stops if it is a
  software one.
- **Always the same frames.** Seeds, canvas size, pixel ratio (2) and time (one
  step per frame) are fixed.
- **Warm.** The first 30 frames don't count, nor do those in which a trail looks
  for its resolution.
- With skwasm the frames that reached the screen are counted, not those that
  were built.

### Held at 60 fps

```sh
node bench/run.mjs --mode=web_profile_canvaskit --headless --vsync --param=cap=60 --scenarios=demo7_chars_1000
```

`--vsync` matters here. Without it Chrome fills the gaps between two frames with
frames of its own, and the sketch reads far slower than it is.

## Compare two versions

Two runs at different times of the day can be 5 to 10 % apart. For small
differences keep two checkouts and let them take turns:

```sh
git worktree add /tmp/flut5-before 857b6fc
for round in 1 2 3 4 5; do
  node bench/run.mjs --root=/tmp/flut5-before --out=/tmp/before-$round.json ...
  node bench/run.mjs                          --out=/tmp/after-$round.json  ...
done
```

Don't build two copies at the same time if one was copied from the other
together with its `.dart_tool`: the builds delete each other's output.

## Compare pictures

```sh
# Store the frames of one version, then compare another one with them
node bench/run.mjs --mode=web_profile_canvaskit --action=reference --headless --ref-dir=/tmp/frames
node bench/run.mjs --mode=web_profile_canvaskit --action=diff      --headless --ref-dir=/tmp/frames --diff-dir=/tmp/diffs
```

- CanvasKit and macOS repeat their pictures exactly. skwasm doesn't: 25 of 301
  frames differ between two runs of the same build. Capture it several times and
  only count what differs every time.
- A trail is captured without what depends on time. `--param=trailPass=live`
  captures it as a running sketch shows it.
- `--param=busy=12` has every frame compute for 12 ms before it draws, like a
  sketch with a lot to work out by itself.
- `still_shapes`, `still_shapes_trail` and `drifting_shapes` are there to look for
  flicker: in the first two, what stands still has to look the same in every
  frame of a page. Capture the one with a trail with `--param=trailPass=live`.
- `--param=steps=30,80,200` captures those frames instead of the scene's own.

## Profile

```sh
node bench/run.mjs --mode=web_debug --action=profile --headless --scenarios=demo7_chars_10000 --profile-dir=/tmp/profiles
```

Chrome's DevTools open the `.cpuprofile` files.

## Files

| | |
| --- | --- |
| `baseline.json`, `after.json` | before and after the last pass |
| `history/` | the same of earlier passes |
| `REPORT.md`, `report/` | the report of the last pass, and the pictures of all reports |
| `macos_runner/` | what the macOS app needs besides the generated project |

## Add a scene

Write a `BenchScenario` in one of the files in `harness/lib/`, add its
`BenchScenarioSpec` to the catalog in the same file, and its id to a list at the
top of `run.mjs`. Take nothing from the clock and seed every random number.
