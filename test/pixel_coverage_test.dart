// Shapes that go into the mesh of a whole frame pixel by pixel: outlines that
// lie over themselves, shapes with holes and tiny ones. They have to look as
// they do on a canvas.
//
// `flutter test --platform chrome` has no shaders, so this only runs on the VM.
@TestOn('vm')
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_shape_mesh.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const int _width = 320;
const int _height = 240;

typedef _Scene = void Function(Flut5Engine e);

Flut5Engine _queued(_Scene scene, double pixelRatio) {
  final engine = Flut5Engine();
  engine.renderQueue.pixelRatio = pixelRatio;
  engine.background(const Color(0xFFFFFFFF));
  scene(engine);
  engine.renderQueue.flushPending();
  return engine;
}

/// Draws [scene] at [pixelRatio] and returns its pixels: as the mesh of a frame,
/// or on a canvas.
Future<Uint8List> _draw(
  _Scene scene, {
  required bool asFrame,
  required double pixelRatio,
}) async {
  Flut5ShapeMesh.debugIsUsed = asFrame;
  final queue = _queued(scene, pixelRatio).renderQueue;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(pixelRatio);
  if (asFrame) {
    final frame = Flut5ShapeMesh(isFrame: true);
    expect(queue.collectInto(frame), isTrue, reason: 'takes everything');
    frame.drawParts(canvas);
  } else {
    queue.execute(canvas);
  }
  queue.clear();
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

/// Calls [draw] for 48 places in rows.
void _grid(void Function(int i, double x, double y) draw) {
  for (var i = 0; i < 48; i++) {
    draw(i, 20 + i % 8 * 40.3, 20 + i ~/ 8 * 40.4);
  }
}

Color _colorOf(int i, double alpha) =>
    HSLColor.fromAHSL(alpha, i * 47.0 % 360, 0.8, 0.5).toColor();

void main() {
  setUpAll(() async {
    Flut5Shaders.debugLoadsShapes = true;
    await Flut5Shaders.load();
  });
  tearDown(() => Flut5ShapeMesh.debugIsUsed = null);

  final kinds = <String, _Scene>{
    'see-through pies whose outline covers their middle': (e) {
      _grid((i, x, y) {
        e.fill(_colorOf(i, 0.7));
        e.stroke(_colorOf(i + 5, 0.6));
        e.strokeWeight(1 + i % 8 * 0.6);
        e.arc(x, y, 5 + i * 0.4, 5 + i * 0.4, 0.2, 4.1, ArcMode.pie);
      });
    },
    'outlines wider than their rects': (e) {
      _grid((i, x, y) {
        e.noFill();
        e.stroke(_colorOf(i, 0.6));
        e.strokeJoin(StrokeJoin.values[i % 3]);
        e.strokeWeight(5 + i % 5);
        e.rect(x, y, 3 + i % 7, 4);
        e.strokeJoin(StrokeJoin.miter);
      });
    },
    'lines that cross themselves': (e) {
      _grid((i, x, y) {
        e.noFill();
        e.stroke(_colorOf(i, 0.6));
        e.strokeJoin(StrokeJoin.values[i % 3]);
        e.strokeCap(StrokeCap.values[i ~/ 3 % 3]);
        e.strokeWeight(1 + i % 6);
        e.beginShape();
        for (var corner = 0; corner < 5; corner++) {
          final angle = i * 0.3 + corner * 4 * math.pi / 5;
          e.vertex(x + 13 * math.cos(angle), y + 13 * math.sin(angle));
        }
        e.endShape();
        e.strokeJoin(StrokeJoin.miter);
      });
    },
    'outlines of narrow ellipses': (e) {
      _grid((i, x, y) {
        e.noFill();
        e.stroke(_colorOf(i, 0.6));
        e.strokeWeight(1 + i % 4);
        e.ellipse(x, y, 28, 2 + i * 0.1);
      });
    },
    'shapes with a hole': (e) {
      _grid((i, x, y) {
        e.noStroke();
        e.fill(_colorOf(i, 0.8));
        e.beginShape();
        e.vertex(x - 12, y - 12);
        e.vertex(x + 12, y - 10);
        e.vertex(x + 13, y + 12);
        e.vertex(x - 12, y + 11);
        e.beginContour();
        e.vertex(x - 3, y - 3 - i * 0.1);
        e.vertex(x - 4, y + 5);
        e.vertex(x + 6, y + 4);
        e.endContour();
        e.endShape(close: true);
      });
    },
    'tiny shapes': (e) {
      _grid((i, x, y) {
        e.noStroke();
        e.fill(_colorOf(i, 0.8));
        e.circle(x, y, 0.4 + i * 0.02);
        e.rect(x + 8, y, 0.3 + i * 0.01, 12);
        e.ellipse(x - 8, y, 0.8, 10);
      });
    },
  };
  for (final MapEntry(key: kind, value: scene) in kinds.entries) {
    test(kind, () async {
      for (final (pixelRatio, finer) in [(1.0, 8), (2.0, 4), (2.625, 4)]) {
        final drawn = await _draw(scene, asFrame: true, pixelRatio: pixelRatio);
        final onCanvas = await _draw(
          scene,
          asFrame: false,
          pixelRatio: pixelRatio,
        );
        final exact = _shrink(
          await _draw(scene, asFrame: false, pixelRatio: pixelRatio * finer),
          pixelRatio,
          finer,
        );
        final (:worst, :mean, :at) = _compare(drawn, exact, pixelRatio);
        final canvas = _compare(onCanvas, exact, pixelRatio);
        final where = 'at $at with $pixelRatio pixels per unit';
        expect(mean, lessThan(canvas.mean), reason: where);
        expect(worst, lessThan(math.max(65, canvas.worst)), reason: where);
      }
    });
  }

  test('more of them than are quick to add are refused', () {
    Flut5ShapeMesh.debugIsUsed = true;
    final queue = _queued((e) {
      e.fill(_colorOf(0, 0.6));
      e.stroke(_colorOf(5, 0.6));
      e.strokeWeight(5);
      for (var i = 0; i < 4000; i++) {
        e.arc(i % 300, i % 200, 9, 9, 0.2, 4.1, ArcMode.pie);
      }
    }, 2).renderQueue;
    expect(queue.collectInto(Flut5ShapeMesh(isFrame: true)), isFalse);
    queue.clear();
  });
}

/// The picture in [pixels], drawn [finer] times larger than at [pixelRatio], at
/// that size.
Float32List _shrink(Uint8List pixels, double pixelRatio, int finer) {
  final width = (_width * pixelRatio).round();
  final height = (_height * pixelRatio).round();
  final wide = (_width * pixelRatio * finer).round();
  final small = Float32List(4 * width * height);
  for (var y = 0; y < height * finer; y++) {
    for (var x = 0; x < width * finer; x++) {
      final to = 4 * (y ~/ finer * width + x ~/ finer);
      final from = 4 * (y * wide + x);
      for (var channel = 0; channel < 4; channel++) {
        small[to + channel] += pixels[from + channel] / (finer * finer);
      }
    }
  }
  return small;
}

({double worst, double mean, Offset at}) _compare(
  Uint8List pixels,
  Float32List exact,
  double pixelRatio,
) {
  final width = (_width * pixelRatio).round();
  var worst = 0.0, sum = 0.0, at = 0;
  for (var i = 0; i < pixels.length; i++) {
    final off = (pixels[i] - exact[i]).abs();
    sum += off;
    if (off > worst) {
      worst = off;
      at = i ~/ 4;
    }
  }
  final where = Offset((at % width).toDouble(), (at ~/ width).toDouble());
  return (worst: worst, mean: sum / pixels.length, at: where / pixelRatio);
}
