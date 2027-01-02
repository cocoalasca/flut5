// Strips and fans of triangles in the mesh of a browser: they look as they do on
// a canvas, wherever a mesh takes them, folded and closed ones as well.
@TestOn('vm')
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_shape_mesh.dart';
import 'package:flut5/core/render/flut5_traced_path.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const int _side = 240;

typedef _Scene = void Function(Flut5Engine e);

Flut5Engine _queued(_Scene scene, {double ratio = 2}) {
  final engine = Flut5Engine();
  engine.renderQueue
    ..pixelRatio = ratio
    ..liesOnScreenPixels = true
    ..trailKeepsScreenPixels = true;
  engine.background(const Color(0xFFFFFFFF));
  scene(engine);
  engine.renderQueue.flushPending();
  return engine;
}

Future<Uint8List> _draw(
  _Scene scene, {
  required bool meshes,
  double ratio = 2,
}) async {
  Flut5ShapeMesh.debugIsUsed = meshes;
  final engine = _queued(scene, ratio: ratio);
  final recorder = ui.PictureRecorder();
  engine.renderQueue.execute(Canvas(recorder)..scale(ratio));
  engine.renderQueue.clear();
  final picture = recorder.endRecording();
  final side = (ratio * _side).round();
  final image = await picture.toImage(side, side);
  picture.dispose();
  final bytes = (await image.toByteData())!.buffer.asUint8List();
  image.dispose();
  return bytes;
}

class _RecordingCanvas() implements Canvas {
  final List<Symbol> calls = [];

  @override
  Float64List getTransform() => Matrix4.identity().storage;

  @override
  int getSaveCount() => 1;

  @override
  void noSuchMethod(Invocation invocation) => calls.add(invocation.memberName);
}

/// How many paths the canvas gets where a browser would draw [scene].
int _countPaths(_Scene scene) {
  Flut5ShapeMesh.debugIsUsed = true;
  final canvas = _RecordingCanvas();
  final engine = _queued(scene);
  engine.renderQueue.execute(canvas);
  engine.renderQueue.clear();
  return canvas.calls.where((call) => call == #drawPath).length;
}

/// The pixels that are off by more than a shade of an edge. [paths] is how many
/// paths are left to the canvas, where it may be any number if that is null.
Future<void> _expectSame(
  _Scene scene, {
  int mostOff = 40,
  int? paths = 0,
}) async {
  if (paths != null) expect(_countPaths(scene), paths);
  final a = await _draw(scene, meshes: true);
  final b = await _draw(scene, meshes: false);
  var off = 0, sum = 0;
  for (var i = 0; i < a.length; i += 4) {
    var most = 0;
    for (var c = 0; c < 3; c++) {
      most = math.max(most, (a[i + c] - b[i + c]).abs());
    }
    sum += most;
    if (most > 110) off++;
  }
  expect(off, lessThanOrEqualTo(mostOff));
  expect(sum / (a.length / 4), lessThan(1.5));
}

void _strip(Flut5Engine e, {double fold = 0, double x = 20, double y = 60}) {
  e.beginShape(ShapeMode.triangleStrip);
  for (var i = 0; i < 12; i++) {
    final isLow = i.isOdd;
    final height = fold > 0 && i % 5 == 3 ? -fold : 30.0;
    e.vertex(
      x + (i ~/ 2) * 34,
      y + math.sin(i * 1.3) * 8 + (isLow ? height : 0),
    );
  }
  e.endShape();
}

/// A ribbon along the way that [middleAt] gives for 0 to 1, that reaches as far
/// to either side as [halfAt] says.
List<Offset> _ribbon(
  int pairs,
  Offset Function(double share) middleAt,
  double Function(double share) halfAt,
) {
  final points = <Offset>[];
  for (var i = 0; i < pairs; i++) {
    final share = i / (pairs - 1), middle = middleAt(share);
    final along = middleAt(share + 1e-4) - middleAt(share - 1e-4);
    final aside = Offset(-along.dy, along.dx) / along.distance * halfAt(share);
    points
      ..add(middle - aside)
      ..add(middle + aside);
  }
  return points;
}

Offset _wave(double share) =>
    Offset(20 + 200 * share, 120 + 60 * math.sin(share * 9));
Offset _loops(double share) => Offset(
  20 + 180 * share + 50 * math.sin(share * 13),
  120 + 65 * math.cos(share * 13),
);

void _drawStrip(Flut5Engine e, List<Offset> points) =>
    _drawFacets(e, points, isFan: false);

void _drawFacets(Flut5Engine e, List<Offset> points, {required bool isFan}) {
  e.beginShape(isFan ? ShapeMode.triangleFan : ShapeMode.triangleStrip);
  for (final point in points) {
    e.vertex(point.dx, point.dy);
  }
  e.endShape();
}

/// Opaque and see-through, without an outline.
const List<Color> _fills = [Color(0xFF143C28), Color(0x80143C28)];

/// How many pixels of the two pictures differ by more than an edge that is
/// smoothed in another way does, where [fill] is on white.
Future<int> _countOff(_Scene scene, Color fill) async {
  final mesh = await _draw(scene, meshes: true);
  final canvas = await _draw(scene, meshes: false);
  var off = 0;
  for (var i = 0; i < mesh.length; i += 4) {
    if ((mesh[i] - canvas[i]).abs() > 100 * fill.a) off++;
  }
  return off;
}

/// How wide a black line looks where it goes through [at], in device pixels.
double _widthAt(Uint8List pixels, Offset at, double ratio) {
  const around = 4;
  final side = (ratio * _side).round();
  final x = (at.dx * ratio).round(), y = (at.dy * ratio).round();
  var ink = 0;
  for (var row = y - around; row < y + around; row++) {
    for (var column = x - around; column < x + around; column++) {
      ink += 255 - pixels[4 * (row * side + column)];
    }
  }
  return ink / (255 * 2 * around);
}

void _fan(Flut5Engine e, int slices, double sweep) {
  e.beginShape(ShapeMode.triangleFan);
  e.vertex(120, 120);
  for (var i = 0; i <= slices; i++) {
    final angle = sweep * i / slices, reach = i.isEven ? 80 : 60;
    e.vertex(120 + reach * math.cos(angle), 120 + reach * math.sin(angle));
  }
  e.endShape();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    Flut5Shaders.debugLoadsShapes = true;
    await Flut5Shaders.load();
    expect(Flut5Shaders.shapes, isNotNull);
  });
  tearDown(() => Flut5ShapeMesh.debugIsUsed = null);

  for (final weight in [0.0, 1.0, 3.0]) {
    for (final join in [StrokeJoin.miter, StrokeJoin.round, StrokeJoin.bevel]) {
      if (weight == 0 && join != StrokeJoin.miter) continue;
      void setPaints(Flut5Engine e) {
        e.fill(const Color(0xFF3377CC));
        if (weight == 0) {
          e.noStroke();
        } else {
          e
            ..stroke(const Color(0xFF221100))
            ..strokeWeight(weight)
            ..strokeJoin(join);
        }
      }

      test('A strip, $weight wide, ${join.name}', () async {
        await _expectSame((e) {
          setPaints(e);
          _strip(e);
          _strip(e, x: 23, y: 150);
        });
      });

      test('A strip that folds, $weight wide, ${join.name}', () async {
        await _expectSame((e) {
          setPaints(e);
          _strip(e, fold: 14);
          // The outline goes where the fill goes.
        }, paths: weight == 0 ? 1 : 2);
      });

      test('A turned strip, $weight wide, ${join.name}', () async {
        await _expectSame((e) {
          setPaints(e);
          e
            ..push()
            ..translate(60, 10)
            ..rotate(0.4);
          _strip(e);
          e.pop();
        });
      });

      test('Fans, $weight wide, ${join.name}', () async {
        await _expectSame((e) {
          setPaints(e);
          _fan(e, 12, 2 * math.pi);
        });
        await _expectSame((e) {
          setPaints(e);
          _fan(e, 7, 4);
        });
      });
    }
  }

  test('A strip with a see-through fill has no seams', () async {
    await _expectSame((e) {
      e
        ..noStroke()
        ..fill(const Color(0x803377CC));
      _strip(e);
    });
  });

  test('A strip that gets thinner than a pixel fades out', () async {
    for (final fill in _fills) {
      for (final pairs in [10, 16, 40]) {
        for (final widest in [2.0, 5.0]) {
          void drawTail(Flut5Engine e) {
            e
              ..noStroke()
              ..fill(fill);
            _drawStrip(
              e,
              _ribbon(pairs, _wave, (share) => widest * (1 - share)),
            );
          }

          void drawPenStroke(Flut5Engine e) {
            e
              ..noStroke()
              ..fill(fill);
            double halfAt(double share) =>
                0.1 + widest * (0.5 + 0.5 * math.sin(share * 23));
            _drawStrip(e, _ribbon(pairs, _wave, halfAt));
          }

          expect(await _countOff(drawTail, fill), lessThan(5));
          expect(await _countOff(drawPenStroke, fill), lessThan(5));
        }
      }
    }
  });

  test('A strip looks the same on both sides of the least width', () async {
    final paths = <int>{};
    for (final fill in _fills) {
      for (var step = 0; step <= 20; step++) {
        final least = 0.2 + step * 0.03;
        void drawTaper(Flut5Engine e) {
          e
            ..noStroke()
            ..fill(fill);
          _drawStrip(e, _ribbon(30, _wave, (share) => least + 5 * (1 - share)));
        }

        paths.add(_countPaths(drawTaper));
        expect(await _countOff(drawTaper, fill), 0);
      }
    }
    // It was thin enough for the canvas, and wide enough for the mesh.
    expect(paths, {0, 1});
  });

  test('A wide strip of thin triangles stays in the mesh', () {
    void drawFine(Flut5Engine e) {
      e
        ..noStroke()
        ..fill(_fills.last);
      _drawStrip(e, _ribbon(400, _wave, (share) => 6));
    }

    expect(_countPaths(drawFine), 0);
  });

  test('A strip that closes or crosses itself fills nothing else', () async {
    for (final fill in _fills) {
      for (final pairs in [13, 40]) {
        for (final sweep in [6.0, 6.25, 6.28, 2 * math.pi, 6.3, 7.0]) {
          Offset around(double share) =>
              const Offset(120, 120) + Offset.fromDirection(share * sweep, 70);
          void drawRing(Flut5Engine e) {
            e
              ..noStroke()
              ..fill(fill);
            _drawStrip(e, _ribbon(pairs, around, (share) => 9));
          }

          expect(await _countOff(drawRing, fill), lessThan(5));
        }
        void drawLoops(Flut5Engine e) {
          e
            ..noStroke()
            ..fill(fill);
          _drawStrip(e, _ribbon(pairs, _loops, (share) => 7));
        }

        expect(await _countOff(drawLoops, fill), lessThan(5));
      }
      // The inner side of this one crosses itself again and again.
      for (final turn in [0.35, 0.5, 0.65, 0.8]) {
        for (final count in [14, 22, 30]) {
          void drawCrossing(Flut5Engine e) {
            e
              ..noStroke()
              ..fill(fill);
            _drawStrip(e, [
              for (var i = 0; i < count; i++)
                Offset(120 + i * 0.9, 120) +
                    Offset.fromDirection(
                      i * turn,
                      40 + 7 * math.sin(i * 0.9) + (i.isOdd ? 11 : 0),
                    ),
            ]);
          }

          expect(await _countOff(drawCrossing, fill), lessThan(5));
        }
      }
    }
  });

  test(
    'A corner close to the other side of a strip fills nothing else',
    () async {
      for (final aside in [30.0, 43.0, 60.0]) {
        for (var gap = 0.1; gap < 1.4; gap += 0.1) {
          void drawNeck(Flut5Engine e) {
            e
              ..noStroke()
              ..fill(_fills.last);
            _drawStrip(e, [
              Offset(120 - aside, 170),
              const Offset(30, 103),
              Offset(120, 100 + gap),
              const Offset(210, 97),
              Offset(120 + aside, 170),
            ]);
          }

          expect(await _countOff(drawNeck, _fills.last), lessThan(5));
        }
      }
    },
  );

  test('A folded strip with an outline has holes, as on a canvas', () async {
    for (var seed = 0; seed < 25; seed++) {
      void drawFolded(Flut5Engine e) {
        final random = math.Random(seed);
        double place() => 40 + 160 * random.nextDouble();
        e
          ..fill(_fills.first)
          ..stroke(const Color(0xFFCC3300))
          ..strokeWeight(2);
        _drawStrip(e, [for (var i = 0; i < 9; i++) Offset(place(), place())]);
      }

      await _expectSame(drawFolded, paths: null, mostOff: 60);
    }
  });

  // Their outlines don't cross, so only the way the triangles go tells.
  const folded = {
    'A strip whose last point lies in its first triangle': (
      false,
      [Offset(40, 200), Offset(120, 40), Offset(200, 200), Offset(120, 150)],
    ),
    'A strip that comes back over itself with its last point': (
      false,
      [
        Offset(30, 60),
        Offset(30, 180),
        Offset(120, 60),
        Offset(210, 180),
        Offset(100, 160),
      ],
    ),
    'A fan that goes back into its first triangle': (
      true,
      [Offset(40, 200), Offset(120, 40), Offset(200, 200), Offset(120, 150)],
    ),
    'A fan that goes back with its last point': (
      true,
      [
        Offset(120, 200),
        Offset(30, 120),
        Offset(120, 40),
        Offset(210, 120),
        Offset(140, 110),
      ],
    ),
  };
  for (final MapEntry(key: name, value: (isFan, points)) in folded.entries) {
    test('$name fills all of its triangles', () async {
      for (final fill in _fills) {
        void drawFolded(Flut5Engine e) {
          e
            ..noStroke()
            ..fill(fill);
          _drawFacets(e, points, isFan: isFan);
        }

        expect(_countPaths(drawFolded), 1);
        expect(await _countOff(drawFolded, fill), lessThan(5));
      }
    });
  }

  test('A fan with a rim close to its middle has no seams', () async {
    for (var seed = 0; seed < 30; seed++) {
      void drawFan(Flut5Engine e) {
        final random = math.Random(seed);
        e
          ..noStroke()
          ..fill(_fills.last)
          ..beginShape(ShapeMode.triangleFan)
          ..vertex(120, 120);
        for (var i = 0; i <= 24; i++) {
          final way = Offset.fromDirection(i * 0.2, 70 * random.nextDouble());
          e.vertex(120 + way.dx, 120 + way.dy);
        }
        e.endShape();
      }

      expect(await _countOff(drawFan, _fills.last), lessThan(5));
    }
  });

  test('Triangles thinner than their outline leave no gaps in it', () async {
    void drawThinOnes(Flut5Engine e) {
      e
        ..fill(const Color(0xFFFFFFFF))
        ..stroke(const Color(0xFF000000))
        ..strokeWeight(1);
      for (var row = 0; row < 6; row++) {
        e.beginShape(ShapeMode.triangleStrip);
        for (var i = 0; i < 120; i++) {
          final height = i.isOdd ? 26 : 0;
          e.vertex(10 + i * 1.8, 12 + row * 37 + math.sin(i / 9) * 6 + height);
        }
        e.endShape();
      }
    }

    final mesh = await _draw(drawThinOnes, meshes: true);
    final canvas = await _draw(drawThinOnes, meshes: false);
    var gaps = 0;
    for (var i = 0; i < mesh.length; i += 4) {
      if (mesh[i] - canvas[i] > 80) gaps++;
    }
    expect(gaps, lessThan(20));
  });

  // A canvas draws a line that is one pixel wide or less for each triangle, and
  // a wider one for all of them. The lines are nearly upright or level, where the
  // software renderer of the tests makes thin ones as wide as a browser does.
  const middle = Offset(120, 120);
  final withSharedSides = {
    'strip': (
      false,
      [for (var i = 0; i < 8; i++) Offset(30 + i * 23.3, i.isOdd ? 190 : 50)],
      [for (var i = 2; i < 7; i++) (i - 1, i)],
    ),
    'fan': (
      true,
      [
        middle,
        for (var i = 0; i < 4; i++)
          middle + Offset.fromDirection(0.1 + i * math.pi / 2, 90),
      ],
      [(0, 2), (0, 3)],
    ),
    'fan that goes all the way around': (
      true,
      [
        middle,
        for (var i = 0; i <= 4; i++)
          middle + Offset.fromDirection(0.1 + i * math.pi / 2, 90),
      ],
      [(0, 1), (0, 2), (0, 3), (0, 4)],
    ),
  };
  for (final MapEntry(key: name, value: (isFan, points, shared))
      in withSharedSides.entries) {
    test('Thin lines between the triangles of a $name are as strong as on a '
        'canvas, and wider ones too', () async {
      for (final ratio in [1.0, 2.0]) {
        for (final alpha in [255, 128]) {
          for (final pixels in [
            0.5,
            0.9,
            0.998,
            0.9999,
            1.0,
            1.001,
            1.1,
            2.0,
          ]) {
            void drawLines(Flut5Engine e) {
              e
                ..noFill()
                ..stroke(Color.fromARGB(alpha, 0, 0, 0))
                ..strokeWeight(pixels / ratio);
              _drawFacets(e, points, isFan: isFan);
            }

            final mesh = await _draw(drawLines, meshes: true, ratio: ratio);
            final canvas = await _draw(drawLines, meshes: false, ratio: ratio);
            for (final (from, to) in shared) {
              final at = (points[from] + points[to]) / 2;
              expect(
                _widthAt(mesh, at, ratio),
                closeTo(_widthAt(canvas, at, ratio), 0.12),
                reason: '$pixels pixels, alpha $alpha, from $from to $to',
              );
            }
          }
        }
      }
    });
  }

  test('Lines as thin as a pixel have no spikes where they meet', () async {
    void drawSharp(Flut5Engine e) {
      e
        ..noFill()
        ..stroke(const Color(0xFF000000))
        ..strokeWeight(0.5);
      _drawStrip(e, const [
        Offset(80, 200),
        Offset(120, 60),
        Offset(160, 200),
        Offset(200, 60),
      ]);
    }

    expect(_countPaths(drawSharp), 0);
    for (final meshes in [true, false]) {
      final pixels = await _draw(drawSharp, meshes: meshes);
      // More than a pixel above the corners.
      const rows = 2 * 60 - 1;
      for (var i = 0; i < 4 * rows * 2 * _side; i += 4) {
        expect(pixels[i], 255);
      }
    }
  });

  test('A point that is nowhere takes no other shape along', () async {
    const places = [
      Offset(30, 40),
      Offset(30, 160),
      Offset(120, 40),
      Offset(120, 160),
      Offset(200, 90),
    ];
    for (final nowhere in [double.nan, double.infinity, -1e39]) {
      for (final join in StrokeJoin.values) {
        for (final isFan in [true, false]) {
          for (final isFilled in [true, false]) {
            for (final lost in [0, 2, 4]) {
              void drawBroken(Flut5Engine e) {
                e
                  ..noStroke()
                  ..fill(const Color(0xFF3377CC))
                  ..circle(60, 200, 40)
                  ..stroke(const Color(0xFF221100))
                  ..strokeWeight(3)
                  ..strokeJoin(join);
                if (!isFilled) e.noFill();
                _drawFacets(e, [
                  for (var i = 0; i < places.length; i++)
                    i == lost ? Offset(nowhere, 40) : places[i],
                ], isFan: isFan);
                e
                  ..noStroke()
                  ..fill(const Color(0xFF3377CC))
                  ..circle(160, 200, 40);
              }

              await _expectSame(drawBroken, paths: null);
            }
          }
        }
      }
    }
  });

  test('Points that are the same but for rounding get no corner', () async {
    const edge = 120 + 3e-14;
    expect(edge, isNot(120.0));
    final shapes = {
      'a fan of one slice': (
        true,
        [const Offset(40, 120), const Offset(140, 120), Offset(140, edge)],
      ),
      'a strip with two points at its start': (
        false,
        [Offset(40, edge), const Offset(40, 120), const Offset(160, 150)],
      ),
      'a leaf': (
        false,
        [
          for (var i = 0; i <= 8; i++)
            for (final side in [-20, 20])
              Offset(
                30 + i * 22,
                i == 8 && side > 0
                    ? edge
                    : 120 + side * math.sin(math.pi * i / 8),
              ),
        ],
      ),
    };
    for (final (isFan, points) in shapes.values) {
      for (final join in StrokeJoin.values) {
        for (final isFilled in [true, false]) {
          void drawTip(Flut5Engine e) {
            e
              ..fill(const Color(0xFF3377CC))
              ..stroke(const Color(0xFF221100))
              ..strokeWeight(9)
              ..strokeJoin(join);
            if (!isFilled) e.noFill();
            _drawFacets(e, points, isFan: isFan);
          }

          await _expectSame(drawTip, mostOff: 20);
        }
      }
    }
  });

  test('A triangle without any size is a dot', () async {
    const spot = Offset(120, 120);
    final shapes = [
      (false, [spot, spot, spot, spot]),
      (true, [spot, spot, spot]),
      (true, [spot, const Offset(60, 60), spot, spot]),
      // The trail of something that stopped.
      (false, [const Offset(40, 40), const Offset(70, 50), spot, spot, spot]),
    ];
    for (final (isFan, points) in shapes) {
      for (final join in StrokeJoin.values) {
        for (final cap in StrokeCap.values) {
          void drawDot(Flut5Engine e) {
            e
              ..noFill()
              ..stroke(const Color(0xFF221100))
              ..strokeWeight(14)
              ..strokeCap(cap)
              ..strokeJoin(join);
            _drawFacets(e, points, isFan: isFan);
          }

          await _expectSame(drawDot, mostOff: 6, paths: null);
        }
      }
    }
  });

  test('A strip with a see-through outline is not filled for nothing', () {
    Flut5ShapeMesh.debugIsUsed = true;
    final path = Flut5TracedPath()
      ..addFacets(
        const [20, 20, 20, 60, 60, 20, 60, 60],
        4,
        isFan: false,
        turns: false,
      );
    final fill = Paint()..color = _fills.first;
    Paint outline(int alpha) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = Color.fromARGB(alpha, 0, 0, 0);
    final mesh = Flut5ShapeMesh()..place(1, 0, 0, 1, 0, 0, scale: 1);
    expect(PathRenderItem(path, fill, outline(128)).addToMesh(mesh), 0);
    expect(mesh.cornerCount, 0);
    expect(PathRenderItem(path, fill, outline(255)).addToMesh(mesh), isNot(0));
    expect(mesh.cornerCount, isNot(0));
  });
}
