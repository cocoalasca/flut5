import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/scheduler.dart';

import 'flut5_render_worker_stub.dart'
    if (dart.library.js_interop) 'flut5_render_worker_web.dart'
    as platform;

/// Decides whether a page draws with meshes where Flutter has a thread of its
/// own for drawing, next to the one the app runs on.
///
/// A mesh takes a lot of work off the drawing thread, but the app's thread has
/// to put it together and copy it, number by number. That can take it a few
/// milliseconds longer than handing over the shapes one by one. The slower of
/// the two threads sets the frame rate. So while the app's thread is busy, and
/// the other isn't, this compares both ways, and stays with what is faster.
///
/// Edges come out a little different in meshes, and must not flicker. So it
/// compares them out of sight, see [wantsComparison], and changes its mind a few
/// times at most.
class Flut5MeshBalance() {
  /// The one of this page, or `null` where a single thread does it all: less
  /// work is always better there.
  static final Flut5MeshBalance? ofPage = platform.hasRenderWorker
      ? (Flut5MeshBalance().._listen())
      : null;

  /// Frames to judge by, and those to leave out after a change: they were on
  /// their way already.
  static const int framesPerWindow = 30;
  static const int _framesToLeaveOut = 6;

  /// Milliseconds from which the app's thread is busy. With less, both ways
  /// reach the frame rate of any display.
  static const double _busyMs = 6;

  /// How much longer than the app's thread, and than before, the drawing thread
  /// may take until it is the one that holds up the sketch.
  ///
  /// Its time alone doesn't tell: when it waits for the app or the display, that
  /// counts as well.
  static const double _heldUp = 1.1;

  /// Meshes that take less than this, in milliseconds, aren't worth comparing,
  /// nor is a way that saves less than this share.
  static const double _leastMs = 0.5;
  static const double _leastShare = 0.1;

  /// Comparisons to decide by, and frames from one to the next: each makes its
  /// frame longer. More apart, a busy sketch would start slower than it has to.
  static const int _comparisonsNeeded = 3;
  static const int _framesBetweenComparisons = 4;

  /// Windows between two decisions, at first and at most.
  static const int _firstRest = 20;
  static const int _longestRest = 640;

  /// How often it may find that going without meshes was a mistake. Then it
  /// stays with them for good.
  static const int _mostReturns = 2;

  /// Whether to draw with meshes now.
  bool get usesMeshes => _usesMeshes;
  bool _usesMeshes = true;

  /// Whether the next queue should be drawn once more without meshes, where
  /// nobody sees it, for [addComparison].
  bool get wantsComparison => _wantsComparison;
  bool _wantsComparison = false;

  /// Frames until it compares again, or 0 if it doesn't.
  int _framesToComparison = 0;

  bool get _isComparing => _wantsComparison || _framesToComparison > 0;

  /// Milliseconds that the same queue took with meshes and without.
  final List<double> _meshMs = [];
  final List<double> _callsMs = [];

  /// Milliseconds it took lately to draw what is in the queues, and how long
  /// each thread worked on a frame.
  final List<double> _replayMs = [];
  final List<double> _appMs = [];
  final List<double> _drawingMs = [];
  int _leftOut = _framesToLeaveOut;

  /// Milliseconds that meshes took when it left them, and the drawing thread in
  /// the window before.
  double _replayBefore = 0;
  double _drawingBefore = 0;

  int _windowsToRest = 0;
  int _nextRest = _firstRest;
  int _returns = 0;

  void _listen() => SchedulerBinding.instance.addTimingsCallback(_addTimings);

  void _addTimings(List<FrameTiming> timings) {
    for (final timing in timings) {
      addFrame(
        appMs: timing.buildDuration.inMicroseconds / 1000,
        drawingMs: timing.rasterDuration.inMicroseconds / 1000,
      );
    }
  }

  /// Notes that the app's thread took [ms] to draw a queue whose shapes could
  /// go into meshes.
  void addReplay(double ms) {
    if (_replayMs.length < framesPerWindow) _replayMs.add(ms);
    if (_framesToComparison > 0 && --_framesToComparison == 0) {
      _wantsComparison = true;
    }
  }

  /// Notes how long the same queue took both ways.
  void addComparison({required double meshMs, required double callsMs}) {
    _wantsComparison = false;
    _meshMs.add(meshMs);
    _callsMs.add(callsMs);
    if (_meshMs.length < _comparisonsNeeded) {
      _framesToComparison = _framesBetweenComparisons;
    } else {
      _decide();
    }
  }

  /// Notes how long each thread worked on a frame.
  @visibleForTesting
  void addFrame({required double appMs, required double drawingMs}) {
    if (_leftOut > 0) {
      if (--_leftOut == 0) _replayMs.clear();
      return;
    }
    _appMs.add(appMs);
    _drawingMs.add(drawingMs);
    if (_appMs.length < framesPerWindow) return;
    // Without such a queue there is nothing to decide.
    if (_replayMs.length >= framesPerWindow ~/ 2) _judge();
    _replayMs.clear();
    _appMs.clear();
    _drawingMs.clear();
  }

  void _judge() {
    final replay = _middleOf(_replayMs);
    final app = _middleOf(_appMs);
    final drawing = _middleOf(_drawingMs);
    final isDrawingSlower = drawing > app * _heldUp;
    if (!_usesMeshes) {
      if (isDrawingSlower && drawing > _drawingBefore * _heldUp ||
          replay > _replayBefore) {
        _returnToMeshes();
      }
      _drawingBefore = drawing;
    } else if (_windowsToRest > 0) {
      _windowsToRest--;
    } else if (_returns == _mostReturns ||
        app <= _busyMs ||
        isDrawingSlower ||
        replay <= _leastMs) {
      _forgetComparisons();
    } else if (!_isComparing) {
      _drawingBefore = drawing;
      _wantsComparison = true;
    }
  }

  void _decide() {
    final mesh = _middleOf(_meshMs);
    if (_middleOf(_callsMs) < mesh * (1 - _leastShare)) {
      _replayBefore = mesh;
      _goTo(usesMeshes: false);
    } else {
      _rest();
    }
    _forgetComparisons();
  }

  void _returnToMeshes() {
    _returns++;
    _goTo(usesMeshes: true);
    _rest();
  }

  /// Leaves things as they are for a while, a longer one each time.
  void _rest() {
    _windowsToRest = _nextRest;
    _nextRest = _nextRest * 2 > _longestRest ? _longestRest : _nextRest * 2;
  }

  void _goTo({required bool usesMeshes}) {
    _usesMeshes = usesMeshes;
    _leftOut = _framesToLeaveOut;
    _appMs.clear();
    _drawingMs.clear();
  }

  void _forgetComparisons() {
    _wantsComparison = false;
    _framesToComparison = 0;
    _meshMs.clear();
    _callsMs.clear();
  }

  static double _middleOf(List<double> values) {
    values.sort();
    return values[values.length ~/ 2];
  }
}
