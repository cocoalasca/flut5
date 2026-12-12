import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../flut5_engine.dart';
import 'flut5_render_queue.dart';
import 'flut5_snapshot_size.dart';
import 'flut5_trail_planner.dart';

/// Draws the frames of a sketch whose earlier frames still show: one without a
/// background, or with one that lets them shine through (a trail).
///
/// Flutter hands a painter an empty canvas every frame, so what was drawn
/// before has to be kept and drawn again first. It is kept as a stored
/// picture, [Flut5Engine.frameSnapshot], plus the frames that aren't part of
/// it yet.
class Flut5TrailRenderer(
  final Flut5Engine _engine, {

  /// Whether pictures are stored by CanvasKit, which is slow at it.
  required final bool _isCanvasKit,
}) {
  static final Paint _snapshotPaint = Paint()
    ..filterQuality = FilterQuality.low;

  /// Frames the snapshot doesn't hold yet, oldest first, in logical pixels.
  final List<ui.Picture> _unstoredFrames = [];

  /// Frames that share the snapshot being stored, shown until it is there.
  final List<ui.Picture> _framesBeingStored = [];

  /// Pictures the frame on screen was composed from, kept until the next
  /// paint.
  final List<ui.Picture> _shownPictures = [];

  /// The [Flut5Engine.frameSnapshotEpoch] the kept frames belong to.
  int _epoch = -1;

  /// How many frames share a snapshot on CanvasKit, and whether it is being
  /// told how long they take.
  final Flut5TrailPlanner _planner = Flut5TrailPlanner();
  bool _usesPlanner = false;
  bool _timesFrames = false;
  int _calibrationRun = 0;

  /// Lets go of the pictures the last frame was composed from, which is on
  /// screen by the time the next one is painted.
  void releaseShownPictures() {
    for (final picture in _shownPictures) {
      picture.dispose();
    }
    _shownPictures.clear();
  }

  void dispose() {
    _stopTimingFrames();
    releaseShownPictures();
    _dropKeptFrames();
  }

  /// Stores what `setup()` drew, for the frames to be drawn over it.
  ///
  /// A sketch that draws nothing else keeps showing this one picture. It is
  /// only stored once, so there is time for the best resolution.
  void storeSetupDrawing(Size size, Flut5RenderQueue queue) {
    final target = Flut5SnapshotSize.best(_engine, size);
    final picture = _recordSnapshot(target, queue.execute);
    _engine.setFrameSnapshot(
      picture.toImageSync(target.width, target.height),
      size,
    );
    picture.dispose();
  }

  /// Shows the trail as it is, for a frame that draws nothing.
  void redraw(Canvas canvas, Size size) {
    _followEpoch();
    // In layered mode the layer below shows it.
    if (!_engine.useLayeredTrails) _drawTrail(canvas, size);
  }

  /// Ends the trail: an opaque background covers it.
  void clear() {
    _followEpoch();
    _stopTimingFrames();
    _dropKeptFrames();
    _engine
      ..noteTrailBatchPending(false)
      ..clearFrameSnapshot();
  }

  /// Draws [queue] over the trail and makes it part of the trail.
  void drawFrame(Canvas canvas, Size size, Flut5RenderQueue queue) {
    _followEpoch();
    _usesPlanner = false;
    if (queue.hasOpaqueFullCanvasBackground) _dropKeptFrames();
    if (_engine.useLayeredTrails) {
      _drawLayeredFrame(canvas, size, queue);
      return;
    }

    // Recorded once, in logical pixels, for the screen and for the snapshot.
    // Text then lands on the same pixel grid in both.
    final frame = _record(size, queue.execute);
    final showsTrail = !queue.hasOpaqueFullCanvasBackground;
    if (showsTrail) _drawTrail(canvas, size);
    canvas.drawPicture(frame);

    final framesPerSnapshot = _framesPerSnapshotFor(queue);
    _engine.noteFramesPerSnapshot(framesPerSnapshot);
    final isStoring = _engine.isFrameSnapshotInFlight;
    if (!_isOnInterval || (isStoring && framesPerSnapshot == 1)) {
      if (_isOnInterval) _engine.noteFrameSnapshotDropped();
      _shownPictures.add(frame);
      return;
    }
    _unstoredFrames.add(frame);
    if (isStoring || _unstoredFrames.length < framesPerSnapshot) {
      _engine.noteTrailBatchPending(true);
      return;
    }
    _storeSnapshot(size, keepsOldOne: showsTrail);
  }

  /// Draws the frame without its background over the layer that shows the
  /// snapshot, see [Flut5Engine.useLayeredTrails].
  void _drawLayeredFrame(Canvas canvas, Size size, Flut5RenderQueue queue) {
    _drawSyntheticFade(canvas, queue);
    if (!_isOnInterval || _engine.isFrameSnapshotInFlight) {
      if (_isOnInterval) _engine.noteFrameSnapshotDropped();
      queue.executeForeground(canvas);
      return;
    }
    final content = _record(size, queue.executeForeground);
    canvas.drawPicture(content);
    final backgroundsComeFirst = queue.backgroundsPrecedeContent;
    _storeSnapshot(
      size,
      keepsOldOne: !queue.hasOpaqueFullCanvasBackground,
      drawOnTop: (canvas) {
        if (backgroundsComeFirst) {
          queue.executeBackground(canvas);
          canvas.drawPicture(content);
        } else {
          queue.execute(canvas);
        }
      },
    );
    _shownPictures.add(content);
  }

  /// Advances the *visible* trail fade on frames where the snapshot beneath
  /// hasn't been rebuilt, so the fade stops stepping at capture cadence.
  ///
  /// The trail layer shows a snapshot containing every fade up to its own
  /// capture. After `k` further frames it should look `k` fades further
  /// along, which for a per-frame alpha `a` composites to `1 - (1 - a)^k` of
  /// the fade color — one `drawColor` regardless of how large `k` grows. At
  /// `k == 0` (a snapshot that just landed) the term is zero and nothing is
  /// drawn, so the real fade in the snapshot is never double-counted.
  void _drawSyntheticFade(Canvas canvas, Flut5RenderQueue queue) {
    if (!_engine.smoothTrailFade) return;
    // Nothing on the trail layer to fade toward the background color.
    if (_engine.frameSnapshot == null) return;
    final fade = queue.trailFadeColor;
    if (fade == null) return;
    final k = _engine.framesSinceSnapshotApplied;
    if (k <= 0) return;
    final residual = math.pow(1.0 - fade.a, k).toDouble();
    final compounded = 1.0 - residual;
    if (compounded <= 0.0) return;
    canvas.drawColor(
      fade.withValues(alpha: compounded.clamp(0.0, 1.0)),
      BlendMode.srcOver,
    );
  }

  /// Whether this is one of the frames that become part of the trail, see
  /// [Flut5Engine.frameSnapshotInterval].
  bool get _isOnInterval {
    final interval = _engine.effectiveFrameSnapshotInterval;
    return interval <= 1 || _engine.frameCount % interval == 0;
  }

  /// How many frames to collect before they are stored together.
  ///
  /// The frame that stores them takes longer than the others. That pays off in
  /// a sketch that runs as fast as it can, but one that keeps to a frame rate
  /// would stutter, so it stores every frame.
  int _framesPerSnapshotFor(Flut5RenderQueue queue) {
    final fade = queue.trailFadeColor;
    if (fade == null ||
        fade.a == 0 ||
        _engine.useSyncSnapshotCapture ||
        _engine.effectiveFrameSnapshotInterval > 1) {
      return 1;
    }
    final configured = _engine.frameSnapshotBatchFrames;
    if (configured != null) return configured;
    if (!_isCanvasKit || _engine.frameRateCap != null) return 1;
    if (_calibrationRun != _engine.frameSnapshotCalibrationRun) {
      _calibrationRun = _engine.frameSnapshotCalibrationRun;
      _planner.reset();
    }
    _usesPlanner = true;
    _timeThisFrame();
    return _planner.framesPerSnapshot;
  }

  void _timeThisFrame() {
    if (!_timesFrames) {
      _timesFrames = true;
      SchedulerBinding.instance.addTimingsCallback(_planner.addTimings);
    }
    _planner.frameDrawn(
      SchedulerBinding.instance.platformDispatcher.frameData.frameNumber,
    );
  }

  void _stopTimingFrames() {
    if (!_timesFrames) return;
    _timesFrames = false;
    SchedulerBinding.instance.removeTimingsCallback(_planner.addTimings);
  }

  /// Stores a new snapshot: the old one, unless a frame covers it, with the
  /// unstored frames and then [drawOnTop] over it.
  void _storeSnapshot(
    Size size, {
    required bool keepsOldOne,
    void Function(Canvas canvas)? drawOnTop,
  }) {
    final target = Flut5SnapshotSize.current(_engine, size);
    final width = target.width;
    final height = target.height;
    final picture = _recordSnapshot(target, (canvas) {
      if (keepsOldOne) drawSnapshot(canvas, _engine, pixelRatio: target.scaleX);
      _unstoredFrames.forEach(canvas.drawPicture);
      drawOnTop?.call(canvas);
    });
    final isShared = _unstoredFrames.length > 1;
    (isShared ? _framesBeingStored : _shownPictures).addAll(_unstoredFrames);
    _unstoredFrames.clear();
    _engine.noteTrailBatchPending(false);

    _engine.beginFrameSnapshotCapture(
      width,
      height,
      appliedResolutionRatio: target.appliedRatio,
      floorResolutionRatio: target.floorRatio,
    );
    final epoch = _engine.frameSnapshotEpoch;
    // One thing at a time: a finer snapshot takes longer to store, which would
    // look like a bad number of frames.
    final calibrates = !(_usesPlanner && _planner.isSearching);
    if (_engine.useSyncSnapshotCapture) {
      // Returns a handle at once and leaves the raster thread to fill it
      // during this frame: the snapshot is current on the next frame, and the
      // in-flight gate, which is what keeps captures from piling up, never
      // trips.
      ui.Image? image;
      try {
        image = picture.toImageSync(width, height);
      } catch (_) {
        image = null;
      }
      _shownPictures.add(picture);
      // The time that took says nothing about the cost of the capture, so the
      // throttle must not see it.
      _engine.completeFrameSnapshotCapture(
        image,
        size,
        epoch,
        recordCost: false,
      );
      return;
    }
    void complete(ui.Image? image) {
      picture.dispose();
      _shownPictures.addAll(_framesBeingStored);
      _framesBeingStored.clear();
      _engine.completeFrameSnapshotCapture(
        image,
        size,
        epoch,
        calibrates: calibrates,
      );
    }

    picture
        .toImage(width, height)
        .then(complete, onError: (Object _) => complete(null));
  }

  /// Draws the snapshot and the frames it doesn't hold yet.
  void _drawTrail(Canvas canvas, Size size) {
    final ratio = _engine.devicePixelRatio;
    drawSnapshot(canvas, _engine, pixelRatio: ratio > 0 ? ratio : 1.0);
    if (_framesBeingStored.isEmpty && _unstoredFrames.isEmpty) return;
    // What they draw past the canvas's edges isn't part of the trail.
    canvas
      ..save()
      ..clipRect(Offset.zero & size);
    _framesBeingStored.forEach(canvas.drawPicture);
    _unstoredFrames.forEach(canvas.drawPicture);
    canvas.restore();
  }

  /// Draws [engine]'s snapshot at the top left of [canvas], which has
  /// [pixelRatio] pixels per logical pixel.
  ///
  /// The snapshot keeps the size the canvas had when it was stored. After a
  /// resize the trail stays in place that way: a wider canvas leaves the new
  /// pixels empty, a smaller one cuts the snapshot off.
  static void drawSnapshot(
    Canvas canvas,
    Flut5Engine engine, {
    required double pixelRatio,
  }) {
    final snapshot = engine.frameSnapshot;
    final size = engine.frameSnapshotLogicalSize;
    if (snapshot == null || size == null) return;
    final pixels = Size(snapshot.width.toDouble(), snapshot.height.toDouble());
    _snapshotPaint.filterQuality = engine.effectiveFrameSnapshotFilterQuality(
      upscaleRatio: math.max(
        size.width * pixelRatio / pixels.width,
        size.height * pixelRatio / pixels.height,
      ),
    );
    canvas.drawImageRect(
      snapshot,
      Offset.zero & pixels,
      Offset.zero & size,
      _snapshotPaint,
    );
  }

  /// Records what [draw] draws, in logical pixels, for a snapshot of [target]'s
  /// size.
  static ui.Picture _recordSnapshot(
    Flut5SnapshotSize target,
    void Function(Canvas canvas) draw,
  ) {
    final pixels = Size(target.width.toDouble(), target.height.toDouble());
    return _record(pixels, (canvas) {
      if (target.scaleX != 1.0 || target.scaleY != 1.0) {
        canvas.scale(target.scaleX, target.scaleY);
      }
      draw(canvas);
    });
  }

  /// Records what [draw] draws onto a canvas of [size].
  static ui.Picture _record(Size size, void Function(Canvas canvas) draw) {
    final recorder = ui.PictureRecorder();
    draw(Canvas(recorder, Offset.zero & size));
    return recorder.endRecording();
  }

  /// Drops the kept frames once [Flut5Engine.clearFrameSnapshot] or a change
  /// of resolution has ended the trail they belong to.
  void _followEpoch() {
    final epoch = _engine.frameSnapshotEpoch;
    if (_epoch == epoch) return;
    _epoch = epoch;
    _dropKeptFrames();
  }

  void _dropKeptFrames() {
    for (final frame in _framesBeingStored.followedBy(_unstoredFrames)) {
      frame.dispose();
    }
    _framesBeingStored.clear();
    _unstoredFrames.clear();
  }
}
