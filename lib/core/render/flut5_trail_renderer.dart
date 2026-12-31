import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../flut5_engine.dart';
import 'flut5_blend_canvas.dart';
import 'flut5_blend_modes.dart';
import 'flut5_gpu_trail.dart';
import 'flut5_picture_images.dart';
import 'flut5_render_queue.dart';
import 'flut5_screen_fit.dart';
import 'flut5_shape_mesh.dart';
import 'flut5_snapshot_size.dart';
import 'flut5_trail_chain.dart';
import 'flut5_trail_picture.dart';
import 'flut5_trail_planner.dart';
import 'flut5_wide_gamut.dart';

/// Draws the frames of a sketch whose earlier frames still show: one without a
/// background, or with one that lets them shine through (a trail).
///
/// Flutter hands a painter an empty canvas every frame, so what was drawn
/// before has to be kept and drawn again first. It is kept as a stored
/// picture, [Flut5Engine.frameSnapshot], plus the frames that aren't part of
/// it yet.
///
/// Native apps and WebAssembly store the frame with the trail first and show
/// that picture, wherever it has the very pixels the frame would have had on
/// the screen, so nothing is drawn twice. Otherwise the frame is drawn over the
/// trail, and a second time to store it.
///
/// In a browser, a sketch of simple shapes, images and text has its trail drawn
/// by WebGL, see [Flut5GpuTrail].
class Flut5TrailRenderer(
  final Flut5Engine _engine, {

  /// Whether pictures are stored by CanvasKit, which is slow at it.
  required final bool _isCanvasKit,

  /// Called when the GPU has caught up that the sketch had to [wait] for.
  final void Function()? _onCaughtUp,
}) {
  /// Frames the snapshot doesn't hold yet, oldest first, in logical pixels.
  final List<ui.Picture> _unstoredFrames = [];

  /// Frames that may wait for a GPU that can't take another snapshot.
  static const int _mostWaitingFrames = 60;

  /// Frames that share the snapshot being stored, shown until it is there.
  final List<ui.Picture> _framesBeingStored = [];

  /// Pictures the frame on screen was composed from, kept until the next
  /// paint.
  final List<ui.Picture> _shownPictures = [];

  /// Looks after the snapshots where each goes on drawing the one before.
  late final Flut5TrailChain? _chain = pictureImagesReplay
      ? Flut5TrailChain(onCaughtUp: () => _onCaughtUp?.call())
      : null;

  /// Keeps the trail on the GPU where that can be done, in browsers.
  late final Flut5GpuTrail? _gpuTrail = Flut5ShapeMesh.isUsed
      ? Flut5GpuTrail(onBaseRead: pictureImagesReplay ? _flattenSnapshot : null)
      : null;

  /// Whether the screen shows the snapshot although newer frames wait to
  /// become part of it, see [Flut5GpuTrail.isHeavy].
  bool get showsLatePicture => _showsLatePicture;
  bool _showsLatePicture = false;

  /// Unstored frames that draw past the edges of the canvas, and the one in the
  /// late picture if it does.
  final Set<ui.Picture> _framesReachingOut = {};
  ui.Picture? _lateFrame;

  /// Frames without a trail after which it gives back what it uses.
  static const int _framesToKeepSurface = 120;
  int _framesWithoutTrail = 0;

  /// Whether the last frame was drawn that way.
  bool get isOnGpu => _gpuTrail?.isRunning ?? false;

  /// The [Flut5Engine.frameSnapshotEpoch] the kept frames belong to.
  int _epoch = -1;

  /// Whether nothing behind the canvas shines through the trail: `setup()` or
  /// enough see-through backgrounds covered it, and nothing has been taken away
  /// since.
  bool _isOpaque = false;

  /// Whether it is once the frame before this one is part of it.
  bool _becomesOpaque = false;

  /// How much the backgrounds so far let through, were their colours exact.
  double _transparency = 1;

  /// Less than this doesn't change any colour.
  static const double _leastTransparency = 1 / 512;

  /// Stored with 8 bits per colour, a trail never gets quite opaque: at some
  /// point a background adds less than half a step. What is missing is filled
  /// in over this many frames, a part of it in each, so that nothing jumps.
  static const int _framesToFill = 32;
  static const int _firstShare = 8;
  int _filledFrames = 0;

  /// How many frames share a snapshot on CanvasKit, and whether it is being
  /// told how long they take.
  final Flut5TrailPlanner _planner = Flut5TrailPlanner();
  bool _timesFrames = false;
  int _calibrationRun = 0;

  /// How long the next frame, or the one [afterNext], has to wait for the GPU
  /// to draw the ones before, unless it catches up earlier.
  Duration wait({required bool afterNext}) =>
      _chain?.wait(afterNext: afterNext) ?? Duration.zero;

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
    _chain?.dispose();
    _gpuTrail?.dispose();
  }

  /// Stores what `setup()` drew, for the frames to be drawn over it.
  ///
  /// A sketch that draws nothing else keeps showing this one picture. It is
  /// only stored once, so there is time for the best resolution.
  void storeSetupDrawing(Size size, Flut5RenderQueue queue) {
    final target = Flut5SnapshotSize.best(_engine, size);
    final picture = _recordSnapshot(target, queue.execute);
    _engine.setFrameSnapshot(
      Flut5PictureImages.noteMade(
        picture.toImageSync(target.width, target.height),
      ),
      size,
    );
    picture.dispose();
    _followEpoch();
    _forgetCover();
    _isOpaque = queue.hasOpaqueFullCanvasBackground && !_clearsPixels;
  }

  /// Shows the trail as it is, for a frame that draws nothing.
  void redraw(Canvas canvas, Size size) {
    _followEpoch();
    _showsLatePicture = false;
    // In layered mode the layer below shows it.
    if (!_engine.useLayeredTrails) _drawTrail(canvas, size);
  }

  /// Ends the trail: an opaque background covers it.
  void clear() {
    _followEpoch();
    _showsLatePicture = false;
    _stopTimingFrames();
    _dropKeptFrames();
    _chain?.end();
    _gpuTrail?.end();
    if (++_framesWithoutTrail == _framesToKeepSurface) _gpuTrail?.dispose();
    _engine
      ..noteFrameSnapshotShown(false)
      ..noteTrailBatchPending(false)
      ..clearFrameSnapshot();
  }

  /// Draws [queue] over the trail and makes it part of the trail. The canvas
  /// lies on the screen's pixels as [fit] says.
  void drawFrame(
    Canvas canvas,
    Size size,
    Flut5RenderQueue queue, {
    Flut5ScreenFit fit = Flut5ScreenFit.loose,
  }) {
    _followEpoch();
    _showsLatePicture = false;
    _framesWithoutTrail = 0;
    _engine.noteFrameSnapshotShown(false);
    if (_clearsPixels || _engine.frameSnapshotLogicalSize != size) {
      _forgetCover();
    } else if (_becomesOpaque) {
      _becomesOpaque = false;
      _isOpaque = true;
    }
    if (queue.hasOpaqueFullCanvasBackground) _dropKeptFrames();
    if (_engine.useLayeredTrails) {
      _drawLayeredFrame(canvas, size, queue);
      return;
    }
    if (_drawOnGpu(canvas, size, queue, fit)) return;

    // Recorded once, in logical pixels, for the screen and for the snapshot.
    // Text then lands on the same pixel grid in both.
    final filling = _fillingFor(queue);
    final frame = _record(size, (canvas) {
      queue.execute(canvas, isOpaque: _isOpaque);
      if (filling != null) canvas.drawRect(Offset.zero & size, filling);
    });
    final showsTrail = !queue.hasOpaqueFullCanvasBackground;
    if (_canShowSnapshot(size, fit)) {
      _unstoredFrames.add(frame);
      _noteCover(queue, isFilled: filling != null);
      _engine.noteFramesPerSnapshot(1);
      if (_storeSnapshot(size, keepsOldOne: showsTrail, isShown: true)) {
        _showSnapshot(canvas, size, frame: fit == .full ? null : frame);
      } else {
        if (showsTrail) _drawTrail(canvas, size);
        canvas.drawPicture(frame);
      }
      return;
    }
    if (showsTrail) _drawTrail(canvas, size);
    canvas.drawPicture(frame);

    final framesPerSnapshot = _framesPerSnapshotFor(queue);
    _engine.noteFramesPerSnapshot(framesPerSnapshot);
    final isStoring = _isStoring;
    final canWait = framesPerSnapshot > 1 || _canWaitForGpu;
    if (!_isOnInterval || (isStoring && !canWait)) {
      if (_isOnInterval) _engine.noteFrameSnapshotDropped();
      _shownPictures.add(frame);
      return;
    }
    _unstoredFrames.add(frame);
    _noteCover(queue, isFilled: filling != null);
    if (isStoring || _unstoredFrames.length < framesPerSnapshot) {
      _engine.noteTrailBatchPending(true);
      return;
    }
    _storeSnapshot(size, keepsOldOne: showsTrail);
  }

  /// Whether a frame that joins the trail now is stored with the very pixels
  /// it has on a screen its canvas lies on. Stored coarser, what only
  /// touches on the screen shares pixels in the trail.
  bool storesScreenPixels(Size size) {
    if (isOnGpu) return true;
    final pixelRatio = _engine.devicePixelRatio;
    return Flut5SnapshotSize.current(_engine, size).isInPixelsOf(pixelRatio) &&
        Flut5SnapshotSize.best(_engine, size).isInPixelsOf(pixelRatio);
  }

  // ── What shines through ───────────────────────────────────────────────

  /// Takes into account that a frame has become part of the trail.
  void _noteCover(Flut5RenderQueue queue, {required bool isFilled}) {
    if (_isOpaque || _clearsPixels) return;
    if (queue.hasOpaqueFullCanvasBackground) {
      _becomesOpaque = true;
      return;
    }
    _transparency *= 1 - (queue.trailFadeColor?.a ?? 0);
    // WebGL keeps enough bits for it to get there by itself.
    if (isOnGpu && _transparency <= _leastTransparency ||
        isFilled && ++_filledFrames == _framesToFill) {
      _becomesOpaque = true;
    }
  }

  void _forgetCover() {
    _isOpaque = _becomesOpaque = false;
    _transparency = 1;
    _filledFrames = 0;
  }

  /// What to put behind the trail and the frame of [queue], to make up for what
  /// its 8 bits have left out: the colour of the background.
  ///
  /// Only for blend modes that would mix with what is behind the canvas. They
  /// would have every frame drawn twice, on the screen and for the trail.
  Paint? _fillingFor(Flut5RenderQueue queue) {
    if (!_mixesWithPage ||
        _clearsPixels ||
        _transparency > _leastTransparency) {
      return null;
    }
    final color = queue.trailFadeColor;
    if (color == null) return null;
    // An eighth of what is missing at first, then a seventh and so on.
    final framesLeft = _framesToFill - _filledFrames;
    return Paint()
      ..color = color.withValues(alpha: 1 / math.min(framesLeft, _firstShare))
      ..blendMode = BlendMode.dstOver;
  }

  // ── On the GPU ────────────────────────────────────────────────────────

  /// Draws [queue] over a trail that WebGL draws, if that can be done.
  bool _drawOnGpu(
    Canvas canvas,
    Size size,
    Flut5RenderQueue queue,
    Flut5ScreenFit fit,
  ) {
    final trail = _gpuTrail;
    if (trail == null) return false;
    final pixels = Flut5SnapshotSize.best(_engine, size);
    if (!_suitsGpu(size, fit, pixels) || trail.isOfOtherSize(size, pixels)) {
      trail.stop();
      return false;
    }
    if (!trail.isRunning && !_startOnGpu(trail, size, pixels, queue) ||
        !trail.add(queue)) {
      trail.noteFrameEnded();
      return false;
    }

    // What a frame draws past the edges of its canvas isn't in the trail.
    final reachesOut = fit != .full && trail.newFrameReachesOut;
    final isComplete = trail.showsNewFrame;
    final frame = isComplete && !reachesOut
        ? null
        : _record(size, (canvas) {
            final helped = Flut5BlendCanvas.over(
              canvas,
              _usedBlendModes,
              isOpaque: _isOpaque,
            );
            if (trail.drawNewFrame(helped)) return;
            queue.execute(canvas, isOpaque: _isOpaque);
          });
    final picture = trail.draw();
    if (!trail.isRunning) {
      if (frame != null) _shownPictures.add(frame);
      trail.noteFrameEnded();
      return false;
    }
    _noteCover(queue, isFilled: false);
    assert(isComplete == (picture?.lastFrame == trail.lastFrame));
    if (picture != null) {
      _dropStoredFrames(trail.lastFrame - picture.lastFrame - 1);
      _engine
        ..beginFrameSnapshotCapture(picture.image.width, picture.image.height)
        ..completeFrameSnapshotCapture(
          picture.image,
          size,
          _engine.frameSnapshotEpoch,
          recordCost: false,
        );
    }
    _engine
      ..noteFramesPerSnapshot(1)
      ..noteTrailBatchPending(!isComplete);
    if (isComplete) {
      if (frame != null) _shownPictures.add(frame);
      _showSnapshot(canvas, size, frame: frame, isOnSurface: true);
    } else {
      _showsLatePicture = trail.isHeavy && _canBeLate;
      if (_showsLatePicture) {
        _showSnapshot(canvas, size, frame: _lateFrame, isOnSurface: true);
      } else {
        if (!queue.hasOpaqueFullCanvasBackground) _drawTrail(canvas, size);
        canvas.drawPicture(frame!);
      }
      _unstoredFrames.add(frame!);
      if (reachesOut) _framesReachingOut.add(frame);
    }
    trail.noteFrameEnded();
    return true;
  }

  /// The lowest frame rate at which nobody sees that a picture is a frame late.
  static const int _lateFrameRate = 30;

  bool get _canBeLate =>
      _engine.frameSnapshot != null &&
      _engine.isLooping &&
      (_engine.frameRateCap ?? _lateFrameRate) >= _lateFrameRate;

  /// Whether this frame's trail can be drawn by WebGL: with the pixels of the
  /// screen, and without settings that ask for something else.
  bool _suitsGpu(Size size, Flut5ScreenFit fit, Flut5SnapshotSize pixels) =>
      fit.isExact &&
      Flut5ShapeMesh.canDraw &&
      _engine.frameSnapshotInterval == 1 &&
      _engine.frameSnapshotBatchFrames == null &&
      !_engine.useSyncSnapshotCapture &&
      !Flut5WideGamut.isUsed &&
      !_mixesWithPage &&
      pixels.isInPixelsOf(_engine.devicePixelRatio);

  /// Has [trail] go on from the snapshot. That has to be up to date.
  bool _startOnGpu(
    Flut5GpuTrail trail,
    Size size,
    Flut5SnapshotSize pixels,
    Flut5RenderQueue queue,
  ) {
    if (!trail.suits(queue) ||
        !trail.canStart(pixels) ||
        !trail.prepare(queue)) {
      return false;
    }
    final snapshot = _engine.frameSnapshot;
    if (_isStoring ||
        _unstoredFrames.isNotEmpty ||
        snapshot != null && _engine.frameSnapshotLogicalSize != size) {
      return false;
    }
    _stopTimingFrames();
    _chain?.end();
    trail.start(snapshot, size: size, pixels: pixels);
    return true;
  }

  /// Has a snapshot that replays the ones before it make way for its [pixels].
  ///
  /// It stays on the screen until the GPU trail has its first picture. In the
  /// meantime the pixels of images are read, a lot of them at times, which push
  /// what the GPU has drawn out of its memory. Drawing the whole chain again is
  /// more than the renderer can take, see [pictureImagesReplay].
  void _flattenSnapshot(ui.Image snapshot, Uint8List pixels) {
    final width = snapshot.width, height = snapshot.height;
    ui.decodeImageFromPixels(pixels, width, height, .rgba8888, (flat) {
      final size = _engine.frameSnapshotLogicalSize;
      if (size == null || !identical(_engine.frameSnapshot, snapshot)) {
        flat.dispose();
        return;
      }
      _engine.setFrameSnapshot(flat, size);
    });
  }

  /// Drops the unstored frames except the [newest] ones.
  void _dropStoredFrames(int newest) {
    final int stored = _unstoredFrames.length - math.max(newest, 0);
    if (stored <= 0) return;
    if (_lateFrame case final frame?) _shownPictures.add(frame);
    _lateFrame = null;
    for (final frame in _unstoredFrames.take(stored)) {
      if (_lateFrame case final older?) _shownPictures.add(older);
      _lateFrame = frame;
    }
    _unstoredFrames.removeRange(0, stored);
    if (!_framesReachingOut.contains(_lateFrame)) {
      _shownPictures.add(_lateFrame!);
      _lateFrame = null;
    }
    _framesReachingOut.retainAll(_unstoredFrames);
  }

  /// Whether the next snapshot can take the place of the frame on the screen:
  /// it has the very pixels the frame would have had there.
  bool _canShowSnapshot(Size size, Flut5ScreenFit fit) {
    if (_isCanvasKit || !fit.isExact || _losesPictures) return false;
    // It holds neither colours beyond sRGB nor what is behind the canvas.
    if (Flut5WideGamut.isUsed || _mixesWithPage) return false;
    final batchFrames = _engine.frameSnapshotBatchFrames ?? 1;
    return batchFrames == 1 &&
        _engine.effectiveFrameSnapshotInterval <= 1 &&
        !_isStoring &&
        Flut5SnapshotSize.best(
          _engine,
          size,
        ).isInPixelsOf(_engine.devicePixelRatio);
  }

  /// Whether the next snapshot has to wait for the ones before.
  bool get _isStoring =>
      _engine.isFrameSnapshotInFlight || (_chain?.isFull ?? false);

  /// Whether one more frame can wait for a chain that [Flut5TrailChain.isFull].
  bool get _canWaitForGpu =>
      _chain != null && _unstoredFrames.length < _mostWaitingFrames;

  /// iOS keeps apps in the background from the GPU. A picture stored there
  /// comes out empty, and the trail would be lost with it.
  static bool get _losesPictures {
    if (defaultTargetPlatform != TargetPlatform.iOS) return false;
    final state = SchedulerBinding.instance.lifecycleState;
    return state != null && state != AppLifecycleState.resumed;
  }

  /// Whether the frame uses a blend mode where what is behind the canvas
  /// shines through: it has to be there for the colours to mix with.
  bool get _mixesWithPage => !_isOpaque && _usedBlendModes != _plainMode;

  /// Whether the frame uses a blend mode that can take away from the pixels
  /// it is drawn on.
  bool get _clearsPixels => _usedBlendModes & Flut5BlendModes.clearing != 0;

  int get _usedBlendModes => _engine.renderQueue.usedBlendModes;
  static final int _plainMode = Flut5BlendModes.bitOf(BlendMode.srcOver);

  /// Shows the snapshot, which already holds the new frame. Pass that [frame]
  /// if there may be a part of it outside of the canvas.
  void _showSnapshot(
    Canvas canvas,
    Size size, {
    required ui.Picture? frame,
    bool isOnSurface = false,
  }) {
    _engine.noteFrameSnapshotShown(true, isOnSurface: isOnSurface);
    var shown = Offset.zero & size;
    _withSnapshot(_engine, (snapshot) {
      snapshot.copyTo(canvas);
      shown = Offset.zero & snapshot.size;
    });
    if (frame == null) return;
    // A frame may draw past the edges of its canvas. The snapshot ends there.
    canvas
      ..save()
      ..clipRect(shown, clipOp: ui.ClipOp.difference, doAntiAlias: false)
      ..drawPicture(frame)
      ..restore();
  }

  /// Draws the frame without its background over the layer that shows the
  /// snapshot, see [Flut5Engine.useLayeredTrails].
  void _drawLayeredFrame(Canvas canvas, Size size, Flut5RenderQueue queue) {
    _drawSyntheticFade(canvas, queue);
    if (!_isOnInterval || _isStoring) {
      if (_isOnInterval && _canWaitForGpu) {
        _unstoredFrames.add(_record(size, queue.execute));
      } else if (_isOnInterval) {
        _engine.noteFrameSnapshotDropped();
      }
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
  int _framesPerSnapshotFor(Flut5RenderQueue queue) {
    if (_engine.useSyncSnapshotCapture ||
        _engine.effectiveFrameSnapshotInterval > 1 ||
        !_canWaitToBeStored(queue)) {
      return 1;
    }
    final configured = _engine.frameSnapshotBatchFrames;
    if (configured != null) return configured;
    if (!_isCanvasKit) return 1;
    // The resolution first. It is then the one the sketch has at a frame rate,
    // and a finer snapshot, which takes longer to store, doesn't look like a
    // bad number of frames.
    if (_engine.frameSnapshotCalibrating) return 1;
    if (_calibrationRun != _engine.frameSnapshotCalibrationRun) {
      _calibrationRun = _engine.frameSnapshotCalibrationRun;
      _planner.reset();
    }
    final frameRate = _engine.frameRateCap;
    _planner.frameIntervalMs = frameRate == null ? null : 1000 / frameRate;
    _timeThisFrame();
    return _planner.framesPerSnapshot;
  }

  /// Whether a frame looks the same before it is stored as it does after.
  ///
  /// Until then it is drawn on the page itself, where some blend modes mix with
  /// what is behind the canvas. A background that fades the trail soon covers
  /// that.
  bool _canWaitToBeStored(Flut5RenderQueue queue) {
    final fade = queue.trailFadeColor;
    return (fade != null && fade.a > 0) || !_mixesWithPage;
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
  ///
  /// Returns whether it is there already, as it has to be when it [isShown].
  bool _storeSnapshot(
    Size size, {
    required bool keepsOldOne,
    void Function(Canvas canvas)? drawOnTop,
    bool isShown = false,
  }) {
    final chain = _chain;
    // Links of a chain take no longer to store the finer they are.
    final target = isShown || chain != null
        ? Flut5SnapshotSize.best(_engine, size)
        : Flut5SnapshotSize.current(_engine, size);
    if (chain != null && drawOnTop != null) {
      _unstoredFrames.add(_record(size, drawOnTop));
      drawOnTop = null;
    }
    if (!keepsOldOne) chain?.restart();
    final picture = _recordSnapshot(target, (canvas) {
      if (keepsOldOne && !(chain?.drawCopy(canvas, target) ?? false)) {
        _drawSnapshotInto(canvas, target, size);
      }
      _unstoredFrames.forEach(canvas.drawPicture);
      drawOnTop?.call(canvas);
    });
    final frames = _unstoredFrames.toList();
    _unstoredFrames.clear();
    _engine
      ..noteTrailBatchPending(false)
      ..beginFrameSnapshotCapture(
        target.width,
        target.height,
        appliedResolutionRatio: target.appliedRatio,
        floorResolutionRatio: target.floorRatio,
      );
    if (!isShown && chain == null && !_engine.useSyncSnapshotCapture) {
      (frames.length > 1 ? _framesBeingStored : _shownPictures).addAll(frames);
      _storeLater(picture, target, size);
      return false;
    }
    final isStored = _storeNow(picture, target, size);
    final isKept =
        isStored && (chain?.add(_engine.frameSnapshot!, frames) ?? false);
    if (!isKept) _shownPictures.addAll(frames);
    return isStored;
  }

  /// Stores [picture] in this frame. Returns whether that worked.
  ///
  /// The handle is there at once and the raster thread fills it during this
  /// frame. So the snapshot is current on the next frame, and the in-flight
  /// gate, which is what keeps captures from piling up, never trips.
  bool _storeNow(ui.Picture picture, Flut5SnapshotSize target, Size size) {
    ui.Image? image;
    try {
      image = Flut5PictureImages.noteMade(
        picture.toImageSync(target.width, target.height),
      );
    } catch (_) {
      image = null;
    }
    _shownPictures.add(picture);
    // The time that took says nothing about the cost of the capture, so the
    // throttle must not see it.
    _engine.completeFrameSnapshotCapture(
      image,
      size,
      _engine.frameSnapshotEpoch,
      recordCost: false,
    );
    return image != null;
  }

  /// Stores [picture] while the sketch runs on.
  void _storeLater(ui.Picture picture, Flut5SnapshotSize target, Size size) {
    final epoch = _engine.frameSnapshotEpoch;
    void complete(ui.Image? image) {
      picture.dispose();
      _shownPictures.addAll(_framesBeingStored);
      _framesBeingStored.clear();
      _engine.completeFrameSnapshotCapture(image, size, epoch);
    }

    picture
        .toImage(target.width, target.height)
        .then(Flut5PictureImages.noteMade)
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
  static void drawSnapshot(
    Canvas canvas,
    Flut5Engine engine, {
    required double pixelRatio,
  }) => _withSnapshot(engine, (snapshot) {
    final upscale = snapshot.upscaleAt(pixelRatio);
    snapshot.drawOn(
      canvas,
      engine.effectiveFrameSnapshotFilterQuality(upscaleRatio: upscale),
    );
  });

  /// Draws the snapshot as the bottom of a new one of [target]'s size.
  void _drawSnapshotInto(Canvas canvas, Flut5SnapshotSize target, Size size) =>
      _withSnapshot(_engine, (snapshot) {
        if (snapshot.matches(
          size,
          width: target.width,
          height: target.height,
        )) {
          snapshot.copyTo(canvas);
        } else {
          drawSnapshot(canvas, _engine, pixelRatio: target.scaleX);
        }
      });

  /// Has [draw] draw [engine]'s snapshot, if there is one. Where the GPU had no
  /// room to store it, the trail starts over.
  static void _withSnapshot(
    Flut5Engine engine,
    void Function(Flut5TrailPicture snapshot) draw,
  ) {
    final image = engine.frameSnapshot;
    final size = engine.frameSnapshotLogicalSize;
    if (image == null || size == null) return;
    try {
      draw(
        Flut5TrailPicture(image, size, screenRatio: engine.devicePixelRatio),
      );
    } on ui.PictureRasterizationException {
      engine.clearFrameSnapshot();
    }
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
    _forgetCover();
    _dropKeptFrames();
    _chain?.restart();
    _gpuTrail?.end();
  }

  void _dropKeptFrames() {
    for (final frame in _framesBeingStored.followedBy(_unstoredFrames)) {
      frame.dispose();
    }
    _framesBeingStored.clear();
    _unstoredFrames.clear();
    _framesReachingOut.clear();
    _lateFrame?.dispose();
    _lateFrame = null;
  }
}
