/// A container's clip that nothing reaches is left out. The picture has to be
/// the same with and without it.
@TestOn('vm')
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_shape_mesh.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const double _width = 60, _height = 30;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    Flut5Shaders.debugLoadsShapes = true;
    await Flut5Shaders.load();
  });
  // As in a browser.
  setUp(() => Flut5RenderQueue.debugWebBatching = true);
  tearDown(() {
    Flut5RenderQueue.debugWebBatching = null;
    Flut5ShapeMesh.debugIsUsed = null;
  });

  /// How many of the 12 containers with that [content] keep their clip, frame
  /// by frame.
  Future<List<int>> clipsWith(
    void Function(Flut5Engine e, int frame) content, {
    int frames = 1,
    double scale = 1,
  }) async {
    final sketch = _Cards(content, scale: scale);
    final plain = _Cards(content, scale: scale);
    final counts = <int>[];
    for (var frame = 0; frame < frames; frame++) {
      Flut5ShapeMesh.debugIsUsed = true;
      final picture = await sketch.frame(frame);
      counts.add(sketch.clips);
      Flut5ShapeMesh.debugIsUsed = false;
      final clipped = await plain.frame(frame);
      expect(plain.clips, 12);
      // Without a GPU, Skia smooths edges a little differently in a round clip.
      expect(_worst(picture, clipped), lessThanOrEqualTo(6));
    }
    return counts;
  }

  test('goes if all of the content stays clear of its edge', () async {
    expect(
      await clipsWith((e, _) {
        e
          ..noStroke()
          ..fill(const Color(0xFF2563EB))
          ..circle(12, 12, 10)
          ..rect(4, 22, 50, 5)
          ..stroke(const Color(0xFFDC2626))
          ..strokeWeight(2)
          ..line(24, 8, 50, 14)
          ..push()
          ..translate(40, 16)
          ..rotate(0.5)
          ..rect(-4, -3, 8, 6)
          ..pop();
      }),
      [0],
    );
  });

  test('goes from an empty container', () async {
    expect(await clipsWith((_, _) {}), [0]);
  });

  test('stays if something reaches its edge', () async {
    final reaching = <void Function(Flut5Engine e)>[
      (e) => e.circle(_width, 12, 10),
      (e) => e.rect(-3, 10, 10, 10),
      // Half a pixel short of the edge.
      (e) => e.rect(10, 10, _width - 10.5, 5),
      // Only its outline does.
      (e) => e
        ..stroke(const Color(0xFFDC2626))
        ..strokeWeight(8)
        ..rect(3, 3, 20, 10),
      // Inside of the rect, but not of the round corner.
      (e) => e.rect(1.5, 1.5, 6, 6),
      (e) => e
        ..push()
        ..translate(50, 15)
        ..rotate(0.8)
        ..rect(-15, -2, 30, 4)
        ..pop(),
    ];
    for (final draw in reaching) {
      expect(
        await clipsWith((e, _) {
          e
            ..noStroke()
            ..fill(const Color(0xFF2563EB));
          draw(e);
        }),
        [12],
      );
    }
  });

  test('stays in a container that is scaled', () async {
    expect(await clipsWith((e, _) => e.circle(20, 12, 10), scale: 0.5), [12]);
  });

  test('is left alone for a while once something reached it', () async {
    final counts = await clipsWith(
      (e, frame) => e
        ..noStroke()
        ..circle(frame == 1 ? _width : 20, 14, 10),
      frames: 90,
    );
    expect(counts[0], 0);
    expect(counts[1], 12);
    expect(counts[2], 12);
    expect(counts[60], 12);
    expect(counts.last, 0);
  });
}

int _worst(Uint8List a, Uint8List b) {
  var worst = 0;
  for (var i = 0; i < a.length; i++) {
    final apart = (a[i] - b[i]).abs();
    if (apart > worst) worst = apart;
  }
  return worst;
}

class _Cards(
  final void Function(Flut5Engine e, int frame) content, {
  final double scale = 1,
}) {
  final Flut5Engine _engine = Flut5Engine();
  int clips = 0;

  Future<Uint8List> frame(int frame) async {
    final queue = _engine.renderQueue
      ..pixelRatio = 2
      ..liesOnScreenPixels = true;
    _engine
      ..background(const Color(0xFFFFFFFF))
      ..containerOverflow(Flut5ContainerOverflow.hidden)
      ..push()
      ..scale(scale);
    for (var i = 0; i < 12; i++) {
      _engine
        ..fill(const Color(0xFFE2E8F0))
        ..stroke(const Color(0xFF475569))
        ..strokeWeight(1)
        ..beginContainer(
          5 + i % 3 * 65,
          5 + i ~/ 3 * 35,
          _width,
          _height,
          const {'borderRadius': 8},
        );
      content(_engine, frame);
      _engine.endContainer();
    }
    _engine.pop();
    queue.flushPending();
    clips = queue.items.whereType<ClipRenderItem>().length;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(2);
    // One by one, so that nothing but the clips can make a difference.
    for (final item in queue.items) {
      item.execute(canvas);
    }
    queue.clear();
    final picture = recorder.endRecording();
    final image = await picture.toImage(410, 300);
    picture.dispose();
    final bytes = (await image.toByteData())!.buffer.asUint8List();
    image.dispose();
    return bytes;
  }
}
