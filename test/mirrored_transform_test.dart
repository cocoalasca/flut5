// scale(-1, 1) and scale(x, y) stay with the shapes that a browser draws in a
// mesh, and go to the canvas for everything else. So whatever a sketch can draw
// has to look mirrored or stretched, right after a shape that a mesh takes.
@TestOn('vm')
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_shape_mesh.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'skip_on_impeller.dart';

const int _side = 200;

/// Draws so many [frames] of [scene]. Returns the pixels of the last one, and how
/// many of its items change the canvas's transform.
Future<(Uint8List, int)> _draw(
  void Function(Flut5Engine e) scene, {
  required bool meshes,
  int frames = 3,
}) async {
  Flut5ShapeMesh.debugIsUsed = meshes;
  final engine = Flut5Engine();
  final queue = engine.renderQueue
    ..pixelRatio = 2
    ..liesOnScreenPixels = true
    ..trailKeepsScreenPixels = true;
  late ui.Picture picture;
  var transforms = 0;
  for (var frame = 0; frame < frames; frame++) {
    engine.background(const Color(0xFFFFFFFF));
    scene(engine);
    queue.flushPending();
    transforms = queue.items.whereType<TransformRenderItem>().length;
    final recorder = ui.PictureRecorder();
    queue
      ..execute(Canvas(recorder)..scale(2))
      ..clear();
    if (frame > 0) picture.dispose();
    picture = recorder.endRecording();
  }
  final image = await picture.toImage(2 * _side, 2 * _side);
  picture.dispose();
  final bytes = (await image.toByteData())!.buffer.asUint8List();
  image.dispose();
  return (bytes, transforms);
}

/// How many pixels of [a] and [b] are further apart than an edge that is
/// smoothed in another way.
int _countOff(Uint8List a, Uint8List b) {
  var count = 0;
  for (var i = 0; i < a.length; i += 4) {
    for (var channel = 0; channel < 3; channel++) {
      if ((a[i + channel] - b[i + channel]).abs() > 100) {
        count++;
        break;
      }
    }
  }
  return count;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    Flut5Shaders.debugLoadsShapes = true;
    await Flut5Shaders.load();
  });
  setUp(() => Flut5RenderQueue.debugWebBatching = true);
  tearDown(() {
    Flut5RenderQueue.debugWebBatching = null;
    Flut5ShapeMesh.debugIsUsed = null;
  });

  void drawShape(Flut5Engine e, ShapeMode mode, {bool hasHole = false}) {
    e
      ..beginShape(mode)
      ..vertex(0, 0)
      ..vertex(30, 4)
      ..vertex(22, 31)
      ..vertex(6, 22);
    if (hasHole) {
      e
        ..beginContour()
        ..vertex(9, 8)
        ..vertex(12, 18)
        ..vertex(20, 9)
        ..endContour();
    }
    e.endShape(close: true);
  }

  final picture = Flut5Engine().createImage(8, 8)
    ..loadPixels()
    ..set(1, 1, const Color(0xFFCC2200))
    ..set(6, 2, const Color(0xFF22CC00))
    ..updatePixels();

  final waysToDraw = <String, void Function(Flut5Engine e)>{
    'point': (e) => e
      ..strokeWeight(9)
      ..point(12, 7),
    'line': (e) => e.line(2, 3, 30, 14),
    'rect': (e) => e.rect(2, 3, 30, 14),
    'round corners': (e) => e.rect(2, 3, 30, 14, 5),
    'two round corners': (e) => e.rect(2, 3, 30, 24, 9, 0, 4, 0),
    'circle': (e) => e.circle(16, 9, 22),
    'ellipse': (e) => e.ellipse(16, 9, 32, 18),
    'arc': (e) => e.arc(16, 12, 30, 22, 0.3, 2),
    'triangle': (e) => e.triangle(0, 0, 30, 6, 9, 25),
    'quad': (e) => e.quad(0, 0, 30, 6, 24, 25, 3, 14),
    'polygon': (e) => e.polygon(14, 12, 5, 26),
    'star': (e) => e.star(14, 12, 5, 26, 12),
    'shape': (e) => drawShape(e, .polygon),
    'shape with a hole': (e) => drawShape(e, .polygon, hasHole: true),
    'strip': (e) => drawShape(e, .triangleStrip),
    'fan': (e) => drawShape(e, .triangleFan),
    'dashes': (e) => e
      ..setLineDash([5, 3])
      ..rect(2, 3, 30, 14)
      ..noLineDash(),
    'gradient': (e) => e
      ..fillGradient = const LinearGradient(
        colors: [Color(0xFF000000), Color(0xFFFFCC00)],
      )
      ..rect(2, 3, 30, 14)
      ..fillGradient = null,
    'shadow': (e) => e
      ..shadow(4, 3, 0, const Color(0xFF00AA88))
      ..rect(2, 3, 30, 14)
      ..noShadow(),
    'blur': (e) => e
      ..blur(3)
      ..rect(2, 3, 30, 14)
      ..noBlur(),
    'blurred group': (e) => e
      ..beginBlur(3)
      ..rect(2, 3, 30, 14)
      ..circle(20, 20, 12)
      ..endBlur(),
    'batch': (e) => e
      ..beginBatch()
      ..rect(2, 3, 30, 14)
      ..circle(20, 20, 12)
      ..endBatch(),
    'text': (e) => e
      ..textSize(20)
      ..textDynamic('Fl', 3, 20),
    'outlined text': (e) => e
      ..textSize(20)
      ..textStatic('Fl', 3, 20),
    'image': (e) => e.image(picture, 2, 3, 24, 24),
    'image of another form': (e) => e.image(picture, 2, 3, 34, 16),
    'clip': (e) => e
      ..clip(() => e.circle(14, 12, 20))
      ..rect(0, 0, 30, 14),
    'container': (e) => e
      ..beginContainer(2, 3, 24, 20)
      ..rect(-4, 5, 20, 9)
      ..endContainer(),
  };
  final scales = [(-1.0, 1.0), (1.0, -1.0), (1.5, 0.75), (-0.8, 1.4)];

  for (final MapEntry(key: name, value: drawIt) in waysToDraw.entries) {
    test('$name: mirrored and stretched as on a canvas', () async {
      void scene(Flut5Engine e) {
        e.noStroke();
        // Enough for a mesh to pay off.
        for (var i = 0; i < 400; i++) {
          e
            ..fill(Color.fromARGB(255, 90 + i % 160, 120, 200))
            ..circle(4 + i % 20 * 10, 4 + i ~/ 20 * 2, 5);
        }
        for (var i = 0; i < scales.length; i++) {
          final (x, y) = scales[i];
          e
            ..push()
            ..translate(50 + i % 2 * 90, 90 + i ~/ 2 * 60)
            ..rotate(0.2 * i)
            ..scale(x, y)
            ..noStroke()
            ..fill(Color.fromARGB(255, 20 * i, 40, 40))
            ..triangle(-20, 0, -4, 0, -12, 14)
            ..fill(const Color(0xFFDD6633))
            ..stroke(const Color(0xFF113355))
            ..strokeWeight(2);
          drawIt(e);
          e.pop();
        }
        // What follows is back where it was.
        e.circle(190, 190, 9);
      }

      final (withMeshes, _) = await _draw(scene, meshes: true);
      final (onCanvas, _) = await _draw(scene, meshes: false);
      expect(_countOff(withMeshes, onCanvas), lessThanOrEqualTo(20));
    }, skip: skipOnImpeller);
  }

  test('Marks under scale(-1, 1) and scale(x, y) leave the canvas alone', () async {
    void scene(Flut5Engine e) {
      e.noStroke();
      for (var i = 0; i < 400; i++) {
        e
          ..push()
          ..translate(10 + i % 20 * 9, 10 + i ~/ 20 * 9)
          ..rotate(i * 0.1)
          ..scale(i.isEven ? -1 : 1, i % 3 == 0 ? 1.3 : 1)
          ..fill(Color.fromARGB(255, i % 250, 120, 200))
          ..circle(0, 0, 8)
          ..pop();
      }
    }

    // The first frame has all of them on the canvas, so meshes rest until it is
    // time to count again.
    expect((await _draw(scene, meshes: true, frames: 40)).$2, 0);
    expect((await _draw(scene, meshes: false)).$2, greaterThan(400));
  });
}
