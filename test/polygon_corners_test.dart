import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/flut5.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Custom polygons go into the batch corner by corner, or in one call on the
/// web, where those with few corners have a path each instead. Either way they
/// have to be what they always were: each polygon a path of its own, added
/// with the fold's matrix.
void main() {
  // So fine a screen that no polygon is small enough to share a path with the
  // others for that reason.
  const fineScreen = 16.0;

  tearDown(() => Flut5RenderQueue.debugWebBatching = null);

  Future<Uint8List> pixelsOf(Path path) async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..scale(2)
      ..drawPath(path, Paint()..color = const Color(0xFF123456));
    final picture = recorder.endRecording();
    final image = picture.toImageSync(600, 600);
    final bytes = await image.toByteData();
    image.dispose();
    picture.dispose();
    return bytes!.buffer.asUint8List();
  }

  /// The numbers a path can be asked for, which tell corners apart that are
  /// too close together for a pixel to show it.
  List<double> outlineOf(Path path) {
    final bounds = path.getBounds();
    final numbers = [bounds.left, bounds.top, bounds.right, bounds.bottom];
    for (final contour in path.computeMetrics()) {
      numbers.add(contour.length);
      for (var part = 0; part <= 12; part++) {
        final at = contour.getTangentForOffset(contour.length * part / 12);
        if (at != null) numbers.addAll([at.position.dx, at.position.dy]);
      }
    }
    return numbers;
  }

  List<Offset> polygon(
    math.Random random,
    double x,
    double y, {
    int fewest = 3,
    int most = 10,
  }) {
    final corners = fewest + random.nextInt(most - fewest + 1);
    final way = random.nextBool() ? 1 : -1;
    final turn = random.nextDouble() * 7;
    return [
      for (var i = 0; i < corners; i++)
        Offset.fromDirection(
              turn + way * i * 2 * math.pi / corners,
              6 + random.nextDouble() * 8,
            ) +
            Offset(x, y),
    ];
  }

  void draw(Flut5Engine engine, List<Offset> corners, {required bool close}) {
    engine.beginShape();
    for (final corner in corners) {
      engine.vertex(corner.dx, corner.dy);
    }
    engine.endShape(close: close);
  }

  Path outline(List<Offset> corners, {required bool close}) {
    final path = Path()..moveTo(corners.first.dx, corners.first.dy);
    for (final corner in corners.skip(1)) {
      path.lineTo(corner.dx, corner.dy);
    }
    if (close) path.close();
    return path;
  }

  /// All the polygons [engine] has drawn, in one path.
  Path drawnBy(Flut5Engine engine) {
    engine.renderQueue.flushPending();
    final items = engine.renderQueue.items.cast<PathRenderItem>();
    if (items.length == 1) return items.single.outline;
    final all = Path();
    for (final item in items) {
      all.addPath(item.outline, Offset.zero);
    }
    return all;
  }

  /// [corners] the way round a batch keeps a fill: clockwise.
  List<Offset> clockwise(List<Offset> corners) {
    var area = 0.0;
    for (var i = 0; i < corners.length; i++) {
      final a = corners[i], b = corners[(i + 1) % corners.length];
      area += a.dx * b.dy - a.dy * b.dx;
    }
    return area < 0 ? corners.reversed.toList() : corners;
  }

  const folds = [
    ('where they are', 1.0, 0.0),
    ('turned', 1.0, 0.7),
    ('scaled', 1.37, 0.0),
    ('turned and scaled', 0.61, -2.1),
  ];

  /// Draws 60 polygons of [fewest] to [most] corners, each [scale]d, turned by
  /// [angle] and perhaps [moved], and returns the engine and the path they
  /// should make together.
  (Flut5Engine, Path) drawMany(
    double scale,
    double angle, {
    required bool moved,
    required int fewest,
    required int most,
  }) {
    final random = math.Random(12);
    final engine = Flut5Engine()
      ..devicePixelRatio = fineScreen
      ..noStroke()
      ..fill(const Color(0xFF123456));
    final expected = Path();
    for (var i = 0; i < 60; i++) {
      // Apart from each other, so all of them may share one path.
      final x = 20.0 + (i % 8) * 36, y = 20.0 + (i ~/ 8) * 36;
      final dx = moved ? x + random.nextDouble() : 0.0;
      final dy = moved ? y + random.nextDouble() : 0.0;
      final corners = polygon(
        random,
        moved ? 0 : x,
        moved ? 0 : y,
        fewest: fewest,
        most: most,
      );
      final close = random.nextBool();
      engine.push();
      if (moved) engine.translate(dx, dy);
      if (angle != 0) engine.rotate(angle);
      if (scale != 1) engine.scale(scale);
      draw(engine, corners, close: close);
      engine.pop();

      final a = math.cos(angle) * scale, b = math.sin(angle) * scale;
      final matrix = Float64List(16)
        ..[0] = a
        ..[1] = b
        ..[4] = -b
        ..[5] = a
        ..[10] = 1
        ..[12] = dx
        ..[13] = dy
        ..[15] = 1;
      expected.addPath(
        outline(clockwise(corners), close: close),
        Offset.zero,
        matrix4: matrix,
      );
    }
    return (engine, expected);
  }

  for (final web in [false, true]) {
    group(web ? 'one call per polygon' : 'corner by corner', () {
      setUp(() => Flut5RenderQueue.debugWebBatching = web);

      for (final (name, scale, angle) in folds) {
        for (final moved in [false, true]) {
          test('fills ${moved ? 'moved and ' : ''}$name', () async {
            final (engine, expected) = drawMany(
              scale,
              angle,
              moved: moved,
              fewest: web ? 10 : 3,
              most: web ? 17 : 10,
            );
            engine.renderQueue.flushPending();
            final item = engine.renderQueue.items.single as PathRenderItem;
            expect(outlineOf(item.outline), outlineOf(expected));
            expect(await pixelsOf(item.outline), await pixelsOf(expected));
          });
        }
      }

      test('a clip masks with the polygon', () async {
        final engine = Flut5Engine()
          ..noStroke()
          ..fill(const Color(0xFF123456));
        const corners = [Offset(10, 10), Offset(90, 20), Offset(40, 80)];
        engine.clip(() {
          engine.translate(5, 0);
          draw(engine, corners, close: true);
        });
        engine.rect(0, 0, 100, 100);
        engine.renderQueue.flushPending();

        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        for (final item in engine.renderQueue.items) {
          item.execute(canvas);
        }
        final image = recorder.endRecording().toImageSync(300, 300);
        final bytes = (await image.toByteData())!;
        bool covered(int x, int y) => bytes.getUint8((y * 300 + x) * 4 + 3) > 0;
        expect(covered(50, 35), isTrue);
        expect(covered(20, 60), isFalse);
        expect(covered(92, 60), isFalse);
      });

      test('an outline is drawn the way round it was given', () {
        final engine = Flut5Engine()
          ..noFill()
          ..stroke(const Color(0xFF123456));
        const corners = [Offset(10, 40), Offset(40, 40), Offset(40, 10)];
        draw(engine, corners, close: false);
        engine.renderQueue.flushPending();
        final item = engine.renderQueue.items.single as PathRenderItem;
        final contour = item.outline.computeMetrics().single;
        expect(contour.isClosed, isFalse);
        expect(contour.length, closeTo(60, 1e-6));
        expect(contour.getTangentForOffset(0)!.position, corners.first);
        expect(contour.getTangentForOffset(60)!.position, corners.last);
      });

      test('polygon() and star() fill the same pixels', () async {
        final engine = Flut5Engine()
          ..devicePixelRatio = fineScreen
          ..noStroke()
          ..fill(const Color(0xFF123456))
          ..translate(3.3, 1.7)
          ..triangle(20, 20, 60, 30, 30, 60)
          ..quad(80, 20, 120, 25, 115, 60, 85, 55)
          ..polygon(160, 40, 22, 7)
          ..star(220, 40, 12, 24, 5);
        final path = drawnBy(engine);

        Flut5RenderQueue.debugWebBatching = !web;
        final other = Flut5Engine()
          ..devicePixelRatio = fineScreen
          ..noStroke()
          ..fill(const Color(0xFF123456))
          ..translate(3.3, 1.7)
          ..triangle(20, 20, 60, 30, 30, 60)
          ..quad(80, 20, 120, 25, 115, 60, 85, 55)
          ..polygon(160, 40, 22, 7)
          ..star(220, 40, 12, 24, 5);
        final otherPath = drawnBy(other);
        expect(outlineOf(path), outlineOf(otherPath));
        expect(await pixelsOf(path), await pixelsOf(otherPath));
      });
    });
  }

  group('a path for each on the web', () {
    setUp(() => Flut5RenderQueue.debugWebBatching = true);

    for (final (name, scale, angle) in folds) {
      for (final moved in [false, true]) {
        test('fills ${moved ? 'moved and ' : ''}$name', () {
          final (engine, expected) = drawMany(
            scale,
            angle,
            moved: moved,
            fewest: 3,
            most: 9,
          );
          final path = drawnBy(engine);
          expect(engine.renderQueue.items, hasLength(60));
          // Closed or not makes no difference to a fill, so only where the
          // contours lie is compared.
          final drawn = path.computeMetrics().toList();
          final contours = expected.computeMetrics().toList();
          for (final (i, contour) in contours.indexed) {
            final box = contour.extractPath(0, contour.length).getBounds();
            final own = drawn[i].extractPath(0, drawn[i].length).getBounds();
            expect(own, rectMoreOrLessEquals(box, epsilon: 1e-3));
            for (var at = 0.0; at < contour.length; at += 1.7) {
              expect(
                drawn[i].getTangentForOffset(at)!.position,
                offsetMoreOrLessEquals(
                  contour.getTangentForOffset(at)!.position,
                  epsilon: 1e-3,
                ),
              );
            }
          }
        });
      }
    }
  });
}
