import 'dart:math' as math;

/// Picks the display frames a sketch draws on, and tells how long its ticker
/// can sleep in between.
///
/// Flutter renders the whole scene again on every display frame a ticker asks
/// for, whether or not anything was painted on it. A sketch held at 60 fps on
/// a 120 Hz display would be rendered twice each time it draws. So the ticker
/// sleeps through the display frames the sketch doesn't draw on, and no other
/// work is done on them either.
///
/// The cap is passed with every question, so a sketch can change its frame
/// rate at any time: the next draw is then due one interval of the new rate
/// after the last one was.
class Flut5FramePacer() {
  /// How early a display frame may come and still count as on time.
  static const Duration _tolerance = Duration(microseconds: 2000);

  /// Display frames timed before their rate is known.
  static const int _gapsPerMeasurement = 5;

  /// Draws after which the display is timed again: the window may have moved
  /// to another one.
  static const int _drawsPerMeasurement = 256;

  /// Draws to stay awake for after oversleeping, doubled each time up to the
  /// most, and how many times to wake in time before starting over.
  static const int _fewestDrawsAwake = 32;
  static const int _mostDrawsAwake = 512;
  static const int _wakesToStartOver = 64;

  /// When the last draw was due, on the ticker's clock; `null` before the
  /// first.
  Duration? _lastDue;

  Duration? _lastTick;
  final List<int> _gapsMicros = [];
  int _displayIntervalMicros = 0;
  int _drawsSinceMeasured = 0;

  /// The latest the display frame the ticker sleeps towards can come.
  Duration? _wakesBy;
  int _wakesInTime = 0;
  int _drawsToStayAwake = 0;
  int _nextDrawsAwake = _fewestDrawsAwake;

  /// Starts over, as when a stopped sketch loops again.
  void reset() {
    _lastDue = null;
    _lastTick = null;
    _wakesBy = null;
  }

  /// Tells that the ticker sleeps for another reason than the cap: when it
  /// wakes says nothing about the display then.
  void pause() {
    _lastTick = null;
    _wakesBy = null;
  }

  /// Whether a sketch held at [cap] frames per second (`null` for none) draws
  /// on the display frame at [elapsed].
  ///
  /// It draws on the first one to reach an absolute due time, which moves on
  /// by a whole interval per draw. Timing from the last draw instead would
  /// drop display frames that come a hair early, and halve the rate of a cap
  /// that matches the display. A sketch that fell behind doesn't catch up.
  bool drawsAt(Duration elapsed, double? cap) {
    _checkWake(elapsed);
    _timeDisplay(elapsed);
    final due = _nextDue(cap);
    if (due == null) {
      _lastDue = elapsed;
      return true;
    }
    if (elapsed + _tolerance < due) return false;
    _lastDue = due + _intervalOf(cap!) > elapsed ? due : elapsed;
    _drawsSinceMeasured++;
    if (_drawsToStayAwake > 0) _drawsToStayAwake--;
    return true;
  }

  /// How long from now, the display frame at [elapsed], the ticker of a
  /// sketch held at [cap] can sleep: through every display frame that comes
  /// too early to draw on, waking soon enough to ask for the one after. Zero
  /// when the very next one will do.
  Duration sleepAfter(Duration elapsed, double? cap) {
    final display = _displayIntervalMicros;
    final due = _nextDue(cap);
    if (display == 0 || due == null || _drawsToStayAwake > 0) {
      return Duration.zero;
    }
    final untilDue = (due - _tolerance - elapsed).inMicroseconds;
    final early = untilDue ~/ display;
    if (early < 1) return Duration.zero;
    final sleep = math.min(early * display + display ~/ 4, untilDue);
    _lastTick = null;
    _wakesBy = elapsed + Duration(microseconds: sleep + display * 5 ~/ 4);
    return Duration(microseconds: sleep);
  }

  /// When the next draw is due at [cap] frames per second, or `null` when
  /// any display frame will do.
  Duration? _nextDue(double? cap) {
    final last = _lastDue;
    if (last == null || cap == null || cap <= 0) return null;
    return last + _intervalOf(cap);
  }

  static Duration _intervalOf(double cap) =>
      Duration(microseconds: (1e6 / cap).round());

  /// Notices a sleep that ended too late, because the draw before it took
  /// longer than the sleep. There was no display frame to sleep through then,
  /// and the next draw had to wait for one more. So the ticker stays awake
  /// for a while: what it asks for is answered the moment a long draw ends.
  void _checkWake(Duration elapsed) {
    final latest = _wakesBy;
    if (latest == null) return;
    _wakesBy = null;
    if (elapsed <= latest) {
      _wakesInTime++;
      if (_wakesInTime >= _wakesToStartOver) {
        _nextDrawsAwake = _fewestDrawsAwake;
      }
      return;
    }
    _wakesInTime = 0;
    _drawsToStayAwake = _nextDrawsAwake;
    _nextDrawsAwake = math.min(_nextDrawsAwake * 2, _mostDrawsAwake);
  }

  void _timeDisplay(Duration elapsed) {
    if (_drawsSinceMeasured >= _drawsPerMeasurement) _forgetDisplay();
    final last = _lastTick;
    _lastTick = elapsed;
    if (last == null) return;
    final gap = (elapsed - last).inMicroseconds;
    // Two ticks at one time say nothing; no display is that fast.
    if (gap < 1000) return;
    if (_displayIntervalMicros > 0) {
      if (gap * 4 >= _displayIntervalMicros * 3) return;
      // Faster than it seemed: draws long enough to hide every other display
      // frame have become shorter.
      _forgetDisplay();
    }
    _gapsMicros.add(gap);
    if (_gapsMicros.length < _gapsPerMeasurement) return;
    // The median: a long frame makes a gap several display frames wide.
    _gapsMicros.sort();
    _displayIntervalMicros = _gapsMicros[_gapsPerMeasurement ~/ 2];
  }

  void _forgetDisplay() {
    _drawsSinceMeasured = 0;
    _displayIntervalMicros = 0;
    _gapsMicros.clear();
  }
}
