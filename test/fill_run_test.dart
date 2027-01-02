// On the web, plain filled shapes are drawn one by one, many of them in one
// canvas call, instead of sharing a path. These tests pin which shapes do,
// which have to stay in one path to look right, and that the picture is that
// of the shapes drawn one after the other. The web's rules are forced on, so
// they hold wherever the tests run.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flut5/flut5.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const int _width = 320;
const int _height = 240;
const _ink = Color(0xFFFFFFFF);
const _glass = Color(0x80FFFFFF);

Future<Uint8List> _pixels(void Function(Canvas canvas) draw) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawColor(const Color(0xFF0E1C2B), BlendMode.src);
  draw(canvas);
  final picture = recorder.endRecording();
  final image = await picture.toImage(_width, _height);
  final bytes = (await image.toByteData())!.buffer.asUint8List();
  image.dispose();
  picture.dispose();
  return bytes;
}

/// A screen so fine that nothing drawn here is small on it, as small figures
/// are drawn in other ways.
const double _fineScreen = 16;

List<Flut5RenderItem> _items(
  void Function(Flut5Engine e) draw, {
  Color fill = _ink,
  double pixelRatio = _fineScreen,
}) {
  final e = Flut5Engine()..devicePixelRatio = pixelRatio;
  e.noStroke();
  e.fill(fill);
  draw(e);
  e.renderQueue.flushPending();
  return [...e.renderQueue.items];
}

Future<Uint8List> _drawn(
  void Function(Flut5Engine e) draw, {
  Color fill = _ink,
  double pixelRatio = _fineScreen,
}) {
  final items = _items(draw, fill: fill, pixelRatio: pixelRatio);
  return _pixels((canvas) {
    for (final item in items) {
      item.execute(canvas);
    }
  });
}

/// [draw] by the rules that hold off the web: one path for everything.
Future<Uint8List> _merged(void Function(Flut5Engine e) draw) async {
  Flut5RenderQueue.debugWebBatching = false;
  try {
    return await _drawn(draw);
  } finally {
    Flut5RenderQueue.debugWebBatching = true;
  }
}

int _worst(Uint8List a, Uint8List b) {
  var worst = 0;
  for (var i = 0; i < a.length; i++) {
    worst = math.max(worst, (a[i] - b[i]).abs());
  }
  return worst;
}

/// Checks that the pixel at [x], [y] shows nothing of the background.
void _expectSolid(Uint8List pixels, int x, int y) => expect(
  pixels[(y * _width + x) * 4],
  greaterThanOrEqualTo(0xFE),
  reason: 'at $x, $y',
);

/// Places scattered so that no two shapes line up.
List<Offset> _scattered(int count, {int seed = 4}) {
  final random = math.Random(seed);
  return [
    for (var i = 0; i < count; i++)
      Offset(
        20 + random.nextDouble() * (_width - 60),
        20 + random.nextDouble() * (_height - 60),
      ),
  ];
}

void _turned(
  Flut5Engine e,
  double x,
  double y,
  double angle,
  VoidCallback draw,
) {
  e.push();
  e.translate(x, y);
  e.rotate(angle);
  draw();
  e.pop();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    Flut5RenderQueue.debugWebBatching = true;
    Flut5RenderQueue.debugCirclesAsPoints = true;
  });
  tearDown(() {
    Flut5RenderQueue.debugWebBatching = null;
    Flut5RenderQueue.debugCirclesAsPoints = null;
  });

  group('one by one', () {
    // Segments and rects take different routes through the software renderer
    // of the test environment, which round an edge pixel differently. The
    // browser's GPU draws both the same way.
    const rounding = kIsWeb ? 1 : 7;

    // Where those routes part further: single pixels of curved edges in the
    // software renderer, and on the web the corners of lying and turned bars.
    // A rect covers its corner pixels by the lesser of its two edges there, a
    // segment by both.
    const roughly = kIsWeb ? 66 : 32;

    /// Draws [draw] with a fill and checks it against [reference], which gets
    /// the fill as a paint.
    Future<void> check(
      void Function(Flut5Engine e) draw,
      void Function(Canvas canvas, Paint paint) reference, {
      Color fill = _ink,
      int tolerance = rounding,
    }) async {
      final paint = Paint()..color = fill;
      final expected = await _pixels((canvas) => reference(canvas, paint));
      expect(
        _worst(await _drawn(draw, fill: fill), expected),
        lessThanOrEqualTo(tolerance),
      );
    }

    test('squares of one size are one call', () async {
      final spots = _scattered(60);
      for (final fill in [_ink, _glass]) {
        void draw(Flut5Engine e) {
          for (final s in spots) {
            e.rect(s.dx, s.dy, 13, 13);
          }
        }

        final run = _items(draw, fill: fill).single as RectRunRenderItem;
        expect(run.mode, ui.PointMode.points);
        expect(run.points, hasLength(2 * spots.length));
        await check(fill: fill, draw, (canvas, paint) {
          for (final s in spots) {
            canvas.drawRect(Rect.fromLTWH(s.dx, s.dy, 13, 13), paint);
          }
        });
      }
    });

    test('squares after a run of bars are points again', () {
      // By themselves: together the two runs would join the line batches.
      Flut5RenderQueue.debugRectsJoinLines = false;
      addTearDown(() => Flut5RenderQueue.debugRectsJoinLines = null);
      final items = _items((e) {
        for (final s in _scattered(5)) {
          e.rect(s.dx, s.dy, 5, 20);
        }
        e.fill(_glass);
        for (final s in _scattered(5)) {
          e.square(s.dx, s.dy, 13);
        }
      });
      expect(
        [for (final item in items) (item as RectRunRenderItem).mode],
        [ui.PointMode.lines, ui.PointMode.points],
      );
    });

    test('a turned square among upright ones turns as it should', () async {
      final spots = _scattered(30);
      for (final turned in [0, 11, 29]) {
        void draw(Flut5Engine e) {
          for (final (i, s) in spots.indexed) {
            if (i == turned) {
              _turned(e, s.dx, s.dy, 0.6, () => e.square(0, 0, 13));
            } else {
              e.square(s.dx, s.dy, 13);
            }
          }
        }

        final run = _items(draw).single as RectRunRenderItem;
        expect(run.mode, ui.PointMode.lines);
        await check(tolerance: roughly, draw, (canvas, paint) {
          for (final (i, s) in spots.indexed) {
            canvas.save();
            canvas.translate(s.dx, s.dy);
            if (i == turned) canvas.rotate(0.6);
            canvas.drawRect(const Rect.fromLTWH(0, 0, 13, 13), paint);
            canvas.restore();
          }
        });
      }
    });

    test('bars of one width or one height are one call', () async {
      final spots = _scattered(40);
      double length(int i) => 6 + (i * 7) % 29 + i * 0.01;
      void columns(Flut5Engine e) {
        for (final (i, s) in spots.indexed) {
          e.rect(s.dx, s.dy, 5, length(i));
        }
      }

      void rows(Flut5Engine e) {
        for (final (i, s) in spots.indexed) {
          e.rect(s.dx, s.dy, length(i), 5);
        }
      }

      expect(_items(columns).single, isA<RectRunRenderItem>());
      expect(_items(rows).single, isA<RectRunRenderItem>());
      await check(columns, (canvas, paint) {
        for (final (i, s) in spots.indexed) {
          canvas.drawRect(Rect.fromLTWH(s.dx, s.dy, 5, length(i)), paint);
        }
      });
      await check(tolerance: roughly, rows, (canvas, paint) {
        for (final (i, s) in spots.indexed) {
          canvas.drawRect(Rect.fromLTWH(s.dx, s.dy, length(i), 5), paint);
        }
      });
    });

    test('turned and scaled bars of one width are one call', () async {
      final spots = _scattered(40);
      for (final fill in [_ink, _glass]) {
        void draw(Flut5Engine e) {
          for (final (i, s) in spots.indexed) {
            e.push();
            e.translate(s.dx, s.dy);
            e.rotate(i * 0.31);
            e.scale(1.5);
            e.rect(-3, -8, 6, 10 + i * 0.3);
            e.pop();
          }
        }

        final items = _items(draw, fill: fill);
        expect(items.single, isA<RectRunRenderItem>());
        await check(fill: fill, tolerance: roughly, draw, (canvas, paint) {
          for (final (i, s) in spots.indexed) {
            canvas.save();
            canvas.translate(s.dx, s.dy);
            canvas.rotate(i * 0.31);
            canvas.scale(1.5);
            canvas.drawRect(Rect.fromLTWH(-3, -8, 6, 10 + i * 0.3), paint);
            canvas.restore();
          }
        });
      }
    });

    test('quarter turns keep edges exactly upright', () async {
      final spots = _scattered(24);
      void draw(Flut5Engine e) {
        for (final (i, s) in spots.indexed) {
          _turned(
            e,
            s.dx.roundToDouble(),
            s.dy.roundToDouble(),
            i * math.pi / 2,
            () => e.rect(-4, 0, 8, 10),
          );
        }
      }

      final pixels = await _drawn(draw);
      // Whole coordinates on an upright edge leave no pixel half covered.
      for (var i = 0; i < pixels.length; i += 4) {
        expect(pixels[i], anyOf(0x0E, 0xFF));
      }
    });

    test('a few sizes are one call each', () async {
      final spots = _scattered(90);
      void squares(Flut5Engine e) {
        for (final (i, s) in spots.indexed) {
          e.square(s.dx, s.dy, 6.0 + i % 3 * 4);
        }
      }

      void circles(Flut5Engine e) {
        for (final (i, s) in spots.indexed) {
          e.circle(s.dx, s.dy, 6.0 + i % 3 * 4);
        }
      }

      expect(_items(squares), hasLength(3));
      for (final run in _items(squares).cast<RectRunRenderItem>()) {
        expect(run.mode, ui.PointMode.points);
        expect(run.points, hasLength(2 * spots.length ~/ 3));
      }
      expect(_items(circles), hasLength(3));
      expect(_items(circles), everyElement(isA<CircleRunRenderItem>()));
      await check(squares, (canvas, paint) {
        for (final (i, s) in spots.indexed) {
          final side = 6.0 + i % 3 * 4;
          canvas.drawRect(Rect.fromLTWH(s.dx, s.dy, side, side), paint);
        }
      });
      // Impeller gives a circle drawn as a point other edges. It never gets
      // one: these are the web's rules.
      if (ui.ImageFilter.isShaderFilterSupported) return;
      await check(circles, (canvas, paint) {
        for (final (i, s) in spots.indexed) {
          canvas.drawCircle(s, (6.0 + i % 3 * 4) / 2, paint);
        }
      });
    });

    test('sizes that are all different are drawn as they are', () async {
      final spots = _scattered(120);
      void draw(Flut5Engine e) {
        for (final (i, s) in spots.indexed) {
          e.rect(s.dx, s.dy, 4 + i * 0.13, 5 + i * 0.17);
        }
      }

      expect(_items(draw), everyElement(isA<RectRenderItem>()));
      expect(_items(draw), hasLength(spots.length));
      await check(draw, (canvas, paint) {
        for (final (i, s) in spots.indexed) {
          final size = Size(4 + i * 0.13, 5 + i * 0.17);
          canvas.drawRect(s & size, paint);
        }
      });
    });

    test('an arc of more than a full turn starts over', () async {
      // An arc and a path are smoothed differently along their edges.
      int light(Uint8List pixels) {
        var sum = 0;
        for (var i = 0; i < pixels.length; i += 4) {
          sum += pixels[i];
        }
        return sum;
      }

      for (final mode in ArcMode.values) {
        for (final turns in [0.1, 0.5, 0.9, 1.0, 1.1, 1.5, 2.0, 3.2]) {
          void draw(Flut5Engine e) =>
              e.arc(160, 120, 200, 160, 0.4, 0.4 + turns * 2 * math.pi, mode);
          final expected = light(await _merged(draw));
          expect(
            light(await _drawn(draw)),
            closeTo(expected, expected * 0.002),
            reason: '${mode.name}, $turns turns',
          );
        }
      }
    });

    test('ellipses, rounded rects and arcs are drawn as they are', () async {
      final spots = _scattered(45);
      void draw(Flut5Engine e) {
        for (final (i, s) in spots.indexed) {
          switch (i % 3) {
            case 0:
              e.ellipse(s.dx, s.dy, 20, 9);
            case 1:
              e.rect(s.dx, s.dy, 18, 11, 4);
            case 2:
              e.arc(s.dx, s.dy, 22, 22, 0.3, 2.4, ArcMode.pie);
          }
        }
      }

      final items = _items(draw);
      expect(items.whereType<EllipseRenderItem>(), hasLength(15));
      expect(items.whereType<RectRenderItem>(), hasLength(15));
      expect(items.whereType<ArcRenderItem>(), hasLength(15));
      expect(items, hasLength(45));
      await check(draw, (canvas, paint) {
        for (final (i, s) in spots.indexed) {
          switch (i % 3) {
            case 0:
              canvas.drawOval(
                Rect.fromCenter(center: s, width: 20, height: 9),
                paint,
              );
            case 1:
              canvas.drawRRect(
                RRect.fromRectAndRadius(
                  s & const Size(18, 11),
                  const Radius.circular(4),
                ),
                paint,
              );
            case 2:
              canvas.drawArc(
                Rect.fromCenter(center: s, width: 22, height: 22),
                0.3,
                2.1,
                true,
                paint,
              );
          }
        }
      });
    });

    test('turned ones are drawn on a canvas turned for them', () async {
      final spots = _scattered(30);
      void draw(Flut5Engine e) {
        for (final (i, s) in spots.indexed) {
          _turned(e, s.dx, s.dy, 0.1 + i * 0.4, () => e.ellipse(0, 0, 24, 8));
        }
      }

      final items = _items(draw);
      expect(items, hasLength(30));
      expect(items, everyElement(isA<TurnedRenderItem>()));
      await check(tolerance: roughly, draw, (canvas, paint) {
        for (final (i, s) in spots.indexed) {
          canvas.save();
          canvas.translate(s.dx, s.dy);
          canvas.rotate(0.1 + i * 0.4);
          canvas.drawOval(const Rect.fromLTRB(-12, -4, 12, 4), paint);
          canvas.restore();
        }
      });
    });

    test('ellipses as wide as they are high are circles', () {
      final spots = _scattered(20);
      final items = _items((e) {
        for (final s in spots) {
          e.ellipse(s.dx, s.dy, 12, 12);
        }
      });
      expect(items.single, isA<CircleRunRenderItem>());
    });

    test('polygons have a path each', () async {
      final spots = _scattered(40);
      final corners = [
        const Offset(12, 0),
        const Offset(-8, 7),
        const Offset(-4, 0),
        const Offset(-8, -7),
      ];
      for (final fill in [_ink, _glass]) {
        void draw(Flut5Engine e) {
          for (final (i, s) in spots.indexed) {
            if (i.isEven) {
              e.triangle(s.dx, s.dy, s.dx + 3, s.dy + 17, s.dx + 14, s.dy + 5);
            } else {
              e.beginShape();
              for (final c in corners) {
                e.vertex(s.dx + c.dx, s.dy + c.dy);
              }
              e.endShape(close: true);
            }
          }
        }

        final items = _items(draw, fill: fill);
        expect(items, hasLength(spots.length));
        expect(items, everyElement(isA<PathRenderItem>()));
        await check(fill: fill, draw, (canvas, paint) {
          for (final (i, s) in spots.indexed) {
            final points = i.isEven
                ? [s, s + const Offset(3, 17), s + const Offset(14, 5)]
                : [for (final c in corners) s + c];
            canvas.drawPath(Path()..addPolygon(points, true), paint);
          }
        });
      }
    });

    test('different kinds share a run until the paint changes', () {
      const red = Color(0xFFFF0000);
      final spots = _scattered(30);
      final items = _items((e) {
        for (final s in spots) {
          e.circle(s.dx, s.dy, 9);
          e.rect(s.dx, s.dy, 7, 7);
        }
        e.fill(red);
        e.rect(10, 10, 50, 50);
        e.fill(_ink);
        e.rect(20, 20, 7, 7);
      });
      expect(items.map((item) => item.runtimeType), [
        CircleRunRenderItem,
        RectRunRenderItem,
        RectRenderItem,
        RectRenderItem,
      ]);
      expect((items[2] as RectRenderItem).fillPaint!.color, isSameColorAs(red));
    });
  });

  group('in one path', () {
    /// Checks that [draw] makes one path, the one it has always made. Its
    /// shapes may be in another order, which rounds a few pixels differently.
    Future<Uint8List> check(void Function(Flut5Engine e) draw) async {
      expect(_items(draw).single, isA<PathRenderItem>());
      final pixels = await _drawn(draw);
      expect(_worst(pixels, await _merged(draw)), lessThanOrEqualTo(1));
      return pixels;
    }

    test('touching cells leave no gaps between them', () async {
      const step = 9.3;
      void draw(Flut5Engine e) {
        for (var i = 0; i < 20 * 15; i++) {
          final x = 20.4 + i % 20 * step, y = 20.6 + i ~/ 20 * step;
          e.rect(x, y, step, step);
        }
      }

      final pixels = await check(draw);
      for (var y = 22; y < 20 + 15 * 9; y++) {
        for (var x = 22; x < 20 + 20 * 9; x++) {
          _expectSolid(pixels, x, y);
        }
      }
    });

    test('cells moved or turned into place', () async {
      await check((e) {
        for (var i = 0; i < 60; i++) {
          e.push();
          e.translate(20.4 + i % 10 * 12.7, 20.6 + i ~/ 10 * 12.7);
          e.rect(0, 0, 12.7, 12.7);
          e.pop();
        }
      });
      await check((e) {
        e.translate(120, 20);
        e.rotate(0.4);
        e.scale(1.3);
        for (var i = 0; i < 60; i++) {
          e.rect(i % 10 * 9.7, i ~/ 10 * 9.7, 9.7, 9.7);
        }
      });
    });

    test('cells whose sizes were rounded', () async {
      for (final (columns, rows) in [(2, 1), (1, 2), (3, 3), (9, 7)]) {
        void draw(Flut5Engine e) {
          for (var i = 0; i < columns * rows; i++) {
            final x = 20.3 + i % columns * 12.7, y = 20.6 + i ~/ columns * 12.7;
            e.rect(x, y, 13, 13);
          }
        }

        await check(draw);
      }
    });

    test('blocks that share part of an edge', () async {
      // A wall: each row is half a brick off the one above.
      await check((e) {
        for (var row = 0; row < 8; row++) {
          for (var i = 0; i < 8; i++) {
            e.rect(20.3 + (i + row % 2 / 2) * 22, 30.7 + row * 11, 22, 11);
          }
        }
      });
      // A roof wider than the house, upright and turned.
      for (final angle in [0.0, 0.23]) {
        await check((e) {
          e.translate(60.3, 80.4);
          e.rotate(angle);
          e.rect(0, 0, 50, 40);
          e.triangle(-10, 0, 25, -30, 60, 0);
        });
      }
    });

    test('a row of rounded cards on a bar', () async {
      await check((e) {
        for (var i = 0; i < 4; i++) {
          e.rect(20.3 + i * 30.2, 30.4, 30.2, 40, 6);
        }
        e.rect(20.3, 70.4, 4 * 30.2, 20);
      });
    });

    test('the slices of a pie', () async {
      await check((e) {
        var from = 0.2;
        for (final part in [0.9, 0.4, 1.7, 0.8, 1.3]) {
          e.arc(150.3, 110.6, 120, 120, from, from + part, ArcMode.pie);
          from += part;
        }
      });
    });

    test('a mesh of triangles', () async {
      double wave(int x, int y) => 6 * math.sin(x * 1.3 + y * 0.7);
      Offset corner(int x, int y) =>
          Offset(30 + x * 16 + wave(x, y), 30 + y * 14 + wave(y, x));
      await check((e) {
        for (var y = 0; y < 9; y++) {
          for (var x = 0; x < 12; x++) {
            final a = corner(x, y), b = corner(x + 1, y);
            final c = corner(x, y + 1), d = corner(x + 1, y + 1);
            e.triangle(a.dx, a.dy, b.dx, b.dy, c.dx, c.dy);
            e.triangle(b.dx, b.dy, d.dx, d.dy, c.dx, c.dy);
          }
        }
      });
    });

    test('a brush stroke of circles that grow', () async {
      await check((e) {
        for (var i = 0; i < 120; i++) {
          final t = i / 119;
          e.circle(30 + t * 250, 120 + 60 * math.sin(t * 5), 8 + 14 * t);
        }
      });
    });

    test('a ribbon of turned bars', () async {
      await check((e) {
        for (var i = 0; i < 80; i++) {
          _turned(e, 40 + i * 3, 120, i * 0.05, () => e.rect(-2, -30, 4, 60));
        }
      });
    });

    /// Draws [structure], which fits to the right of x = 285, after many
    /// shapes that have nothing to do with it, and checks that it alone makes
    /// a path.
    Future<Uint8List> checkAmongOthers(
      void Function(Flut5Engine e) structure,
    ) async {
      void draw(Flut5Engine e) {
        for (final s in _scattered(60)) {
          e.rect(s.dx, s.dy, 5, 5);
        }
        structure(e);
      }

      final items = _items(draw);
      expect(items.map((item) => item.runtimeType), [
        RectRunRenderItem,
        PathRenderItem,
      ]);
      expect(
        (items.last as PathRenderItem).path.getBounds().left,
        greaterThan(285),
      );
      return _drawn(draw);
    }

    test('only the shapes that need it', () async {
      final blocks = await checkAmongOthers((e) {
        e.rect(290.5, 40.5, 20, 20);
        e.rect(290.5, 60.5, 20, 20);
      });
      _expectSolid(blocks, 300, 60);

      // The head of an arrow on its shaft, turned and upright.
      for (final angle in [0.1, 0.0]) {
        final arrow = await checkAmongOthers((e) {
          e.translate(300, 100.3);
          e.rotate(angle);
          e.rect(-4, 0, 8, 40);
          e.triangle(-12, 0, 0, -20, 12, 0);
        });
        if (angle != 0) continue;
        for (var y = 92; y < 110; y++) {
          _expectSolid(arrow, 300, y);
        }
      }

      // Cells placed with single-precision coordinates.
      final places = Float32List.fromList([
        for (var i = 0; i < 4; i++) ...[
          288.7 + i % 2 * 12.7,
          20.4 + i ~/ 2 * 12.7,
        ],
      ]);
      final cells = await checkAmongOthers((e) {
        for (var i = 0; i < 8; i += 2) {
          e.rect(places[i], places[i + 1], 12.7, 12.7);
        }
      });
      for (var at = 0; at < 22; at++) {
        _expectSolid(cells, 301, 22 + at);
        _expectSolid(cells, 290 + at, 33);
      }
    });

    test('shapes that touch one which needs a path', () async {
      // A hill on top of a block, whichever comes first, and a block further
      // away. The hill has a curve, and which way that winds isn't known.
      void hill(Flut5Engine e) {
        e.beginShape();
        e.vertex(40.5, 100.5);
        e.bezierVertex(70, 40, 100, 40, 140.5, 100.5);
        e.endShape(close: true);
      }

      void block(Flut5Engine e) => e.rect(40.5, 100.5, 100, 30);
      for (final parts in [
        [hill, block],
        [block, hill],
      ]) {
        void draw(Flut5Engine e) {
          for (final part in parts) {
            part(e);
          }
          e.rect(200, 100.5, 30, 30);
        }

        expect(_items(draw).map((item) => item.runtimeType), [
          RectRenderItem,
          PathRenderItem,
        ]);
        final pixels = await _drawn(draw);
        for (var x = 45; x < 135; x++) {
          _expectSolid(pixels, x, 100);
        }
      }
    });

    test('polygons of many corners and those that cross themselves', () {
      final star = _items((e) {
        for (final s in _scattered(12)) {
          e.star(s.dx, s.dy, 4, 10, 5);
        }
      });
      expect(star.single, isA<PathRenderItem>());
      final bow = _items((e) {
        e.quad(20, 20, 40, 40, 40, 20, 20, 40);
        e.quad(120, 20, 140, 40, 140, 20, 120, 40);
      });
      expect(bow.single, isA<PathRenderItem>());
    });

    test('very many tiny polygons', () {
      List<Flut5RenderItem> triangles(int count) => _items((e) {
        for (final s in _scattered(count)) {
          e.triangle(s.dx, s.dy, s.dx + 6, s.dy + 2, s.dx + 1, s.dy + 5);
        }
      });
      expect(triangles(400), hasLength(400));
      expect(triangles(600).single, isA<PathRenderItem>());
    });

    test('a shape wound the other way cuts no hole into them', () async {
      void draw(Flut5Engine e) {
        // Counter-clockwise, with a curve, so it needs the batch's path.
        e.beginShape();
        e.vertex(60, 60);
        e.vertex(60, 160);
        e.bezierVertex(90, 190, 130, 190, 160, 160);
        e.vertex(160, 60);
        e.endShape(close: true);
        for (var i = 0; i < 12; i++) {
          e.rect(80.5 + i % 4 * 10, 80.5 + i ~/ 4 * 10, 10, 10);
        }
      }

      final pixels = await _drawn(draw);
      for (var y = 70; y < 150; y++) {
        for (var x = 70; x < 150; x++) {
          _expectSolid(pixels, x, y);
        }
      }
    });
  });

  group('odd input', () {
    test('negative and zero sizes', () async {
      void draw(Flut5Engine e) {
        e.rect(100, 60, -40, 20);
        e.rect(100, 120, 40, -20);
        e.rect(180, 60, 0, 40);
        e.circle(220, 60, 0);
        e.ellipse(220, 90, 30, 0);
        e.triangle(200, 150, 200, 150, 200, 150);
        e.arc(250, 150, 40, 40, 1, 1, ArcMode.pie);
      }

      expect(_worst(await _drawn(draw), await _merged(draw)), 0);
    });

    test('round corners with negative sizes', () async {
      void drawCards(Flut5Engine e, {required bool isNegative}) {
        void card(double x, double y, double w, double h, [double? right]) =>
            isNegative
            ? e.rect(x + w, y + h, -w, -h, 9, right)
            : e.rect(x, y, w, h, 9, right);
        card(40, 60, 70, 40);
        card(150, 60, 70, 40, 2);
        e
          ..stroke(const Color(0xFFFFFFFF))
          ..strokeWeight(3);
        card(40, 130, 70, 40);
        card(150, 130, 70, 40, 2);
      }

      // A small one may be drawn in another way, as on a usual screen here.
      for (final ratio in [2.0, _fineScreen]) {
        final negative = await _drawn(
          (e) => drawCards(e, isNegative: true),
          pixelRatio: ratio,
        );
        final positive = await _drawn(
          (e) => drawCards(e, isNegative: false),
          pixelRatio: ratio,
        );
        expect(_worst(negative, positive), lessThan(40));
      }
    });

    test('coordinates that are no place', () {
      for (final bad in [double.infinity, double.negativeInfinity, 1e300]) {
        final items = _items((e) {
          e.rect(bad, 10, 20, 20);
          e.rect(10, 10, bad, 20);
          e.circle(bad, 10, 20);
          e.circle(10, 10, bad);
          e.ellipse(10, bad, 20, 10);
          e.ellipse(10, 10, 20, bad);
          e.rect(bad, 10, 20, 20, 4);
          e.triangle(10, 10, bad, 20, 30, 30);
          _turned(e, bad, 10, 0.3, () => e.rect(0, 0, 10, 10));
          _turned(e, 10, 10, 0.3, () => e.ellipse(0, bad, 10, 20));
          _turned(e, 10, 10, 0.3, () => e.triangle(0, 0, 9, bad, 9, 9));
          e.push();
          e.scale(bad.isFinite ? 1e200 : bad);
          e.rect(1, 1, bad, 10);
          e.ellipse(1, 1, 10, 20);
          e.triangle(1, 1, 10, 20, 5, 30);
          e.pop();
          e.arc(bad, 10, 20, 20, 0, 2, ArcMode.pie);
          e.arc(10, 10, 20, 20, 0, bad.isFinite ? 2 : bad, ArcMode.pie);
          for (final s in _scattered(10)) {
            e.rect(s.dx, s.dy, 5, 5);
          }
        });
        expect(items.whereType<RectRunRenderItem>(), isNotEmpty);
      }
    });
  });

  group('with other drawing', () {
    test('text stays on top of earlier shapes and under later ones', () {
      final items = _items((e) {
        e.textSize(20);
        e.rect(20, 20, 60, 30);
        e.text('label', 30, 30);
        // Clear of the label: may go beneath it, with the first.
        e.rect(200, 20, 60, 30);
        // On the label: has to cover it.
        e.rect(25, 25, 60, 30);
      });
      final text = items.indexWhere(
        (item) =>
            item is TextDynamicRenderItem || item is TextDynamicBatchRenderItem,
      );
      expect(text, 1);
      expect(items, hasLength(3));
      expect((items.first as RectRunRenderItem).points, hasLength(8));
    });

    test('lines and points between two runs keep their place', () {
      final items = _items((e) {
        e.rect(20, 20, 30, 30);
        e.stroke(const Color(0xFFFF0000));
        e.line(0, 0, 100, 100);
        e.noStroke();
        e.rect(30, 30, 30, 30);
      });
      expect(items.map((item) => item.runtimeType), [
        RectRenderItem,
        MultiLineRenderItem,
        RectRenderItem,
      ]);
    });

    test('shadows and pixelate scopes keep their one path', () {
      void draw(Flut5Engine e) {
        for (final s in _scattered(12)) {
          e.rect(s.dx, s.dy, 12, 12);
        }
      }

      final shadowed = _items((e) {
        e.shadow(3, 3, 6);
        draw(e);
      });
      expect(shadowed.single, isA<PathRenderItem>());

      final pixelated = _items((e) {
        draw(e);
        e.beginPixelate(6);
        draw(e);
        e.endPixelate();
        draw(e);
      });
      expect(pixelated.whereType<RectRunRenderItem>(), hasLength(2));
      expect(pixelated.whereType<PathRenderItem>(), hasLength(1));
    });

    test('blurred shapes are still blurred one by one', () {
      final items = _items((e) {
        e.rect(20, 20, 30, 30);
        e.blur(4);
        e.rect(80, 20, 30, 30);
        e.rect(140, 20, 30, 30);
        e.noBlur();
        e.rect(200, 20, 30, 30);
      });
      expect(items, hasLength(4));
      expect(items, everyElement(isA<RectRenderItem>()));
      expect((items[1] as RectRenderItem).fillPaint!.maskFilter, isNotNull);
      expect((items[3] as RectRenderItem).fillPaint!.maskFilter, isNull);
    });

    test('a clip still gets the shapes themselves', () async {
      void draw(Flut5Engine e) {
        e.rect(10, 10, 20, 20);
        e.clip(() {
          for (final s in _scattered(12)) {
            e.rect(s.dx, s.dy, 25, 25);
          }
        });
        e.rect(0, 0, 300, 220);
      }

      expect(_worst(await _drawn(draw), await _merged(draw)), 0);
    });
  });

  group('small figures', () {
    /// A fish of 40 by 24 pixels: a body, a tail, a fin and an eye socket.
    void fish(Flut5Engine e, double x, double y, {double size = 1}) {
      e.ellipse(x + 24 * size, y + 12 * size, 32 * size, 20 * size);
      e.triangle(x, y, x, y + 24 * size, x + 14 * size, y + 12 * size);
      e.triangle(
        x + 20 * size,
        y + 6 * size,
        x + 30 * size,
        y + 6 * size,
        x + 22 * size,
        y + 1 * size,
      );
      e.circle(x + 33 * size, y + 9 * size, 9 * size);
    }

    test('share one path', () async {
      void draw(Flut5Engine e) => fish(e, 50, 40);
      expect(_items(draw, pixelRatio: 2).single, isA<PathRenderItem>());
      expect(await _drawn(draw, pixelRatio: 2), await _merged(draw));
    });

    test('are drawn one by one once they are large on the screen', () {
      expect(
        _items((e) => fish(e, 10, 10, size: 6), pixelRatio: 2),
        unorderedEquals([
          isA<EllipseRenderItem>(),
          isA<PathRenderItem>(),
          isA<PathRenderItem>(),
          isA<CircleRenderItem>(),
        ]),
      );
    });

    test('are the smaller the finer the screen is', () {
      void draw(Flut5Engine e) {
        for (var i = 0; i < 5; i++) {
          final x = 20.0 + i * 19, y = 20 + (i * 37) % 70.0;
          e.triangle(x, y, x + 9, y + 2, x + 2, y + 11);
        }
      }

      expect(_items(draw, pixelRatio: 1), hasLength(1));
      expect(_items(draw, pixelRatio: 2), hasLength(1));
      expect(_items(draw, pixelRatio: 4), hasLength(5));
    });

    test('may be long and narrow, up to what the GPU takes', () {
      void draw(Flut5Engine e) {
        for (var i = 0; i < 24; i++) {
          final x = 4.0 + i * 13;
          e.triangle(x, 20, x + 8, 22, x + 2, 31);
        }
      }

      expect(_items(draw, pixelRatio: 3), hasLength(1));
      expect(_items(draw, pixelRatio: 3.5), hasLength(24));
    });

    test('of many shapes are no larger than the GPU takes either', () {
      void draw(Flut5Engine e) {
        for (var i = 0; i < 60; i++) {
          final x = 20.0 + (i * 37) % 131, y = 20.0 + (i * 53) % 127;
          e.triangle(x, y, x + 8, y + 2, x + 2, y + 11);
        }
      }

      expect(_items(draw, pixelRatio: 1.7), hasLength(1));
      expect(_items(draw, pixelRatio: 2), hasLength(60));
    });

    test('keep to one call when that draws all of them', () {
      expect(
        _items((e) {
          for (var i = 0; i < 6; i++) {
            e.circle(20.0 + i * 9, 20 + (i * 7) % 30, 8);
          }
        }, pixelRatio: 2).single,
        isA<CircleRunRenderItem>(),
      );
      expect(
        _items((e) {
          for (var i = 0; i < 6; i++) {
            e.square(20.0 + i * 11, 20 + (i * 7) % 30, 8);
          }
        }, pixelRatio: 2).single,
        isA<RectRunRenderItem>(),
      );
    });

    test('of two simple shapes gain nothing from a path', () {
      expect(
        _items((e) {
          e.circle(20, 20, 8);
          e.circle(35, 24, 12);
        }, pixelRatio: 2),
        everyElement(isA<CircleRenderItem>()),
      );
    });

    test('of many circles share a call for each size', () {
      final items = _items((e) {
        final random = math.Random(5);
        for (var i = 0; i < 90; i++) {
          e.circle(
            20 + random.nextDouble() * 50,
            20 + random.nextDouble() * 50,
            3.0 + i % 3,
          );
        }
      }, pixelRatio: 2);
      expect(items, hasLength(3));
      expect(items, everyElement(isA<CircleRunRenderItem>()));
    });

    void wing(Flut5Engine e, double x, double y) {
      e.beginShape();
      e.vertex(x, y);
      e.bezierVertex(x + 14, y - 18, x + 30, y - 12, x + 34, y);
      e.endShape(close: true);
    }

    test('join the path of a curve of their colour', () async {
      void draw(Flut5Engine e) {
        wing(e, 40, 60);
        e.triangle(42, 62, 52, 62, 46, 74);
        e.circle(64, 66, 7);
      }

      expect(_items(draw, pixelRatio: 2).single, isA<PathRenderItem>());
      expect(await _drawn(draw, pixelRatio: 2), await _merged(draw));
    });

    test('stay out of a path that is far away', () {
      expect(
        _items((e) {
          wing(e, 10, 30);
          e.triangle(262, 202, 272, 202, 266, 214);
          e.circle(284, 206, 7);
        }, pixelRatio: 2),
        hasLength(3),
      );
    });

    test('are still blended one by one where they let light through', () {
      expect(
        _items((e) => fish(e, 50, 40), fill: _glass, pixelRatio: 2),
        hasLength(4),
      );
    });

    test('leave nothing behind for the shapes after them', () {
      void scattered(Flut5Engine e) {
        for (final s in _scattered(12)) {
          e.rect(s.dx, s.dy, 5 + s.dx / 20, 5 + s.dy / 20);
          e.triangle(s.dx, s.dy, s.dx + 9, s.dy + 2, s.dx + 1, s.dy + 8);
        }
      }

      final alone = _items(scattered, pixelRatio: 2);
      final items = _items((e) {
        fish(e, 50, 40);
        e.fill(const Color(0xFF20A0FF));
        scattered(e);
      }, pixelRatio: 2);
      expect(items, hasLength(alone.length + 1));
    });

    test('know the pixel ratio of the display', () {
      final e = Flut5Engine()..devicePixelRatio = 3;
      expect(e.renderQueue.pixelRatio, 3);
      expect(e.devicePixelRatio, 3);
    });
  });

  test('off the web everything shares a path', () {
    Flut5RenderQueue.debugWebBatching = false;
    final items = _items((e) {
      for (final s in _scattered(30)) {
        e.rect(s.dx, s.dy, 5, 5);
        e.ellipse(s.dx, s.dy, 12, 7);
        e.triangle(s.dx, s.dy, s.dx + 9, s.dy + 2, s.dx + 1, s.dy + 8);
      }
    });
    expect(items.single, isA<PathRenderItem>());
  });
}
