// Shapes with numbers that are none, or endless, in the mesh of a browser. Such
// a shape shares its triangles with others: it may be missing, they may not.
@TestOn('vm')
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_shape_mesh.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const int _side = 240;
const int _pixels = 2 * _side;
const double _nowhere = 1e39;

typedef _Scene = void Function(Flut5Engine e);

Future<Uint8List> _draw(_Scene drawOdd) async {
  Flut5ShapeMesh.debugIsUsed = true;
  final engine = Flut5Engine();
  engine.renderQueue
    ..pixelRatio = 2
    ..liesOnScreenPixels = true
    ..trailKeepsScreenPixels = true;
  engine.background(const Color(0xFFFFFFFF));
  void drawOthers(double x) => engine
    ..noStroke()
    ..fill(const Color(0xFF3377CC))
    ..circle(x, 200, 40)
    ..rect(x + 30, 180, 30, 40);

  drawOthers(30);
  engine
    ..stroke(const Color(0xFF221100))
    ..strokeWeight(2)
    ..fill(const Color(0xFFCC7733));
  drawOdd(engine);
  drawOthers(140);
  engine.renderQueue.flushPending();
  final recorder = ui.PictureRecorder();
  engine.renderQueue.execute(Canvas(recorder)..scale(2));
  engine.renderQueue.clear();
  final picture = recorder.endRecording();
  final image = await picture.toImage(_pixels, _pixels);
  picture.dispose();
  final bytes = (await image.toByteData())!.buffer.asUint8List();
  image.dispose();
  return bytes;
}

/// How many pixels of the other shapes, which are in the lower half, are off.
Future<int> _lostPixels(_Scene drawOdd) async {
  final expected = await _draw((e) {}), pixels = await _draw(drawOdd);
  var lost = 0;
  for (var i = 4 * _pixels * 280; i < pixels.length; i += 4) {
    if ((pixels[i] - expected[i]).abs() > 60) lost++;
  }
  return lost;
}

void main() {
  setUpAll(() async {
    Flut5Shaders.debugLoadsShapes = true;
    await Flut5Shaders.load();
    expect(Flut5Shaders.shapes, isNotNull);
  });
  tearDown(() => Flut5ShapeMesh.debugIsUsed = null);

  test('An outline of a width that is no number leaves the rest', () async {
    void drawFacets(Flut5Engine e, ShapeMode mode) {
      e
        ..beginShape(mode)
        ..vertex(20, 20)
        ..vertex(60, 90)
        ..vertex(100, 20)
        ..vertex(140, 90)
        ..endShape();
    }

    final shapes = <String, _Scene>{
      'rect': (e) => e.rect(20, 20, 50, 40),
      'round rect': (e) => e.rect(20, 20, 50, 40, 8),
      'circle': (e) => e.circle(60, 60, 40),
      'triangle': (e) => e.triangle(20, 20, 60, 90, 100, 20),
      'star': (e) => e.star(60, 60, 14, 32, 5),
      'arc': (e) => e.arc(60, 60, 50, 50, 0, 2),
      'line': (e) => e.line(20, 20, 90, 90),
      'strip': (e) => drawFacets(e, ShapeMode.triangleStrip),
      'fan': (e) => drawFacets(e, ShapeMode.triangleFan),
    };
    // An endless line may cover everything, so that only has to go on.
    for (final width in [double.nan, double.infinity]) {
      for (final MapEntry(key: name, value: draw) in shapes.entries) {
        for (final isFilled in [true, false]) {
          final lost = await _lostPixels((e) {
            e.strokeWeight(width);
            if (!isFilled) e.noFill();
            draw(e);
          });
          if (width.isNaN) expect(lost, 0, reason: '$name, filled: $isFilled');
        }
      }
    }
  });

  test('A shape that is nowhere leaves the rest', () async {
    for (final nowhere in [double.nan, double.infinity, _nowhere, -_nowhere]) {
      final shapes = <String, _Scene>{
        'point': (e) => e
          ..strokeWeight(6)
          ..point(nowhere, 50),
        'dot': (e) => e
          ..noStroke()
          ..circle(nowhere, 50, 40),
        'triangle': (e) => e
          ..noFill()
          ..triangle(nowhere, 50, 20, 20, 90, 90),
      };
      if (nowhere.isFinite) {
        // Flutter itself stops at a rect without a place in debug mode.
        shapes['rect'] = (e) => e.rect(20, 20, nowhere, 20);
        shapes['round rect'] = (e) => e.rect(20, 20, nowhere, 20, 5);
      }
      for (final MapEntry(key: name, value: draw) in shapes.entries) {
        expect(await _lostPixels(draw), 0, reason: '$name at $nowhere');
      }
    }
  });
}
