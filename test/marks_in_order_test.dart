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
import 'package:flut5/core/render/items/flut5_paint_runs_render_item.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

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

  for (final scene in scenes.entries) {
    test('${scene.key}: nothing changes when they stay in order', () async {
      final sketch = _Sketch((e) {
        for (var i = 0; i < 900; i++) {
          scene.value(e, i);
        }
      });
      final first = await sketch.frame();
      expect(sketch.runsInLastFrame, 0);
      for (var frame = 0; frame < 3; frame++) {
        final next = await sketch.frame();
        expect(sketch.runsInLastFrame, greaterThan(0));
        expect(_worst(first, next), lessThanOrEqualTo(1));
      }
      // Drawn one by one after all, it is what the canvas draws elsewhere.
      final apart = await sketch.frame(byMesh: false);
      expect(sketch.runsInLastFrame, greaterThan(0));
      Flut5ShapeMesh.debugIsUsed = false;
      final plain = await _Sketch(sketch.draw).frame();
      expect(_worst(apart, plain), lessThanOrEqualTo(1));
    });
  }

  test('shapes with ever new colours go the other way for a while', () async {
    var frame = 0;
    final sketch = _Sketch((e) {
      e.noStroke();
      for (var i = 0; i < 900; i++) {
        e
          ..fill(Color(0xFF000000 | (i * 4099 + frame * 7919) & 0xFFFFFF))
          ..circle(xOf(i), yOf(i), 8 + i % 5);
      }
    });
    final runs = <int>[];
    for (; frame < 12; frame++) {
      await sketch.frame();
      runs.add(sketch.runsInLastFrame);
    }
    expect(runs.sublist(1, 3), everyElement(greaterThan(0)));
    expect(runs.sublist(6), everyElement(0));
  });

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

int _worst(Uint8List a, Uint8List b) {
  var worst = 0;
  for (var i = 0; i < a.length; i++) {
    worst = math.max(worst, (a[i] - b[i]).abs());
  }
  return worst;
}

class _Sketch(final void Function(Flut5Engine e) draw) {
  final Flut5Engine _engine = Flut5Engine();
  int runsInLastFrame = 0;

  Future<Uint8List> frame({bool byMesh = true}) async {
    final queue = _engine.renderQueue
      ..pixelRatio = 2
      ..liesOnScreenPixels = true
      ..trailKeepsScreenPixels = true;
    _engine.background(const Color(0xFFFFFFFF));
    draw(_engine);
    queue.flushPending();
    runsInLastFrame = queue.items.whereType<PaintRunsRenderItem>().length;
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
