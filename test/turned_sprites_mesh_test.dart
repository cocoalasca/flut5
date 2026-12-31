// Runs of turned sprites in a browser: a canvas takes a call for each, so a mesh
// takes them all, however many there are.
//
// `flutter test --platform chrome` has no shaders, so this only runs on the VM.
@TestOn('vm')
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_shape_mesh.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const int _width = 320;
const int _height = 240;

/// How large the sprites are drawn, and how large the image is. A turned image
/// drawn at its own size needs no call of its own.
const double _size = 11;
const int _imageSide = 16;

ui.Image _makeImage() {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..drawColor(Colors.teal, BlendMode.src);
  canvas.drawRect(
    const Rect.fromLTWH(1, 1, 7, 4),
    Paint()..color = Colors.orange,
  );
  final picture = recorder.endRecording();
  final image = picture.toImageSync(_imageSide, _imageSide);
  picture.dispose();
  return image;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Flut5Image image;
  setUpAll(() async {
    Flut5Shaders.debugLoadsShapes = true;
    await Flut5Shaders.load();
    image = Flut5Image.fromUiImage(_makeImage(), source: 'turned sprites');
  });
  setUp(() => Flut5RenderQueue.debugWebBatching = true);
  tearDown(() {
    Flut5RenderQueue.debugWebBatching = null;
    Flut5ShapeMesh.debugIsUsed = null;
  });

  Flut5RenderQueue queued(
    int count, {
    bool Function(int i)? isTurned,
    double size = _size,
  }) {
    final e = Flut5Engine();
    final queue = e.renderQueue
      ..pixelRatio = 2
      ..liesOnScreenPixels = true
      ..trailKeepsScreenPixels = true;
    e.background(const Color(0xFFFFFFFF));
    for (var i = 0; i < count; i++) {
      e
        ..push()
        ..translate(8 + i * 13 % 304, 8 + i * 7 % 224);
      if (isTurned == null || isTurned(i)) e.rotate(.2 + i % 40 * .15);
      e
        ..image(image, -size / 2, -size / 2, size, size)
        ..pop();
    }
    return queue..flushPending();
  }

  List<Symbol> callsOf(Flut5RenderQueue queue) {
    Flut5ShapeMesh.debugIsUsed = true;
    final canvas = _RecordingCanvas();
    queue.execute(canvas);
    return canvas.draws;
  }

  Future<Uint8List> pixelsOf(int count, {required bool inMesh}) async {
    Flut5ShapeMesh.debugIsUsed = inMesh;
    final recorder = ui.PictureRecorder();
    queued(count).execute(Canvas(recorder)..scale(2));
    final picture = recorder.endRecording();
    final frame = await picture.toImage(2 * _width, 2 * _height);
    picture.dispose();
    final bytes = (await frame.toByteData())!.buffer.asUint8List();
    frame.dispose();
    return bytes;
  }

  test('a long run takes one call', () {
    expect(callsOf(queued(1000)), [#drawVertices]);
  });

  test('a long run with a few turned ones stays on the canvas', () {
    final draws = callsOf(queued(1000, isTurned: (i) => i % 500 == 3));
    expect(draws, isNot(contains(#drawVertices)));
  });

  test('a long run at the size of its image is one call on the canvas', () {
    final draws = callsOf(queued(1000, size: _imageSide.toDouble()));
    expect(draws, [#drawRawAtlas]);
  });

  test('a run too long for one call is split between sprites', () {
    // 18 corners each, and a call can't take more than 65535.
    const count = 15000;
    final mesh = Flut5ShapeMesh()..place(1, 0, 0, 1, 0, 0, scale: 2);
    final item = queued(count).items.whereType<ImageAtlasRenderItem>().single;
    expect(item.addToMesh(mesh), count);
    expect(mesh.partCount, 5);
    for (var part = 0; part < mesh.partCount; part++) {
      expect(mesh.vertexCountOf(part), inInclusiveRange(1, 65535));
      expect(mesh.partAt(part).images.count, 1);
    }
  });

  for (final count in [600, 15000]) {
    test('$count of them look the same in a mesh', () async {
      final alone = await pixelsOf(count, inMesh: false);
      final inMesh = await pixelsOf(count, inMesh: true);
      var sum = 0, farOff = 0;
      for (var i = 0; i < alone.length; i++) {
        final by = (alone[i] - inMesh[i]).abs();
        sum += by;
        if (by > 110) farOff++;
      }
      // The renderer of the tests smooths edges in a coarse way, and with so many
      // sprites most pixels are at one.
      printOnFailure('mean ${sum / alone.length}, far off $farOff');
      expect(sum / alone.length, lessThan(3));
      expect(farOff, lessThan(alone.length * .001));
    });
  }
}

/// Notes what is drawn on it, except for the background.
class _RecordingCanvas() implements Canvas {
  final List<Symbol> draws = [];

  @override
  Float64List getTransform() => Matrix4.identity().storage;

  @override
  int getSaveCount() => 1;

  @override
  void noSuchMethod(Invocation invocation) {
    final name = invocation.memberName;
    if (name != #drawColor && '$name'.contains('draw')) draws.add(name);
  }
}
