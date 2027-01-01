// Figures that come back with the same numbers keep their corners in the mesh of a
// browser. They have to look as they did when those were found.
@TestOn('vm')
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_figure_cache.dart';
import 'package:flut5/core/render/flut5_shape_mesh.dart';
import 'package:flut5/core/render/flut5_traced_path.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Where a figure goes: scaled, turned and moved as a whole.
class const _Spot(
  final double x,
  final double y, {
  final double angle = 0,
  final double size = 1,
}) {
  /// What undoes it.
  _Spot get back => _Spot(
    (-math.cos(angle) * x - math.sin(angle) * y) / size,
    (math.sin(angle) * x - math.cos(angle) * y) / size,
    angle: -angle,
    size: 1 / size,
  );
}

/// A path with what [draw] draws, at [spot].
Flut5TracedPath _at(_Spot spot, void Function(Path path) draw) {
  final figure = Flut5TracedPath();
  draw(figure);
  final cos = spot.size * math.cos(spot.angle);
  final sin = spot.size * math.sin(spot.angle);
  return Flut5TracedPath()..addPath(
    figure,
    Offset.zero,
    matrix4: Float64List(16)
      ..[0] = cos
      ..[1] = sin
      ..[4] = -sin
      ..[5] = cos
      ..[10] = 1
      ..[12] = spot.x
      ..[13] = spot.y
      ..[15] = 1,
  );
}

void _heart(Path path) => path
  ..moveTo(0, -8)
  ..cubicTo(12, -24, 28, -4, 0, 18)
  ..cubicTo(-28, -4, -12, -24, 0, -8)
  ..close();

void _leaf(Path path) => path
  ..moveTo(-20, 0)
  ..quadraticBezierTo(0, -20, 20, 0)
  ..quadraticBezierTo(0, 20, -20, 0)
  ..close();

void _star(Path path, {double reach = 20}) => path.addPolygon([
  for (var i = 0; i < 10; i++)
    Offset(
      (i.isEven ? reach : reach * 0.45) * math.cos(i * math.pi / 5),
      (i.isEven ? reach : reach * 0.45) * math.sin(i * math.pi / 5),
    ),
], true);

void _zigzag(Path path) => path
  ..moveTo(-20, 0)
  ..lineTo(-8, 14)
  ..lineTo(2, -12)
  ..lineTo(20, 9);

final Map<String, void Function(Path path)> _figures = {
  'heart': _heart,
  'leaf': _leaf,
  'star': _star,
  'zigzag': _zigzag,
  'square': (path) => path.addRect(const Rect.fromLTRB(-9, -7, 9, 7)),
  'card': (path) => path.addRRect(
    RRect.fromRectAndCorners(
      const Rect.fromLTRB(-20, -12, 20, 12),
      topLeft: const Radius.circular(9),
      bottomRight: const Radius.elliptical(12, 5),
    ),
  ),
  'pie': (path) => path
    ..moveTo(0, 0)
    ..arcTo(const Rect.fromLTRB(-20, -20, 20, 20), 0.3, 2, false)
    ..close(),
  'oval': (path) => path.addOval(const Rect.fromLTRB(-20, -9, 20, 9)),
  'two apart': (path) => path
    ..addRect(const Rect.fromLTRB(-60, -9, -40, 9))
    ..addOval(const Rect.fromLTRB(30, -20, 70, 20)),
  'hole': (path) => path
    ..addRect(const Rect.fromLTRB(-20, -20, 20, 20))
    ..addOval(const Rect.fromLTRB(-7.7, -7.7, 7.7, 7.7)),
};

Paint _filled(int color, [BlendMode mode = BlendMode.srcOver]) => Paint()
  ..color = Color(color)
  ..blendMode = mode;

Paint _outlined(
  int color, {
  double width = 3,
  StrokeJoin join = StrokeJoin.miter,
  StrokeCap cap = StrokeCap.butt,
}) => Paint()
  ..style = PaintingStyle.stroke
  ..color = Color(color)
  ..strokeWidth = width
  ..strokeJoin = join
  ..strokeCap = cap;

Flut5ShapeMesh _mesh([Flut5FigureCache? figures]) =>
    Flut5ShapeMesh(figures: figures)
      ..place(1, 0, 0, 1, 0, 0, scale: 2)
      ..addCircle(5, 5, 4, _filled(0xFF00FF00));

/// Whether a mesh that knows [figures] can take [path].
bool _add(Flut5ShapeMesh mesh, Flut5TracedPath path, Paint paint) =>
    PathRenderItem(path, null, null).addShapeTo(mesh, paint);

/// Expects that what was added to [kept] is what was added to [traced].
void _expectSame(Flut5ShapeMesh kept, Flut5ShapeMesh traced, String reason) {
  void expectNear(Float32List a, Float32List b, double off) {
    expect(a.length, b.length, reason: reason);
    for (var i = 0; i < a.length; i++) {
      if ((a[i] - b[i]).abs() > off) {
        fail('$reason: ${a[i]} is not ${b[i]}, number $i of ${a.length}');
      }
    }
  }

  expectNear(kept.positions, traced.positions, 1e-3);
  // Those of whole ellipses are large numbers.
  expectNear(kept.coordinates, traced.coordinates, 2e-2);
  expect(kept.colors, traced.colors, reason: reason);
}

/// Draws what [draw] draws in some frames that share [figures], each time at
/// another of the [spots] and as if it had never been there. Returns whether a
/// mesh could take it.
///
/// What it is compared with always has the numbers of the second frame, in which
/// the figure is kept, and lies on a canvas that is turned for it. With other
/// numbers its inside would be cut into other triangles.
bool _expectSteady(
  Flut5FigureCache figures,
  void Function(Path path) draw,
  List<_Spot> spots,
  Paint paint,
  String reason, {
  _Axes axes = const _Axes(1, 0, 0, 1, 0, 0),
}) {
  var isTaken = false;
  for (final (frame, spot) in spots.indexed) {
    final kept = _mesh(figures), traced = _mesh();
    axes.place(kept);
    axes.at(spot).at(spots[1].back).place(traced);
    isTaken = _add(traced, _at(spots[1], draw), paint);
    final isKept = _add(kept, _at(spot, draw), paint);
    if (frame == 0 || !isTaken) continue;
    expect(isKept, isTrue, reason: reason);
    _expectSame(kept, traced, '$reason, $frame');
  }
  return isTaken;
}

/// How a canvas lies, see [Flut5ShapeMesh.place].
class const _Axes(
  final double xx,
  final double yx,
  final double xy,
  final double yy,
  final double dx,
  final double dy,
) {
  double get scale => 2 * math.sqrt(xx * xx + yx * yx);

  void place(Flut5ShapeMesh mesh) =>
      mesh.place(xx, yx, xy, yy, dx, dy, scale: scale);

  _Axes at(_Spot spot) {
    final a = spot.size * math.cos(spot.angle);
    final b = spot.size * math.sin(spot.angle);
    return _Axes(
      xx * a + xy * b,
      yx * a + yy * b,
      xy * a - xx * b,
      yy * a - yx * b,
      xx * spot.x + xy * spot.y + dx,
      yx * spot.x + yy * spot.y + dy,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    Flut5Shaders.debugLoadsShapes = true;
    await Flut5Shaders.load();
    expect(Flut5Shaders.shapes, isNotNull);
  });
  setUp(() => Flut5ShapeMesh.debugIsUsed = true);
  tearDown(() => Flut5ShapeMesh.debugIsUsed = null);

  group('A figure that is kept has the corners it would have anew', () {
    final paints = {
      'filled': _filled(0xFF3377CC),
      'filled, see-through': _filled(0x803377CC),
      'outlined': _outlined(0xFF221100),
      'outlined, see-through': _outlined(0x80221100),
      'wide': _outlined(0xFF221100, width: 9),
      'thinner than a pixel': _outlined(0xFF221100, width: 0.3),
      'round': _outlined(
        0xFF221100,
        join: StrokeJoin.round,
        cap: StrokeCap.round,
      ),
      'with round corners': _outlined(0xFF221100, join: StrokeJoin.round),
      'with round ends': _outlined(0xFF221100, cap: StrokeCap.round),
      'cut off': _outlined(
        0xFF221100,
        join: StrokeJoin.bevel,
        cap: StrokeCap.square,
      ),
    };

    for (final MapEntry(key: name, value: draw) in _figures.entries) {
      test(name, () {
        // All of them at once: none may get the corners of another.
        final figures = Flut5FigureCache();
        var taken = 0;
        for (final MapEntry(key: look, value: paint) in paints.entries) {
          final reason = '$name, $look';
          final spots = [
            for (var i = 0; i < 4; i++)
              _Spot(50 + 7.3 * i, 60 - 3.1 * i, angle: 0.7 * i),
          ];
          if (_expectSteady(figures, draw, spots, paint, reason)) taken++;
          _expectSteady(
            figures,
            draw,
            [
              for (var i = 0; i < 4; i++)
                _Spot(50, 60.0 + i, angle: 1.0 * i, size: 1.7),
            ],
            paint,
            '$reason, larger',
          );
          _expectSteady(
            figures,
            draw,
            spots,
            paint,
            '$reason, mirrored',
            axes: const _Axes(-1, 0, 0, 1, 200, 0),
          );
          _expectSteady(
            figures,
            draw,
            spots,
            paint,
            '$reason, on a canvas turned and scaled',
            axes: const _Axes(2, 1, -1, 2, 9, 5),
          );
        }
        if (name != 'hole') {
          expect(taken, greaterThan(paints.length ~/ 2));
          expect(figures.count, greaterThan(taken));
        }
      });
    }
  });

  test('It is known from its second time on', () {
    final figures = Flut5FigureCache();
    final paint = _filled(0xFF3377CC);
    final counts = <int>[];
    for (var frame = 0; frame < 3; frame++) {
      _add(_mesh(figures), _at(_Spot(9.0 * frame, 0), _heart), paint);
      counts.add(figures.count);
    }
    expect(counts, [0, 1, 1]);
  });

  test('Figures that differ in one number are two', () {
    final figures = Flut5FigureCache();
    final paint = _filled(0xFF3377CC);
    for (var round = 0; round < 3; round++) {
      for (var i = 0; i < 40; i++) {
        final kept = _mesh(figures), traced = _mesh();
        final path = _at(
          _Spot(50, 50, angle: round + i * 0.1),
          (path) => path
            ..moveTo(0, -20)
            ..lineTo(20, 0)
            ..quadraticBezierTo(0, 20 + i * 0.01, -20, 0)
            ..close(),
        );
        _add(kept, path, paint);
        _add(traced, path, paint);
        _expectSame(kept, traced, 'figure $i in round $round');
      }
    }
    expect(figures.count, 40);
  });

  test('Figures with one key are told apart by their numbers', () {
    // These two give the same sum: it weighs each number 1.0314159 times as much
    // as the next.
    void sharing(Path path, double x, double y) => path
      ..moveTo(0, -20)
      ..lineTo(20 + x, y)
      ..lineTo(0, 30)
      ..lineTo(-20, 0)
      ..close();
    final paths = [
      _at(const _Spot(50, 50), (path) => sharing(path, 10, 0)),
      _at(const _Spot(50, 50), (path) => sharing(path, 0, 10.314159)),
    ];
    const look = Flut5FigureLook(2, 1, -1, 2);
    expect(
      Flut5FigureCache.keyOf(paths[0], look),
      Flut5FigureCache.keyOf(paths[1], look),
    );
    final figures = Flut5FigureCache();
    for (var round = 0; round < 4; round++) {
      for (final path in paths) {
        final kept = _mesh(figures), traced = _mesh();
        _add(kept, path, _filled(0xFF3377CC));
        _add(traced, path, _filled(0xFF3377CC));
        _expectSame(kept, traced, 'round $round');
      }
    }
    final key = Flut5FigureCache.keyOf(paths[1], look)!;
    expect(figures.find(key, paths[1], look), isNotNull);
    expect(figures.find(key, paths[0], look), isNull);
    const wider = Flut5FigureLook(2, 1, 3, 2);
    expect(figures.find(key, paths[1], wider), isNull);
  });

  test('Numbers that are none, and far too large ones, are not kept', () {
    final figures = Flut5FigureCache();
    for (final odd in [double.nan, double.infinity, 1e300, -1e300]) {
      for (var frame = 0; frame < 4; frame++) {
        for (final paint in [_filled(0xFF3377CC), _outlined(0xFF3377CC)]) {
          final path = _at(
            _Spot(50, 50, angle: 1.0 * frame),
            (path) => path
              ..moveTo(0, -20)
              ..lineTo(20, odd)
              ..lineTo(0, 20)
              ..close(),
          );
          expect(_add(_mesh(figures), path, paint), _add(_mesh(), path, paint));
        }
      }
    }
    expect(figures.count, 0);
    // One that is scaled to nothing has no coordinates to keep them in.
    for (var frame = 0; frame < 4; frame++) {
      final path = _at(const _Spot(50, 50, size: 0), _heart);
      final kept = _mesh(figures);
      _add(kept, path, _filled(0xFF3377CC));
      expect(kept.positions.every((number) => number.isFinite), isTrue);
    }
    expect(figures.count, 0);
  });

  test('Far from its origin it is as exact as near it', () {
    // A world as large as a map, with a camera above it that moves.
    void leafAt(Path path, double place) => path
      ..moveTo(place - 20, place)
      ..quadraticBezierTo(place, place - 20, place + 20, place)
      ..quadraticBezierTo(place, place + 20, place - 20, place)
      ..close();
    for (final world in [3e3, 1e6, 1e7]) {
      for (final paint in [_filled(0xFF3377CC), _outlined(0xFF221100)]) {
        // The camera is a part of the figure's place, or of the canvas's.
        for (final isOnCanvas in [false, true]) {
          final figures = Flut5FigureCache();
          for (var frame = 0; frame < 4; frame++) {
            final away = 100.0 + 8 * frame - world;
            final kept = _mesh(figures), traced = _mesh();
            final path = Flut5TracedPath();
            if (isOnCanvas) {
              for (final mesh in [kept, traced]) {
                mesh.place(1, 0, 0, 1, away, away, scale: 2);
              }
              leafAt(path, world);
            } else {
              final figure = Flut5TracedPath();
              leafAt(figure, world);
              path.addPath(figure, Offset(away, away));
            }
            _add(kept, path, paint);
            _add(traced, path, paint);
            _expectSame(kept, traced, '$world, $isOnCanvas, frame $frame');
          }
        }
      }
    }
  });

  test('Scaled down a lot, its outline stays as wide', () {
    for (final size in [0.1, 1e-3, 1e-4]) {
      final figures = Flut5FigureCache();
      for (var i = 0; i < 40; i++) {
        final path = _at(
          _Spot(50, 50, size: size * (1 + i ~/ 2 * 0.005)),
          (path) => _star(path, reach: 20 / size),
        );
        final kept = _mesh(figures), traced = _mesh();
        _add(kept, path, _outlined(0xFF221100, width: 6));
        _add(traced, path, _outlined(0xFF221100, width: 6));
        _expectSame(kept, traced, 'scaled by $size, $i');
      }
    }
  });

  test('One that was parked far away comes back whole', () {
    for (final away in [1e15, 1e18, 1e300, double.infinity]) {
      for (final paint in [_filled(0xFF3377CC), _outlined(0xFF221100)]) {
        final figures = Flut5FigureCache();
        final spot = _Spot(away, 50, angle: 0.3);
        for (var frame = 0; frame < 3; frame++) {
          _add(_mesh(figures), _at(spot, _heart), paint);
        }
        for (var frame = 0; frame < 3; frame++) {
          final kept = _mesh(figures), traced = _mesh();
          final path = _at(const _Spot(50, 50, angle: 0.3), _heart);
          _add(kept, path, paint);
          _add(traced, path, paint);
          _expectSame(kept, traced, 'after $away, frame $frame');
        }
      }
    }
  });

  test('In a whole frame it goes on from the part before', () {
    final figures = Flut5FigureCache();
    for (var round = 0; round < 3; round++) {
      final frames = [
        for (final shared in [figures, null])
          Flut5ShapeMesh(isFrame: true, figures: shared)
            ..place(1, 0, 0, 1, 0, 0, scale: 2),
      ];
      for (final frame in frames) {
        for (final mode in [
          BlendMode.srcOver,
          BlendMode.plus,
          BlendMode.srcOver,
        ]) {
          // The second part starts with the figure as it comes for the second time.
          for (var i = 0; i < (mode == BlendMode.srcOver ? 1 : 2); i++) {
            final path = _at(_Spot(20.0 * i, 50, angle: 1.0 * round), _leaf);
            expect(_add(frame, path, _filled(0x803377CC, mode)), isTrue);
          }
        }
        expect(frame.partCount, 3);
      }
      for (var i = 0; i < 3; i++) {
        expect(
          frames[0].partAt(i).firstVertex,
          frames[1].partAt(i).firstVertex,
        );
      }
      _expectSame(frames[0], frames[1], 'round $round');
    }
    expect(figures.count, 1);
  });

  test('It is not kept where a canvas call has no room for it', () {
    final figures = Flut5FigureCache();
    final paint = _filled(0xFF3377CC);
    final path = _at(const _Spot(50, 50), _heart);
    _add(_mesh(figures), path, paint);
    final meshes = [_mesh(figures), _mesh()];
    for (final mesh in meshes) {
      while (mesh.vertexCount < 65500) {
        mesh.addCircle(5, 5, 4, paint);
      }
      expect(_add(mesh, path, paint), isTrue);
      expect(mesh.partCount, 2);
    }
    _expectSame(meshes[0], meshes[1], 'over two calls');
    expect(figures.count, 0);
  });

  test('In a scope that shows its pixels outlines are as they were', () {
    final figures = Flut5FigureCache();
    final paint = _outlined(0xFF221100, width: 0.3);
    for (var frame = 0; frame < 4; frame++) {
      for (final showsPixels in [false, true]) {
        final kept = _mesh(figures)..showsPixels = showsPixels;
        final traced = _mesh()..showsPixels = showsPixels;
        final path = Flut5TracedPath();
        _star(path);
        expect(_add(kept, path, paint), _add(traced, path, paint));
        _expectSame(kept, traced, 'pixels: $showsPixels, frame $frame');
      }
    }
    expect(figures.count, 1);
  });

  group('The cache', () {
    Flut5TracedPath numbered(int number) => _at(
      const _Spot(50, 50),
      (path) => path
        ..moveTo(0, -20)
        ..quadraticBezierTo(20 + number / 7, 0, 0, 20)
        ..quadraticBezierTo(-20, 0, 0, -20)
        ..close(),
    );

    void drawAgain(Flut5FigureCache figures, int from, int to) {
      for (var time = 0; time < 10; time++) {
        final mesh = _mesh(figures);
        for (var i = from; i < to; i++) {
          _add(mesh, numbered(i), _filled(0xFF3377CC));
          if (mesh.isFull) mesh.clear();
        }
      }
    }

    test('lets go of figures that are no longer drawn', () {
      final figures = Flut5FigureCache();
      drawAgain(figures, 0, 100);
      expect(figures.count, 100);
      for (var frame = 0; frame < 300; frame++) {
        drawAgain(figures, 0, 10);
        figures.noteFrameEnded();
      }
      expect(figures.count, 10);
      for (var frame = 0; frame < 300; frame++) {
        figures.noteFrameEnded();
      }
      expect(figures.count, 0);
      expect(figures.bytes, 0);
    });

    test('has a limit, and keeps what it has when that is reached', () {
      final figures = Flut5FigureCache();
      for (var from = 0; from < 9000; from += 100) {
        drawAgain(figures, from, from + 100);
        expect(figures.bytes, lessThanOrEqualTo(Flut5FigureCache.mostBytes));
      }
      expect(figures.bytes, greaterThan(Flut5FigureCache.mostBytes * 0.95));
      final count = figures.count;
      expect(count, lessThan(9000));
      drawAgain(figures, 9000, 9100);
      expect(figures.count, count);
      final first = numbered(0);
      const look = Flut5FigureLook(2, 1, -1, 2);
      final key = Flut5FigureCache.keyOf(first, look)!;
      expect(figures.find(key, first, look), isNotNull);
    });

    test('leaves most figures alone while none is of use again', () {
      // New in every frame, or in every other one.
      for (final times in [1, 2]) {
        final figures = Flut5FigureCache();
        final mesh = _mesh(figures);
        for (var i = 0; i < 1024; i++) {
          expect(figures.skipsNext, isFalse);
          _add(mesh, numbered(i ~/ times), _filled(0xFF3377CC));
        }
        expect(figures.skipsNext, isTrue);
      }
    });

    test('looks at every figure while they come back', () {
      final figures = Flut5FigureCache();
      for (var frame = 0; frame < 40; frame++) {
        final mesh = _mesh(figures);
        for (var i = 0; i < 100; i++) {
          expect(figures.skipsNext, isFalse);
          _add(mesh, numbered(i), _filled(0xFF3377CC));
        }
        figures.noteFrameEnded();
      }
    });
  });

  test('A sketch looks the same in every frame', () async {
    Flut5RenderQueue.debugWebBatching = true;
    addTearDown(() => Flut5RenderQueue.debugWebBatching = null);
    const side = 240;
    void leaf(Flut5Engine e, double size) => e
      ..beginShape()
      ..vertex(-size, 0)
      ..quadraticVertex(0, -size, size, 0)
      ..quadraticVertex(0, size, -size, 0)
      ..endShape(close: true);

    void heart(Flut5Engine e) => e
      ..beginShape()
      ..vertex(0, -6)
      ..bezierVertex(8, -16, 20, -3, 0, 13)
      ..bezierVertex(-20, -3, -8, -16, 0, -6)
      ..endShape(close: true);

    void star(Flut5Engine e) {
      e.beginShape();
      for (var i = 0; i < 10; i++) {
        final reach = i.isEven ? 15 : 7, angle = i * math.pi / 5;
        e.vertex(reach * math.cos(angle), reach * math.sin(angle));
      }
      e.endShape(close: true);
    }

    void withHole(Flut5Engine e) => e
      ..beginShape()
      ..vertex(-14, -10)
      ..vertex(14, -10)
      ..quadraticVertex(0, 0, 14, 10)
      ..vertex(-14, 10)
      ..beginContour()
      ..vertex(-7, -4)
      ..vertex(-7, 4)
      ..vertex(0, 0)
      ..endContour()
      ..endShape(close: true);

    void scene(Flut5Engine e) {
      e.background(const Color(0xFFFFFFFF));
      for (var i = 0; i < 24; i++) {
        e
          ..push()
          ..translate(20.5 + i % 6 * 40, 20.3 + i ~/ 6 * 40)
          ..rotate(i * 0.4)
          ..fill(Color(0xFF000000 | i * 0x1A2B3C & 0xFFFFFF));
        if (i.isEven) {
          e
            ..stroke(const Color(0xC0102030))
            ..strokeWeight(1 + i % 3)
            ..strokeJoin(StrokeJoin.values[i % 3]);
        } else {
          e.noStroke();
        }
        if (i % 5 == 1) e.scale(-1, 1);
        if (i % 5 == 2) e.scale(1.4, 0.8);
        if (i % 5 == 3) e.scale(1.5);
        if (i % 7 == 3) e.clipRect(-9, -30, 40, 60);
        switch (i % 4) {
          case 0:
            leaf(e, 14);
          case 1:
            heart(e);
          case 2:
            star(e);
          default:
            withHole(e);
        }
        e.pop();
      }
      e
        ..noStroke()
        ..beginPixelate(6)
        ..push()
        ..translate(40, 200)
        ..rotate(0.3);
      leaf(e, 30);
      e
        ..pop()
        ..endPixelate()
        ..beginBlur(4)
        ..push()
        ..translate(120, 200)
        ..rotate(0.3);
      leaf(e, 30);
      e
        ..pop()
        ..endBlur();
    }

    final engine = Flut5Engine();
    final queue = engine.renderQueue
      ..pixelRatio = 2
      ..liesOnScreenPixels = true
      ..trailKeepsScreenPixels = true;
    Uint8List? first;
    for (var frame = 0; frame < 5; frame++) {
      scene(engine);
      queue.flushPending();
      final recorder = ui.PictureRecorder();
      queue
        ..execute(Canvas(recorder)..scale(2))
        ..clear();
      final picture = recorder.endRecording();
      final image = await picture.toImage(2 * side, 2 * side);
      picture.dispose();
      final pixels = (await image.toByteData())!.buffer.asUint8List();
      image.dispose();
      first ??= pixels;
      var most = 0;
      for (var i = 0; i < pixels.length; i++) {
        most = math.max(most, (pixels[i] - first[i]).abs());
      }
      expect(most, lessThanOrEqualTo(2), reason: 'frame $frame');
    }
  });
}
