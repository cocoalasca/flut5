import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:flut5/flut5.dart';

// Deliberately mutable: it records every rect passed to createShader.
// ignore: prefer_const_constructors_in_immutables
class _RecordingGradient() extends LinearGradient {
  this : super(colors: [Colors.red, Colors.blue]);

  final shaderRects = <Rect>[];

  @override
  ui.Shader createShader(Rect rect, {TextDirection? textDirection}) {
    shaderRects.add(rect);
    return super.createShader(rect, textDirection: textDirection);
  }
}

/// A ball that has what it needs from the class it extends.
class _Mover(var Flut5Vector position) {
  void move() => position.x += 10;
}

class _MovingBall(super.position, @override var double radius)
    extends _Mover
    with Flut5MetaballMixin;

Flut5Metaball _ball(double x, double y, double radius) =>
    Flut5Metaball(Flut5Vector(x, y), radius);

/// The outline [draw] leaves in the queue as its only item.
Path _outlineOf(Flut5Engine engine) {
  engine.renderQueue.flushPending();
  return (engine.renderQueue.items.single as PathRenderItem).path;
}

/// Points every pixel or so along each contour of [path].
List<List<Offset>> _contoursOf(Path path) => [
  for (final metric in path.computeMetrics())
    [
      for (var at = 0.0; at < metric.length; at++)
        metric.getTangentForOffset(at)!.position,
    ],
];

/// Twice the area inside [contour], above 0 if it runs clockwise on screen.
double _turnOf(List<Offset> contour) {
  var sum = 0.0;
  for (var i = 0; i < contour.length; i++) {
    final a = contour[i], b = contour[(i + 1) % contour.length];
    sum += a.dx * b.dy - b.dx * a.dy;
  }
  return sum;
}

/// A path that only takes down the corners it is given.
class _CornerList() implements Path {
  final List<Offset> corners = [];

  @override
  void moveTo(double x, double y) => corners.add(Offset(x, y));
  @override
  void lineTo(double x, double y) => corners.add(Offset(x, y));
  @override
  void close() {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Every place where the outline of [field] crosses the side of a block, from
/// the strengths of all corners, each measured on its own.
List<Offset> _plainCrossingsOf(Flut5MetaballsField field) {
  final size = field.resolution;
  // One over the root of the strength: 1 on the outline, less inside.
  double distanceAt(int column, int row) {
    if (column < 0 || column > field.columns) return double.infinity;
    if (row < 0 || row > field.rows) return double.infinity;
    var strength = 0.0;
    for (final Flut5MetaballMixin(:position, :radius) in field.balls) {
      final x = column * size - position.x, y = row * size - position.y;
      strength += radius * radius / (x * x + y * y);
    }
    return 1 / math.sqrt(strength);
  }

  final crossings = <Offset>[];
  for (var row = -1; row <= field.rows; row++) {
    for (var column = -1; column <= field.columns; column++) {
      final here = distanceAt(column, row);
      for (final (right, down) in [(1, 0), (0, 1)]) {
        final there = distanceAt(column + right, row + down);
        if ((here <= 1) == (there <= 1)) continue;
        // Around the field the outline is closed right at its edge.
        final share = here.isInfinite
            ? 1.0
            : there.isInfinite
            ? 0.0
            : (1 - here) / (there - here);
        crossings.add(
          Offset((column + right * share) * size, (row + down * share) * size),
        );
      }
    }
  }
  return crossings;
}

Future<Uint8List> _pixelsOf(
  Flut5Engine engine, {
  int width = 200,
  int height = 200,
}) async {
  final recorder = ui.PictureRecorder();
  engine.renderQueue.execute(Canvas(recorder));
  final picture = recorder.endRecording();
  final image = picture.toImageSync(width, height);
  final data = await image.toByteData();
  image.dispose();
  picture.dispose();
  return data!.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    Flut5Engine.current = null;
    Flut5.instanceMode = false;
    Flut5RenderQueue.debugWebBatching = null;
  });

  group('Size', () {
    test('rows come first, then columns', () {
      final field = Flut5MetaballsField(4, 6);
      expect(field.rows, 4);
      expect(field.columns, 6);
      expect(field.resolution, 5);
      expect(field.width, 30);
      expect(field.height, 20);
      expect(field.linearInterpolation, isTrue);
    });

    test('resolution is the size of a block', () {
      final field = Flut5MetaballsField(4, 6, resolution: 2.5);
      expect(field.width, 15);
      expect(field.height, 10);
    });

    test('a field without blocks is refused', () {
      expect(() => Flut5MetaballsField(0, 6), throwsArgumentError);
      expect(() => Flut5MetaballsField(4, -1), throwsArgumentError);
      for (final resolution in [0.0, -5.0, double.nan, double.infinity]) {
        expect(
          () => Flut5MetaballsField(4, 6, resolution: resolution),
          throwsArgumentError,
        );
      }
    });
  });

  group('Balls', () {
    test('one is reached by its place and changed there', () {
      final engine = Flut5Engine();
      final field = Flut5MetaballsField(40, 40, flut5: engine)
        ..addBall(_ball(500, 500, 1))
        ..addBall(_ball(50, 50, 20));
      field.balls[1].radius = 30;
      field.balls[1].position = Flut5Vector(100, 90);
      field.balls[1].position.x += 10;
      field.draw(0, 0);
      final bounds = _outlineOf(engine).getBounds();
      expect(bounds.center.dx, closeTo(110, 0.2));
      expect(bounds.center.dy, closeTo(90, 0.2));
      expect(bounds.width, closeTo(60, 0.4));

      field.balls.removeAt(1);
      engine.renderQueue.clear();
      field.draw(0, 0);
      engine.renderQueue.flushPending();
      expect(engine.renderQueue.items, isEmpty);
    });

    test('a class of its own keeps its type and what it extends', () {
      final engine = Flut5Engine();
      final field = Flut5MetaballsField(40, 40, flut5: engine);
      final _MovingBall ball = field.addBall(
        _MovingBall(Flut5Vector(100, 90), 30),
      );
      expect(field.balls.single, same(ball));
      ball.move();
      field.draw(0, 0);
      final bounds = _outlineOf(engine).getBounds();
      expect(bounds.center.dx, closeTo(110, 0.2));
      expect(bounds.center.dy, closeTo(90, 0.2));
    });

    test('a ball follows the vector it was given', () {
      final position = Flut5Vector(10, 20);
      final ball = Flut5Metaball(position, 5);
      position.x = 40;
      expect(ball.position.x, 40);
    });
  });

  group('Outline', () {
    test('a single ball is a circle of its radius', () {
      final engine = Flut5Engine();
      final field = Flut5MetaballsField(20, 20, resolution: 5, flut5: engine);
      field.addBall(_ball(48, 53, 30));
      field.draw(100, 200);

      final contour = _contoursOf(_outlineOf(engine)).single;
      const center = Offset(148, 253);
      for (final point in contour) {
        expect((point - center).distance, closeTo(30, 0.2));
      }
    });

    test('without interpolation it only crosses the middle of sides', () {
      final engine = Flut5Engine();
      final field = Flut5MetaballsField(
        20,
        20,
        resolution: 10,
        linearInterpolation: false,
        flut5: engine,
      );
      field.addBall(_ball(98, 103, 42));
      field.draw(0, 0);

      final contour = _contoursOf(_outlineOf(engine)).single;
      for (var i = 0; i < contour.length; i++) {
        final step = contour[(i + 1) % contour.length] - contour[i];
        final isStraight = step.dx.abs() < 1e-3 || step.dy.abs() < 1e-3;
        final isDiagonal = (step.dx.abs() - step.dy.abs()).abs() < 1e-3;
        final passesCorner = step.distance < 1;
        expect(isStraight || isDiagonal || passesCorner, isTrue);
      }
      // Upright and level pieces run through the middle of blocks.
      final bounds = _outlineOf(engine).getBounds();
      for (final edge in [
        bounds.left,
        bounds.top,
        bounds.right,
        bounds.bottom,
      ]) {
        expect(edge % 10, 5);
      }
    });

    test('it moves evenly with a ball, small as it may be', () {
      final engine = Flut5Engine();
      final field = Flut5MetaballsField(20, 20, resolution: 10, flut5: engine);
      final ball = field.addBall(_ball(100, 100, 12));
      for (var step = 0; step <= 40; step++) {
        ball.position.x = 100 + step * 0.25;
        engine.renderQueue.clear();
        field.draw(0, 0);
        final bounds = _outlineOf(engine).getBounds();
        expect(bounds.right, closeTo(ball.position.x + 12, 0.8));
        expect(bounds.left, closeTo(ball.position.x - 12, 0.8));
      }
    });

    test('balls merge when they come close', () {
      final engine = Flut5Engine();
      final field = Flut5MetaballsField(20, 30, resolution: 10, flut5: engine);
      field.addBall(_ball(80, 100, 30));
      final other = field.addBall(_ball(230, 100, 30));
      field.draw(0, 0);
      expect(_contoursOf(_outlineOf(engine)), hasLength(2));

      other.position.x = 150;
      engine.renderQueue.clear();
      field.draw(0, 0);
      final path = _outlineOf(engine);
      expect(_contoursOf(path), hasLength(1));
      expect(path.contains(const Offset(115, 100)), isTrue);
    });

    test('a ring of balls leaves a hole that winds the other way', () {
      final engine = Flut5Engine();
      final field = Flut5MetaballsField(40, 40, resolution: 5, flut5: engine);
      for (var i = 0; i < 12; i++) {
        final angle = i * math.pi / 6;
        field.addBall(
          _ball(100 + 70 * math.cos(angle), 100 + 70 * math.sin(angle), 9),
        );
      }
      // So close that they touch, yet too weak to fill the middle.
      for (final ball in field.balls) {
        ball.radius = 14;
      }
      field.draw(0, 0);
      final path = _outlineOf(engine);
      final turns = _contoursOf(path).map(_turnOf).toList()..sort();
      expect(turns, hasLength(2));
      expect(turns.first, lessThan(0));
      expect(turns.last, greaterThan(-turns.first));
      expect(path.contains(const Offset(100, 100)), isFalse);
      expect(path.contains(const Offset(170, 100)), isTrue);
    });

    test('it always is where the balls say, saddles included', () {
      final random = math.Random(4);
      var saddles = 0;
      for (var round = 0; round < 60; round++) {
        final engine = Flut5Engine();
        final field = Flut5MetaballsField(
          24,
          24,
          resolution: 10,
          linearInterpolation: round.isEven,
          flut5: engine,
        );
        for (var i = 0; i < 12; i++) {
          field.addBall(
            _ball(
              random.nextDouble() * 240,
              random.nextDouble() * 240,
              8 + random.nextDouble() * 14,
            ),
          );
        }
        field.draw(0, 0);
        final path = _outlineOf(engine);
        double strengthAt(Offset point) {
          var strength = 0.0;
          for (final ball in field.balls) {
            final distance =
                (point - Offset(ball.position.x, ball.position.y)).distance;
            strength += math.pow(ball.radius / distance, 2);
          }
          return strength;
        }

        void check(Offset point) {
          final strength = strengthAt(point);
          // Too close to the outline to tell in single precision.
          if ((strength - 1).abs() < 1e-3) return;
          expect(path.contains(point), strength > 1);
        }

        for (var row = 1; row < 24; row++) {
          for (var column = 1; column < 24; column++) {
            final corner = Offset(column * 10, row * 10);
            check(corner);
            bool covers(double right, double down) =>
                strengthAt(corner + Offset(right, down)) >= 1;
            // Only two opposite corners are covered: the middle decides.
            if (covers(0, 0) == covers(10, 10) &&
                covers(10, 0) == covers(0, 10) &&
                covers(0, 0) != covers(10, 0)) {
              saddles++;
              check(corner + const Offset(5, 5));
            }
          }
        }
        // Nothing is wound around twice or backwards.
        expect(
          _contoursOf(path).map(_turnOf).fold(0.0, (sum, turn) => sum + turn),
          greaterThan(0),
        );
      }
      expect(saddles, greaterThan(5));
    });

    test('it crosses the blocks where every corner measured alone says', () {
      final random = math.Random(9);
      double upTo(double size) => random.nextDouble() * size;
      final fields = {
        'none near another': [_ball(60, 60, 30), _ball(230, 150, 45)],
        'one in another': [_ball(150, 100, 80), _ball(160, 100, 20)],
        'past the edges': [_ball(-40, 90, 70), _ball(290, 210, 60)],
        'far away': [_ball(-900, 100, 850), _ball(200, 100, 15)],
        'on corners': [_ball(100, 100, 30), _ball(150, 100, 25)],
        'as good as on a corner': [_ball(1e-160, 1e-160, 50)],
        'next to nothing': [_ball(100, 100, 1e-3), _ball(130, 80, 30)],
        for (var i = 0; i < 60; i++)
          'random $i': [
            for (var ball = 0; ball < 2 + i % 20; ball++)
              _ball(upTo(300), upTo(200), 2 + upTo(i.isEven ? 15 : 50)),
          ],
      };
      for (final MapEntry(key: name, value: balls) in fields.entries) {
        final engine = Flut5Engine();
        final field = Flut5MetaballsField(40, 60, flut5: engine);
        balls.forEach(field.addBall);
        final outline = _CornerList();
        engine.batchPath = outline;
        field.draw(0, 0);

        final expected = _plainCrossingsOf(field);
        expect(expected, isNotEmpty, reason: name);
        bool isIn(List<Offset> points, Offset point) =>
            points.any((other) => (other - point).distance < 1e-9);
        for (final crossing in expected) {
          expect(isIn(outline.corners, crossing), isTrue, reason: name);
        }
        for (final corner in outline.corners) {
          expect(isIn(expected, corner), isTrue, reason: name);
        }
      }
    });

    test('a blob that reaches past the field is closed at its edge', () {
      final engine = Flut5Engine();
      final field = Flut5MetaballsField(10, 10, resolution: 10, flut5: engine);
      field.addBall(_ball(0, 50, 30));
      field.draw(20, 40);
      final path = _outlineOf(engine);
      expect(_contoursOf(path), hasLength(1));
      expect(path.getBounds().left, 20);
      expect(path.getBounds().right, closeTo(50, 0.5));
    });

    test('a ball larger than the field fills it to its corners', () {
      final engine = Flut5Engine();
      final field = Flut5MetaballsField(3, 5, resolution: 10, flut5: engine);
      field.addBall(_ball(25, 15, 500));
      field.draw(7, 9);
      final path = _outlineOf(engine);
      expect(path.getBounds(), const Rect.fromLTWH(7, 9, 50, 30));
      final length = path.computeMetrics().single.length;
      expect(length, closeTo(160, 1e-3));
    });

    test('a ball on a corner of a block has a finite outline', () {
      final engine = Flut5Engine();
      final field = Flut5MetaballsField(10, 10, resolution: 10, flut5: engine);
      field.addBall(_ball(50, 50, 20));
      field.draw(0, 0);
      final bounds = _outlineOf(engine).getBounds();
      expect(bounds.isFinite, isTrue);
      expect(bounds.width, closeTo(40, 1e-3));
    });

    test('balls that make no sense leave the others alone', () {
      final engine = Flut5Engine();
      final field = Flut5MetaballsField(10, 10, resolution: 10, flut5: engine);
      field.addBall(_ball(50, 50, 20));
      field.draw(0, 0);
      final alone = _outlineOf(engine).getBounds();

      field.addBall(_ball(double.nan, 50, 20));
      field.addBall(_ball(50, double.infinity, 20));
      field.addBall(_ball(50, 50, double.nan));
      field.addBall(_ball(30, 30, 0));
      field.addBall(_ball(30, 30, -20));
      // Shrunk for so long that its square is 0, on a corner of a block.
      field.addBall(_ball(50, 50, 1e-170));
      engine.renderQueue.clear();
      field.draw(0, 0);
      expect(_outlineOf(engine).getBounds(), alone);
    });

    test('a field with nothing to show queues nothing', () {
      final engine = Flut5Engine();
      final field = Flut5MetaballsField(10, 10, resolution: 10, flut5: engine);
      field.draw(0, 0);
      field.addBall(_ball(500, 500, 10));
      field.draw(0, 0);
      field.addBall(_ball(50, 50, 20));
      engine.noFill();
      engine.noStroke();
      field.draw(0, 0);
      engine.renderQueue.flushPending();
      expect(engine.renderQueue.items, isEmpty);
    });
  });

  group('Style', () {
    PathRenderItem draw(void Function(Flut5Engine engine) style) {
      final engine = Flut5Engine();
      style(engine);
      Flut5MetaballsField(10, 10, resolution: 10, flut5: engine)
        ..addBall(_ball(50, 50, 20))
        ..draw(0, 0);
      engine.renderQueue.flushPending();
      return engine.renderQueue.items.single as PathRenderItem;
    }

    test('it takes the current fill and stroke', () {
      final item = draw((engine) {
        engine.fill(Colors.teal);
        engine.stroke(Colors.orange);
        engine.strokeWeight(6);
      });
      expect(item.fillPaint!.color.toARGB32(), Colors.teal.toARGB32());
      expect(item.strokePaint!.color.toARGB32(), Colors.orange.toARGB32());
      expect(item.strokePaint!.strokeWidth, 6);
    });

    test('noFill() and noStroke() leave one of them out', () {
      final outlined = draw((engine) {
        engine.noFill();
        engine.stroke(255);
      });
      expect(outlined.fillPaint, isNull);
      expect(outlined.strokePaint, isNotNull);

      final filled = draw((engine) {
        engine.fill(255);
        engine.noStroke();
      });
      expect(filled.fillPaint, isNotNull);
      expect(filled.strokePaint, isNull);
    });

    test('a gradient spans the field and stays while balls move', () {
      final engine = Flut5Engine();
      final gradient = _RecordingGradient();
      engine.fill(gradient);
      final field = Flut5MetaballsField(10, 20, resolution: 10, flut5: engine);
      final ball = field.addBall(_ball(50, 50, 20));
      field.draw(30, 40);
      ball.position.x = 90;
      field.draw(30, 40);
      expect(gradient.shaderRects, [const Rect.fromLTWH(30, 40, 200, 100)]);
    });
  });

  group('Picture', () {
    for (final webBatching in [false, true]) {
      final platform = webBatching ? 'in the browser' : 'in native apps';

      test('filled and stroked blobs with a hole, $platform', () async {
        Flut5RenderQueue.debugWebBatching = webBatching;
        final engine = Flut5Engine();
        engine.noStroke();
        // Under the hole, in the same colour: must still be seen.
        engine.fill(255, 0, 0);
        engine.circle(100, 100, 20);
        final field = Flut5MetaballsField(40, 40, resolution: 5, flut5: engine);
        for (var i = 0; i < 12; i++) {
          final angle = i * math.pi / 6;
          field.addBall(
            _ball(100 + 70 * math.cos(angle), 100 + 70 * math.sin(angle), 14),
          );
        }
        field.draw(0, 0);
        engine.stroke(0, 0, 255);
        engine.strokeWeight(4);
        engine.noFill();
        field.draw(0, 0);

        final pixels = await _pixelsOf(engine);
        List<int> at(int x, int y) =>
            pixels.sublist(4 * (y * 200 + x), 4 * (y * 200 + x) + 4);
        expect(at(170, 100), [255, 0, 0, 255]);
        expect(at(100, 100), [255, 0, 0, 255]);
        expect(at(100, 122), [0, 0, 0, 0]);
        expect(at(2, 2), [0, 0, 0, 0]);
        var bluePixels = 0;
        for (var i = 0; i < pixels.length; i += 4) {
          if (pixels[i + 2] == 255 && pixels[i] == 0) bluePixels++;
        }
        expect(bluePixels, greaterThan(500));
      });

      test('it moves, turns and grows with the canvas, $platform', () async {
        Flut5RenderQueue.debugWebBatching = webBatching;
        final engine = Flut5Engine();
        engine.noStroke();
        engine.fill(255);
        engine.translate(100, 100);
        engine.rotate(math.pi / 2);
        engine.scale(2);
        Flut5MetaballsField(10, 10, resolution: 4, flut5: engine)
          ..addBall(_ball(30, 20, 8))
          ..draw(0, 0);
        final pixels = await _pixelsOf(engine);
        // (30, 20) doubled is (60, 40), a quarter turn makes it (-40, 60).
        expect(pixels[4 * (160 * 200 + 60) + 3], 255);
        expect(pixels[4 * (140 * 200 + 160) + 3], 0);
      });
    }
  });

  test('it cuts a clip, painted or not', () async {
    for (final isPainted in [true, false]) {
      final engine = Flut5Engine();
      final field = Flut5MetaballsField(20, 20, resolution: 10, flut5: engine)
        ..addBall(_ball(100, 100, 50));
      engine.noStroke();
      if (!isPainted) engine.noFill();
      engine.push();
      engine.clip(() => field.draw(0, 0));
      engine.fill(255, 0, 0);
      engine.rect(0, 0, 200, 200);
      engine.pop();
      final pixels = await _pixelsOf(engine);
      expect(pixels[4 * (100 * 200 + 100)], 255);
      expect(pixels[4 * (100 * 200 + 20) + 3], 0);
    }
  });

  test('it goes into a batch like any other shape', () {
    final engine = Flut5Engine();
    final field = Flut5MetaballsField(10, 10, resolution: 10, flut5: engine)
      ..addBall(_ball(50, 50, 20));
    engine.beginBatch();
    field.draw(0, 0);
    field.draw(100, 0);
    engine.endBatch();
    final path = _outlineOf(engine);
    expect(path.contains(const Offset(50, 50)), isTrue);
    expect(path.contains(const Offset(150, 50)), isTrue);
  });

  group('Engine', () {
    test('a field made before any sketch draws on the running one', () {
      final field = Flut5MetaballsField(10, 10, resolution: 10)
        ..addBall(_ball(50, 50, 20));
      for (var i = 0; i < 2; i++) {
        final engine = Flut5Engine();
        Flut5Engine.current = engine;
        field.draw(0, 0);
        expect(_outlineOf(engine).getBounds().isEmpty, isFalse);
      }
    });

    test('drawing without a sketch says what is wrong', () {
      final field = Flut5MetaballsField(10, 10, resolution: 10);
      expect(() => field.draw(0, 0), throwsStateError);
    });

    test('instance mode asks for the engine', () {
      final engine = Flut5Engine();
      Flut5Engine.current = engine;
      Flut5.instanceMode = true;
      expect(() => Flut5MetaballsField(10, 10).draw(0, 0), throwsStateError);
      Flut5MetaballsField(10, 10, flut5: engine).draw(0, 0);
    });
  });
}
