import 'dart:ui' as ui;

/// Chooses how many frames of a trail share one stored picture, by trying it
/// out.
///
/// CanvasKit stores a picture by reading its pixels back from the GPU, and
/// everything waits for that. Storing one only every few frames saves most of
/// the wait, but the frames in between have to be drawn again and again. Which
/// of the two costs more depends on the sketch and on the machine, and part of
/// it hides in the time the GPU takes, so whole frames are timed.
///
/// The search starts with a picture per frame and doubles the number while
/// frames get faster. It ends at a number that is faster than both its double
/// and its half, each timed after it: a sketch may speed up on its own in the
/// meantime, as one does while its glyphs are being cached, and then the
/// number tried last looks better than it is. The search starts again from
/// where it ended when the sketch starts to take a different amount of time.
///
/// The frame that stores a picture takes longer than the others. So a sketch
/// that keeps to a frame rate runs most evenly with a picture per frame, and
/// there is only a search if its frames take too long for that.
class Flut5TrailPlanner() {
  static const int _mostFramesPerSnapshot = 8;

  /// Frames left out of the timing at the start, while everything warms up,
  /// and after each change.
  static const int _warmUpFrames = 8;
  static const int _settlingFrames = 4;

  /// Frames timed before a verdict: three rounds, of which the middle one
  /// counts, so that one pause can't decide it. A round holds as many stored
  /// pictures whichever number is being tried.
  static const int _framesPerRound = _mostFramesPerSnapshot;
  static const int _framesPerWindow = 3 * _framesPerRound;

  /// How much shorter frames have to get for a change to count.
  static const double _worthwhile = 0.97;

  /// How far the time per frame may drift before the search starts again.
  static const double _heavier = 1.3;
  static const double _lighter = 0.7;

  /// How much of its time a frame may take to be on time: the browser needs
  /// some as well.
  static const double _onTime = 0.95;

  /// The time between two frames of a sketch that keeps to a frame rate, or
  /// `null` for one that runs as fast as it can.
  double? get frameIntervalMs => _frameIntervalMs;
  double? _frameIntervalMs;
  set frameIntervalMs(double? value) {
    if (value == _frameIntervalMs) return;
    _frameIntervalMs = value;
    reset();
  }

  /// How many frames share a snapshot.
  int get framesPerSnapshot => _framesPerSnapshot;
  int _framesPerSnapshot = 1;

  /// The fastest number so far, and what a frame takes with it, or `null` if
  /// no other had to be tried.
  int _best = 1;
  double? _bestMs;

  /// Whether the search is still going on.
  bool _isSearching = true;
  bool _triesMore = true;

  /// Whether the search has gone the other way since the best was timed.
  bool _hasTurned = false;

  /// Frames that were drawn the current way and aren't timed yet.
  final Set<int> _untimedFrames = {};
  int _framesToLeaveOut = _warmUpFrames;
  final List<double> _windowMs = [];

  /// Starts over, for a canvas that isn't the one that was timed.
  void reset() {
    _best = 1;
    _bestMs = null;
    _isSearching = true;
    _triesMore = true;
    _hasTurned = false;
    _change(to: 1);
    _framesToLeaveOut = _warmUpFrames;
  }

  /// Notes that the trail was drawn in the frame with this
  /// [ui.FrameData.frameNumber].
  void frameDrawn(int frameNumber) {
    // Times that never come, for example in a hidden window.
    if (_untimedFrames.length > 1000) _untimedFrames.clear();
    _untimedFrames.add(frameNumber);
  }

  /// Takes in how long frames took.
  void addTimings(List<ui.FrameTiming> timings) {
    for (final timing in timings) {
      if (!_untimedFrames.remove(timing.frameNumber)) continue;
      if (_framesToLeaveOut > 0) {
        _framesToLeaveOut--;
        continue;
      }
      final busy = timing.buildDuration + timing.rasterDuration;
      _windowMs.add(busy.inMicroseconds / 1000);
      if (_windowMs.length < _framesPerWindow) continue;
      final frameMs = _middleRoundMs();
      _windowMs.clear();
      _isSearching ? _judge(frameMs) : _watch(frameMs);
    }
  }

  /// Mean time of a frame in the middle one of the window's three rounds.
  double _middleRoundMs() {
    final rounds = <double>[];
    for (var start = 0; start < _framesPerWindow; start += _framesPerRound) {
      var sum = 0.0;
      for (var i = start; i < start + _framesPerRound; i++) {
        sum += _windowMs[i];
      }
      rounds.add(sum / _framesPerRound);
    }
    rounds.sort();
    return rounds[1];
  }

  /// Whether frames come in time, each with a picture of its own.
  bool _runsEvenly(double frameMs) {
    final intervalMs = _frameIntervalMs;
    return intervalMs != null &&
        _framesPerSnapshot == 1 &&
        frameMs <= intervalMs * _onTime;
  }

  /// Keeps the number being tried if it is faster, and tries the next one.
  void _judge(double frameMs) {
    if (_runsEvenly(frameMs)) {
      _best = 1;
      _bestMs = null;
      _isSearching = false;
      return;
    }
    final bestMs = _bestMs;
    if (bestMs != null && frameMs > bestMs * _worthwhile) {
      _turnOrSettle();
      return;
    }
    _best = _framesPerSnapshot;
    _bestMs = frameMs;
    _hasTurned = false;
    _tryNext();
  }

  /// Searches again when frames have become a lot heavier or lighter, or no
  /// longer come in time.
  void _watch(double frameMs) {
    if (_runsEvenly(frameMs)) return;
    final bestMs = _bestMs;
    if (bestMs == null) {
      _isSearching = true;
      _judge(frameMs);
      return;
    }
    final ratio = frameMs / bestMs;
    if (ratio > _lighter && ratio < _heavier) return;
    if (ratio < 1 && _frameIntervalMs != null) {
      // A picture per frame may do again.
      reset();
      return;
    }
    _bestMs = frameMs;
    // Drawing frames again costs more in a heavier sketch.
    _triesMore = ratio < 1;
    _hasTurned = false;
    _isSearching = true;
    _tryNext();
  }

  void _tryNext() {
    final next = _triesMore ? _best * 2 : _best ~/ 2;
    if (next < 1 || next > _mostFramesPerSnapshot) {
      _turnOrSettle();
    } else {
      _change(to: next);
    }
  }

  /// Goes the other way from the best so far, or stays with it if neither way
  /// is faster.
  void _turnOrSettle() {
    if (!_hasTurned) {
      _hasTurned = true;
      _triesMore = !_triesMore;
      _tryNext();
      return;
    }
    _isSearching = false;
    if (_framesPerSnapshot != _best) _change(to: _best);
  }

  void _change({required int to}) {
    _framesPerSnapshot = to;
    _untimedFrames.clear();
    _windowMs.clear();
    _framesToLeaveOut = _settlingFrames;
  }
}
