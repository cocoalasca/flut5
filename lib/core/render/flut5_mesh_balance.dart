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
/// the other isn't, this tries how long it takes without meshes, and stays with
/// what is faster.
///
/// It changes its mind rarely: edges come out a little different in meshes.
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

  /// Meshes that take less than this, in milliseconds, aren't worth a trial,
  /// nor is a way that saves less than this share.
  static const double _leastMs = 0.5;
  static const double _leastShare = 0.1;

  /// Windows between two trials, at first and at most.
  static const int _firstRest = 20;
  static const int _longestRest = 640;

  /// Whether to draw with meshes now.
  bool get usesMeshes => _stage == _Stage.meshes;
  _Stage _stage = _Stage.meshes;

  /// Milliseconds it took lately to draw what is in the queues, and how long
  /// each thread worked on a frame.
  final List<double> _replayMs = [];
  final List<double> _appMs = [];
  final List<double> _drawingMs = [];
  int _leftOut = _framesToLeaveOut;

  /// Milliseconds that the last way took, for the one after to be compared with.
  double _replayBefore = 0;
  double _drawingBefore = 0;

  int _windowsToRest = 0;
  int _nextRest = _firstRest;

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
    final isHeldUp = isDrawingSlower && drawing > _drawingBefore * _heldUp;
    switch (_stage) {
      case _Stage.meshes:
        if (_windowsToRest > 0) {
          _windowsToRest--;
        } else if (app > _busyMs && !isDrawingSlower && replay > _leastMs) {
          _replayBefore = replay;
          _drawingBefore = drawing;
          _goTo(_Stage.trial);
        }
      case _Stage.trial:
        if (isHeldUp || replay > _replayBefore * (1 - _leastShare)) {
          _rest();
        } else {
          _stage = _Stage.calls;
          _drawingBefore = drawing;
        }
      case _Stage.calls:
        // What the sketch does may have changed since the trial.
        final hasTime = isDrawingSlower && app < _busyMs;
        if (hasTime || isHeldUp || replay > _replayBefore) _rest();
    }
  }

  /// Goes back to meshes for a while, a longer one each time.
  void _rest() {
    _goTo(_Stage.meshes);
    _windowsToRest = _nextRest;
    _nextRest = _nextRest * 2 > _longestRest ? _longestRest : _nextRest * 2;
  }

  void _goTo(_Stage stage) {
    _stage = stage;
    _leftOut = _framesToLeaveOut;
  }

  static double _middleOf(List<double> values) {
    values.sort();
    return values[values.length ~/ 2];
  }
}

enum _Stage() {
  meshes,
  trial,
  calls,
}
