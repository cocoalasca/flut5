import 'dart:collection';
import 'dart:math' as math;

/// Keeps a sketch with a trail from running ahead of the worker that draws its
/// pictures next to the app (see [pictureImagesReplay]).
///
/// Each frame is part of the trail, so none can be skipped. A sketch that runs
/// ahead gets no faster, only uneven.
///
/// The worker tells only now and then how far it has got. In between this
/// reckons when it will be done with the frames it has, by what frames took so
/// far.
class Flut5TrailPace({
  /// The time in milliseconds, for tests.
  final double Function()? _clock,
}) {
  /// Frames the worker should have left when the next one is begun.
  static const double _framesAhead = 1.5;

  /// How much a new measurement counts.
  static const double _weight = 0.3;

  /// Waits that aren't worth it: the next display frame would come too late.
  static const double _shortestWait = 2;

  /// When the frames were added that the worker may still have to draw, oldest
  /// first.
  final ListQueue<double> _addedAt = ListQueue();

  /// When it was done with the one before them.
  double _doneAt = 0;

  final Stopwatch _stopwatch = Stopwatch()..start();
  double get _now => _clock?.call() ?? _stopwatch.elapsedMicroseconds / 1000;

  /// Milliseconds a frame takes to draw, once known.
  double? get frameMs => _frameMs;
  double? _frameMs;

  /// Notes that a frame was handed to the worker.
  void frameAdded() => _addedAt.add(_now);

  /// Notes that the worker is done with the [count] oldest frames.
  void framesDrawn(int count) {
    if (count <= 0) return;
    final ms = _measure(count);
    final known = _frameMs;
    _frameMs = known == null ? ms : known + (ms - known) * _weight;
    for (var i = 0; i < count; i++) {
      _addedAt.removeFirst();
    }
    _doneAt = _now;
  }

  /// Forgets all frames, and what they took.
  void reset() {
    _addedAt.clear();
    _frameMs = null;
  }

  /// How long to wait with the next frame.
  Duration get wait => _waitUntil(_doneBy);

  /// How long to wait with the frame after one that is handed over now.
  Duration get waitAfterNext =>
      _waitUntil(math.max(_doneBy, _now) + (_frameMs ?? 0));

  /// When the worker will be done with all frames it has.
  double get _doneBy {
    final frameMs = _frameMs ?? 0;
    var doneBy = _doneAt;
    for (final addedAt in _addedAt) {
      doneBy = math.max(doneBy, addedAt) + frameMs;
    }
    return doneBy;
  }

  /// How long to wait so that the worker, done at [doneBy], has just enough
  /// left.
  Duration _waitUntil(double doneBy) {
    final frameMs = _frameMs;
    if (frameMs == null) return Duration.zero;
    final ms = doneBy - _framesAhead * frameMs - _now;
    if (ms < _shortestWait) return Duration.zero;
    return Duration(microseconds: (ms * 1000).round());
  }

  /// What each of the [count] oldest frames took, which are done just now. The
  /// worker began with a frame when it got it, or when it was done with the one
  /// before.
  double _measure(int count) {
    final now = _now;
    var ms = (now - _doneAt) / count;
    var left = count;
    for (final addedAt in _addedAt.take(count)) {
      ms = math.min(ms, (now - addedAt) / left);
      left--;
    }
    return ms;
  }
}
