// Browsers draw what is in a pixelate scope, and in a wide blur, into a layer
// with larger pixels than the canvas's. Elsewhere the blocks become an image,
// and a blur has the canvas's own pixels. Both have to look the same.
//
// The tests stand in for a browser, where they would have no shaders.
@TestOn('vm')
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_coarse_blur_pass.dart';
import 'package:flut5/core/render/flut5_scope_passes.dart';
import 'package:flut5/core/render/flut5_shape_mesh.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Only browsers draw filters into scaled layers, and they draw with Skia.
final Object? _needsSkia = ui.ImageFilter.isShaderFilterSupported
    ? 'Browsers draw with Skia'
    : null;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    Flut5Shaders.debugLoadsShapes = true;
    return Flut5Shaders.load();
  });
  tearDownAll(() => Flut5Shaders.debugLoadsShapes = null);
  setUp(() => Flut5ShapeMesh.debugIsUsed = true);
  tearDown(() {
    Flut5ShapeMesh.debugIsUsed = null;
    Flut5ScopePasses.debugUsesLayers = null;
  });

  void shapes(Flut5Engine e) {
    e
      ..noStroke()
      ..fill(const Color(0xFFE04060))
      ..circle(50, 60, 50)
      ..fill(const Color(0x9920C0F0))
      ..rect(70, 40, 60, 45, 8)
      ..stroke(const Color(0xFFFFFFFF))
      ..strokeWeight(3)
      ..fill(const Color(0xFF30A050))
      ..triangle(30, 150, 90, 170, 60, 110)
      ..line(100, 120, 180, 175)
      ..noStroke();
    for (var i = 0; i < 12; i++) {
      e
        ..fill(Color.fromARGB(255, 20 * i, 200, 120))
        ..circle(20 + 14.0 * i, 20 + 5.0 * (i % 3), 2 + 1.5 * (i % 5));
    }
  }

  void words(Flut5Engine e) => e
    ..fill(const Color(0xFFFFE08A))
    ..textSize(20)
    ..text('Words', 110, 90);

  const palette = [
    Color(0xFF101820),
    Color(0xFFE04060),
    Color(0xFF30A050),
    Color(0xFFFFE08A),
  ];

  group('Blocks in a layer are those of an image:', () {
    final scenes = <String, void Function(Flut5Engine e)>{
      'shapes': (e) => e
        ..beginPixelate(6)
        ..also(shapes)
        ..endPixelate(),
      'text that adds its light': (e) => e
        ..blendMode(BlendMode.plus)
        ..beginPixelate(6)
        ..also(words)
        ..endPixelate(),
      'text left of the origin': (e) => e
        ..translate(170, 120)
        ..blendMode(BlendMode.plus)
        ..beginPixelate(5)
        ..translate(-250, -170)
        ..also(words)
        ..endPixelate(),
      'a palette': (e) => e
        ..beginPixelate(7, palette)
        ..also(shapes)
        ..also(words)
        ..endPixelate(),
      'blocks in blocks': (e) => e
        ..beginPixelate(4)
        ..beginPixelate(12)
        ..also(shapes)
        ..endPixelate()
        ..fill(const Color(0xFFFFFFFF))
        ..circle(120, 130, 40)
        ..endPixelate(),
      'a moved and turned canvas': (e) => e
        ..translate(30.4, -12.7)
        ..rotate(20)
        ..beginPixelate(6)
        ..also(shapes)
        ..endPixelate(),
      'a clip': (e) => e
        ..beginPixelate(6)
        ..clipRect(30, 30, 90, 110)
        ..also(shapes)
        ..endPixelate(),
      'blocks that are blurred': (e) => e
        ..beginBlur(9)
        ..beginPixelate(8)
        ..also(shapes)
        ..endPixelate()
        ..endBlur(),
      'a blur in blocks': (e) => e
        ..beginPixelate(8)
        ..beginBlur(9)
        ..also(shapes)
        ..endBlur()
        ..endPixelate(),
    };
    for (final MapEntry(key: name, value: scene) in scenes.entries) {
      for (final pixelRatio in [1.0, 2.0]) {
        test('$name, at a pixel ratio of $pixelRatio', () async {
          final image = await _draw(scene, pixelRatio, layers: false);
          final layer = await _draw(scene, pixelRatio, layers: true);
          expect(_brightness(image), greaterThan(0));
          expect(_worst(image, layer), lessThanOrEqualTo(2));
        });
      }
    }

    test('blocks of one device pixel, or between pixels', () async {
      for (final (size, ratio) in [(1.0, 1.0), (3.0, 1.5), (5.5, 1.0)]) {
        void scene(Flut5Engine e) => e
          ..beginPixelate(size)
          ..also(shapes)
          ..endPixelate();
        final image = await _draw(scene, ratio, layers: false);
        final layer = await _draw(scene, ratio, layers: true);
        // Where a block ends half way through a pixel, either may have it.
        expect(_shareApart(image, layer), lessThan(0.03), reason: '$size');
      }
    });
  }, skip: _needsSkia);

  group('Wide blurs', () {
    // The tests' renderer blurs with boxes of whole pixels. On fewer pixels
    // they fit less well. A browser's GPU doesn't: 6 levels at most there.
    const limit = 18;

    void blurred(Flut5Engine e, double amount, [bool hasText = false]) {
      e
        ..beginBlur(amount)
        ..also(shapes);
      if (hasText) words(e);
      e.endBlur();
    }

    for (final amount in [6.0, 12.0, 30.0, 70.0]) {
      for (final hasText in [false, true]) {
        test('of $amount look the same, text: $hasText', () async {
          void scene(Flut5Engine e) => blurred(e, amount, hasText);
          final fine = await _draw(scene, 2, layers: false);
          final coarse = await _draw(scene, 2, layers: true);
          expect(_worst(fine, coarse), lessThanOrEqualTo(limit));
        });
      }
    }

    test('give a cluster of tiny dots as much light', () async {
      void dots(Flut5Engine e) {
        e
          ..beginBlur(40)
          ..noStroke()
          ..fill(const Color(0xFFFFFFFF));
        for (var i = 0; i < 400; i++) {
          e.circle(50 + 5.0 * (i % 20), 50 + 5.0 * (i ~/ 20), 2);
        }
        e.endBlur();
      }

      final fine = await _draw(dots, 2, layers: false);
      final coarse = await _draw(dots, 2, layers: true);
      expect(_worst(fine, coarse), lessThanOrEqualTo(6));
    });

    test('are drawn on as few pixels as leave them smooth', () {
      expect(
        [
          0.5,
          3.9,
          4.0,
          7.9,
          8.0,
          16.0,
          32.0,
          500.0,
        ].map(Flut5CoarseBlurPass.coarsenessOf),
        [1, 1, 2, 2, 4, 8, 16, 16],
      );
    });

    test('take larger pixels only where a few shapes are large enough', () {
      double smallestOf(void Function(Flut5Engine e) scene) {
        final engine = Flut5Engine();
        final queue = engine.renderQueue
          ..pixelRatio = 2
          ..liesOnScreenPixels = true
          ..trailKeepsScreenPixels = true;
        late BlurBeginRenderItem marker;
        // Shapes are marks once a frame has gone into meshes.
        for (var frame = 0; frame < 3; frame++) {
          engine.beginBlur(40);
          scene(engine);
          engine.endBlur();
          marker = queue.items.whereType<BlurBeginRenderItem>().single;
          final recorder = ui.PictureRecorder();
          queue
            ..execute(Canvas(recorder)..scale(2))
            ..clear();
          recorder.endRecording().dispose();
        }
        return marker.smallestOfFew;
      }

      Flut5RenderQueue.debugWebBatching = true;
      addTearDown(() => Flut5RenderQueue.debugWebBatching = null);
      final colors = [for (var i = 0; i < 5; i++) Color(0xFF204060 + 40 * i)];
      void few(Flut5Engine e) => e
        ..noStroke()
        ..fill(colors[0])
        ..circle(50, 50, 30)
        ..fill(colors[1])
        ..rect(20, 20, 40, 12)
        ..fill(colors[2])
        ..triangle(0, 0, 60, 0, 0, 60)
        ..stroke(colors[3])
        ..line(10, 10, 60, 10);
      expect(smallestOf(few), closeTo(12, 1e-3));
      expect(
        smallestOf(
          (e) => e
            ..also(few)
            ..fill(colors[4])
            ..strokeWeight(3)
            ..circle(90, 90, 8),
        ),
        closeTo(5, 1e-3),
      );
      expect(
        smallestOf((e) {
          for (var i = 0; i < 100; i++) {
            e
              ..fill(colors[i % 5])
              ..circle(2.0 * i, 50, 30);
          }
        }),
        0,
      );
    });

    test('of a clipped or a blended scope look the same', () async {
      final scenes = <void Function(Flut5Engine e)>[
        (e) => e
          ..clipRect(40, 40, 80, 80)
          ..also((e) => blurred(e, 16)),
        (e) => e
          ..blendMode(BlendMode.multiply)
          ..also((e) => blurred(e, 16)),
        (e) => e
          ..translate(20.3, 10.6)
          ..scale(1.4)
          ..also((e) => blurred(e, 16)),
      ];
      for (final scene in scenes) {
        final fine = await _draw(scene, 2, layers: false);
        final coarse = await _draw(scene, 2, layers: true);
        expect(_worst(fine, coarse), lessThanOrEqualTo(limit));
      }
    });
  }, skip: _needsSkia);
}

extension on Flut5Engine {
  void also(void Function(Flut5Engine e) draw) => draw(this);
}

const int _size = 200;

Future<Uint8List> _draw(
  void Function(Flut5Engine e) scene,
  double pixelRatio, {
  required bool layers,
}) async {
  Flut5ScopePasses.debugUsesLayers = layers;
  final engine = Flut5Engine()
    ..environment = const SketchEnvironment().withSize(
      Size.square(_size.toDouble()),
    );
  engine.renderQueue
    ..pixelRatio = pixelRatio
    ..liesOnScreenPixels = true;
  engine.background(const Color(0xFF203040));
  scene(engine);
  final recorder = ui.PictureRecorder();
  engine.renderQueue.execute(Canvas(recorder)..scale(pixelRatio));
  final picture = recorder.endRecording();
  final side = (_size * pixelRatio).round();
  final image = await picture.toImage(side, side);
  final bytes = (await image.toByteData())!.buffer.asUint8List();
  engine.renderQueue.clear();
  picture.dispose();
  image.dispose();
  return bytes;
}

/// How much of the picture isn't background.
int _brightness(Uint8List pixels) {
  var count = 0;
  for (var i = 0; i < pixels.length; i += 4) {
    if ((pixels[i] - 0x20).abs() > 24) count++;
  }
  return count;
}

int _worst(Uint8List a, Uint8List b) {
  var worst = 0;
  for (var i = 0; i < a.length; i++) {
    worst = math.max(worst, (a[i] - b[i]).abs());
  }
  return worst;
}

/// The share of pixels that differ at all clearly.
double _shareApart(Uint8List a, Uint8List b) {
  var count = 0;
  for (var i = 0; i < a.length; i += 4) {
    if ((a[i] - b[i]).abs() > 8 || (a[i + 1] - b[i + 1]).abs() > 8) count++;
  }
  return count / (a.length / 4);
}
