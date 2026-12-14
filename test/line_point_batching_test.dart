// Lines and points of many colours: which go back into the batch of their
// colour, and that the picture is the one they give drawn one by one. Run
// it with `--platform chrome` too.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_overlap_index.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

const int _width = 320;
const int _height = 240;

typedef _Scene = void Function(Flut5Engine e, void Function() drawn);

/// Draws [scene] and returns its pixels and how many items it took. With
/// [oneByOne] every line or point is closed off as soon as it is drawn.
Future<(Uint8List, int)> _draw(_Scene scene, {required bool oneByOne}) async {
  final e = Flut5Engine();
  scene(e, oneByOne ? e.renderQueue.flushPending : () {});
  e.renderQueue.flushPending();
  final items = e.renderQueue.itemCount;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawColor(const Color(0xFFFFFFFF), BlendMode.src);
  e.renderQueue.execute(canvas);
  final picture = recorder.endRecording();
  final image = await picture.toImage(_width, _height);
  picture.dispose();
  final bytes = (await image.toByteData())!.buffer.asUint8List();
  image.dispose();
  return (bytes, items);
}

/// Expects [scene] to give the very same bytes batched and one by one, and
/// returns how many items the batched run took. Up to [strayPixels] pixels
/// may differ, for [_roundCapStrayPixels].
Future<int> _expectSamePicture(_Scene scene, {int strayPixels = 0}) async {
  final (pixels, items) = await _draw(scene, oneByOne: false);
  final (expected, _) = await _draw(scene, oneByOne: true);
  if (strayPixels == 0) {
    expect(pixels, expected);
    return items;
  }
  var differing = 0;
  for (var offset = 0; offset < pixels.length; offset += 4) {
    for (var channel = 0; channel < 4; channel++) {
      if (pixels[offset + channel] != expected[offset + channel]) {
        differing++;
        break;
      }
    }
  }
  expect(differing, lessThanOrEqualTo(strayPixels));
  return items;
}

/// How many pixels of a picture of round-capped lines may differ in the
/// browser. CanvasKit draws such a line from a mask kept in an atlas, and a
/// pixel on its edge can come out a shade different with what else the frame
/// holds: one was seen to change when a line 140 pixels away was added. Lines
/// drawn in the wrong order differ where they cross, by far more than this,
/// and with the other caps not a single pixel may differ.
const int _roundCapStrayPixels = kIsWeb ? 4 : 0;

/// How many pixels of a picture of dots may differ in the browser. Its
/// renderer groups dots that reach it in one call, and what else the frame
/// holds decides how: a pixel on the edge of a dot was seen to come out one
/// shade different once more dots shared a call, with every pair of dots
/// that touch still in the order of the sketch. The software renderer of the
/// VM knows no such thing, and there not a pixel may differ.
const int _dotStrayPixels = kIsWeb ? 4 : 0;

List<Color> _palette(int size) => [
  for (var i = 0; i < size; i++)
    HSVColor.fromAHSV(1, i * 360 / size, 0.7, 0.9).toColor(),
];

/// The gap between two segments by walking along both in small steps: slow,
/// and never under the true gap by more than a step.
double _sampledGap(List<double> a, List<double> b) {
  const steps = 200;
  var least = double.infinity;
  for (var i = 0; i <= steps; i++) {
    final ax = a[0] + (a[2] - a[0]) * i / steps;
    final ay = a[1] + (a[3] - a[1]) * i / steps;
    for (var j = 0; j <= steps; j++) {
      final bx = b[0] + (b[2] - b[0]) * j / steps;
      final by = b[1] + (b[3] - b[1]) * j / steps;
      least = math.min(
        least,
        math.sqrt(math.pow(ax - bx, 2) + math.pow(ay - by, 2)),
      );
    }
  }
  return least;
}

double _gap(List<double> a, List<double> b) => math.sqrt(
  flut5SegmentGapSquared(a[0], a[1], a[2], a[3], b[0], b[1], b[2], b[3]),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('The gap between two segments', () {
    test('is zero where they cross or touch', () {
      expect(_gap([0, 0, 10, 10], [0, 10, 10, 0]), 0);
      expect(_gap([0, 0, 10, 0], [10, 0, 10, 10]), 0);
      expect(_gap([0, 0, 10, 0], [5, 0, 5, 8]), 0);
      expect(_gap([0, 0, 10, 0], [4, 0, 20, 0]), 0);
    });

    test('is measured between the nearest points', () {
      expect(_gap([0, 0, 10, 0], [0, 3, 10, 3]), 3);
      expect(_gap([0, 0, 10, 0], [13, 4, 20, 9]), 5);
      expect(_gap([0, 0, 10, 0], [5, 2, 5, 9]), 2);
      expect(_gap([0, 0, 10, 0], [12, 0, 20, 0]), 2);
      // Two slanted lines side by side: their boxes overlap, they don't.
      expect(
        _gap([0, 0, 30, 30], [10, 0, 40, 30]),
        closeTo(10 / math.sqrt2, 1e-9),
      );
    });

    test('takes a segment of no length as a point', () {
      expect(_gap([3, 4, 3, 4], [0, 0, 0, 0]), 5);
      expect(_gap([5, 5, 5, 5], [0, 0, 10, 0]), 5);
      expect(_gap([0, 0, 10, 0], [5, 0, 5, 0]), 0);
    });

    test('agrees with walking along both, whichever way round', () {
      final rng = math.Random(11);
      List<double> segment() => [
        for (var i = 0; i < 4; i++) rng.nextDouble() * 40,
      ];
      for (var round = 0; round < 300; round++) {
        final a = segment(), b = segment();
        final gap = _gap(a, b);
        final sampled = _sampledGap(a, b);
        expect(gap, lessThanOrEqualTo(sampled + 1e-9));
        expect(gap, greaterThan(sampled - 0.3));
        expect(_gap(b, a), closeTo(gap, 1e-9));
        expect(
          _gap([a[2], a[3], a[0], a[1]], [b[2], b[3], b[0], b[1]]),
          closeTo(gap, 1e-9),
        );
      }
    });
  });

  group('Segments in the overlap index', () {
    test('slanted lines side by side keep clear, crossing ones do not', () {
      final index = Flut5OverlapIndex()..addSegment(0, 0, 30, 30, 2, batch: 1);
      // The boxes overlap all the way; the strokes are seven pixels apart.
      expect(index.overlaps(10, 0, 40, 30), isTrue);
      expect(index.segmentOverlaps(10, 0, 40, 30, 2), isFalse);
      expect(index.segmentOverlaps(5, 0, 35, 30, 2), isTrue);
      expect(index.segmentOverlaps(0, 30, 30, 0, 2), isTrue);
      // Only what later batches hold counts.
      expect(index.segmentOverlaps(0, 30, 30, 0, 2, laterThan: 1), isFalse);
    });

    test('strokes that only touch keep clear', () {
      final index = Flut5OverlapIndex()..addSegment(0, 0, 50, 0, 2);
      expect(index.segmentOverlaps(0, 4, 50, 4, 2), isFalse);
      expect(index.segmentOverlaps(0, 3.99, 50, 3.99, 2), isTrue);
    });

    test('a plain box is met wherever its box is', () {
      final index = Flut5OverlapIndex()..add(0, 0, 30, 30);
      expect(index.segmentOverlaps(25, 2, 28, 5, 1), isTrue);
      expect(index.segmentOverlaps(40, 0, 60, 10, 1), isFalse);
    });

    test('never calls two strokes clear that are not', () {
      final rng = math.Random(4);
      for (var round = 0; round < 20; round++) {
        final index = Flut5OverlapIndex();
        final filed = <List<double>>[];
        for (var i = 0; i < 400; i++) {
          final x = rng.nextDouble() * 600, y = rng.nextDouble() * 400;
          final angle = rng.nextDouble() * math.pi * 2;
          final length = rng.nextDouble() * 30;
          final segment = [
            x,
            y,
            x + math.cos(angle) * length,
            y + math.sin(angle) * length,
            1 + rng.nextDouble() * 4,
          ];
          var meets = false;
          for (final other in filed) {
            final reach = segment[4] + other[4];
            if (_gap(segment, other) < reach) meets = true;
          }
          final answer = index.segmentOverlaps(
            segment[0],
            segment[1],
            segment[2],
            segment[3],
            segment[4],
          );
          if (meets) expect(answer, isTrue);
          if (!answer) {
            index.addSegment(
              segment[0],
              segment[1],
              segment[2],
              segment[3],
              segment[4],
            );
            filed.add(segment);
          }
        }
        // Most of them found room, so the index was asked in earnest.
        expect(filed.length, greaterThan(100));
      }
    });

    test('lines that cannot be placed are never called clear', () {
      final index = Flut5OverlapIndex()..addSegment(0, 0, 10, 10, 1);
      expect(index.segmentOverlaps(double.nan, 0, 5, 5, 1), isTrue);
      index.addSegment(double.infinity, 0, 5, 5, 1);
      expect(index.segmentOverlaps(500, 500, 510, 510, 1), isTrue);
    });
  });

  group('Lines of several colours', () {
    test('side by side on a slant draw as one batch per colour', () async {
      final colours = _palette(3);
      final items = await _expectSamePicture((e, drawn) {
        e.strokeWeight(2);
        for (var i = 0; i < 30; i++) {
          e.stroke(colours[i % 3]);
          e.line(10 + i * 9, 20, 50 + i * 9 - 30, 200);
          drawn();
        }
      });
      expect(items, 3);
    });

    test('crossing each other keep their order', () async {
      final colours = _palette(5);
      final items = await _expectSamePicture((e, drawn) {
        final rng = math.Random(8);
        for (var i = 0; i < 400; i++) {
          final x = rng.nextDouble() * _width, y = rng.nextDouble() * _height;
          final angle = rng.nextDouble() * math.pi;
          e.stroke(colours[rng.nextInt(5)]);
          e.strokeWeight(1.0 + rng.nextInt(4));
          e.line(x, y, x + math.cos(angle) * 40, y + math.sin(angle) * 40);
          drawn();
        }
      });
      expect(items, lessThan(400));
    });

    test('with every cap, see-through or not, come out the same', () async {
      for (final cap in StrokeCap.values) {
        for (final alpha in [1.0, 0.5]) {
          final colours = [
            for (final colour in _palette(6)) colour.withValues(alpha: alpha),
          ];
          final strayPixels = cap == StrokeCap.round ? _roundCapStrayPixels : 0;
          await _expectSamePicture(strayPixels: strayPixels, (e, drawn) {
            final rng = math.Random(21 + cap.index);
            e.strokeCap(cap);
            for (var i = 0; i < 250; i++) {
              final x = rng.nextDouble() * _width,
                  y = rng.nextDouble() * _height;
              final angle = rng.nextDouble() * math.pi;
              final length = 4 + rng.nextDouble() * 30;
              e.stroke(colours[rng.nextInt(6)]);
              e.strokeWeight(1.0 + rng.nextInt(7));
              e.line(
                x,
                y,
                x + math.cos(angle) * length,
                y + math.sin(angle) * length,
              );
              drawn();
            }
          });
        }
      }
    });

    test(
      'see-through, in a long cycle of colours, batch where clear',
      () async {
        final wheel = [
          for (final colour in _palette(200)) colour.withValues(alpha: 0.6),
        ];
        final items = await _expectSamePicture((e, drawn) {
          final rng = math.Random(19);
          for (var i = 0; i < 2000; i++) {
            final x = rng.nextDouble() * _width, y = rng.nextDouble() * _height;
            final angle = rng.nextDouble() * math.pi;
            e.stroke(wheel[i % 200]);
            e.strokeWeight(1.0 + i % 2);
            e.line(x, y, x + math.cos(angle) * 9, y + math.sin(angle) * 9);
            drawn();
          }
        });
        expect(items, lessThan(1500));
      },
    );

    test(
      'a branching tree takes far fewer items than it has branches',
      () async {
        final colours = _palette(9);
        var branches = 0;
        final items = await _expectSamePicture((e, drawn) {
          branches = 0;
          void branch(double length, int depth) {
            e.stroke(colours[depth]);
            e.strokeWeight(math.max(1, 6 - depth * 0.7));
            e.line(0, 0, 0, -length);
            branches++;
            drawn();
            if (depth == colours.length - 1) return;
            e.translate(0, -length);
            for (final turn in [0.5, -0.45]) {
              e.push();
              e.rotate(turn);
              branch(length * 0.7, depth + 1);
              e.pop();
            }
          }

          e.push();
          e.translate(_width / 2, _height.toDouble());
          branch(70, 0);
          e.pop();
        });
        expect(branches, 511);
        expect(items, lessThan(branches ~/ 3));
      },
    );
  });

  group('Points of many colours and weights', () {
    test(
      'more styles than the least number of open batches still batch',
      () async {
        final colours = _palette(40);
        final items = await _expectSamePicture((e, drawn) {
          final rng = math.Random(3);
          for (var i = 0; i < 3000; i++) {
            e.stroke(colours[rng.nextInt(40)]);
            e.strokeWeight(1.0 + i % 3);
            e.point(rng.nextDouble() * _width, rng.nextDouble() * _height);
            drawn();
          }
        }, strayPixels: _dotStrayPixels);
        // 120 styles: with room for 64 batches only, nearly every point was a
        // call of its own.
        expect(items, lessThan(1500));
      },
    );

    test('a wheel of hues taken in turn batches once it comes round', () async {
      final wheel = _palette(360);
      final items = await _expectSamePicture((e, drawn) {
        final rng = math.Random(17);
        e.strokeWeight(2);
        for (var i = 0; i < 3600; i++) {
          e.stroke(wheel[i % 360]);
          e.point(rng.nextDouble() * _width, rng.nextDouble() * _height);
          drawn();
        }
      }, strayPixels: _dotStrayPixels);
      expect(items, lessThan(2400));
    });

    test('a colour of its own per point still draws every point', () async {
      final items = await _expectSamePicture((e, drawn) {
        final rng = math.Random(6);
        e.strokeWeight(3);
        for (var i = 0; i < 600; i++) {
          e.stroke(Color(0xFF000000 | rng.nextInt(0x1000000)));
          e.point(rng.nextDouble() * _width, rng.nextDouble() * _height);
          drawn();
        }
      });
      expect(items, 600);
    });
  });
}
