import 'dart:math' as math;
import 'dart:ui';

import 'package:flut5/core/render/flut5_trail_planner.dart';
import 'package:flutter_test/flutter_test.dart';

/// A sketch on CanvasKit, as far as the time its frames take goes.
class _TimedSketch({
  /// Milliseconds it takes to store a picture, and to draw a frame once.
  required var double storeMs,
  required var double frameMs,

  /// Milliseconds of the sketch's own work per frame.
  var double ownMs = 1,

  /// The frame rate it keeps to, if it does.
  double? framesPerSecond,
}) {
  final Flut5TrailPlanner planner = Flut5TrailPlanner()
    ..frameIntervalMs = framesPerSecond == null ? null : 1000 / framesPerSecond;
  int _frameNumber = 0;
  int _framesWaiting = 0;

  /// Mean time of a frame when [frames] of them share a snapshot: the sketch's
  /// own work, the frames that aren't stored yet, and the picture.
  double meanMs(int frames) =>
      ownMs +
      frameMs * (frames + 1) / 2 +
      (storeMs + frames * frameMs) / frames;

  /// The number of frames per snapshot that is fastest among those tried.
  int get fastest =>
      [1, 2, 4, 8].reduce((a, b) => meanMs(a) <= meanMs(b) * 1.03 ? a : b);

  /// Draws [count] frames; [pauseAt] takes 80 ms longer.
  void run(int count, {int? pauseAt}) {
    for (var i = 0; i < count; i++) {
      _frameNumber++;
      planner.frameDrawn(_frameNumber);
      _framesWaiting++;
      var buildMs = ownMs;
      final rasterMs = _framesWaiting * frameMs;
      if (_framesWaiting >= planner.framesPerSnapshot) {
        buildMs += storeMs + _framesWaiting * frameMs;
        _framesWaiting = 0;
      }
      if (i == pauseAt) buildMs += 80;
      planner.addTimings([
        _timing(_frameNumber, buildMs: buildMs, rasterMs: rasterMs),
      ]);
    }
  }
}

FrameTiming _timing(
  int frameNumber, {
  required double buildMs,
  required double rasterMs,
}) {
  final buildFinish = (buildMs * 1000).round();
  return FrameTiming(
    vsyncStart: 0,
    buildStart: 0,
    buildFinish: buildFinish,
    rasterStart: buildFinish,
    rasterFinish: buildFinish + (rasterMs * 1000).round(),
    rasterFinishWallTime: 0,
    frameNumber: frameNumber,
  );
}

void main() {
  group('Flut5TrailPlanner', () {
    test('starts with a snapshot per frame', () {
      expect(Flut5TrailPlanner().framesPerSnapshot, 1);
    });

    test('finds the fastest number of frames', () {
      for (final frameMs in [0.1, 0.5, 1.0, 2.0, 4.0, 8.0, 30.0]) {
        final sketch = _TimedSketch(storeMs: 6, frameMs: frameMs)..run(200);
        expect(
          sketch.planner.framesPerSnapshot,
          sketch.fastest,
          reason: 'a frame that takes $frameMs ms',
        );
      }
    });

    test('a single pause does not decide', () {
      for (var pauseAt = 0; pauseAt < 120; pauseAt += 7) {
        final sketch = _TimedSketch(storeMs: 6, frameMs: 0.1)
          ..run(200, pauseAt: pauseAt);
        expect(sketch.planner.framesPerSnapshot, 8, reason: 'at $pauseAt');
      }
    });

    test('follows a sketch that gets heavier, and lighter again', () {
      final sketch = _TimedSketch(storeMs: 6, frameMs: 0.1)..run(200);
      expect(sketch.planner.framesPerSnapshot, 8);

      sketch
        ..frameMs = 12
        ..run(200);
      expect(sketch.planner.framesPerSnapshot, 1);

      sketch
        ..frameMs = 0.1
        ..run(200);
      expect(sketch.planner.framesPerSnapshot, 8);
    });

    test('is not misled by a sketch that speeds up on its own', () {
      // As one does while the glyphs it draws are being cached.
      for (final slowFrames in [40, 70, 100, 140, 180]) {
        for (final frameMs in [0.1, 1.0, 5.0]) {
          final sketch = _TimedSketch(storeMs: 6, frameMs: 60);
          for (var frame = 0; frame < slowFrames; frame++) {
            sketch
              ..frameMs = 60 + (frameMs - 60) * frame / slowFrames
              ..run(1);
          }
          sketch
            ..frameMs = frameMs
            ..run(400);
          expect(
            sketch.meanMs(sketch.planner.framesPerSnapshot),
            lessThan(sketch.meanMs(sketch.fastest) * 1.3),
            reason:
                '${sketch.planner.framesPerSnapshot} per snapshot after '
                '$slowFrames slow frames, then $frameMs ms each',
          );
        }
      }
    });

    test('leaves out frames drawn before a change', () {
      // On the web, times arrive in batches: these frames were all drawn one
      // per snapshot, also the ones after the verdict on that.
      final planner = Flut5TrailPlanner();
      final timings = <FrameTiming>[];
      for (var frame = 1; frame <= 90; frame++) {
        planner.frameDrawn(frame);
        timings.add(_timing(frame, buildMs: 6, rasterMs: 1));
      }
      planner.addTimings(timings);
      expect(planner.framesPerSnapshot, 2);
    });

    test('ignores frames it was not told about', () {
      final planner = Flut5TrailPlanner();
      planner.addTimings([
        for (var frame = 1; frame <= 200; frame++)
          _timing(frame, buildMs: 6, rasterMs: 1),
      ]);
      expect(planner.framesPerSnapshot, 1);
    });

    test('reset starts over', () {
      final sketch = _TimedSketch(storeMs: 6, frameMs: 0.1)..run(200);
      expect(sketch.planner.framesPerSnapshot, 8);
      sketch.planner.reset();
      expect(sketch.planner.framesPerSnapshot, 1);
      sketch.run(200);
      expect(sketch.planner.framesPerSnapshot, 8);
    });

    group('at a frame rate', () {
      test('stores every frame as long as that keeps the pace', () {
        final sketch = _TimedSketch(
          storeMs: 11,
          frameMs: 0.2,
          framesPerSecond: 60,
        );
        for (var frame = 0; frame < 400; frame++) {
          sketch.run(1);
          expect(sketch.planner.framesPerSnapshot, 1);
        }
      });

      test('finds the fastest number when the sketch is late otherwise', () {
        final slow = _TimedSketch(
          storeMs: 11,
          frameMs: 0.2,
          ownMs: 8,
          framesPerSecond: 60,
        )..run(200);
        expect(slow.planner.framesPerSnapshot, 8);

        final fast = _TimedSketch(
          storeMs: 11,
          frameMs: 0.2,
          framesPerSecond: 120,
        )..run(200);
        expect(fast.planner.framesPerSnapshot, 8);
      });

      test('follows a sketch that is late for a while', () {
        final sketch = _TimedSketch(
          storeMs: 11,
          frameMs: 0.2,
          ownMs: 4,
          framesPerSecond: 60,
        )..run(200);
        expect(sketch.planner.framesPerSnapshot, 1);

        // Less than a third more than before, but too much.
        sketch
          ..ownMs = 6
          ..run(200);
        expect(sketch.planner.framesPerSnapshot, 8);

        sketch
          ..ownMs = 2
          ..run(200);
        expect(sketch.planner.framesPerSnapshot, 1);
      });

      test('does not search again and again for a pace out of reach', () {
        // Drawing the frames again takes longer than storing them.
        final sketch = _TimedSketch(
          storeMs: 8,
          frameMs: 12,
          framesPerSecond: 60,
        )..run(200);
        for (var frame = 0; frame < 400; frame++) {
          sketch.run(1);
          expect(sketch.planner.framesPerSnapshot, 1);
        }
      });

      test('a new frame rate starts over', () {
        final sketch = _TimedSketch(
          storeMs: 11,
          frameMs: 0.2,
          ownMs: 8,
          framesPerSecond: 60,
        )..run(200);
        expect(sketch.planner.framesPerSnapshot, 8);
        sketch.planner.frameIntervalMs = 1000 / 30;
        expect(sketch.planner.framesPerSnapshot, 1);
        sketch.run(200);
        expect(sketch.planner.framesPerSnapshot, 1);
        sketch.planner.frameIntervalMs = null;
        sketch.run(200);
        expect(sketch.planner.framesPerSnapshot, 8);
      });
    });

    test('settles whatever the times are', () {
      final random = math.Random(5);
      final planner = Flut5TrailPlanner();
      for (var frame = 1; frame <= 3000; frame++) {
        planner.frameDrawn(frame);
        planner.addTimings([
          _timing(
            frame,
            buildMs: random.nextDouble() * 30,
            rasterMs: random.nextDouble() * 30,
          ),
        ]);
        expect([1, 2, 4, 8], contains(planner.framesPerSnapshot));
      }
    });
  });
}
