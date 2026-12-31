import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show
        kDebugMode,
        kIsWasm,
        kIsWeb,
        kReleaseMode,
        mapEquals,
        visibleForTesting;
import 'package:flutter/widgets.dart';
import 'package:flutter/scheduler.dart';

import '../flut5.dart';
import 'flut5_frame_pacer.dart';
import 'flut5_pixel_snap.dart';
import 'flut5_restart_watch.dart';
import 'render/flut5_frame_sheet.dart';
import 'render/flut5_screen_fit.dart';
import 'render/flut5_shape_mesh.dart';
import 'render/flut5_trail_renderer.dart';

/// Notifier used to manually trigger repaints of the Flut5 canvas.
///
/// Internally hooked to a [Ticker] that fires continuously.

class Flut5CanvasRepaintController() extends ChangeNotifier {
  /// Notifies listeners (the CustomPainter) that a new frame should be drawn.
  void refresh() {
    notifyListeners();
  }
}

/// The primary widget that hosts a [Flut5Sketch].
///
/// It sets up the [Ticker] loop, handles pointer events, and layers
/// the custom UI elements defined by the sketch on top of the drawing canvas.
class const Flut5Canvas({
  super.key,

  /// The user's implemented sketch containing the `setup` and `draw` logic.
  required final Flut5Sketch sketch,

  /// Optional size constraints for the canvas. Defaults to infinite,
  /// causing it to fill the available space.
  final Size size = Size.infinite,

  /// Flexible props map that flows from the parent widget into the sketch's
  /// engine environment. Available as `props` inside [Flut5Sketch.setup],
  /// [Flut5Sketch.draw], and any [Flut5] helper sharing the sketch's engine.
  ///
  /// When this map changes by value, the engine's `props` are updated
  /// synchronously and `onStateChange()` is broadcast to the sketch and to
  /// every helper constructed with `listenEvents: true` — the sketch is NOT
  /// reset. Keep the sketch instance stable (as a field, not inline) to avoid
  /// unintended resets on parent rebuilds.
  ///
  /// Comparison is [mapEquals], so a fresh `List`/closure literal in the map
  /// counts as a change on every parent rebuild.
  /// Null means no props are provided; the sketch will use an empty map.
  final Map<String, dynamic>? props,

  /// Flutter widgets drawn over the canvas, sized to it. Follows the
  /// [CustomPaint] convention: the painter renders behind, the child in front.
  ///
  /// A [Stack] is the usual choice — it is transparent to hit-testing, so
  /// [Positioned] children occupy only the regions they paint:
  ///
  /// ```dart
  /// Flut5Canvas(
  ///   sketch: _sketch,
  ///   child: Stack(children: [
  ///     Positioned(top: 8, right: 8, child: ScoreReadout(sketch: _sketch)),
  ///   ]),
  /// )
  /// ```
  ///
  /// A gesture that starts inside a widget's bounds belongs to that widget and
  /// never reaches the sketch; one that starts on empty space reaches the
  /// sketch for its whole duration, even while passing over a widget. Wrap a
  /// widget in [IgnorePointer] to let presses through to the sketch.
  ///
  /// Three things this slot cannot do — use a sibling widget instead:
  /// * It cannot take layout space; it always matches the canvas rect.
  /// * It unmounts whenever the canvas resolves to a zero size, discarding any
  ///   state it holds (an in-flight `AnimationController`, scroll position).
  /// * It sits inside the canvas's autofocused [KeyboardListener], so a
  ///   [TextField] here takes focus and silences the sketch's key events.
  final Widget? child,
}) extends StatefulWidget {
  @override
  State<Flut5Canvas> createState() => _Flut5CanvasState();

  /// Whether the one-time multi-canvas / global-mode advice has fired this
  /// session. Test-only seam for the warning in [_Flut5CanvasState].
  @visibleForTesting
  static bool get debugMultiCanvasWarned =>
      _Flut5CanvasState._multiCanvasWarned;

  /// Resets the one-time multi-canvas warning guard so a following test can
  /// observe it fire again. Does not touch the live-canvas count, which
  /// balances itself as widgets mount and unmount.
  @visibleForTesting
  static void debugResetMultiCanvasWarning() {
    _Flut5CanvasState._multiCanvasWarned = false;
  }

  /// Whether the one-time [child] orientation note has fired this session.
  /// Test-only seam for the notice in [_Flut5CanvasState].
  @visibleForTesting
  static bool get debugChildNoticeShown => _Flut5CanvasState._childNoticeShown;

  /// Resets the one-time [child] notice guard so a following test can observe
  /// it fire again.
  @visibleForTesting
  static void debugResetChildNotice() {
    _Flut5CanvasState._childNoticeShown = false;
  }

  /// Whether the one-time low-FPS WebAssembly (`--wasm`) advice has fired this
  /// session. Test-only seam for [Flut5Painter].
  @visibleForTesting
  static bool get debugWasmAdviceShown => Flut5Painter._wasmAdviceShown;

  /// Resets the one-time WebAssembly advice guard for tests.
  @visibleForTesting
  static void debugResetWasmAdvice() {
    Flut5Painter._wasmAdviceShown = false;
  }

  /// Optional test override for `(kIsWeb && !kIsWasm)` inside
  /// [Flut5Painter]: its low-FPS console advisor and how it keeps a trail.
  @visibleForTesting
  static bool? debugIsJsWebOverride;
}

class _Flut5CanvasState()
    extends State<Flut5Canvas>
    with SingleTickerProviderStateMixin {
  late Ticker _ticker;
  late Flut5Painter _painter;
  late _TrailPainter _trailPainter;
  late final FocusNode _keyboardFocusNode;
  final Flut5CanvasRepaintController _repaint = Flut5CanvasRepaintController();

  bool _setupScheduled = false;
  Size _previousSize = Size.zero;
  final Flut5FramePacer _pacer = Flut5FramePacer();

  /// Ends the ticker's sleep between two draws.
  Timer? _wakeTimer;

  /// Whether it sleeps until the GPU has caught up with the trail.
  bool _waitsForTrail = false;

  /// The view this canvas is in, whose pixels the painter lines up with.
  ui.FlutterView? _view;

  late final Flut5RestartWatch _restartWatch = Flut5RestartWatch(() => _view);

  /// Number of [Flut5Canvas] widgets currently mounted. Incremented in
  /// [initState] and decremented in [dispose] so [_maybeWarnMultipleCanvases]
  /// can detect the global-mode multi-canvas hazard.
  static int _liveCanvasCount = 0;

  /// Guards [_maybeWarnMultipleCanvases] so the advice is printed at most once
  /// per app session, never per frame or per extra canvas.
  static bool _multiCanvasWarned = false;

  /// Guards [_maybeNoteChildInput] so the orientation note is printed at most
  /// once per app session, never per frame or per canvas.
  static bool _childNoticeShown = false;

  @override
  void initState() {
    super.initState();
    Flut5TextCache.instance.trackFrames();
    // Started, not awaited: an engine asset load never completes under a
    // widget test's fake clock, so waiting would stall setup(). It normally
    // lands before the first frame; see Flut5Shaders.
    Flut5Shaders.load();
    _ticker = createTicker(_onTick);
    _restartWatch.start();
    widget.sketch.flut5.updateEnvironmentProps(widget.props ?? const {});
    _attachLoopControls(widget.sketch.flut5);
    if (widget.sketch.flut5.isLooping) {
      _ticker.start();
    }
    _painter = _createPainter();
    _trailPainter = _TrailPainter(widget.sketch.flut5);
    _keyboardFocusNode = FocusNode(debugLabel: 'Flut5Canvas');
    _liveCanvasCount++;
    _maybeWarnMultipleCanvases();
  }

  /// The canvas's transform to the screen, read by the painter each paint —
  /// after layout, so it is the frame's own. The painters begin where the
  /// child of [Flut5PixelSnap] does.
  Matrix4? _screenTransform() {
    final box = _pixelSnap.currentContext?.findRenderObject();
    if (box is! RenderFlut5PixelSnap || !box.attached) return null;
    return box.transformToScreen();
  }

  final GlobalKey _pixelSnap = GlobalKey(debugLabel: 'Flut5PixelSnap');

  Flut5Painter _createPainter() => Flut5Painter(
    sketch: widget.sketch,
    repaint: _repaint,
    screenTransform: _screenTransform,
    view: () => _view,
    onTrailCaughtUp: _onTrailCaughtUp,
  );

  void _attachLoopControls(Flut5Engine engine) {
    engine.attachLoopControls(
      onLoopingChanged: _handleLoopingChanged,
      onRedrawRequested: _handleRedrawRequested,
      onFrameRateCapChanged: _handleFrameRateCapChanged,
    );
  }

  void _handleLoopingChanged(bool looping) {
    if (!mounted || _restartWatch.isBeingRestarted) return;
    if (looping) {
      _painter.drawNextFrame();
      _pacer.reset();
      _wakeTicker();
      if (!_ticker.isActive) _ticker.start();
    } else {
      if (_ticker.isActive) _ticker.stop();
      if (_painter.showLastFrame()) _refresh();
    }
  }

  /// A new rate applies from the next display frame, not from the end of a
  /// sleep the old one asked for.
  void _handleFrameRateCapChanged() {
    if (_wakeTimer != null) _wakeTicker();
  }

  void _handleRedrawRequested() {
    if (!mounted || _restartWatch.isBeingRestarted) return;
    _painter.drawNextFrame();
    _refresh();
  }

  void _refresh() {
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _repaint.refresh();
      });
    } else {
      _repaint.refresh();
    }
  }

  /// Emits a one-time note the first time a [Flut5Canvas.child] is used.
  ///
  /// Not a defect report — overlaid widgets capturing input is ordinary
  /// behaviour, identical to a DOM element over a `<canvas>`. The note exists
  /// so the first time a press lands on an overlay and the sketch stays quiet,
  /// the reason is already familiar. Debug builds only: an orientation note has
  /// no business in a shipped app's logs.
  void _maybeNoteChildInput() {
    if (!kDebugMode || _childNoticeShown) return;
    _childNoticeShown = true;
    Flut5Console.printLater(
      'Flut5Canvas.child draws Flutter widgets over the canvas. A Stack is the '
      'recommended child when positioning several widgets. Widgets there take '
      'pointer events first, so a press inside their bounds never reaches the '
      'sketch (mousePressed / onPointerDown). Wrap one in IgnorePointer to let '
      'presses through.',
    );
  }

  /// Emits a one-time console warning when more than one [Flut5Canvas] is
  /// alive while Flut5 is in *global mode* ([Flut5.instanceMode] is false).
  ///
  /// In global mode every sketch shares one engine through
  /// [Flut5Engine.current], which is retargeted to whichever canvas is running
  /// `setup()`/`draw()`. With a single canvas that's unambiguous, but two or
  /// more sharing the singleton means a plain [Flut5] helper constructed
  /// outside `setup()`/`draw()` (a timer, gesture callback, or app state) can
  /// bind to whichever canvas painted last — a coin flip. Instance mode makes
  /// that explicit and safe.
  ///
  /// The check is deferred to after the current frame so an in-place canvas
  /// swap (hot reload, a keyed rebuild) whose old state disposes moments later
  /// doesn't trip a false positive on the transient overlap.
  void _maybeWarnMultipleCanvases() {
    if (_multiCanvasWarned || Flut5.instanceMode) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_multiCanvasWarned || Flut5.instanceMode) return;
      if (_liveCanvasCount <= 1) return;
      _multiCanvasWarned = true;
      Flut5Console.printLater(
        'Multiple Flut5Canvas widgets are active in global mode '
        '(Flut5.instanceMode == false), so they all share one engine via '
        'Flut5Engine.current. A Flut5 helper constructed outside '
        'setup()/draw() may bind to the wrong canvas. Switch to instance '
        'mode and pass each engine explicitly:\n'
        '  Flut5.instanceMode = true; // once, e.g. in main()\n'
        '  class Enemy extends Flut5 {\n'
        '    Enemy(Flut5Engine engine) : super(flut5: engine);\n'
        '  }',
      );
    });
  }

  @override
  void reassemble() {
    super.reassemble();
    // Developer helper: Force setup to run again on Hot Reload
    widget.sketch.isReady = false;
    _setupScheduled = false;
  }

  @override
  void didUpdateWidget(Flut5Canvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sketch != widget.sketch) {
      oldWidget.sketch.flut5.detachLoopControls();
      _disposeSketch(oldWidget.sketch);
      widget.sketch.flut5.updateEnvironmentProps(widget.props ?? const {});
      _attachLoopControls(widget.sketch.flut5);
      _handleLoopingChanged(widget.sketch.flut5.isLooping);
      _painter.dispose();
      _painter = _createPainter();
      _trailPainter = _TrailPainter(widget.sketch.flut5);
      _setupScheduled = false;
    } else if (!mapEquals(oldWidget.props, widget.props)) {
      final newProps = widget.props ?? const {};
      // The engine's environment props are updated synchronously so
      // setup()/draw() and any pointer callback read the new value
      // immediately. The onStateChange notification rides the engine's event
      // stream like every other event, so the sketch and any helper with
      // `listenEvents: true` receive it uniformly — one microtask later,
      // which still lands before the next frame — and read `props` directly.
      widget.sketch.flut5.updateEnvironmentProps(newProps);
      widget.sketch.flut5.events.addStateChange();
    }
  }

  @override
  void dispose() {
    _liveCanvasCount--;
    widget.sketch.flut5.detachLoopControls();
    _painter.dispose();
    _wakeTimer?.cancel();
    _restartWatch.dispose();
    _ticker.dispose();
    _keyboardFocusNode.dispose();
    _repaint.dispose();
    _disposeSketch(widget.sketch);
    // While there is another canvas, the sheet goes once nobody has drawn from it
    // for a while.
    if (_liveCanvasCount == 0) Flut5FrameSheet.shared.clear();
    super.dispose();
  }

  /// Tears [sketch] down: its own `dispose()` first, so a user override runs,
  /// then [Flut5.disposeFlut5] directly.
  ///
  /// A sketch that mixes in [ChangeNotifier] (as [Flut5ChangeNotifier] asks it
  /// to) inherits `ChangeNotifier.dispose`, which overrides `Flut5.dispose`
  /// and does not chain to it — so the engine teardown would never run.
  /// `disposeFlut5` is idempotent, so the ordinary path pays nothing for the
  /// second call.
  void _disposeSketch(Flut5Sketch sketch) {
    sketch.dispose();
    sketch.disposeFlut5();
  }

  /// Draws on the display frames [Flut5Engine.frameRateCap] leaves, and has
  /// the ticker sleep through the others.
  void _onTick(Duration elapsed) {
    _wakeTimer?.cancel();
    _wakeTimer = null;
    final cap = widget.sketch.flut5.frameRateCap;
    final draws = _pacer.drawsAt(elapsed, cap);
    if (draws) _repaint.refresh();
    final sleep = _pacer.sleepAfter(elapsed, cap);
    final trailWait = _painter.trailWait(afterNext: draws);
    if (trailWait > sleep) {
      _waitForTrail(trailWait);
    } else if (sleep > Duration.zero) {
      _sleepFor(sleep);
    }
  }

  void _sleepFor(Duration time) {
    _ticker.muted = true;
    _wakeTimer = Timer(time, _wakeTicker);
  }

  /// Sleeps until the GPU has caught up with the trail. A frame in the meantime
  /// would only have it draw the last one again.
  void _waitForTrail(Duration time) {
    _pacer.pause();
    _waitsForTrail = true;
    _sleepFor(time);
  }

  void _onTrailCaughtUp() {
    if (_waitsForTrail) _wakeTicker();
  }

  void _wakeTicker() {
    _wakeTimer?.cancel();
    _wakeTimer = null;
    _waitsForTrail = false;
    if (!mounted || _restartWatch.isBeingRestarted) return;
    final trailWait = _painter.trailWait(afterNext: false);
    if (trailWait > Duration.zero) {
      _waitForTrail(trailWait);
      return;
    }
    _ticker.muted = !TickerMode.getValuesNotifier(context).value.enabled;
  }

  void _handlePointerDown(PointerDownEvent event) {
    _keyboardFocusNode.requestFocus();
    widget.sketch.flut5.events.addPointerDown(event);
  }

  /// Init sketch vars and call the setup.
  Future<void> setupCanvasSketch(double width, double height) async {
    // Mark this sketch's engine as the running one so Flut5 helper classes
    // constructed inside setup() adopt it (global mode).
    Flut5Engine.current = widget.sketch.flut5;

    // Set the size of the sketch
    widget.sketch.flut5.updateEnvironmentSize(Size(width, height));

    // Drop any leftover trail snapshot so setup() / hot reload starts clean.
    widget.sketch.flut5.clearFrameSnapshot();

    // Inject props into the engine environment before setup runs so they are
    // accessible via `props` on the sketch and any Flut5 helper sharing it.
    widget.sketch.flut5.updateEnvironmentProps(widget.props ?? const {});

    // Provide a valid dummy canvas for setup() so drawing/transform commands don't crash
    final recorder = ui.PictureRecorder();
    widget.sketch.flut5.canvas = Canvas(recorder);

    // Reset UI elements before setup so repeated setup runs, such as hot reload,
    // do not duplicate sketch-owned controls.
    widget.sketch.flut5.flut5Widgets.clear();
    // Same for physics bodies registered by a previous setup run.
    widget.sketch.flut5.physicsEngine.clear();

    // Preload pubspec-registered font shape data before user setup so
    // textFont('Family') can drive both raster text and textToPoints/contours.
    await widget.sketch.flut5.preloadRegisteredFonts();

    // Call the setup of the sketch — supports both sync and async overrides
    await widget.sketch.setup();
    widget.sketch.isReady = true;

    // Flush any warnings queued during setup() — printed once before first frame
    Flut5Console.flush();

    // Release the dummy recorder's native resources
    recorder.endRecording().dispose();

    // Persist setup-time draws as a snapshot. Drawing calls in setup() (e.g.
    // background(Colors.blue)) enqueue render items. Without this, the first
    // paint frame would execute and clear them; if draw() is empty, every
    // subsequent frame paints nothing and the canvas appears blank.
    _painter.storeSetupDrawing(Size(width, height));

    // If setup() called noLoop(), still run draw() once for the initial frame
    // (matching Processing / p5.js) while keeping the continuous ticker paused.
    if (!widget.sketch.flut5.isLooping && mounted) {
      if (_ticker.isActive) _ticker.stop();
      _repaint.refresh();
    }
  }

  /// Schedules and calls the setup of the sketch and inits basic vars.
  /// uses addPostFrameCallback to run setup after the initial and current paint of the widget. this prevents render and paint conflicts.
  void scheduleCanvasSetup(double width, double height) {
    if (!_setupScheduled) {
      _setupScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await setupCanvasSketch(width, height);
      });
    }
  }

  /// Determines the finite canvas dimensions based on the parent's constraints.
  /// If the parent allows infinite size (e.g., inside a scrolling widget like [ListView]),
  /// it falls back to the screen size.
  Size _resolveDimensions(BuildContext context, BoxConstraints constraints) {
    // 1. Get the maximum possible dimensions from the parent widget
    double width = constraints.maxWidth;
    double height = constraints.maxHeight;

    // 2. Handle unbounded (infinite) constraints (e.g., inside a ListView or Column)
    // A canvas needs a finite size, so we fall back to the actual screen size using MediaQuery
    if (width == double.infinity || height == double.infinity) {
      final mq = MediaQuery.maybeSizeOf(context) ?? Size.zero;
      if (width == double.infinity) width = mq.width;
      if (height == double.infinity) height = mq.height;
    }
    return Size(width, height);
  }

  @override
  Widget build(BuildContext context) {
    _view = View.maybeOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = _resolveDimensions(context, constraints);
        final width = size.width;
        final height = size.height;

        // Wait for the layout to settle. If size is 0, setup() would fail or cause errors.
        if (width == 0 || height == 0) {
          return const SizedBox.shrink(); // Wait until we have a real size!
        }

        if (_previousSize != Size.zero &&
            _previousSize != size &&
            widget.sketch.isReady) {
          final psize = _previousSize;

          // Pre-update the engine dimensions before firing the event
          widget.sketch.flut5.updateEnvironmentSize(size);

          // Default behaviour: drop the trail snapshot on resize so the
          // next frame starts a fresh accumulation at the new size.
          // Sketches that want trails preserved across drags can opt in
          // via `engine.preserveSnapshotOnResize = true`, in which case
          // the painter anchors the existing snapshot at top-left at its
          // original logical size.
          if (!widget.sketch.flut5.preserveSnapshotOnResize) {
            widget.sketch.flut5.clearFrameSnapshot();
          }

          widget.sketch.flut5.events.addResize(ResizeEvent(psize, size));
        }
        _previousSize = size;

        // Sync DPR each build so trail snapshots capture at native resolution.
        final devicePixelRatio =
            MediaQuery.maybeOf(context)?.devicePixelRatio ?? 1.0;
        if (widget.sketch.flut5.devicePixelRatio != devicePixelRatio) {
          widget.sketch.flut5.clearFrameSnapshot();
        }
        widget.sketch.flut5.devicePixelRatio = devicePixelRatio;

        scheduleCanvasSetup(width, height);

        if (widget.child != null) _maybeNoteChildInput();

        return Flut5PixelSnap(
          key: _pixelSnap,
          pixelRatio: devicePixelRatio,
          child: KeyboardListener(
            focusNode: _keyboardFocusNode,
            autofocus: true,
            onKeyEvent: widget.sketch.flut5.events.addKeyEvent,
            child: ListenableBuilder(
              listenable: widget.sketch.flut5.flut5Widgets,
              // Cached child: it does NOT rebuild when Flut5Widgets notifies
              child: ValueListenableBuilder<MouseCursor>(
                valueListenable: widget.sketch.flut5.cursorNotifier,
                child: Listener(
                  onPointerDown: _handlePointerDown,
                  onPointerHover: widget.sketch.flut5.events.addPointerHover,
                  onPointerUp: widget.sketch.flut5.events.addPointerUp,
                  onPointerMove: widget.sketch.flut5.events.addPointerMove,
                  onPointerCancel: widget.sketch.flut5.events.addPointerCancel,
                  onPointerSignal: widget.sketch.flut5.events.addPointerScroll,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // Trail layer: cached snapshot blit, repaints only when
                      // engine.trailRepaint fires. No-ops when
                      // useLayeredTrails is false, so the legacy single-painter
                      // path works unchanged.
                      RepaintBoundary(
                        child: CustomPaint(
                          size: Size(width, height),
                          isComplex: true,
                          painter: _trailPainter,
                        ),
                      ),
                      // Foreground layer: runs sketch.draw() every frame.
                      RepaintBoundary(
                        child: CustomPaint(
                          size: Size(width, height),
                          willChange: true,
                          painter: _painter,
                        ),
                      ),
                    ],
                  ),
                ),
                builder: (context, cursor, child) {
                  return MouseRegion(cursor: cursor, child: child);
                },
              ),
              builder: (context, canvas) {
                return Flut5UIScope(
                  transitionDuration: Duration(
                    milliseconds: widget.sketch.flut5.flut5Widgets.transitionMs,
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    clipBehavior: Clip.none,
                    children: [
                      // Base layer: cached canvas (not rebuilt)
                      canvas!,
                      // Overlay layer: sits above the painters but OUTSIDE the
                      // pointer Listener, so a gesture starting on an overlay
                      // widget belongs to that widget and is never also
                      // delivered to the sketch. Positioned with explicit
                      // extents rather than Positioned.fill so it matches the
                      // painters exactly, including the unbounded-constraints
                      // path where _resolveDimensions falls back to MediaQuery.
                      // Positioned children never influence Stack sizing, so the
                      // canvas box is unaffected by whatever is passed here.
                      if (widget.child != null)
                        Positioned(
                          left: 0,
                          top: 0,
                          width: width,
                          height: height,
                          child: widget.child!,
                        ),
                      // UI layer: only this part rebuilds on notification.
                      // Stays on top — sketch-owned controls outrank app chrome.
                      ...widget.sketch.flut5.flut5Widgets.elements.map(
                        (e) => e.build(context),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

/// The internal [CustomPainter] that executes the sketch's drawing commands.
///
/// Listens to the repaint notifier to draw continuously each frame.
class Flut5Painter({
  required final Flut5Sketch sketch,
  super.repaint,

  /// The canvas's transform to the screen, when the host can tell —
  /// [Flut5Engine.screenUpright] follows it each paint.
  final Matrix4? Function()? screenTransform,

  /// The view the canvas is in, when the host can tell. With it the painter
  /// knows whether the canvas lies on whole pixels of the screen.
  final ui.FlutterView? Function()? view,

  /// Called when the GPU has caught up before a [trailWait] was over.
  final VoidCallback? onTrailCaughtUp,
}) extends CustomPainter {
  /// Draws the frames that let earlier ones show through.
  late final Flut5TrailRenderer _trail = Flut5TrailRenderer(
    sketch.flut5,
    isCanvasKit: _isCanvasKit,
    onCaughtUp: onTrailCaughtUp,
  );

  /// How long the sketch has to wait with its next frame, or with the one
  /// [afterNext], for the GPU to draw the trail up to the last ones.
  Duration trailWait({required bool afterNext}) =>
      _trail.wait(afterNext: afterNext);

  /// Has the next paint show what is there without calling `draw()`, if the
  /// screen is a frame behind. Returns whether it is.
  bool showLastFrame() => _onlyShows = _trail.showsLatePicture;
  void drawNextFrame() => _onlyShows = false;
  bool _onlyShows = false;

  static bool get _isCanvasKit =>
      Flut5Canvas.debugIsJsWebOverride ?? (kIsWeb && !kIsWasm);

  /// Cached HUD text layout. [_paintSnapshotHud] rebuilds the [TextPainter]
  /// only when the rendered string actually changes — the HUD's numbers move
  /// at most once per capture, but `paint` runs every frame, and
  /// `TextPainter.layout()` shapes glyphs on each call. Rebuilding it per
  /// frame made the diagnostic overlay a measurable share of the very frame
  /// cost it exists to report.
  String? _hudText;
  TextPainter? _hudTextPainter;

  /// Monotonic frame clock so [Flut5Painter.paint] advances [SketchEnvironment]
  /// without allocating a [DateTime] or jumping under NTP adjustments.
  final Stopwatch _frameClock = Stopwatch()..start();

  /// Reused background paint for [_paintSnapshotHud].
  static final Paint _hudBgPaint = Paint();

  /// Keeps what `setup()` drew on the canvas, under what `draw()` draws.
  void storeSetupDrawing(Size size) {
    final queue = sketch.flut5.renderQueue;
    if (queue.isEmpty) return;
    _trail.storeSetupDrawing(size, queue);
    queue.clear();
  }

  /// Releases the pictures this painter holds. Called when [Flut5Canvas]
  /// disposes or replaces it.
  void dispose() => _trail.dispose();

  /// Guards the one-time debug-build advice in [_maybeAdviseTrailBuildMode].
  /// Static so it fires once per session rather than once per canvas, and
  /// never per frame.
  static bool _trailBuildModeAdviceShown = false;

  /// Frames with a trail that WebGL could have drawn and didn't.
  int _framesOffGpu = 0;
  static const int _framesToAdvise = 60;

  /// Whether the translucent-background build-mode advice has fired this
  /// session. Test-only seam.
  @visibleForTesting
  static bool get debugTrailBuildModeAdviceShown => _trailBuildModeAdviceShown;

  /// Re-arms the one-time translucent-background advice so a following test
  /// can observe it fire again.
  @visibleForTesting
  static void debugResetTrailBuildModeAdvice() {
    _trailBuildModeAdviceShown = false;
  }

  /// Prints one-time guidance when a sketch runs the trail-snapshot path in a
  /// debug build.
  ///
  /// A translucent `background()` puts every frame through snapshot capture —
  /// the most expensive path in the engine — and debug is the worst place to
  /// judge it: unoptimized Dart, and on web the DDC compiler rather than
  /// dart2js. A sketch that feels heavy here can be entirely comfortable
  /// shipped, so without this note the natural response is to tune quality
  /// down against a number that was never real.
  ///
  /// Not when WebGL draws the trail, which it does at the resolution of the
  /// screen. It takes a few frames to find out.
  void _maybeAdviseTrailBuildMode() {
    if (!kDebugMode || _trailBuildModeAdviceShown || _trail.isOnGpu) return;
    if (Flut5ShapeMesh.isUsed && ++_framesOffGpu < _framesToAdvise) return;
    _trailBuildModeAdviceShown = true;
    final advice = StringBuffer(
      'Flut5: in debug, a translucent background() captures the background '
      'trail at lower resolution and may run slower. A release build usually '
      'fixes both.',
    );
    // Not on a WasmGC build — suggesting the flag you already compiled with
    // is noise. Both are compile-time constants, so this branch disappears
    // from every build that isn't debug web-on-JS.
    if (kIsWeb && !kIsWasm) {
      advice.write(' If it persists, try `flutter build web --wasm`.');
    }
    Flut5Console.printLater(advice.toString());
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (!sketch.isReady) return;

    final width = size.width;
    final height = size.height;
    if (width <= 0 || height <= 0) return;

    final engine = sketch.flut5;
    final toScreen = screenTransform?.call();
    if (toScreen != null) engine.screenUpright = _upright(toScreen);
    // Last frame's pictures have been composited by now; release them before
    // recording anything new so at most one frame's worth is ever alive.
    _trail.releaseShownPictures();
    if (_onlyShows) {
      _onlyShows = false;
      _trail.redraw(canvas, size);
      return;
    }
    // Refresh the global-mode singleton alongside the canvas so helpers
    // constructed during this sketch's draw() adopt the right engine even
    // when multiple canvases are alive.
    Flut5Engine.current = engine;
    engine.canvas = canvas;
    if (engine.updateEnvironmentSize(size)) {
      // Capture cost scales with canvas area, so a measurement taken at the
      // old size says nothing about the new one. Resizing already drops the
      // trail by default, so re-searching costs nothing to trail quality.
      engine.resetSnapshotCalibration();
    }

    // Update frame timing before draw() — monotonic ms (+1 so frame 1 is > 0).
    final now = _frameClock.elapsedMilliseconds + 1;
    engine.advanceEnvironmentFrame(now);
    // Age the displayed snapshot by one frame (reset whenever a fresh capture
    // lands, so smoothTrailFade always knows how far the visible trail has
    // fallen behind the fade it should be showing) and fold this frame into
    // the smoothed rate the HUD reports.
    engine.noteFramePainted();

    // How the canvas lies on the screen's pixels. The queue has to know
    // while it is filled: where rects fall on whole pixels, the cells of a
    // grid may share calls however close they are.
    final fit = Flut5ScreenFit.of(
      size,
      toScreen: toScreen,
      view: view?.call(),
      pixelRatio: engine.devicePixelRatio,
    );
    engine.renderQueue
      ..liesOnScreenPixels = fit.isExact
      ..trailKeepsScreenPixels = fit.isExact && _trail.storesScreenPixels(size);

    final physics = engine.physicsEngine;
    if (physics.updateTiming == .beforeDraw) physics.update();
    sketch.draw();
    if (physics.updateTiming == .afterDraw) physics.update();

    // Close any layout scopes draw() left open (missing endLayout()) — this
    // also closes the containers belonging to them — then any remaining
    // container scopes (missing endContainer()). Layouts go first because
    // endContainer() refuses to close a container from outside a still-open
    // layout. Both must run before the wheel / pointer buffers are cleared so
    // the forced endContainer() still sees this frame's input.
    engine.closeUnbalancedLayouts();
    engine.closeUnbalancedContainers();

    // A buffered wheel sample drives scroll-mode containers for exactly one
    // frame; clear it now that draw() has read it.
    engine.events.clearPendingWheel();

    // Per-frame pointer events are dispatched to container callbacks during
    // draw(); drain them so each is delivered exactly once.
    engine.events.clearPendingPointerEvents();

    final queue = engine.renderQueue;
    if (queue.isEmpty) {
      _trail.redraw(canvas, size);
    } else if (queue.lastBackgroundIsOpaqueFullCanvas) {
      queue.execute(canvas);
      _trail.clear();
    } else {
      // Translucent full-canvas fill: the trail path is live, so in a debug
      // build say once that this is not where to judge its cost.
      if (queue.trailFadeColor != null) _maybeAdviseTrailBuildMode();
      _trail.drawFrame(canvas, size, queue, fit: fit);
    }

    _maybeAdvisePerformance(engine);

    queue.clear();

    if (engine.showFrameSnapshotDebug) {
      _paintSnapshotHud(canvas, engine);
    }

    // Flush deferred console warnings accumulated during draw()
    Flut5Console.flush();
  }

  static bool _wasmAdviceShown = false;

  /// Frames a sketch needs to be slow for, on balance, before it gets advice.
  static const int _slowFramesToAdvise = 60;
  int _slowFrames = 0;

  /// Test-only seam to exercise [_maybeAdvisePerformance] deterministically
  /// without waiting for wall-clock frame durations.
  @visibleForTesting
  void debugCheckPerformanceAdvisor(Flut5Engine engine) =>
      _maybeAdvisePerformance(engine);

  /// Suggests a WebAssembly build, once a session, when a sketch in a
  /// JavaScript browser build (`kIsWeb && !kIsWasm`) stays well below its
  /// frame rate. Release builds keep quiet: their console is the audience's.
  ///
  /// It counts slow frames instead of reading [Flut5Engine.avgFrameRate],
  /// which one long pause, like a page coming back from the background, keeps
  /// low for dozens of frames.
  void _maybeAdvisePerformance(Flut5Engine engine) {
    if (kReleaseMode || _wasmAdviceShown || !_isCanvasKit) return;
    if (!engine.isLooping) {
      _slowFrames = 0;
      return;
    }
    final frameTime = engine.deltaTime;
    if (engine.frameCount < 30 || frameTime <= 0) return;
    // A browser doesn't tell the screen's refresh rate, so a cap above 60
    // may be one the screen can't show.
    final cap = engine.frameRateCap;
    final target = cap == null || cap <= 0 ? 60.0 : math.min(cap, 60.0);
    final isSlow = 1000 / frameTime < target * 0.75;
    if (!isSlow) {
      if (_slowFrames > 0) _slowFrames--;
      return;
    }
    if (++_slowFrames < _slowFramesToAdvise) return;
    _wasmAdviceShown = true;
    final reached = (engine.avgFrameRate ?? 1000 / frameTime).round();
    final pace =
        'this sketch runs at about $reached fps, below its ${target.round()}.';
    Flut5Console.printLater(
      kDebugMode
          ? '$pace Debug builds are slower in the browser: try '
                '"flutter run -d chrome --release". A WebAssembly build is '
                'often faster still: add --wasm.'
          : '$pace A WebAssembly build is often faster: '
                '"flutter run -d chrome --wasm" or "flutter build web --wasm".',
    );
  }

  /// Paints a small corner HUD with snapshot timing/size info. Only invoked
  /// when [Flut5Engine.showFrameSnapshotDebug] is true.
  void _paintSnapshotHud(Canvas canvas, Flut5Engine engine) {
    final ms = engine.frameSnapshotLastCaptureMs;
    final size = engine.frameSnapshotLastPhysicalSize;
    final effective = engine.effectiveFrameSnapshotInterval;
    final configured = engine.frameSnapshotInterval;
    final intervalLine = configured == effective
        ? 'interval $configured'
        : 'interval $configured → $effective';
    final resScale = engine.frameSnapshotResolutionScale;
    // Only show the adaptive scale while the throttle is actually applying
    // it — with the throttle off the painter captures at full configured
    // resolution regardless of the stored scale.
    final showScale = engine.adaptiveSnapshotThrottle && resScale < 1.0;

    // Frame budget the raster load is measured against — the same target the
    // engine uses, so the percentage answers "does capture fit in a frame at
    // the rate I asked for".
    final target = engine.frameRateCap ?? 60.0;
    final budgetMs = target > 0 ? 1000.0 / target : 0.0;
    final costEma = engine.frameSnapshotCostEmaMs;
    final load = engine.frameSnapshotRasterLoad;
    final fps = engine.avgFrameRate;

    // The resolution dial as it currently stands — the calibrated factor, not
    // the configured floor — shown only when it's actually cutting, since at
    // 1.0 it explains nothing about the number beside it. When an absolute cap
    // binds, even that isn't what the painter captured at, so show both rather
    // than let the knob misreport itself (same `→ effective` shape as the
    // interval line).
    final activeFactor = engine.frameSnapshotCalibratedFactor;
    final effectiveFactor = engine.effectiveFrameSnapshotResolutionFactor;
    final factorCapped = effectiveFactor < activeFactor - 0.005;
    final factorSuffix = activeFactor >= 1.0 && !factorCapped
        ? ''
        : factorCapped
        ? ' f${activeFactor.toStringAsFixed(2)}'
              ' → ${effectiveFactor.toStringAsFixed(2)}'
              ' ${engine.frameSnapshotCapBinding ?? ''}'
        : ' f${activeFactor.toStringAsFixed(2)}';

    // Calibration line, shown only when a search is configured at all (floor
    // below ceiling). While running it reports where the climb has reached;
    // once locked it reports the settled rung, so a surprising steady-state
    // resolution can be traced back to the measurement that chose it.
    final floor = engine.frameSnapshotResolutionFactor;
    final ceiling = engine.frameSnapshotResolutionFactorMax;
    final calibrationActive = ceiling > floor + 1e-6;
    final calibrationLine = engine.frameSnapshotCalibrating
        ? 'calibrating ${engine.frameSnapshotCalibratedFactor.toStringAsFixed(2)}'
              ' ↗ ${ceiling.toStringAsFixed(2)}'
        : 'calibrated ${engine.frameSnapshotCalibratedFactor.toStringAsFixed(2)}'
              ' of ${floor.toStringAsFixed(2)}–${ceiling.toStringAsFixed(2)}'
              // Why it stopped. A factor resting on the floor is ambiguous
              // without this: "climbed and this was the best fit" and "never got
              // off the floor because even that is over budget" look identical.
              '${engine.frameSnapshotCalibrationOutcome == null ? '' : ' (${engine.frameSnapshotCalibrationOutcome})'}';

    final isOnGpu = _trail.isOnGpu;
    // A snapshot that is shown is the frame: it has no cost of its own.
    final isShown = isOnGpu || engine.isFrameSnapshotShown;
    final fpsLine =
        'fps ${fps == null ? '—' : fps.toStringAsFixed(0)}'
        ' / cap ${engine.frameRateCap == null ? '—' : target.toStringAsFixed(0)}';
    final resolution = size == null ? '—' : '${size.$1}×${size.$2}';
    final lines = <String>[
      // The rest is about storing snapshots, and none are stored there.
      if (isOnGpu) ...[
        'trail on the GPU',
        fpsLine,
        'res $resolution',
      ] else ...[
        isShown
            ? 'snapshot shown'
            : 'snapshot ${ms == null ? '—' : '${ms.toStringAsFixed(1)} ms'}'
                  '${costEma == null ? '' : ' (ema ${costEma.toStringAsFixed(1)})'}',
        // The headline number: capture cost amortized over the capture cadence,
        // as a share of one frame. Past 100% the raster thread cannot keep up
        // regardless of anything on the Dart side.
        //
        // The trailing limit is frameSnapshotBudgetMs expressed in the same
        // units. Without it the reading has no scale — the measured share is
        // against the whole frame while the budget is a slice of it, so how
        // close you are to the point where calibration stops climbing was left
        // as arithmetic for the reader.
        'raster ${load == null || isShown ? '—' : '${(load * 100).round()}%'}'
            ' of ${budgetMs.toStringAsFixed(1)} ms'
            '${budgetMs > 0 ? ' · limit ${(engine.frameSnapshotBudgetMs / budgetMs * 100).round()}%' : ''}',
        fpsLine,
        'res $resolution'
            '${showScale ? ' ×${resScale.toStringAsFixed(2)}' : ''}'
            '$factorSuffix',
        'dropped ${engine.frameSnapshotDroppedCount}',
        intervalLine,
        if (engine.effectiveFrameSnapshotBatchFrames > 1)
          'batch ${engine.effectiveFrameSnapshotBatchFrames}',
        if (calibrationActive) calibrationLine,
        'throttle ${engine.adaptiveSnapshotThrottle ? 'auto' : 'manual'}',
        'layered ${engine.useLayeredTrails}',
        'capture ${isShown || engine.useSyncSnapshotCapture ? 'sync' : 'async'}',
        if (engine.useLayeredTrails)
          'fade ${engine.smoothTrailFade ? 'smooth +${engine.framesSinceSnapshotApplied}' : 'stepped'}',
      ],
    ];
    // Re-shape only when the text changed; otherwise reuse last frame's
    // layout. The HUD is on precisely when frame cost is being measured, so
    // it must not add per-frame glyph shaping to the number it reports.
    final text = lines.join('\n');
    var tp = _hudTextPainter;
    if (tp == null || _hudText != text) {
      tp = TextPainter(
        text: TextSpan(
          text: text,
          style: const TextStyle(
            color: Color(0xFFFFFFFF),
            fontSize: 11,
            fontFamily: 'monospace',
            height: 1.2,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      _hudTextPainter = tp;
      _hudText = text;
    }
    const pad = 6.0;
    final boxRect = Rect.fromLTWH(
      8,
      8,
      tp.width + pad * 2,
      tp.height + pad * 2,
    );
    // Tint the panel once capture stops fitting in a frame, so the state that
    // actually caps the frame rate is visible at a glance instead of needing
    // the percentage to be read.
    final overBudget = load != null && load > 1.0 && !isShown;
    _hudBgPaint.color = overBudget
        ? const Color(0xCC7A1020)
        : const Color(0xAA000000);
    canvas.drawRect(boxRect, _hudBgPaint);
    tp.paint(canvas, Offset(boxRect.left + pad, boxRect.top + pad));
  }

  /// Whether [m] keeps the canvas upright: no rotation, skew or perspective.
  static bool _upright(Matrix4 m) {
    final s = m.storage;
    return s[1] == 0 && s[4] == 0 && s[3] == 0 && s[7] == 0 && s[15] == 1;
  }

  @override
  bool shouldRepaint(covariant Flut5Painter oldDelegate) {
    return true;
  }
}

/// Companion painter for [Flut5Engine.useLayeredTrails]: blits the cached
/// [Flut5Engine.frameSnapshot] beneath the foreground [Flut5Painter] and
/// repaints only when the snapshot itself changes (via
/// [Flut5Engine.trailRepaint]). Returns early when layered trails are off so
/// the same widget tree works for both modes without an extra Stack swap.
class _TrailPainter(final Flut5Engine engine) extends CustomPainter {
  this : super(repaint: engine.trailRepaint);

  @override
  void paint(Canvas canvas, Size size) {
    if (!engine.useLayeredTrails) return;
    final ratio = engine.devicePixelRatio;
    Flut5TrailRenderer.drawSnapshot(
      canvas,
      engine,
      pixelRatio: ratio > 0 ? ratio : 1.0,
    );
  }

  @override
  bool shouldRepaint(covariant _TrailPainter oldDelegate) =>
      oldDelegate.engine != engine;
}
