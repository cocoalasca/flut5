// Pieces of a circle's outline in the mesh of a browser, and wide outlines
// around whole circles: they look as they do on a canvas, and take few corners.
@TestOn('vm')
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_shape_mesh.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const int _side = 240;

typedef _Scene = void Function(Flut5Engine e);

Flut5Engine _queued(_Scene scene) {
  final engine = Flut5Engine();
  engine.renderQueue
    ..pixelRatio = 2
    ..liesOnScreenPixels = true
    ..trailKeepsScreenPixels = true;
  engine.background(const Color(0xFFFFFFFF));
  scene(engine);
  engine.renderQueue.flushPending();
  return engine;
}

Future<Uint8List> _draw(_Scene scene, {required bool meshes}) async {
  Flut5ShapeMesh.debugIsUsed = meshes;
  final engine = _queued(scene);
  final recorder = ui.PictureRecorder();
  engine.renderQueue.execute(Canvas(recorder)..scale(2));
  engine.renderQueue.clear();
  final picture = recorder.endRecording();
  final image = await picture.toImage(2 * _side, 2 * _side);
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

Future<void> _expectSame(_Scene scene, {bool areAllTaken = true}) async {
  Flut5ShapeMesh.debugIsUsed = true;
  final canvas = _RecordingCanvas();
  final engine = _queued(scene);
  engine.renderQueue.execute(canvas);
  engine.renderQueue.clear();
  expect(canvas.calls, contains(#drawVertices));
  if (areAllTaken) {
    expect(canvas.calls, isNot(contains(#drawArc)));
    expect(canvas.calls, isNot(contains(#drawPath)));
  }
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
  expect(off, lessThanOrEqualTo(12));
  expect(sum / (a.length / 4), lessThan(1.5));
}

/// Arcs of every length, both ways around, 16 of them in different sizes.
void _drawArcs(Flut5Engine e, double weight, StrokeCap cap) {
  e
    ..noFill()
    ..strokeWeight(weight)
    ..strokeCap(cap);
  for (var i = 0; i < 16; i++) {
    final x = 30.0 + i % 4 * 60, y = 30.0 + i ~/ 4 * 60;
    final size = 22.0 + i * 1.3, start = i * 0.9;
    final sweep = 0.05 + i * 0.4;
    e
      ..stroke(Color.fromARGB(255, 10 * i, 60, 200 - 10 * i))
      ..arc(x, y, size, size, start, start + sweep);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    Flut5Shaders.debugLoadsShapes = true;
    await Flut5Shaders.load();
    expect(Flut5Shaders.shapes, isNotNull);
  });
  tearDown(() => Flut5ShapeMesh.debugIsUsed = null);

  for (final cap in [StrokeCap.round, StrokeCap.butt]) {
    for (final weight in [0.7, 1.5, 4.0, 9.0]) {
      test('Arcs $weight wide with ${cap.name} ends', () async {
        await _expectSame((e) => _drawArcs(e, weight, cap));
      });
    }
  }

  test('Wide outlines around whole circles', () async {
    await _expectSame((e) {
      e.noFill();
      for (var i = 0; i < 16; i++) {
        final x = 30.0 + i % 4 * 60, y = 30.0 + i ~/ 4 * 60;
        e
          ..stroke(Color.fromARGB(255, 10 * i, 60, 200 - 10 * i))
          ..strokeWeight(2.2 + i * 0.9)
          ..circle(x, y, 20.0 + i * 1.2);
      }
    });
  });

  test('See-through arcs are nowhere darker, not even nearly closed', () async {
    // The last ones lie over themselves: a mesh leaves them to the canvas.
    await _expectSame(areAllTaken: false, (e) {
      e
        ..noFill()
        ..strokeWeight(6);
      for (var i = 0; i < 16; i++) {
        final x = 30.0 + i % 4 * 60, y = 30.0 + i ~/ 4 * 60;
        e
          ..stroke(Color.fromARGB(128, 10 * i, 60, 200 - 10 * i))
          ..arc(x, y, 36, 36, i * 0.7, i * 0.7 + 4.6 + i * 0.1);
      }
    });
  });

  test('Arcs and curves that are nowhere leave the rest as it is', () async {
    void drawCircles(Flut5Engine e) {
      for (var i = 0; i < 9; i++) {
        e.circle(30.0 + i * 20, 200, 16);
      }
    }

    for (final isFilled in [true, false]) {
      void drawWith(Flut5Engine e, void Function(double nowhere)? drawBroken) {
        e
          ..stroke(const Color(0xFF221100))
          ..strokeWeight(4);
        isFilled ? e.fill(const Color(0xFF3377CC)) : e.noFill();
        drawCircles(e);
        drawBroken?.call(double.nan);
        drawBroken?.call(double.infinity);
        e.arc(120, 80, 60, 60, 0, 2);
      }

      final expected = await _draw((e) => drawWith(e, null), meshes: true);
      final pixels = await _draw(
        (e) => drawWith(e, (nowhere) {
          for (final mode in ArcMode.values) {
            e
              ..arc(50, 50, 60, 60, nowhere, 1, mode)
              ..arc(50, 50, 60, 60, 0, nowhere, mode)
              ..arc(50, 50, nowhere, 60, 0, 1, mode)
              ..arc(nowhere, 50, 60, 60, 0, 1, mode);
          }
          // Shapes of one look share a path, and none of it is drawn if a point
          // is nowhere. With a width of its own this one goes alone.
          e
            ..strokeWeight(3)
            ..beginShape()
            ..vertex(20, 20)
            ..bezierVertex(60, nowhere, 90, 20, 90, 90)
            ..quadraticVertex(nowhere, 90, 20, 90)
            ..endShape()
            ..strokeWeight(4);
        }),
        meshes: true,
      );
      var off = 0;
      for (var i = 0; i < pixels.length; i++) {
        if ((pixels[i] - expected[i]).abs() > 60) off++;
      }
      expect(off, 0);
    }
  });

  test('An arc and a wide ring take few corners', () {
    final mesh = Flut5ShapeMesh()..place(1, 0, 0, 1, 0, 0, scale: 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    final circle = Rect.fromCircle(center: const Offset(50, 50), radius: 20);
    expect(mesh.addArc(circle, 1, 4, false, paint), isTrue);
    expect(mesh.cornerCount, lessThan(50));
    final before = mesh.cornerCount;
    expect(mesh.addCircle(50, 50, 20, paint), isTrue);
    expect(mesh.cornerCount - before, lessThan(10));
  });
}
