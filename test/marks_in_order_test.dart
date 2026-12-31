// Points, lines, circles and rects that change their colour all the time go to
// a mesh in the order they are drawn, as one item.
//
// `flutter test --platform chrome` has no shaders, so this only runs on the VM.
// In a browser the scenes `point_cloud_20000` and `hue_wheel_12000` of `bench/`
// draw this way.
@TestOn('vm')
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_shape_mesh.dart';
import 'package:flut5/core/render/items/flut5_marks_render_item.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'skip_on_impeller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    Flut5Shaders.debugLoadsShapes = true;
    await Flut5Shaders.load();
  });
  setUp(() {
    // As in a browser.
    Flut5RenderQueue.debugWebBatching = true;
    Flut5ShapeMesh.debugIsUsed = true;
  });
  tearDown(() {
    Flut5RenderQueue.debugWebBatching = null;
    Flut5ShapeMesh.debugIsUsed = null;
  });

  Color colorOf(int i) =>
      HSVColor.fromAHSV(i % 3 == 0 ? 1 : 0.5, i * 37 % 360, 0.7, 0.9).toColor();
  double xOf(int i) => 20 + math.sin(i * 1.7) * 14 + i % 9 * 11;
  double yOf(int i) => 20 + math.cos(i * 2.3) * 14 + i % 7 * 14;

  final scenes = <String, void Function(Flut5Engine e, int i)>{
    'points': (e, i) => e
      ..stroke(colorOf(i % 200))
      ..strokeWeight(3 + i % 4)
      ..point(xOf(i), yOf(i)),
    'lines': (e, i) => e
      ..stroke(colorOf(i % 200))
      ..strokeWeight(1 + i % 4)
      ..line(xOf(i), yOf(i), xOf(i + 3), yOf(i + 1)),
    'circles': (e, i) => e
      ..noStroke()
      ..fill(colorOf(i % 200))
      ..circle(xOf(i), yOf(i), 8 + i % 5),
    'rects': (e, i) => e
      ..noStroke()
      ..fill(colorOf(i % 200))
      ..rect(xOf(i), yOf(i), 9 + i % 5, 7),
    'outlined circles': (e, i) => e
      ..fill(colorOf(i % 90))
      ..stroke(colorOf(i % 200 + 7))
      ..strokeWeight(0.3 + i % 6)
      ..circle(xOf(i), yOf(i), 8 + i % 25),
    'outlined rects': (e, i) {
      i % 2 == 0 ? e.noFill() : e.fill(colorOf(i % 90));
      e
        ..stroke(colorOf(i % 200 + 7))
        ..strokeWeight(0.3 + i % 4)
        ..rect(xOf(i), yOf(i), 9.3 + i % 5, 7.1);
    },
    'ellipses': (e, i) {
      i % 3 == 0 ? e.noStroke() : e.stroke(colorOf(i % 200 + 7));
      i % 3 == 1 ? e.noFill() : e.fill(colorOf(i % 90));
      e
        ..strokeWeight(1 + i % 3)
        ..ellipse(xOf(i), yOf(i), 12.3 + i % 5, 7.1 + i % 9);
    },
    'cards': (e, i) {
      i % 3 == 0 ? e.noStroke() : e.stroke(colorOf(i % 200 + 7));
      i % 3 == 1 ? e.noFill() : e.fill(colorOf(i % 90));
      e
        ..strokeWeight(0.3 + i % 9 / 2)
        ..rect(xOf(i), yOf(i), 12.3 + i % 25, 7.1 + i % 9, 0.4 + i % 11 / 2);
    },
    'turned rects': (e, i) {
      i % 3 == 0 ? e.noStroke() : e.stroke(colorOf(i % 200 + 7));
      i % 3 == 1 ? e.noFill() : e.fill(colorOf(i % 90));
      e
        ..strokeWeight(0.3 + i % 5 / 2)
        ..push()
        ..translate(xOf(i), yOf(i))
        ..rotate(i * 0.37)
        ..scale(0.5 + i % 4 / 3)
        ..rect(-6, -4, 12.3, 7.1 + i % 9)
        ..pop();
    },
    'turned ellipses and cards': (e, i) {
      i % 3 == 0 ? e.noStroke() : e.stroke(colorOf(i % 200 + 7));
      i % 3 == 1 ? e.noFill() : e.fill(colorOf(i % 90));
      e
        ..strokeWeight(1 + i % 3 / 2)
        ..push()
        ..translate(xOf(i), yOf(i))
        ..rotate(i * 0.37)
        ..scale(1 + i % 4 / 3);
      i.isEven
          ? e.ellipse(0, 0, 12.3 + i % 5, 7.1 + i % 9)
          : e.rect(-6, -4, 12.3, 7.1 + i % 9, 2 + i % 3);
      e.pop();
    },
    // These share a path where they touch.
    'a few turned ellipses and cards of one colour': (e, i) {
      e
        ..noStroke()
        ..fill(HSVColor.fromAHSV(1, i * 37 % 360, 0.7, 0.9).toColor())
        ..push()
        ..translate(xOf(i), yOf(i))
        ..rotate(i * 0.3);
      i.isEven ? e.ellipse(0, 0, 12.3, 7.3) : e.rect(0, 0, 9.3, 7.3, 2);
      if (i % 30 < 2) e.ellipse(5, 2, 12.3, 7.3);
      e.pop();
    },
    'mirrored and turned': (e, i) {
      e
        ..push()
        ..translate(xOf(i), yOf(i))
        ..scale(i.isEven ? -1.2 : 1.2, i % 3 == 0 ? -1.2 : 1.2)
        ..rotate(i * 0.3)
        ..translate(2, 1)
        ..noStroke()
        ..fill(colorOf(i % 200))
        ..rect(1, 1, 5, 6)
        ..triangle(0, 0, 7, 2, 3, 8)
        ..stroke(colorOf(i % 200 + 9))
        ..strokeWeight(1.5)
        ..circle(3, 0, 6)
        ..line(0, 0, 8, 3)
        ..point(-4, 2);
      if (i % 20 == 0) e.arc(0, 0, 12, 12, 0, 2);
      e
        ..pop()
        ..point(xOf(i), yOf(i));
    },
    'stretched and turned': (e, i) {
      e
        ..push()
        ..translate(xOf(i), yOf(i))
        ..rotate(i * 0.3)
        ..scale(1 + i % 3 / 4, 1 - i % 4 / 6)
        ..noStroke()
        ..fill(colorOf(i % 200))
        ..rect(1, 1, 7, 8)
        ..fill(colorOf(i % 200 + 3))
        ..circle(3, 0, 9)
        ..fill(colorOf(i % 200 + 6))
        ..triangle(0, 0, 7, 2, 3, 8);
      if (i % 300 == 0) {
        e
          ..rotate(0.4)
          ..rect(0, 0, 6, 6)
          ..stroke(colorOf(i % 200 + 9))
          ..line(0, 0, 8, 3);
      }
      e.pop();
    },
    // These share a path where they touch.
    'a few mirrored and turned ones of one colour': (e, i) {
      e
        ..noStroke()
        ..fill(HSVColor.fromAHSV(1, i * 37 % 360, 0.7, 0.9).toColor())
        ..push()
        ..translate(xOf(i), yOf(i))
        ..rotate(i * 0.3)
        ..scale(-1, i % 5 == 0 ? 1.4 : 1)
        ..rect(0, 0, 7.3, 7.3);
      if (i % 45 == 0) {
        e
          ..rect(7.3, 0, 7.3, 7.3)
          ..triangle(0, 0, 7.3, 0, 3, -6)
          ..circle(3, 7.3, 6);
      }
      e.pop();
    },
    'mirrored as a whole': (e, i) {
      if (i == 0) {
        e
          ..translate(0, 140)
          ..scale(1, -1);
      }
      e
        ..fill(colorOf(i % 90))
        ..stroke(colorOf(i % 200 + 7))
        ..strokeWeight(1.5)
        ..circle(xOf(i), yOf(i), 8 + i % 5)
        ..line(xOf(i), yOf(i), xOf(i + 3), yOf(i + 1));
    },
    'triangles': (e, i) {
      i % 3 == 0 ? e.noStroke() : e.stroke(colorOf(i % 200 + 7));
      i % 3 == 1 ? e.noFill() : e.fill(colorOf(i % 90));
      final x = xOf(i), y = yOf(i), size = 3 + i % 17;
      e
        ..strokeWeight(0.3 + i % 5 / 2)
        ..triangle(x, y - size, x + size * (i % 7 - 2) / 3, y + size, x - 8, y);
    },
    'a few triangles of one colour': (e, i) {
      final x = xOf(i), y = yOf(i);
      e
        ..noStroke()
        ..fill(HSVColor.fromAHSV(1, i * 37 % 360, 0.7, 0.9).toColor())
        ..triangle(x, y, x + 9, y, x, y + 9);
      if (i % 90 == 0) e.triangle(x + 9, y, x + 9, y + 9, x, y + 9);
    },
    // These share a path where they touch.
    'a few cards and turned rects of one colour': (e, i) {
      e
        ..noStroke()
        ..fill(HSVColor.fromAHSV(1, i * 37 % 360, 0.7, 0.9).toColor());
      if (i.isEven) {
        e.rect(xOf(i), yOf(i), 9.3, 7.3, 2);
        if (i % 90 == 0) e.rect(xOf(i) + 7.3, yOf(i), 9.3, 7.3, 2);
      } else {
        e
          ..push()
          ..translate(xOf(i), yOf(i))
          ..rotate(i * 0.3)
          ..rect(0, 0, 9.3, 7.3);
        if (i % 45 == 0) e.rect(9.3, 0, 7.3, 7.3);
        e.pop();
      }
    },
    'ends of lines': (e, i) => e
      ..stroke(colorOf(i % 200))
      ..strokeWeight(0.2 + i % 7)
      ..strokeCap(StrokeCap.values[i % 3])
      ..line(xOf(i), yOf(i), xOf(i + 3), yOf(i + 1)),
    'small and large': (e, i) => e
      ..noStroke()
      ..fill(colorOf(i % 200))
      ..circle(xOf(i), yOf(i), i % 50 == 0 ? 180 : 0.2 + i % 11)
      ..fill(colorOf(i % 200 + 1))
      ..rect(yOf(i), xOf(i), 0.4 + i % 13 / 2, i % 50 == 0 ? 90 : 3),
    // These share a path where they touch.
    'a few of one colour': (e, i) {
      e
        ..noStroke()
        ..fill(HSVColor.fromAHSV(1, i * 37 % 360, 0.7, 0.9).toColor())
        ..rect(xOf(i), yOf(i), 7.3, 7.3);
      if (i % 90 == 0) e.rect(xOf(i) + 7.3, yOf(i), 7.3, 7.3);
      if (i % 130 == 0) e.circle(xOf(i) + 5, yOf(i), 8);
    },
    'moved, turned and scaled': (e, i) {
      e
        ..push()
        ..translate(xOf(i), yOf(i))
        ..scale(1 + i % 3 / 4)
        ..noStroke()
        ..fill(colorOf(i % 200))
        ..rect(1, 1, 5, 6)
        ..rotate(i * 0.3)
        ..circle(3, 0, 6)
        ..stroke(colorOf(i % 200 + 9))
        ..strokeWeight(1.5)
        ..line(0, 0, 8, 3)
        ..point(-4, 2);
      if (i % 4 == 0) e.rect(0, 0, 5, 4);
      e.pop();
    },
    'between other things': (e, i) {
      e
        ..noStroke()
        ..fill(colorOf(i % 200))
        ..circle(xOf(i), yOf(i), 9);
      if (i % 3 == 0) e.triangle(xOf(i), yOf(i), xOf(i) + 9, yOf(i), 60, 60);
      if (i % 7 == 0) e.rect(xOf(i), yOf(i), 12, 9, 3);
      if (i % 31 == 0) e.text('$i', xOf(i), yOf(i));
      if (i % 11 == 0) {
        e
          ..stroke(colorOf(i % 200 + 5))
          ..strokeWeight(3)
          ..point(xOf(i) + 4, yOf(i))
          ..line(xOf(i), yOf(i), xOf(i + 1), yOf(i + 1))
          ..arc(xOf(i), yOf(i), 14, 14, 0, 2);
      }
      if (i % 13 == 0) {
        e
          ..noFill()
          ..rect(xOf(i), yOf(i), 14, 8);
      }
    },
    'other blend modes': (e, i) => e
      ..blendMode(
        const [BlendMode.srcOver, BlendMode.plus, BlendMode.screen][i ~/
            150 %
            3],
      )
      ..noStroke()
      ..fill(colorOf(i ~/ 2 % 200))
      ..circle(xOf(i), yOf(i), 9)
      ..blendMode(BlendMode.srcOver),
    'multiplied': (e, i) {
      e
        ..blendMode(BlendMode.multiply)
        ..fill(colorOf(i % 200));
      i.isEven ? e.noStroke() : e.stroke(colorOf((i + 1) % 200));
      i % 3 == 0 ? e.rect(xOf(i), yOf(i), 14, 9) : e.circle(xOf(i), yOf(i), 12);
      e.blendMode(BlendMode.srcOver);
    },
    'all of them': (e, i) {
      e.fill(colorOf(i % 200));
      switch (i ~/ 5 % 4) {
        case 0:
          e
            ..stroke(colorOf(i % 200))
            ..strokeWeight(4)
            ..point(xOf(i), yOf(i));
        case 1:
          e
            ..stroke(colorOf(i % 200))
            ..strokeWeight(2)
            ..line(xOf(i), yOf(i), xOf(i + 3), yOf(i + 1));
        case 2:
          e
            ..noStroke()
            ..circle(xOf(i), yOf(i), 11);
        default:
          e
            ..noStroke()
            ..rect(xOf(i), yOf(i), 9, 7);
      }
    },
  };

  /// Whether the canvas mirrors or stretches the shapes where none is a mark.
  bool isLaidOnCanvas(String scene) =>
      scene.contains('mirrored') || scene.contains('stretched');

  for (final scene in scenes.entries) {
    test('${scene.key}: nothing changes when they stay in order', () async {
      final sketch = _Sketch((e) {
        for (var i = 0; i < 900; i++) {
          scene.value(e, i);
        }
      });
      final first = await sketch.frame();
      expect(sketch.marksInLastFrame, 0);
      // Where the canvas mirrors all of it, meshes rest, and it takes a while
      // until they are counted again.
      for (var frame = 0; frame < 40 && sketch.marksInLastFrame == 0; frame++) {
        await sketch.frame();
      }
      for (var frame = 0; frame < 3; frame++) {
        final next = await sketch.frame();
        expect(sketch.marksInLastFrame, greaterThan(0));
        // The canvas mirrors the first one, and a mesh the others.
        final mirrors = isLaidOnCanvas(scene.key);
        expect(
          _worst(first, next, strays: mirrors ? 400 : 4),
          lessThanOrEqualTo(mirrors ? 32 : 1),
        );
      }
      // Drawn one by one after all, it is what the canvas draws elsewhere.
      final apart = await sketch.frame(byMesh: false);
      expect(sketch.marksInLastFrame, greaterThan(0));
      Flut5ShapeMesh.debugIsUsed = false;
      final plain = await _Sketch(sketch.draw).frame();
      // The corners of a turned rect come from its middle. That rounds them
      // another way, which moves an edge pixel here and there.
      final turns = scene.key.contains('turned') || isLaidOnCanvas(scene.key);
      expect(
        _worst(apart, plain, strays: turns ? 400 : 0),
        lessThanOrEqualTo(isLaidOnCanvas(scene.key) ? 32 : (turns ? 16 : 1)),
      );
    }, skip: skipOnImpeller);
  }

  test(
    'nothing multiplied is a mark where the canvas is not covered',
    () async {
      final sketch = _Sketch((e) {
        for (var i = 0; i < 900; i++) {
          scenes['multiplied']!(e, i);
        }
      }, background: const Color(0x40FFFFFF));
      final first = await sketch.frame();
      for (var frame = 0; frame < 3; frame++) {
        expect(_worst(first, await sketch.frame()), 0);
        expect(sketch.marksInLastFrame, 0);
      }
    },
  );

  test('a shadow, a blur or another blend mode keeps its place', () async {
    final sketch = _Sketch((e) {
      e.strokeWeight(6);
      for (var i = 0; i < 200; i++) {
        i % 20 == 7 ? e.shadow(2, 2, 0, const Color(0xFF000000)) : e.noShadow();
        i % 20 == 13 ? e.blur(2) : e.noBlur();
        e.blendMode(i % 20 == 17 ? BlendMode.multiply : BlendMode.srcOver);
        e
          ..stroke(colorOf(i % 200))
          ..point(xOf(i), yOf(i));
      }
    });
    final first = await sketch.frame();
    for (var frame = 0; frame < 3; frame++) {
      expect(_worst(first, await sketch.frame()), lessThanOrEqualTo(6));
    }
  });
}

/// How far the pixels of [a] and [b] are apart, leaving out so many [strays].
///
/// A turned rect in a mesh has a triangle without an area. Skia paints a pixel
/// of one now and then where there is no GPU.
int _worst(Uint8List a, Uint8List b, {int strays = 0}) {
  final apart = [for (var i = 0; i < a.length; i++) (a[i] - b[i]).abs()]
    ..sort();
  return apart[apart.length - 1 - strays];
}

class _Sketch(
  final void Function(Flut5Engine e) draw, {
  final Color background = const Color(0xFFFFFFFF),
}) {
  final Flut5Engine _engine = Flut5Engine();
  int marksInLastFrame = 0;

  Future<Uint8List> frame({bool byMesh = true}) async {
    final queue = _engine.renderQueue
      ..pixelRatio = 2
      ..liesOnScreenPixels = true
      ..trailKeepsScreenPixels = true;
    _engine.background(background);
    draw(_engine);
    queue.flushPending();
    marksInLastFrame = queue.items.whereType<MarksRenderItem>().fold(
      0,
      (sum, item) => sum + item.count,
    );
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(2);
    if (byMesh) {
      queue.execute(canvas);
    } else {
      for (final item in queue.items) {
        item.execute(canvas);
      }
    }
    queue.clear();
    final picture = recorder.endRecording();
    final image = await picture.toImage(260, 260);
    picture.dispose();
    final bytes = (await image.toByteData())!.buffer.asUint8List();
    image.dispose();
    return bytes;
  }
}
