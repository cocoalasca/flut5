// Ellipses, rounded rects and round arcs that are turned go into a batch
// without a path and a matrix of their own. What they draw has to be what
// that path and matrix drew.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flut5/flut5.dart';
import 'package:flut5/core/render/flut5_turned_outline.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const int _side = 240;

/// How far two pictures of the same outline may be apart in a block of pixels
/// ([_worstBlock]). Moved by a hundred-thousandth of a pixel, an outline comes
/// out up to 7 levels apart in the browser and 0.7 in Skia's software renderer.
const double _rounding = kIsWeb ? 12 : 1.5;

Future<Uint8List> _pixels(void Function(Canvas canvas) draw) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawColor(const Color(0xFF0E1C2B), BlendMode.src);
  draw(canvas);
  final picture = recorder.endRecording();
  final image = await picture.toImage(_side, _side);
  final bytes = (await image.toByteData())!.buffer.asUint8List();
  image.dispose();
  picture.dispose();
  return bytes;
}

int _worst(Uint8List a, Uint8List b) {
  var worst = 0;
  for (var i = 0; i < a.length; i++) {
    worst = math.max(worst, (a[i] - b[i]).abs());
  }
  return worst;
}

/// How many pixels are more than a rounding step apart.
int _differing(Uint8List a, Uint8List b) {
  var count = 0;
  for (var i = 0; i < a.length; i += 4) {
    if ((a[i] - b[i]).abs() > 2) count++;
  }
  return count;
}

/// How far the means of any block of 6 by 6 pixels are apart: little where
/// only the smoothing of an edge differs, a lot where a shape is elsewhere.
double _worstBlock(Uint8List a, Uint8List b) {
  const block = 6;
  var worst = 0.0;
  for (var top = 0; top < _side; top += block) {
    for (var left = 0; left < _side; left += block) {
      var sum = 0;
      for (var y = top; y < top + block; y++) {
        for (var x = left; x < left + block; x++) {
          final at = (y * _side + x) * 4;
          sum += a[at] - b[at];
        }
      }
      worst = math.max(worst, sum.abs() / (block * block));
    }
  }
  return worst;
}

/// A turn, scale and move that puts the point (0, 0) near the middle.
typedef _Fold = ({double a, double b, double dx, double dy});

_Fold _randomFold(math.Random random) {
  final scale = 0.3 + random.nextDouble() * 2;
  final turn = random.nextDouble() * 2 * math.pi;
  return (
    a: scale * math.cos(turn),
    b: scale * math.sin(turn),
    dx: 90 + random.nextDouble() * 60,
    dy: 90 + random.nextDouble() * 60,
  );
}

Path _turned(Path path, _Fold fold) => Path()
  ..addPath(
    path,
    Offset.zero,
    matrix4: Float64List(16)
      ..[0] = fold.a
      ..[1] = fold.b
      ..[4] = -fold.b
      ..[5] = fold.a
      ..[10] = 1
      ..[12] = fold.dx
      ..[13] = fold.dy
      ..[15] = 1,
  );

RRect _randomCard(math.Random random) {
  final rect = Rect.fromLTWH(
    random.nextDouble() * 20 - 30,
    random.nextDouble() * 20 - 30,
    8 + random.nextDouble() * 50,
    8 + random.nextDouble() * 50,
  );
  // Some corners without a radius, and some larger than there is room for.
  Radius radius() => switch (random.nextInt(4)) {
    0 => Radius.zero,
    1 => const Radius.circular(40),
    _ => Radius.elliptical(random.nextDouble() * 12, random.nextDouble() * 12),
  };
  return RRect.fromRectAndCorners(
    rect,
    topLeft: radius(),
    topRight: radius(),
    bottomRight: radius(),
    bottomLeft: radius(),
  );
}

void main() {
  final onImpeller = ui.ImageFilter.isShaderFilterSupported;
  final fill = Paint()..color = const Color(0xFFFFFFFF);
  final outline = Paint()
    ..color = const Color(0xFFFFFFFF)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3;

  /// Compares [direct] with [byMatrix] for 40 folds: where the outline runs,
  /// and what it draws.
  ///
  /// Skia's software renderer makes lines of a curve in a number of steps that
  /// may change with the last digit of a corner. Some pixels of an edge then
  /// differ, and neither picture is closer to the exact one. Impeller draws
  /// the same fills, and outlines that now and then differ in a pixel or two
  /// where two corners meet, also without a step towards the exact picture.
  Future<void> expectSame(
    void Function(Path path, _Fold fold, math.Random random) direct,
    Path Function(math.Random random) byMatrix,
  ) async {
    for (var seed = 0; seed < 40; seed++) {
      final fold = _randomFold(math.Random(seed));
      final path = Path();
      direct(path, fold, math.Random(seed + 100));
      final expected = _turned(byMatrix(math.Random(seed + 100)), fold);
      expect(
        path.getBounds(),
        rectMoreOrLessEquals(expected.getBounds(), epsilon: 1e-3),
      );
      expect(
        path.computeMetrics().single.length,
        moreOrLessEquals(expected.computeMetrics().single.length, epsilon: .01),
      );
      Future<Uint8List> drawn(Path path, Paint paint) =>
          _pixels((canvas) => canvas.drawPath(path, paint));
      final fills = (await drawn(path, fill), await drawn(expected, fill));
      expect(
        _worstBlock(fills.$1, fills.$2),
        lessThan(_rounding),
        reason: '$seed',
      );
      if (!onImpeller) continue;
      expect(_worst(fills.$1, fills.$2), lessThanOrEqualTo(2));
      final outlines = (
        await drawn(path, outline),
        await drawn(expected, outline),
      );
      expect(
        _differing(outlines.$1, outlines.$2),
        lessThanOrEqualTo(3),
        reason: '$seed',
      );
    }
  }

  test('ellipses are what a matrix makes of them', () {
    Rect oval(math.Random random) => Rect.fromLTWH(
      random.nextDouble() * 20 - 30,
      random.nextDouble() * 20 - 30,
      1 + random.nextDouble() * 60,
      1 + random.nextDouble() * 60,
    );
    return expectSame(
      (path, fold, random) => Flut5TurnedOutline.addOval(
        path,
        oval(random),
        fold.a,
        fold.b,
        fold.dx,
        fold.dy,
      ),
      (random) => Path()..addOval(oval(random)),
    );
  });

  test('rounded rects are what a matrix makes of them', () {
    return expectSame(
      (path, fold, random) => Flut5TurnedOutline.addRRect(
        path,
        _randomCard(random),
        fold.a,
        fold.b,
        fold.dx,
        fold.dy,
      ),
      (random) => Path()..addRRect(_randomCard(random)),
    );
  });

  test('both wind clockwise, also mirrored, so that overlaps stay filled', () {
    const oval = Rect.fromLTRB(-9, -6, 9, 6);
    const mirrored = [
      Rect.fromLTRB(9, -6, -9, 6),
      Rect.fromLTRB(-9, 6, 9, -6),
      Rect.fromLTRB(9, 6, -9, -6),
    ];
    for (var seed = 0; seed < 20; seed++) {
      final fold = _randomFold(math.Random(seed));
      final middle = Offset(fold.dx, fold.dy);
      // Against the circle, which is clockwise, the other way round would
      // leave a hole.
      Path onCircle() =>
          Path()..addOval(Rect.fromCircle(center: middle, radius: 60));
      for (final rect in [oval, ...mirrored]) {
        final path = onCircle();
        Flut5TurnedOutline.addOval(
          path,
          rect,
          fold.a,
          fold.b,
          fold.dx,
          fold.dy,
        );
        expect(path.contains(middle), isTrue, reason: '$rect');
      }
      final path = onCircle();
      final card = RRect.fromRectXY(oval, 3, 3);
      Flut5TurnedOutline.addRRect(path, card, fold.a, fold.b, fold.dx, fold.dy);
      expect(path.contains(middle), isTrue);
    }
  });

  group('in a sketch', () {
    tearDown(() => Flut5RenderQueue.debugWebBatching = null);

    /// Draws [draw] turned and scaled, once by the queue, in [items] items, and
    /// once [path] by the canvas, and returns how far apart the pictures are.
    Future<double> apart(
      void Function(Flut5Engine e) draw,
      Path path, {
      int? items,
    }) async {
      final e = Flut5Engine()
        ..noStroke()
        ..fill(const Color(0xFFFFFFFF))
        ..translate(110, 120)
        ..rotate(0.7)
        ..scale(1.3);
      draw(e);
      e.renderQueue.flushPending();
      if (items != null) expect(e.renderQueue.items, hasLength(items));
      return _worstBlock(
        await _pixels(e.renderQueue.execute),
        await _pixels(
          (canvas) => canvas
            ..translate(110, 120)
            ..rotate(0.7)
            ..scale(1.3)
            ..drawPath(path, fill),
        ),
      );
    }

    for (final web in [false, true]) {
      final rules = web ? 'by the rules of the web' : 'by the native rules';
      // Impeller smooths a circle drawn by itself, which only the web does,
      // in another way than a circle in a path.
      final tolerance = kIsWeb || (web && onImpeller) ? 12 : 6;

      // On the web the petals of the small flower share a path, those of the
      // large one don't.
      for (final (size, petal, gap) in [
        ('small', const Rect.fromLTRB(5, -2, 17, 3), 13.0),
        ('large', const Rect.fromLTRB(14, -5, 38, 5), 30.0),
      ]) {
        test('petals of a $size flower are where they belong $rules', () async {
          Flut5RenderQueue.debugWebBatching = web;
          final card = petal.translate(gap, 0);
          final flower = Path();
          for (var i = 0; i < 5; i++) {
            flower.addPath(
              Path()
                ..addOval(petal)
                ..addRRect(RRect.fromRectXY(card, 2, 2)),
              Offset.zero,
              matrix4: Matrix4.rotationZ(i * 1.2566).storage,
            );
          }
          final worst = await apart(
            (e) {
              for (var i = 0; i < 5; i++) {
                e.push();
                e.rotate(i * 1.2566);
                e.ellipse(
                  petal.center.dx,
                  petal.center.dy,
                  petal.width,
                  petal.height,
                );
                e.rect(card.left, card.top, card.width, card.height, 2);
                e.pop();
              }
            },
            flower,
            items: web && size == 'large' ? 10 : 1,
          );
          expect(worst, lessThan(tolerance));
        });
      }

      test('a turned round arc starts where it should $rules', () async {
        Flut5RenderQueue.debugWebBatching = web;
        for (final mode in [ArcMode.pie, ArcMode.chord]) {
          for (final sweep in [0.4, 2.1, 4.4, 6.1]) {
            final arcs = Path();
            for (final (x, y, r, start) in [
              (-10.0, 5.0, 30.0, 0.3),
              (40.0, -30.0, 12.0, 2.0),
            ]) {
              final oval = Rect.fromCircle(center: Offset(x, y), radius: r);
              if (mode == ArcMode.pie) arcs.moveTo(x, y);
              arcs
                ..arcTo(oval, start, sweep, mode != ArcMode.pie)
                ..close();
            }
            final worst = await apart((e) {
              e.arc(-10, 5, 60, 60, 0.3, 0.3 + sweep, mode);
              e.arc(40, -30, 24, 24, 2, 2 + sweep, mode);
            }, arcs);
            expect(worst, lessThan(tolerance), reason: '$mode $sweep');
          }
        }
      });
    }
  });
}
