import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'flut5_trail_pace.dart';

/// Makes sure that the GPU keeps up with the snapshots of a trail, where these
/// go on replaying what they were made from (see [pictureImagesReplay]).
///
/// A worker next to the app draws the pictures there, and leaves out frames it
/// has no time for, or that nothing shows. Nothing can be left out of a trail:
/// each snapshot draws the one before, and too many at once are more than the
/// worker can take.
///
/// So every now and then it is asked for a pixel of a snapshot. It has to draw
/// that one to answer. From then on the snapshot is pixels on the GPU, and the
/// next one only copies them.
class Flut5TrailFence(
  final void Function() _onCaughtUp, {

  /// Asks the worker for a pixel of a snapshot, and completes with its answer.
  final Future<void> Function(ui.Image snapshot) _askForPixel = _readPixel,

  /// The time in milliseconds, for tests.
  final double Function()? _clock,
}) {
  /// Snapshots per question. To answer, the worker waits for the GPU and
  /// resizes the canvas it draws on.
  static const int _snapshotsPerQuestion = 4;

  /// Questions that may be open before the sketch has to wait.
  static const int _mostOpen = 2;

  /// Snapshots that may be drawn one inside the other. More overflow the stack
  /// of the worker: about twenty, but only twelve while a page starts, when the
  /// GPU's programs are still being compiled on top of them. What lies next to
  /// the stack is overwritten then, and the page freezes or stays empty.
  static const int _mostUndrawn = _snapshotsPerQuestion * _mostOpen;

  /// Milliseconds a sketch waits for a worker that doesn't answer.
  static const double _longestWait = 2000;

  static const Rect _pixel = Rect.fromLTWH(0, 0, 1, 1);
  static final Paint _copyPaint = Paint();

  late final Flut5TrailPace _pace = Flut5TrailPace(clock: _clock);

  final Stopwatch _stopwatch = Stopwatch()..start();
  double get _now => _clock?.call() ?? _stopwatch.elapsedMicroseconds / 1000;

  /// How many snapshots were added, asked for a pixel of, and drawn.
  int _added = 0;
  int _asked = 0;
  int _drawn = 0;

  int _openQuestions = 0;
  double _lastAskedAt = 0;

  /// Goes up when the trail is over, and with it the open questions.
  int _trail = 0;

  /// Milliseconds a frame takes to draw, once known.
  double? get frameMs => _pace.frameMs;

  /// Whether one more snapshot would be one too many. It takes a sketch that
  /// doesn't [wait], or a worker that doesn't answer, to get there.
  bool get isFull => _added - _drawn >= _mostUndrawn;

  /// How long to wait with the next frame, or with the one [afterNext], unless
  /// the worker catches up before.
  Duration wait({required bool afterNext}) {
    final asksNext = afterNext && _added + 1 - _asked >= _snapshotsPerQuestion;
    if (_openQuestions + (asksNext ? 1 : 0) < _mostOpen) {
      return afterNext ? _pace.waitAfterNext : _pace.wait;
    }
    final waited = asksNext ? 0 : _now - _lastAskedAt;
    return Duration(milliseconds: math.max(0, _longestWait - waited).ceil());
  }

  /// Takes in the next [snapshot].
  void add(ui.Image snapshot) {
    _added++;
    _pace.frameAdded();
    if (_added - _asked >= _snapshotsPerQuestion) _ask(snapshot);
  }

  /// Forgets the snapshots: the trail is over.
  void reset() {
    if (_added == 0) return;
    _trail++;
    _added = 0;
    _asked = 0;
    _drawn = 0;
    _openQuestions = 0;
    _pace.reset();
  }

  void _ask(ui.Image snapshot) {
    _asked = _added;
    _openQuestions++;
    _lastAskedAt = _now;
    final trail = _trail;
    final upTo = _added;
    void answered(Object? _) {
      if (trail == _trail) _noteDrawn(upTo);
    }

    _askForPixel(snapshot).then(answered, onError: answered);
  }

  void _noteDrawn(int upTo) {
    _pace.framesDrawn(upTo - _drawn);
    _drawn = math.max(_drawn, upTo);
    _openQuestions--;
    if (_openQuestions == _mostOpen - 1) _onCaughtUp();
  }

  static Future<void> _readPixel(ui.Image snapshot) async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(snapshot, _pixel, _pixel, _copyPaint);
    final picture = recorder.endRecording();
    final pixel = picture.toImageSync(1, 1);
    picture.dispose();
    try {
      await pixel.toByteData();
    } finally {
      pixel.dispose();
    }
  }
}
