// Simple shapes, images and text that go out together as one mesh in a
// browser. Checks that a mesh gives the picture they give one by one, that
// everything is still drawn in the sketch's order, what ends a mesh, and that
// the paints it keeps go away again.
//
// `flutter test --platform chrome` has no shaders, so this only runs on the VM.
// In a browser the scene `shape_kinds` of `bench/` shows the same shapes.
@TestOn('vm')
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_light.dart';
import 'package:flut5/core/render/flut5_mesh_paints.dart';
import 'package:flut5/core/render/flut5_mesh_replay.dart';
import 'package:flut5/core/render/flut5_shape_mesh.dart';
import 'package:flut5/core/render/flut5_traced_path.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const String _family = 'ShapeMeshFont';

const int _width = 320;
const int _height = 240;

typedef _Scene = void Function(Flut5Engine e);

/// Draws [scene] at [pixelRatio] and returns its pixels.
Future<Uint8List> _draw(
  _Scene scene, {
  required bool meshes,
  double pixelRatio = 2,
}) async {
  Flut5ShapeMesh.debugIsUsed = meshes;
  final engine = _queued(scene, pixelRatio: pixelRatio);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(pixelRatio);
  engine.renderQueue.execute(canvas);
  engine.renderQueue.clear();
  final picture = recorder.endRecording();
  final image = await picture.toImage(
    (_width * pixelRatio).round(),
    (_height * pixelRatio).round(),
  );
  picture.dispose();
  final bytes = (await image.toByteData())!.buffer.asUint8List();
  image.dispose();
  return bytes;
}

Flut5Engine _queued(_Scene scene, {double pixelRatio = 2}) {
  final engine = Flut5Engine();
  engine.renderQueue
    ..pixelRatio = pixelRatio
    ..liesOnScreenPixels = true
    ..trailKeepsScreenPixels = true;
  engine.background(const Color(0xFFFFFFFF));
  scene(engine);
  engine.renderQueue.flushPending();
  return engine;
}

/// The canvas calls that [scene] takes with meshes, by name, in order.
List<Symbol> _calls(_Scene scene, {bool onScreenPixels = true}) {
  Flut5ShapeMesh.debugIsUsed = true;
  final engine = _queued(scene);
  engine.renderQueue.liesOnScreenPixels = onScreenPixels;
  final canvas = _RecordingCanvas();
  engine.renderQueue.execute(canvas);
  engine.renderQueue.clear();
  return canvas.calls;
}

class _RecordingCanvas() implements Canvas {
  final List<Symbol> calls = [];
  int _saves = 1;

  @override
  Float64List getTransform() => Matrix4.identity().storage;

  @override
  int getSaveCount() => _saves;

  @override
  void save() {
    _saves++;
    calls.add(#save);
  }

  @override
  void restore() {
    _saves--;
    calls.add(#restore);
  }

  @override
  void noSuchMethod(Invocation invocation) => calls.add(invocation.memberName);
}

/// Something no mesh can take.
class _CountingItem() extends Flut5RenderItem {
  int timesDrawn = 0;

  @override
  void execute(Canvas canvas) => timesDrawn++;
}

({int worst, double mean, int pixelsOff}) _compare(
  Uint8List a,
  Uint8List b, {
  int tolerance = 255,
}) {
  expect(a.length, b.length);
  var worst = 0, sum = 0, pixelsOff = 0, lastOff = -1;
  for (var i = 0; i < a.length; i++) {
    final off = (a[i] - b[i]).abs();
    sum += off;
    worst = math.max(worst, off);
    if (off > tolerance && i ~/ 4 != lastOff) {
      lastOff = i ~/ 4;
      pixelsOff++;
    }
  }
  return (worst: worst, mean: sum / a.length, pixelsOff: pixelsOff);
}

/// How far a channel of an edge pixel may be off what the shape gives by
/// itself. The software renderer of `flutter test` samples an edge in a few
/// places only, so it is off by itself; a shape that is missing, in the wrong
/// place or in the wrong order would be off by whole colours. How close edges
/// are to the truth takes a browser to see.
const int _edgeTolerance = 110;

/// Joins and ends lie at every angle, and that renderer is further off there.
/// It also leaves out a pixel now and then where triangles meet: 'An outline has
/// no gaps' checks that nothing is missing there.
const int _joinTolerance = 160;
const int _mostJoinPixelsOff = 2;

Future<void> _expectSamePicture(
  _Scene scene, {
  double pixelRatio = 2,
  double meanTolerance = 1,
  int edgeTolerance = _edgeTolerance,
  int mostPixelsOff = 0,
  String? reason,
}) async {
  final off = _compare(
    await _draw(scene, meshes: true, pixelRatio: pixelRatio),
    await _draw(scene, meshes: false, pixelRatio: pixelRatio),
    tolerance: edgeTolerance,
  );
  if (off.pixelsOff > mostPixelsOff) {
    expect(off.worst, lessThanOrEqualTo(edgeTolerance), reason: reason);
  }
  expect(off.mean, lessThanOrEqualTo(meanTolerance), reason: reason);
}

Color _colorOf(int i, {double alpha = 1}) =>
    HSVColor.fromAHSV(alpha, i * 47 % 360, 0.8, 0.9).toColor();

/// Calls [drawAt] for places in a grid of shapes that keep clear of each other,
/// each somewhere else within a pixel.
void _grid(void Function(int i, double x, double y) drawAt) {
  for (var i = 0; i < 48; i++) {
    drawAt(i, 20 + i % 8 * 40 + i * 0.137, 20 + i ~/ 8 * 40 + i * 0.071);
  }
}

/// The corners of a polygon. With a [depth] below 1 it is a star.
Float32List _corners(
  int count,
  double turn,
  double x,
  double y, {
  double depth = 1,
}) {
  final corners = Float32List(2 * count);
  for (var i = 0; i < count; i++) {
    final angle = turn + i * 2 * math.pi / count;
    final reach = i.isEven ? 12 : 12 * depth;
    corners[2 * i] = x + reach * math.cos(angle);
    corners[2 * i + 1] = y + reach * math.sin(angle);
  }
  return corners;
}

/// Something no mesh can take.
void _blurredCircle(Flut5Engine e, double x, double y) {
  e.blur(2);
  e.circle(x, y, 20);
  e.noBlur();
}

/// A mesh never takes this one.
void _darkeningCircle(Flut5Engine e, double x, double y) {
  e.blendMode(BlendMode.darken);
  e.circle(x, y, 20);
  e.blendMode(BlendMode.srcOver);
}

/// How many triangles of [mesh] lie over [point]. Those that only touch it with
/// an edge count [withEdges].
int _trianglesAt(Flut5ShapeMesh mesh, Offset point, {required bool withEdges}) {
  final corners = mesh.positions;
  double side(int a, int b) {
    final x = corners[2 * a], y = corners[2 * a + 1];
    return (corners[2 * b] - x) * (point.dy - y) -
        (corners[2 * b + 1] - y) * (point.dx - x);
  }

  final least = withEdges ? 0 : 1e-3;
  var count = 0;
  for (var i = 0; i + 2 < mesh.vertexCount; i++) {
    final a = side(i, i + 1), b = side(i + 1, i + 2), c = side(i + 2, i);
    if (a == 0 && b == 0 && c == 0) continue;
    if (a >= least && b >= least && c >= least ||
        a <= -least && b <= -least && c <= -least) {
      count++;
    }
  }
  return count;
}

/// A curve in the shape of an S whose bends are tighter than a wide line is wide.
Flut5TracedPath _tightCurve(double x, double y, double size) =>
    Flut5TracedPath()
      ..moveTo(x - size, y)
      ..quadraticBezierTo(x - size * 0.4, y - size * 1.5, x, y)
      ..quadraticBezierTo(x + size * 0.4, y + size * 1.5, x + size, y);

/// An open line that turns by less than a right angle at each corner.
Flut5TracedPath _bentLine(int i, double x, double y) => Flut5TracedPath()
  ..moveTo(x - 13, y - 4)
  ..lineTo(x - 5, y + 4 * math.sin(i * 0.3))
  ..lineTo(x + 4, y - 4 * math.sin(i * 0.5))
  ..lineTo(x + 13, y + 3);

Future<void> _loadFont() async {
  final bytes = await File('agent_assets/Gambarino-Regular.otf').readAsBytes();
  final loader = FontLoader(_family)
    ..addFont(Future.value(ByteData.sublistView(bytes)));
  await loader.load();
}

/// Draws [scene] until its letters have moved to a page they share.
Future<void> _settleText(_Scene scene) async {
  for (var frame = 0; frame < 45; frame++) {
    _calls(scene);
    Flut5TextCache.instance.finishFrame();
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
}

/// An image of [width] by [height] pixels whose four corners differ.
Flut5Image _picture(int width, int height, int hue) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final wide = width / 2, high = height / 2;
  for (var part = 0; part < 4; part++) {
    canvas.drawRect(
      Rect.fromLTWH(part % 2 * wide, part ~/ 2 * high, wide, high),
      Paint()..color = _colorOf(hue + 2 * part),
    );
  }
  final picture = recorder.endRecording();
  final image = picture.toImageSync(width, height);
  picture.dispose();
  return Flut5Image.fromUiImage(image, source: 'mesh test');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await _loadFont();
    Flut5Shaders.debugLoadsShapes = true;
    await Flut5Shaders.load();
    expect(Flut5Shaders.shapes, isNotNull);
    expect(Flut5Shaders.sprites, isNotNull);
  });
  setUp(() => Flut5RenderQueue.debugWebBatching = true);
  tearDown(() {
    Flut5RenderQueue.debugWebBatching = null;
    Flut5ShapeMesh.debugIsUsed = null;
  });

  group('What only adds light', () {
    test('is the same in a mesh as on a canvas, and covers nothing', () async {
      final lines = [
        for (var i = 0; i < 40; i++)
          Offset(20 + i % 8 * 36.0, 20 + i ~/ 8 * 40.0),
      ];
      Paint light(int i) {
        final paint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 6;
        Flut5Light.shineLike(paint, 0x80000000 | i * 0x030507);
        return paint;
      }

      Future<Uint8List> pixels(void Function(Canvas canvas) draw) async {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder)
          ..drawColor(const Color(0x40204060), BlendMode.src);
        draw(canvas);
        final picture = recorder.endRecording();
        final image = await picture.toImage(_width, _height);
        picture.dispose();
        final bytes = (await image.toByteData())!.buffer.asUint8List();
        image.dispose();
        return bytes;
      }

      final mesh = Flut5ShapeMesh()..place(1, 0, 0, 1, 0, 0, scale: 1);
      for (final (i, at) in lines.indexed) {
        expect(
          mesh.addLine(at.dx, at.dy, at.dx + 20, at.dy + 9, light(i)),
          true,
        );
      }
      expect(mesh.takesMode(BlendMode.plus), isFalse, reason: 'other shader');
      final inMesh = await pixels(mesh.draw);
      final onCanvas = await pixels((canvas) {
        for (final (i, at) in lines.indexed) {
          canvas.drawLine(at, at + const Offset(20, 9), light(i));
        }
      });
      final off = _compare(inMesh, onCanvas);
      expect(off.worst, lessThan(60));
      expect(off.mean, lessThan(.2));
      for (var i = 3; i < inMesh.length; i += 4) {
        expect(inMesh[i], 0x40);
      }
    });
  });

  test('Slim ellipses with wide outlines never run out of room', () {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7;
    for (final height in [8.2, 8.5, 9.0, 11.0]) {
      final mesh = Flut5ShapeMesh()..place(1, 0, 0, 1, 0, 0, scale: 1);
      for (var i = 0; i < 400; i++) {
        final box = Rect.fromLTWH(0, 0, 49.4 - i % 7, height);
        mesh.addEllipse(box, paint);
      }
      expect(mesh.vertexCount, greaterThan(0), reason: '$height');
    }
  });

  group('A mesh gives the picture of its shapes one by one:', () {
    final kinds = <String, _Scene>{
      'filled circles of all sizes': (e) {
        e.noStroke();
        _grid((i, x, y) {
          e.fill(_colorOf(i));
          e.circle(x, y, 0.6 + i * 0.78);
        });
      },
      'large circles': (e) {
        e.noStroke();
        for (var i = 0; i < 10; i++) {
          e.fill(_colorOf(i, alpha: 0.4));
          e.circle(60.3 + i * 21, 118.6, 60 + i * 19.7);
        }
      },
      'outlined circles': (e) {
        _grid((i, x, y) {
          e.fill(_colorOf(i));
          e.stroke(_colorOf(i + 5));
          e.strokeWeight(const [0.5, 1.0, 1.5, 2.0][i % 4]);
          e.circle(x, y, 6 + i * 0.6);
        });
      },
      'thick outlines around circles': (e) {
        e.noFill();
        _grid((i, x, y) {
          e.stroke(_colorOf(i));
          e.strokeWeight(2.5 + i * 0.1);
          e.circle(x, y, 14 + i * 0.35);
        });
      },
      'thick outlines around small holes': (e) {
        _grid((i, x, y) {
          final width = 3.0 + i % 9, hole = 0.6 + i * 0.15;
          e.fill(_colorOf(i));
          e.stroke(_colorOf(i + 5));
          e.strokeWeight(width);
          e.circle(x, y, 2 * hole + width);
        });
      },
      'outlines of many widths': (e) {
        e.noFill();
        _grid((i, x, y) {
          e.stroke(_colorOf(i));
          e.strokeWeight(0.5 + i * 0.03);
          e.circle(x, y, 20);
        });
      },
      'rects': (e) {
        e.noStroke();
        _grid((i, x, y) {
          e.fill(_colorOf(i));
          e.rect(x - 9, y - 7, 1 + i * 0.6, 28.4 - i * 0.55);
        });
      },
      'outlined rects': (e) {
        _grid((i, x, y) {
          e.fill(_colorOf(i));
          e.stroke(_colorOf(i + 5));
          e.strokeWeight(0.5 + i % 7);
          e.rect(x - 10, y - 9, 20.3, 17.6);
        });
      },
      'rounded rects': (e) {
        _grid((i, x, y) {
          e.fill(_colorOf(i));
          i.isEven ? e.noStroke() : e.stroke(_colorOf(i + 5));
          e.strokeWeight(1.5);
          e.rect(x - 12, y - 10, 25.3, 21.7, 3.0 + i % 6);
        });
      },
      'lines with every cap': (e) {
        _grid((i, x, y) {
          e.stroke(_colorOf(i));
          e.strokeWeight(0.5 + i % 9);
          e.strokeCap(StrokeCap.values[i % 3]);
          final angle = i * 0.4;
          e.line(x, y, x + 15 * math.cos(angle), y + 15 * math.sin(angle));
        });
      },
      'ellipses': (e) {
        _grid((i, x, y) {
          e.push();
          e.translate(x, y);
          e.rotate(i * 0.4);
          e.fill(_colorOf(i));
          i.isEven ? e.noStroke() : e.stroke(_colorOf(i + 5));
          e.ellipse(0, 0, 12.0 + i % 9 * 2, 26);
          e.pop();
        });
      },
      'polygons': (e) {
        _grid((i, x, y) {
          e.fill(_colorOf(i));
          i.isEven ? e.noStroke() : e.stroke(_colorOf(i + 5));
          e.strokeWeight(1.5);
          final corners = 3 + i % 6;
          e.beginShape();
          for (var corner = 0; corner < corners; corner++) {
            final angle = i * 0.3 + corner * 2 * math.pi / corners;
            e.vertex(x + 13 * math.cos(angle), y + 13 * math.sin(angle));
          }
          e.endShape(close: true);
        });
      },
      'thick outlines around rounded rects': (e) {
        _grid((i, x, y) {
          e.fill(_colorOf(i));
          e.stroke(_colorOf(i + 5));
          e.strokeWeight(3.0 + i % 5);
          e.rect(x - 12, y - 11, 24.3, 21.7, 6.0 + i % 3);
        });
      },
      'points': (e) {
        _grid((i, x, y) {
          e.stroke(_colorOf(i));
          e.strokeWeight(1 + i * 0.4);
          e.point(x, y);
        });
      },
      'turned and scaled shapes': (e) {
        _grid((i, x, y) {
          e.push();
          e.translate(x, y);
          e.rotate(i * 0.31);
          e.scale(0.5 + i % 4 * 0.4);
          e.fill(_colorOf(i));
          e.stroke(_colorOf(i + 5));
          e.strokeWeight(2);
          i.isEven ? e.rect(-9, -6, 18, 12) : e.circle(0, 0, 15);
          e.pop();
        });
      },
      'mirrored shapes': (e) {
        _grid((i, x, y) {
          e.push();
          e.translate(x, y);
          e.scale(-1, 1);
          e.fill(_colorOf(i));
          e.stroke(_colorOf(i + 5));
          e.rect(-3, -6, 14, 12);
          e.pop();
        });
      },
      'arcs of every kind': (e) {
        _grid((i, x, y) {
          e.fill(_colorOf(i));
          i % 4 == 0 ? e.noStroke() : e.stroke(_colorOf(i + 5));
          e.strokeWeight(0.8 + i % 5);
          e.strokeCap(StrokeCap.values[i % 3]);
          final mode = ArcMode.values[i % ArcMode.values.length];
          e.arc(x, y, 26, 14.0 + i % 13, i * 0.3, 0.4 + i % 11 * 0.5, mode);
        });
      },
      'stars': (e) {
        _grid((i, x, y) {
          e.fill(_colorOf(i));
          i.isEven ? e.noStroke() : e.stroke(_colorOf(i + 5));
          e.strokeWeight(1 + i % 3);
          e.strokeJoin(StrokeJoin.values[i % 3]);
          final corners = _corners(10, i * 0.3, x, y, depth: 0.5);
          e.beginShape();
          for (var at = 0; at < corners.length; at += 2) {
            e.vertex(corners[at], corners[at + 1]);
          }
          e.endShape(close: true);
        });
      },
      'open lines with every join': (e) {
        e.noFill();
        _grid((i, x, y) {
          e.stroke(_colorOf(i));
          e.strokeWeight(1 + i % 4 * 0.7);
          e.strokeJoin(StrokeJoin.values[i % 3]);
          e.strokeCap(StrokeCap.values[i ~/ 3 % 3]);
          e.beginShape();
          for (var corner = 0; corner < 6; corner++) {
            e.vertex(x - 12 + corner * 5, y + math.sin(i + corner * 1.8) * 11);
          }
          e.endShape();
        });
      },
      'curves': (e) {
        _grid((i, x, y) {
          i.isEven ? e.noFill() : e.fill(_colorOf(i));
          e.stroke(_colorOf(i + 5));
          e.strokeWeight(1 + i % 3);
          final bend = 14 * math.sin(i.toDouble());
          e.beginShape();
          e.vertex(x - 13, y);
          e.quadraticVertex(x + bend, y - 15, x + 13, y);
          if (i.isOdd) e.quadraticVertex(x + bend, y + 15, x - 13, y);
          e.endShape(close: i.isOdd);
        });
      },
      'see-through curves with tight bends': (e) {
        _grid((i, x, y) {
          final bend = 5.0 + i % 8;
          e.noFill();
          e.stroke(_colorOf(i, alpha: 0.6));
          e.strokeWeight(1 + i % 7 * 0.7);
          e.strokeCap(StrokeCap.values[i % 3]);
          e.beginShape();
          e.curveVertex(x - bend, y);
          e.curveVertex(x - bend, y);
          e.curveVertex(x - bend * 0.3, y - bend * 0.8);
          e.curveVertex(x + bend * 0.4, y + bend * 0.7);
          e.curveVertex(x + bend, y - bend * 0.2);
          e.curveVertex(x + bend, y - bend * 0.2);
          e.endShape();
        });
      },
      'see-through outlined pies': (e) {
        _grid((i, x, y) {
          e.fill(_colorOf(i, alpha: 0.7));
          e.stroke(_colorOf(i + 5, alpha: 0.6));
          e.strokeWeight(1 + i % 5 * 0.6);
          e.arc(x, y, 22 + i % 9, 22 + i % 9, 0.2 + i, 4.1 + i, ArcMode.pie);
        });
      },
      'small figures of one colour': (e) {
        e.noStroke();
        _grid((i, x, y) {
          e.push();
          e.translate(x, y);
          e.rotate(i * 0.3);
          e.fill(_colorOf(i));
          e.ellipse(0, 0, 22, 11);
          e.triangle(-8, 0, -17, -6, -17, 6);
          e.pop();
        });
      },
      'translucent shapes on top of each other': (e) {
        for (var i = 0; i < 60; i++) {
          e.fill(_colorOf(i, alpha: 0.35));
          e.stroke(_colorOf(i + 7, alpha: 0.6));
          e.strokeWeight(1.5);
          final x = 60 + i * 37 % 200 + 0.3, y = 50 + i * 53 % 140 + 0.6;
          i % 3 == 0 ? e.rect(x, y, 41, 33) : e.circle(x, y, 38);
        }
      },
    };
    const withJoins = {
      'arcs of every kind',
      'stars',
      'open lines with every join',
      'curves',
      'see-through curves with tight bends',
      'see-through outlined pies',
    };
    for (final MapEntry(key: kind, value: scene) in kinds.entries) {
      test(kind, () async {
        expect(_calls(scene), contains(#drawVertices));
        for (final pixelRatio in [1.0, 2.0, 2.625]) {
          await _expectSamePicture(
            scene,
            pixelRatio: pixelRatio,
            edgeTolerance: withJoins.contains(kind)
                ? _joinTolerance
                : _edgeTolerance,
            mostPixelsOff: withJoins.contains(kind) ? _mostJoinPixelsOff : 0,
            reason: '$pixelRatio pixels per unit',
          );
        }
      });
    }
  });

  // Checked on the triangles themselves: the renderer of these tests rounds
  // where they meet, and may leave out a pixel there that a GPU doesn't.
  group('An outline has no gaps:', () {
    final random = math.Random(7);
    Paint outline(int i) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1 + i % 9 * 0.8
      ..strokeJoin = StrokeJoin.values[i % 3]
      ..strokeCap = StrokeCap.values[i ~/ 3 % 3];

    /// Points along the line from [from] to [to], up to nearly half the width of
    /// [paint] beside it.
    List<Offset> besideLine(Offset from, Offset to, Paint paint) {
      final along = to - from;
      final across = Offset(-along.dy, along.dx) / along.distance;
      return [
        for (var k = 0; k < 60; k++)
          from +
              along * random.nextDouble() +
              across * ((random.nextDouble() - 0.5) * 0.98 * paint.strokeWidth),
      ];
    }

    Flut5ShapeMesh newMesh() =>
        Flut5ShapeMesh()..place(1, 0, 0, 1, 0, 0, scale: 2.625);

    void expectCovered(Flut5ShapeMesh mesh, List<Offset> points, String shape) {
      for (final point in points) {
        expect(
          _trianglesAt(mesh, point, withEdges: true),
          greaterThan(0),
          reason: '$shape at $point',
        );
      }
    }

    test('stars', () {
      for (var i = 0; i < 200; i++) {
        final mesh = newMesh(), paint = outline(i);
        final corners = _corners(10, i * 0.3, 50, 50, depth: 0.2 + i % 8 * 0.1);
        expect(mesh.addPolygon(corners, paint), isTrue, reason: '$i');
        Offset corner(int k) =>
            Offset(corners[2 * (k % 10)], corners[2 * (k % 10) + 1]);
        for (var k = 0; k < 10; k++) {
          final points = besideLine(corner(k), corner(k + 1), paint);
          expectCovered(mesh, points, 'star $i');
        }
      }
    });

    test('open lines', () {
      for (var i = 0; i < 200; i++) {
        final mesh = newMesh(), paint = outline(i);
        final corners = [
          for (var k = 0; k < 6; k++)
            Offset(
              40 + random.nextDouble() * 30,
              40 + random.nextDouble() * 30,
            ),
        ];
        final path = Flut5TracedPath()..moveTo(corners[0].dx, corners[0].dy);
        for (final corner in corners.skip(1)) {
          path.lineTo(corner.dx, corner.dy);
        }
        expect(mesh.addPath(path, paint), isTrue, reason: '$i');
        for (var k = 0; k < 5; k++) {
          final points = besideLine(corners[k], corners[k + 1], paint);
          expectCovered(mesh, points, 'line $i');
        }
      }
    });

    test('see-through curves with tight bends', () {
      for (var i = 0; i < 200; i++) {
        final mesh = newMesh();
        final paint = outline(i)..color = const Color(0x80FF0000);
        final path = _tightCurve(50, 50, 8 + i % 20 * 0.5);
        expect(mesh.addPath(path, paint), isTrue, reason: '$i');
        final length = path.computeMetrics().single;
        final points = <Offset>[];
        for (var k = 0; k < 400; k++) {
          final at = length.getTangentForOffset(
            length.length * (0.01 + 0.98 * random.nextDouble()),
          )!;
          final across = Offset(-at.vector.dy, at.vector.dx);
          final far = (random.nextDouble() - 0.5) * 0.96 * paint.strokeWidth;
          points.add(at.position + across * far);
        }
        expectCovered(mesh, points, 'curve $i');
      }
    });

    test('pies', () {
      const middle = Offset(50, 50);
      for (var i = 0; i < 200; i++) {
        final mesh = newMesh(), paint = outline(i);
        final start = i * 0.3, sweep = 0.4 + i % 11 * 0.5;
        const wide = 13.0;
        final high = 7.0 + i % 7;
        final rect = Rect.fromCenter(
          center: middle,
          width: 2 * wide,
          height: 2 * high,
        );
        expect(mesh.addArc(rect, start, sweep, true, paint), isTrue);
        Offset rim(double angle) =>
            middle + Offset(wide * math.cos(angle), high * math.sin(angle));
        final points = [
          ...besideLine(middle, rim(start), paint),
          ...besideLine(middle, rim(start + sweep), paint),
        ];
        for (var k = 0; k < 400; k++) {
          final angle = start + sweep * random.nextDouble();
          final out = Offset(high * math.cos(angle), wide * math.sin(angle));
          final far = (random.nextDouble() - 0.5) * 0.96 * paint.strokeWidth;
          points.add(rim(angle) + out / out.distance * far);
        }
        expectCovered(mesh, points, 'pie $i');
      }
    });
  });

  test(
    'An outlined pie of a full turn keeps the lines to its middle',
    () async {
      void scene(Flut5Engine e) {
        e.fill(Colors.amber);
        e.strokeWeight(3);
        e.arc(100, 100, 80, 60, 0.4, 0.4 + 2 * math.pi, ArcMode.pie);
      }

      await _expectSamePicture(scene);
    },
  );

  // Where two triangles of a shape overlap, a translucent one gets too dark.
  group('A mesh paints no pixel of a shape twice:', () {
    final fill = Paint()..color = const Color(0x80FF0000);
    Paint outline(double width) => Paint()
      ..color = const Color(0x80FF0000)
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    const widths = [1.0, 1.3, 2.0, 3.5, 4.5, 8.0];
    final kinds = <String, bool Function(Flut5ShapeMesh, int, double, double)>{
      'filled circles': (mesh, i, x, y) =>
          mesh.addCircle(x, y, 0.7 + i * 0.3, fill),
      'outlined circles': (mesh, i, x, y) =>
          mesh.addCircle(x, y, 6 + i * 0.1, outline(widths[i % 6])),
      'outlines around small holes': (mesh, i, x, y) =>
          mesh.addCircle(x, y, 1.2 + i * 0.05 + 3, outline(6)),
      'rects': (mesh, i, x, y) => mesh.addRect(
        Rect.fromLTWH(x - 9, y - 9, 1 + i * 0.4, 20 - i * 0.3),
        fill,
      ),
      'outlined rects': (mesh, i, x, y) => mesh.addRect(
        Rect.fromLTWH(x - 9, y - 9, 18.4, 17.1),
        outline(widths[i % 6]),
      ),
      'rounded rects': (mesh, i, x, y) => mesh.addCard(
        RRect.fromLTRBR(x - 9, y - 9, x + 9, y + 8, Radius.circular(2 + i / 9)),
        fill,
      ),
      'outlined rounded rects': (mesh, i, x, y) => mesh.addCard(
        RRect.fromLTRBR(
          x - 9,
          y - 9,
          x + 9,
          y + 8,
          Radius.circular(5 + i / 16),
        ),
        outline(widths[i % 6]),
      ),
      'ellipses': (mesh, i, x, y) => mesh.addEllipse(
        Rect.fromCenter(center: Offset(x, y), width: 9 + i * 0.3, height: 21),
        fill,
      ),
      'outlined ellipses': (mesh, i, x, y) => mesh.addEllipse(
        Rect.fromCenter(center: Offset(x, y), width: 13 + i * 0.1, height: 23),
        outline(widths[i % 5]),
      ),
      'polygons': (mesh, i, x, y) =>
          mesh.addPolygon(_corners(3 + i % 6, i * 0.3, x, y), fill),
      'outlined polygons': (mesh, i, x, y) => mesh.addPolygon(
        _corners(3 + i % 6, i * 0.3, x, y),
        outline(widths[i % 4]),
      ),
      'pies': (mesh, i, x, y) => mesh.addArc(
        Rect.fromCenter(center: Offset(x, y), width: 24, height: 13 + i * 0.2),
        i * 0.3,
        0.5 + i * 0.11,
        true,
        fill,
      ),
      'open arcs': (mesh, i, x, y) => mesh.addArc(
        Rect.fromCenter(center: Offset(x, y), width: 24, height: 21),
        i * 0.3,
        0.5 + i * 0.09,
        false,
        outline(widths[i % 5])..strokeCap = StrokeCap.values[i % 3],
      ),
      'pieces of a circle': (mesh, i, x, y) => mesh.addArc(
        Rect.fromCircle(center: Offset(x, y), radius: 11 + i * 0.03),
        i * 0.3,
        (i.isEven ? 1 : -1) * (0.5 + i * 0.09),
        false,
        outline(widths[i % 5])..strokeCap = StrokeCap.round,
      ),
      'stars': (mesh, i, x, y) =>
          mesh.addPolygon(_corners(10, i * 0.3, x, y, depth: 0.6), fill),
      'outlined stars': (mesh, i, x, y) => mesh.addPolygon(
        _corners(10, i * 0.3, x, y, depth: 0.7),
        outline(widths[i % 3])..strokeJoin = StrokeJoin.values[i % 3],
      ),
      'bent lines': (mesh, i, x, y) => mesh.addPath(
        _bentLine(i, x, y),
        outline(widths[i % 5])
          ..strokeJoin = StrokeJoin.values[i % 3]
          ..strokeCap = StrokeCap.values[i ~/ 3 % 3],
      ),
      'curves with tight bends': (mesh, i, x, y) => mesh.addPath(
        _tightCurve(x, y, 6 + i * 0.1),
        outline(widths[i % 5])..strokeCap = StrokeCap.values[i % 3],
      ),
      'outlined pies': (mesh, i, x, y) => mesh.addArc(
        Rect.fromCenter(center: Offset(x, y), width: 26 + i * 0.1, height: 27),
        i * 0.3,
        3.2 + i * 0.02,
        true,
        outline(widths[i % 5]),
      ),
      'outlined leaves': (mesh, i, x, y) => mesh.addPath(
        Flut5TracedPath()
          ..moveTo(x - 13, y)
          ..quadraticBezierTo(x + i % 7 - 3, y - 19, x + 13, y)
          ..quadraticBezierTo(x + i % 5 - 2, y + 19, x - 13, y)
          ..close(),
        outline(widths[i % 5]),
      ),
      'lines': (mesh, i, x, y) => mesh.addLine(
        x - 6 * math.cos(i * 0.3),
        y - 6 * math.sin(i * 0.3),
        x + 6 * math.cos(i * 0.3),
        y + 6 * math.sin(i * 0.3),
        outline(widths[i % 6])..strokeCap = StrokeCap.values[i % 3],
      ),
    };
    for (final MapEntry(key: kind, value: add) in kinds.entries) {
      test('$kind, by its triangles', () {
        final random = math.Random(3);
        for (var i = 0; i < 48; i++) {
          final mesh = Flut5ShapeMesh()..place(1, 0, 0, 1, 0, 0, scale: 1);
          expect(add(mesh, i, 20, 20), isTrue, reason: '$i');
          for (var k = 0; k < 1500; k++) {
            final x = random.nextDouble() * 40, y = random.nextDouble() * 40;
            expect(
              _trianglesAt(mesh, Offset(x, y), withEdges: false),
              lessThan(2),
              reason: '$i at $x, $y',
            );
          }
        }
      });

      test(kind, () async {
        final mesh = Flut5ShapeMesh()..place(1, 0, 0, 1, 0, 0, scale: 1);
        _grid((i, x, y) => expect(add(mesh, i, x, y), isTrue, reason: '$i'));
        final recorder = ui.PictureRecorder();
        mesh.draw(Canvas(recorder));
        final picture = recorder.endRecording();
        final image = await picture.toImage(_width + 40, _height + 40);
        picture.dispose();
        final pixels = (await image.toByteData())!.buffer.asUint8List();
        image.dispose();
        var most = 0, paintedTwice = 0;
        for (var at = 3; at < pixels.length; at += 4) {
          most = math.max(most, pixels[at]);
          if (pixels[at] > 129) paintedTwice++;
        }
        expect(most, greaterThanOrEqualTo(120));
        // The renderer of these tests rounds where corners meet. A GPU doesn't.
        expect(paintedTwice, lessThanOrEqualTo(6));
      });
    }
  });

  group('What a mesh takes', () {
    void circles(Flut5Engine e, int count) {
      e.noStroke();
      for (var i = 0; i < count; i++) {
        e.fill(_colorOf(i));
        e.circle(20 + i * 5, 50, 20 + i % 5);
      }
    }

    test('shapes of any colour take one call', () {
      final calls = _calls((e) => circles(e, 200));
      expect(calls.where((call) => call != #drawColor), [#drawVertices]);
    });

    test('a few shapes as well, unless they look the same without', () {
      expect(_calls((e) => circles(e, 3)), contains(#drawVertices));
      final rects = _calls((e) {
        e.noStroke();
        for (var i = 0; i < 3; i++) {
          e.fill(_colorOf(i));
          e.rect(20 + i * 30, 50, 20, 20);
        }
      });
      expect(rects, isNot(contains(#drawVertices)));
    });

    test(
      'many points of one colour, though they are one call already',
      () async {
        void scene(Flut5Engine e) {
          e.stroke(const Color(0xFF1D3557));
          e.strokeWeight(3);
          for (var i = 0; i < 300; i++) {
            e.point(10 + i % 30 * 9.3, 10 + i ~/ 30 * 9.7);
          }
        }

        expect(_calls(scene).where((call) => call != #drawColor), [
          #drawVertices,
        ]);
        await _expectSamePicture(scene);
      },
    );

    test('no long run of images, which the canvas is as fast at', () {
      final picture = _picture(8, 8, 1);
      void images(Flut5Engine e, int count) {
        for (var i = 0; i < count; i++) {
          e.image(picture, 5.0 + i % 40 * 7, 60.0 + i ~/ 40 * 10);
        }
      }

      final calls = _calls((e) {
        circles(e, 40);
        images(e, 200);
      });
      expect(calls, containsAllInOrder([#drawVertices, #drawRawAtlas]));
    });

    test('a frame that may be shown on other pixels has none', () {
      final calls = _calls((e) => circles(e, 200), onScreenPixels: false);
      expect(calls, isNot(contains(#drawVertices)));
    });

    test('blurred shapes, clips, backgrounds and gradient text end it', () {
      final others = <String, _Scene>{
        'gradient text': (e) {
          e.fill(const LinearGradient(colors: [Colors.red, Colors.blue]));
          e.text('between', 20, 45);
        },
        'blurred circle': (e) => _blurredCircle(e, 100, 50),
        'darkening circle': (e) => _darkeningCircle(e, 100, 50),
        'background': (e) => e.background(const Color(0x40FFFFFF)),
        'clip': (e) => e.clipRect(0, 0, 200, 200),
      };
      others.forEach((kind, drawOther) {
        final calls = _calls((e) {
          circles(e, 40);
          drawOther(e);
          circles(e, 40);
        });
        final first = calls.indexOf(#drawVertices);
        final last = calls.lastIndexOf(#drawVertices);
        expect(first, isNonNegative, reason: kind);
        expect(last, greaterThan(first + 1), reason: kind);
      });
    });

    test('a mesh has one blend mode', () async {
      void scene(Flut5Engine e) {
        e.background(const Color(0xFF203040));
        for (final mode in [
          BlendMode.srcOver,
          BlendMode.plus,
          BlendMode.screen,
          BlendMode.srcOver,
        ]) {
          e.blendMode(mode);
          for (var i = 0; i < 60; i++) {
            e.fill(_colorOf(i, alpha: 0.3));
            e.stroke(_colorOf(i + 7, alpha: 0.4));
            e.circle(40 + i * 37 % 240 + 0.3, 40 + i * 53 % 160 + 0.6, 38);
          }
        }
      }

      final calls = _calls(scene).where((call) => call != #drawColor);
      expect(calls, List.filled(4, #drawVertices));
      await _expectSamePicture(scene);
    });

    test('MULTIPLY takes one call on what is known to be opaque', () async {
      _Scene scene({required bool hasHole}) => (e) {
        e.background(const Color(0xFFE8E0D0));
        if (hasHole) {
          e.blendMode(BlendMode.dstOut);
          e.circle(100, 100, 60);
        }
        e.blendMode(BlendMode.multiply);
        for (var i = 0; i < 60; i++) {
          e.fill(_colorOf(i, alpha: 0.2 + i % 5 * 0.2));
          e.stroke(_colorOf(i + 7, alpha: 0.4));
          e.strokeWeight(1 + i % 4);
          e.circle(40 + i * 37 % 240 + 0.3, 40 + i * 53 % 160 + 0.6, 38);
        }
      };

      final calls = _calls(scene(hasHole: false));
      expect(calls.where((call) => call != #drawColor), [#drawVertices]);
      await _expectSamePicture(scene(hasHole: false));

      // Elsewhere it takes two calls for each shape.
      expect(_calls(scene(hasHole: true)), isNot(contains(#drawVertices)));
      await _expectSamePicture(scene(hasHole: true));
    });

    test('shapes between others with a slow blend mode are taken', () async {
      void scene(Flut5Engine e) {
        circles(e, 40);
        e.blendMode(BlendMode.multiply);
        circles(e, 5);
        e.blendMode(BlendMode.srcOver);
        circles(e, 40);
      }

      expect(_calls(scene).where((call) => call == #drawVertices).length, 3);
      await _expectSamePicture(scene);
    });

    test('other blend modes, gradients and blurs are left out', () {
      final special = <String, _Scene>{
        'blend mode': (e) => e.blendMode(BlendMode.darken),
        'blur': (e) => e.blur(3),
      };
      special.forEach((kind, change) {
        final calls = _calls((e) {
          change(e);
          circles(e, 40);
        });
        expect(calls, isNot(contains(#drawVertices)), reason: kind);
      });
    });

    test('of a shape with a soft shadow only the shape', () {
      final calls = _calls((e) {
        e.noStroke();
        e.shadow(2, 2, 4, const Color(0xFF000000));
        for (var i = 0; i < 3; i++) {
          e.fill(_colorOf(i));
          e.circle(20.0 + 9 * i, 50, 20);
        }
      });
      final drawn = [
        for (final call in calls)
          if ('$call'.contains('draw')) call == #drawVertices,
      ];
      // The background, then a shadow by the engine and what lies on it.
      expect(drawn, [
        false,
        for (var i = 0; i < 3; i++) ...[false, true],
      ]);
    });
  });

  group('Images and text between shapes', () {
    final images = [for (var i = 0; i < 15; i++) _picture(24, 24, i)];

    void shape(Flut5Engine e, int i, double x, double y) {
      e.fill(_colorOf(i + 3));
      e.stroke(_colorOf(i + 9));
      e.circle(x + 8, y + 6, 14);
    }

    final scenes = <String, _Scene>{
      'images': (e) => _grid((i, x, y) {
        e.image(images[i % 3], x.roundToDouble() - 12, y.roundToDouble() - 12);
        shape(e, i, x, y);
      }),
      'stretched images': (e) => _grid((i, x, y) {
        e.image(images[i % 3], x - 12, y - 12, 18.4 + i * 0.3, 25.7);
        shape(e, i, x, y);
      }),
      'turned images': (e) => _grid((i, x, y) {
        e.push();
        e.translate(x, y);
        e.rotate(i * 0.3);
        e.image(images[i % 3], -12, -12);
        e.pop();
        shape(e, i, x, y);
      }),
      'tinted images': (e) => _grid((i, x, y) {
        e.tint(_colorOf(i, alpha: 0.6));
        e.image(images[i % 3], x.roundToDouble() - 12, y.roundToDouble() - 12);
        shape(e, i, x, y);
      }),
      'more images than a call has room for': (e) => _grid((i, x, y) {
        e.image(images[i % 15], x.roundToDouble() - 12, y.roundToDouble() - 12);
        shape(e, i, x, y);
      }),
      'text': (e) => _grid((i, x, y) {
        shape(e, i, x, y);
        e.noStroke();
        e.fill(_colorOf(i));
        e.text('Ag$i', x - 14, y - 12);
      }),
      'changing text': (e) => _grid((i, x, y) {
        shape(e, i, x, y);
        e.noStroke();
        e.fill(_colorOf(i));
        e.textDynamic('Ag$i', x - 14, y - 12);
      }),
      'turned text': (e) => _grid((i, x, y) {
        shape(e, i, x, y);
        e.push();
        e.translate(x, y);
        e.rotate(i * 0.3);
        e.fill(_colorOf(i));
        e.textDynamic('Ag$i', -14, -12);
        e.pop();
      }),
      'text with a shadow': (e) => _grid((i, x, y) {
        e.noShadow();
        shape(e, i, x, y);
        e.shadow(2, 2, i % 2 * 3, const Color(0x80000000));
        e.noStroke();
        e.fill(_colorOf(i));
        e.textDynamic('Ag$i', x - 14, y - 12);
      }),
    };
    for (final MapEntry(key: kind, value: scene) in scenes.entries) {
      test('look the same in a mesh: $kind', () async {
        void withFont(Flut5Engine e) {
          e.textFont(_family);
          e.textSize(15);
          scene(e);
        }

        if (kind.contains('text')) await _settleText(withFont);
        final calls = _calls(withFont).where((call) => call != #drawColor);
        expect(calls, everyElement(#drawVertices));
        expect(calls.length, lessThan(kind.startsWith('more') ? 30 : 4));
        await _expectSamePicture(withFont);
      });
    }

    test('a part of an image is drawn on its own', () async {
      void scene(Flut5Engine e) => _grid((i, x, y) {
        e.image(images[0], x - 9, y - 9, 18.4, 18.4, 6, 6, 12, 12);
        shape(e, i, x, y);
      });

      expect(_calls(scene), contains(#drawImageRect));
      await _expectSamePicture(scene);
    });
  });

  test('a run of sprites tells how much opaque ones cover', () {
    const opaque = 0xFF336699, clear = 0xFE336699;
    double areaOf(int count, int Function(int) colorOf, {double turn = 0}) {
      final frame = Flut5ShapeMesh(isFrame: true)
        ..place(3, 0, 0, 2, 5, 5, scale: 3);
      // Twice as large as the 10 x 4 pixels they come from.
      final cos = 2 * math.cos(turn), sin = 2 * math.sin(turn);
      final isTaken = frame.addSprites(
        _picture(24, 24, 0).uiImage,
        Float32List.fromList([
          for (var i = 0; i < count; i++) ...[cos, sin, 7.0 * i, 9],
        ]),
        Float32List.fromList([
          for (var i = 0; i < count; i++) ...[2, 3, 12, 7],
        ]),
        Int32List.fromList([for (var i = 0; i < count; i++) colorOf(i)]),
        FilterQuality.low,
      );
      expect(isTaken, isTrue);
      return frame.opaqueAreaOf(frame.parts.last);
    }

    const each = 10 * 4 * 2 * 2 * 3 * 2;
    Matcher isAbout(int sprites) =>
        closeTo(sprites * each, 0.02 * sprites * each);
    expect(areaOf(700, (_) => opaque), isAbout(700));
    expect(areaOf(700, (_) => opaque, turn: 1), isAbout(700));
    expect(areaOf(700, (_) => clear), 0);
    // Letters, each after its shadow.
    expect(areaOf(700, (i) => i.isOdd ? opaque : clear), isAbout(350));
  });

  group('Transforms', () {
    void squares(Flut5Engine e) {
      for (var i = 0; i < 20; i++) {
        e.fill(_colorOf(i));
        e.stroke(_colorOf(i + 3));
        e.rect(i * 6, i * 3, 20, 20);
      }
    }

    test('what follows a mesh is drawn where it belongs', () async {
      // The mesh ends inside a push(), whose rotation has to stay.
      void scene(Flut5Engine e) {
        e.push();
        e.translate(60, 40);
        e.rotate(0.3);
        squares(e);
        e.fill(const Color(0xFF203040));
        e.ellipse(80, 60, 90, 30);
        squares(e);
        e.pop();
        e.ellipse(80, 60, 90, 30);
        squares(e);
      }

      expect(_calls(scene), contains(#drawVertices));
      await _expectSamePicture(scene);
    });

    test('a canvas stretched one way keeps its shapes out', () async {
      void scene(Flut5Engine e) {
        e.push();
        e.scale(1.5, 0.75);
        squares(e);
        e.pop();
        squares(e);
      }

      await _expectSamePicture(scene);
    });

    test('a pop() without a push() changes nothing', () async {
      void scene(Flut5Engine e) {
        squares(e);
        e.pop();
        squares(e);
      }

      await _expectSamePicture(scene);
    });
  });

  test('more shapes than one call can take', () async {
    void scene(Flut5Engine e) {
      e.strokeWeight(1);
      for (var i = 0; i < 40000; i++) {
        e.fill(_colorOf(i));
        e.circle(3 + i % 310 + 0.5, 3 + i * 7 % 230 + 0.5, 4 + i % 3);
      }
    }

    final meshes = _calls(scene).where((call) => call == #drawVertices).length;
    expect(meshes, inInclusiveRange(2, 10));
    // Nearly every pixel is on some edge here.
    await _expectSamePicture(scene, meanTolerance: 4);
  });

  group('The paints a mesh keeps', () {
    test('for images that are gone go away again', () {
      final paints = Flut5MeshPaints();
      for (var frame = 0; frame < 1000; frame++) {
        final image = _picture(8, 8, frame).uiImage;
        final images = Flut5MeshImages()..placeOf(image, FilterQuality.low);
        for (var more = 0; more < 5 && paints.canMake(1); more++) {
          paints.of(images);
        }
        paints.noteFrameEnded();
        expect(paints.count, lessThanOrEqualTo(64 + 241));
      }
      for (var frame = 0; frame < 300; frame++) {
        paints.noteFrameEnded();
      }
      expect(paints.count, 0);
    });

    test('hold on to a limited amount of old images', () {
      final paints = Flut5MeshPaints();
      var most = 0;
      for (var frame = 0; frame < 300; frame++) {
        final image = _picture(1024, 1024, frame).uiImage;
        final images = Flut5MeshImages()..placeOf(image, FilterQuality.low);
        if (paints.canMake(1)) paints.of(images);
        paints.noteFrameEnded();
        most = math.max(most, paints.count);
      }
      // Of 4 MB each.
      expect(most, lessThanOrEqualTo(19));
    });

    test('are the same ones for the same images', () {
      final paints = Flut5MeshPaints();
      final a = _picture(8, 8, 1).uiImage, b = _picture(8, 8, 1).uiImage;
      Paint paintOf(ui.Image image, FilterQuality quality) =>
          paints.of(Flut5MeshImages()..placeOf(image, quality));
      final first = paintOf(a, FilterQuality.low);
      expect(paintOf(a, FilterQuality.low), same(first));
      expect(paintOf(b, FilterQuality.low), isNot(same(first)));
      expect(paintOf(a, FilterQuality.medium), isNot(same(first)));
    });
  });

  // Edges come out a little different in a mesh. So a sketch may not go back
  // and forth between meshes and single calls.
  group('What stands still does not flicker', () {
    late Flut5Engine engine;
    setUp(() {
      Flut5ShapeMesh.debugIsUsed = true;
      engine = Flut5Engine();
      engine.renderQueue
        ..pixelRatio = 2
        ..liesOnScreenPixels = true
        ..trailKeepsScreenPixels = true;
    });

    void drawFrame(Canvas canvas, _Scene scene) {
      engine.background(const Color(0xFFFFFFFF));
      scene(engine);
      engine.renderQueue
        ..flushPending()
        ..execute(canvas)
        ..clear();
    }

    List<Symbol> callsOf(_Scene scene) {
      final canvas = _RecordingCanvas();
      drawFrame(canvas, scene);
      return canvas.calls;
    }

    /// Circles with something else after every [apart] of them.
    void circles(Flut5Engine e, int count, {int apart = 1 << 20}) {
      e.noStroke();
      for (var i = 0; i < count; i++) {
        e.fill(_colorOf(i));
        e.circle(20.0 + i, 50, 20);
        if (i % apart == apart - 1) _darkeningCircle(e, 100, 50);
      }
    }

    test('while other things come and go', () async {
      const still = 120;
      Uint8List? first;
      for (var others = 0; others < 24; others++) {
        final recorder = ui.PictureRecorder();
        drawFrame(Canvas(recorder)..scale(2), (e) {
          void other(int i, void Function() goBackToStyle) {
            if (i >= others) return;
            e.noStroke();
            e.fill(_colorOf(i + others));
            i % 3 == 0
                ? _blurredCircle(e, 150.0 + i, 40)
                : e.circle(150.0 + i, 60, 20);
            goBackToStyle();
          }

          for (var i = 0; i < 6; i++) {
            final y = 8.3 + i * 18.1;
            void style() {
              e.fill(_colorOf(i));
              e.stroke(_colorOf(i + 5));
              e.strokeWeight(1 + i * 0.3);
            }

            style();
            e.circle(12.2, y, 10.7);
            other(3 * i, style);
            e.line(25.1, y - 5, 40.4, y + 4.3);
            e.triangle(48.2, y + 6, 60.9, y + 5.1, 53.3, y - 6.2);
            other(3 * i + 1, style);
            e.ellipse(75.6, y, 15.3, 8.8);
            e.point(90.7, y);
            other(3 * i + 2, style);
            e.noStroke();
            e.ellipse(105.1, y, 9.9, 14.2);
          }
        });
        final picture = recorder.endRecording();
        final image = await picture.toImage(2 * still, 2 * still);
        picture.dispose();
        final pixels = (await image.toByteData())!.buffer.asUint8List();
        image.dispose();
        first ??= pixels;
        // One level comes from rounding.
        expect(
          _compare(first, pixels).worst,
          lessThanOrEqualTo(1),
          reason: '$others others',
        );
      }
    });

    test('while more new images come than there can be paints for', () {
      for (var frame = 0; frame < 150; frame++) {
        final calls = callsOf((e) {
          for (var i = 0; i < 3; i++) {
            circles(e, 20);
            // Too many different ones for one call.
            for (var k = 0; k < Flut5MeshImages.most; k++) {
              e.image(_picture(8, 8, frame + k), 10.0 * k, 20);
            }
          }
        });
        expect(calls, isNot(contains(#drawCircle)), reason: 'frame $frame');
      }
    });

    test('in a sketch that gains nothing: it gets no mesh, ever', () {
      for (var frame = 0; frame < 100; frame++) {
        final calls = callsOf((e) => circles(e, 150, apart: 2));
        expect(calls, isNot(contains(#drawVertices)), reason: 'frame $frame');
      }
    });

    test('in a sketch of a few long lines: they are worth many calls', () {
      void lines(Flut5Engine e) {
        e.noFill();
        for (var line = 0; line < 6; line++) {
          e.stroke(_colorOf(line));
          e.beginShape();
          for (var i = 0; i < 300; i++) {
            e.vertex(i * 0.6, 20.0 + 12 * line + 6 * math.sin(i * 0.2));
          }
          e.endShape();
        }
        circles(e, 60, apart: 2);
      }

      for (var frame = 0; frame < 100; frame++) {
        final calls = callsOf(lines);
        expect(calls, contains(#drawVertices), reason: 'frame $frame');
      }
    });

    test('and only the first frame is drawn twice to find out', () {
      final item = _CountingItem();
      final replay = Flut5MeshReplay();
      for (var frame = 0; frame < 20; frame++) {
        replay.draw(_RecordingCanvas(), [item], pixelRatio: 1);
      }
      expect(item.timesDrawn, 21);
    });

    test('in a sketch that now gains, now loses from meshes', () {
      var changes = 0;
      bool? hadMesh;
      for (var frame = 0; frame < 3000; frame++) {
        final gains = frame ~/ 45 % 2 == 1;
        final calls = callsOf((e) => circles(e, 250, apart: gains ? 250 : 1));
        final hasMesh = calls.contains(#drawVertices);
        if (hasMesh != (hadMesh ?? hasMesh)) changes++;
        hadMesh = hasMesh;
      }
      // Each rest is twice as long as the one before.
      expect(changes, inInclusiveRange(2, 14));
    });
  });
}
