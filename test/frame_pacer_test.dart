// A capped sketch draws at the cap on displays of any rate, and its ticker
// asks for no display frame it won't draw on.
import 'package:flut5/core/flut5_frame_pacer.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// What a sketch held at [cap] does over [seconds] on a display of [hertz]:
/// the display frames it drew on, and how many it asked for in all.
///
/// Draw number `n` keeps the thread busy for [workOf]`(n)`. As in a browser,
/// a display frame that was asked for before it came is handed out late, once
/// the thread is free; one asked for after is missed.
({List<Duration> draws, int asked}) _run({
  required double hertz,
  required double? cap,
  double seconds = 2,
  Duration Function(int draw)? workOf,
  bool sleeps = true,
}) {
  final pacer = Flut5FramePacer();
  final draws = <Duration>[];
  var asked = 0;
  final display = 1e6 / hertz;
  int displayFrameAt(double micros) => (micros / display + 1e-6).floor();
  var askedAt = -1.0;
  var freeAt = 0.0;
  while (true) {
    final comesAt = (displayFrameAt(askedAt) + 1) * display;
    final startsAt = comesAt > freeAt ? comesAt : freeAt;
    if (startsAt >= seconds * 1e6) break;
    asked++;
    final stamp = Duration(
      microseconds: (displayFrameAt(startsAt) * display).round(),
    );
    var work = Duration.zero;
    if (pacer.drawsAt(stamp, cap)) {
      work = workOf?.call(draws.length) ?? Duration.zero;
      draws.add(stamp);
    }
    final sleep = sleeps ? pacer.sleepAfter(stamp, cap) : Duration.zero;
    freeAt = startsAt + work.inMicroseconds;
    final wakesAt = startsAt + sleep.inMicroseconds;
    askedAt = sleep == Duration.zero
        ? startsAt
        : (wakesAt > freeAt ? wakesAt : freeAt);
  }
  return (draws: draws, asked: asked);
}

class _CountingSketch({required final double? cap}) extends Flut5Sketch {
  int draws = 0;

  @override
  void setup() => flut5.frameRateCap = cap;

  @override
  void draw() {
    draws++;
    background(const Color(0xFF000000));
  }
}

void main() {
  group('Flut5FramePacer', () {
    test('asks only for the display frames it draws on', () {
      for (final hertz in [60.0, 75.0, 120.0, 144.0, 165.0, 240.0]) {
        final run = _run(hertz: hertz, cap: 60);
        // The first few are spent on timing the display.
        expect(run.asked - run.draws.length, lessThan(20), reason: '$hertz Hz');
      }
    });

    test('draws as often as without sleeping', () {
      for (final (hertz, cap, expected) in [
        (60.0, 60.0, 60),
        (120.0, 60.0, 60),
        (240.0, 60.0, 60),
        (120.0, 30.0, 30),
        (60.0, 24.0, 24),
        (144.0, 60.0, 60),
        (59.94, 60.0, 60),
        (60.0, 120.0, 60),
        (120.0, 120.0, 120),
        (120.0, 90.0, 90),
        (144.0, 100.0, 100),
      ]) {
        final run = _run(hertz: hertz, cap: cap, seconds: 4);
        expect(
          run.draws.length / 4,
          closeTo(expected, 1.5),
          reason: '$cap fps on $hertz Hz',
        );
      }
    });

    test('draws on every display frame without a cap, and never sleeps', () {
      final run = _run(hertz: 120, cap: null);
      expect(run.draws, hasLength(240));
      expect(run.asked, 240);
    });

    test('a new frame rate counts from the last draw', () {
      for (final (before, after) in [
        (1.0, 60.0),
        (1.0, 24.0),
        (60.0, 30.0),
        (60.0, 10.0),
        (null, 30.0),
      ]) {
        final pacer = Flut5FramePacer();
        final draws = <Duration>[];
        for (var i = 0; i <= 600; i++) {
          final now = Duration(microseconds: (i * 1e6 / 120).round());
          final cap = i <= 130 ? before : after;
          if (pacer.drawsAt(now, cap)) draws.add(now);
        }
        final changedAt = Duration(microseconds: (130 * 1e6 / 120).round());
        final last = draws.lastWhere((draw) => draw <= changedAt);
        final next = draws.firstWhere((draw) => draw > changedAt);
        final due = last + Duration(microseconds: (1e6 / after).round());
        final expected = due > changedAt ? due : changedAt;
        expect(
          (next - expected).inMicroseconds,
          inInclusiveRange(-2500, 8400),
          reason: 'from $before to $after fps',
        );
      }
    });

    test('a frame rate that changes every frame keeps its average', () {
      final pacer = Flut5FramePacer();
      var draws = 0;
      // Between 40 and 50 fps on a display that can only show 60, 30, 20.
      for (var i = 0; i < 600; i++) {
        final now = Duration(microseconds: (i * 1e6 / 60).round());
        if (pacer.drawsAt(now, 45 + 5 * (i.isEven ? 1 : -1))) draws++;
      }
      expect(draws / 10, closeTo(45, 3));
    });

    test('notices display frames that long draws had hidden', () {
      // Draws of 10 ms hide every other display frame; those of 5 ms don't.
      final run = _run(
        hertz: 120,
        cap: 60,
        workOf: (draw) => Duration(milliseconds: draw < 60 ? 10 : 5),
      );
      expect(run.draws.length, closeTo(120, 1));
      expect(run.asked - run.draws.length, lessThan(15));
    });

    test('never holds back a sketch whose draws take long', () {
      for (final (hertz, cap, workOf) in [
        for (final milliseconds in [9, 12, 15, 17, 19, 24, 30])
          (120.0, 60.0, (int _) => Duration(milliseconds: milliseconds)),
        (240.0, 60.0, (int _) => const Duration(milliseconds: 17)),
        // As a trail does: every other draw reads the canvas back.
        (120.0, 60.0, (int n) => Duration(milliseconds: n.isEven ? 10 : 22)),
        (120.0, 60.0, (int n) => Duration(milliseconds: n % 8 == 0 ? 30 : 6)),
        // Sketches that get heavier after their first second.
        (120.0, 60.0, (int n) => Duration(milliseconds: n < 60 ? 4 : 18)),
        (
          120.0,
          60.0,
          (int n) => Duration(milliseconds: n < 60 ? 4 : (n.isEven ? 13 : 21)),
        ),
      ]) {
        List<Duration> draws({required bool sleeps}) => _run(
          hertz: hertz,
          cap: cap,
          seconds: 10,
          workOf: workOf,
          sleeps: sleeps,
        ).draws;
        expect(
          draws(sleeps: true).length / draws(sleeps: false).length,
          greaterThan(0.99),
          reason: 'draws of ${workOf(0)} to ${workOf(64)} at $hertz Hz',
        );
      }
    });

    test('sleeps again once draws are short again', () {
      var asked = 0;
      var draws = 0;
      for (final seconds in [20.0, 30.0]) {
        final run = _run(
          hertz: 120,
          cap: 60,
          seconds: seconds,
          workOf: (draw) => Duration(milliseconds: draw < 300 ? 20 : 4),
        );
        asked = run.asked - asked;
        draws = run.draws.length - draws;
      }
      // The last ten seconds.
      expect(draws, closeTo(600, 2));
      expect(asked - draws, lessThan(30));
    });

    test('follows a move to a faster display', () {
      final pacer = Flut5FramePacer();
      var now = Duration.zero;
      var sleptAt = 0;
      for (var i = 0; i < 600; i++) {
        now += Duration(microseconds: i < 100 ? 16667 : 8333);
        pacer.drawsAt(now, 60);
        if (pacer.sleepAfter(now, 60) > Duration.zero && sleptAt == 0) {
          sleptAt = i;
        }
      }
      expect(sleptAt, inInclusiveRange(100, 110));
    });
  });

  group('A capped canvas', () {
    Future<_CountingSketch> run(
      WidgetTester tester, {
      required double? cap,
      required int displayFrames,
    }) async {
      final sketch = _CountingSketch(cap: cap);
      await tester.pumpWidget(MaterialApp(home: Flut5Canvas(sketch: sketch)));
      await tester.pump();
      await tester.pump();
      for (var i = 0; i < displayFrames; i++) {
        await tester.pump(const Duration(microseconds: 8333));
      }
      return sketch;
    }

    testWidgets('draws at the cap and lets the display rest', (tester) async {
      final sketch = await run(tester, cap: 60, displayFrames: 40);
      final drawn = sketch.draws;
      var idle = 0;
      for (var i = 0; i < 40; i++) {
        if (!SchedulerBinding.instance.hasScheduledFrame) idle++;
        await tester.pump(const Duration(microseconds: 8333));
      }
      expect(sketch.draws - drawn, closeTo(20, 1));
      expect(idle, greaterThan(15));
    });

    testWidgets('follows the frame rate while it sleeps', (tester) async {
      for (final changeRate in <void Function(Flut5Sketch)>[
        (sketch) => sketch.frameRateCap = 60,
        (sketch) => sketch.frameRate(60),
        (sketch) => sketch.frameRateCap = null,
        (sketch) => sketch.frameRate(0),
      ]) {
        final sketch = await run(tester, cap: 2, displayFrames: 100);
        final drawn = sketch.draws;
        changeRate(sketch);
        for (var i = 0; i < 12; i++) {
          await tester.pump(const Duration(microseconds: 8333));
        }
        expect(sketch.draws - drawn, greaterThanOrEqualTo(5));
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('slows down when the frame rate goes down', (tester) async {
      final sketch = await run(tester, cap: 60, displayFrames: 40);
      sketch.frameRate(10);
      final drawn = sketch.draws;
      for (var i = 0; i < 120; i++) {
        await tester.pump(const Duration(microseconds: 8333));
      }
      expect(sketch.draws - drawn, closeTo(10, 1));
    });

    testWidgets('stops, and wakes when it loops again', (tester) async {
      final sketch = await run(tester, cap: 60, displayFrames: 40);
      sketch.noLoop();
      final stoppedAt = sketch.draws;
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(microseconds: 8333));
      }
      expect(sketch.draws, stoppedAt);
      sketch.loop();
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(microseconds: 8333));
      }
      expect(sketch.draws, greaterThan(stoppedAt + 3));
    });

    testWidgets('stays asleep while tickers are off', (tester) async {
      final sketch = _CountingSketch(cap: 60);
      Widget app({required bool enabled}) => MaterialApp(
        home: TickerMode(enabled: enabled, child: Flut5Canvas(sketch: sketch)),
      );
      await tester.pumpWidget(app(enabled: true));
      await tester.pump();
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(microseconds: 8333));
      }
      await tester.pumpWidget(app(enabled: false));
      final mutedAt = sketch.draws;
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(microseconds: 8333));
      }
      expect(sketch.draws, lessThanOrEqualTo(mutedAt + 1));
      await tester.pumpWidget(app(enabled: true));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(microseconds: 8333));
      }
      expect(sketch.draws, greaterThan(mutedAt + 6));
    });

    testWidgets('leaves nothing running when it goes away', (tester) async {
      await run(tester, cap: 60, displayFrames: 41);
      await tester.pumpWidget(const SizedBox());
      // The test framework fails a test that leaves a timer behind.
    });
  });
}
