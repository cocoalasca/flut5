// In a browser, `beginBlur()` scopes that lie side by side are blurred in one
// layer. The picture must not change, so none may join another that it meets,
// or move below something that was drawn before it.
//
// The tests stand in for a browser, where they would have no shaders.
@TestOn('vm')
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_blur_joins.dart';
import 'package:flut5/core/render/flut5_scope_passes.dart';
import 'package:flut5/core/render/flut5_shape_mesh.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Only browsers join scopes, and they draw with Skia.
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
  setUp(() {
    Flut5ShapeMesh.debugIsUsed = true;
    Flut5ScopePasses.debugUsesLayers = true;
  });
  tearDown(() {
    Flut5ShapeMesh.debugIsUsed = null;
    Flut5ScopePasses.debugUsesLayers = null;
    Flut5BlurJoins.debugIsUsed = true;
  });

  /// A blurred scope with two shapes around [x], [y].
  void glow(Flut5Engine e, double x, double y, [double radius = 3]) => e
    ..beginBlur(radius)
    ..noStroke()
    ..fill(const Color(0xFFE04060))
    ..circle(x, y, 20)
    ..fill(const Color(0xFF20C0F0))
    ..rect(x - 4, y - 4, 14, 10)
    ..endBlur();

  final scenes = <String, (int, void Function(Flut5Engine e))>{
    'far from each other': (
      1,
      (e) {
        glow(e, 40, 40);
        glow(e, 110, 40);
        glow(e, 40, 120);
        glow(e, 110, 120);
      },
    ),
    'with something beside them in between': (
      1,
      (e) {
        glow(e, 40, 40);
        e.circle(40, 40, 8);
        glow(e, 110, 40);
        e.circle(110, 40, 8);
      },
    ),
    'on a canvas that was moved': (
      1,
      (e) {
        for (final x in [40.0, 110.0]) {
          e
            ..push()
            ..translate(x, 60);
          glow(e, 0, 0);
          e
            ..circle(0, 0, 8)
            ..pop();
        }
      },
    ),
    'with a canvas that moves and turns inside of them': (
      1,
      (e) {
        for (final x in [40.0, 110.0]) {
          e
            ..beginBlur(3)
            ..fill(const Color(0xFF30A050))
            ..translate(x, 60)
            ..rotate(30)
            ..scale(1.2, 0.8)
            ..rect(-8, -8, 16, 16)
            ..clipRect(-5, -5, 30, 30)
            ..circle(0, 0, 24)
            ..endBlur();
        }
      },
    ),
    'that hold text': (
      1,
      (e) {
        for (final x in [20.0, 100.0]) {
          e
            ..beginBlur(2)
            ..fill(const Color(0xFFFFE08A))
            ..textSize(18)
            ..text('Ab', x, 60)
            ..endBlur();
        }
      },
    ),
    'that meet each other': (
      2,
      (e) {
        glow(e, 60, 60);
        glow(e, 80, 60);
      },
    ),
    'whose halos meet': (
      2,
      (e) {
        glow(e, 50, 60);
        glow(e, 84, 60);
      },
    ),
    'with something below the second': (
      2,
      (e) {
        glow(e, 40, 40);
        e
          ..fill(const Color(0xFFFFFFFF))
          ..rect(90, 30, 50, 20);
        glow(e, 110, 40);
      },
    ),
    'with a background in between': (
      2,
      (e) {
        glow(e, 40, 40);
        e.background(const Color(0x80402010));
        glow(e, 110, 40);
      },
    ),
    'that are blurred differently': (
      2,
      (e) {
        glow(e, 40, 40);
        glow(e, 110, 40, 5);
      },
    ),
    'of which one is scaled': (
      2,
      (e) {
        glow(e, 40, 40);
        e
          ..push()
          ..translate(120, 100)
          ..scale(1.5);
        glow(e, 0, 0);
        e.pop();
      },
    ),
    'of which one is clipped': (
      2,
      (e) {
        glow(e, 40, 40);
        e
          ..push()
          ..clipRect(100, 30, 30, 30);
        glow(e, 110, 40);
        e.pop();
      },
    ),
    'of which the first is clipped': (
      2,
      (e) {
        e
          ..push()
          ..clipRect(30, 30, 30, 30);
        glow(e, 40, 40);
        e.pop();
        glow(e, 110, 40);
      },
    ),
    'of which one is empty': (
      2,
      (e) {
        glow(e, 40, 40);
        e
          ..beginBlur(3)
          ..endBlur();
        glow(e, 110, 40);
      },
    ),
    'with a pixelate scope in one': (
      2,
      (e) {
        glow(e, 40, 40);
        e
          ..beginBlur(3)
          ..beginPixelate(4)
          ..circle(110, 40, 20)
          ..endPixelate()
          ..endBlur();
      },
    ),
    'in a pixelate scope': (
      2,
      (e) {
        e.beginPixelate(4);
        glow(e, 40, 40);
        glow(e, 110, 40);
        e.endPixelate();
      },
    ),
  };

  group('Blur scopes', () {
    for (final MapEntry(key: name, value: (count, scene)) in scenes.entries) {
      for (final pixelRatio in [1.0, 2.0]) {
        test('$name look the same in $count, at $pixelRatio', () async {
          Flut5BlurJoins.debugIsUsed = false;
          final (apart, _) = await _draw(scene, pixelRatio);
          Flut5BlurJoins.debugIsUsed = true;
          final (joined, scopes) = await _draw(scene, pixelRatio);
          expect(scopes, count);
          expect(_worst(apart, joined), lessThanOrEqualTo(3));
        });
      }
    }

    test('are drawn alike a second time', () async {
      final (_, scene) = scenes['with something beside them in between']!;
      final (once, _) = await _draw(scene, 2);
      final (twice, scopes) = await _draw(scene, 2, times: 2);
      expect(scopes, 1);
      expect(twice, once);
    });

    test('across the canvas are joined where that is few pixels', () async {
      void corners(Flut5Engine e) {
        glow(e, 15, 15, 1);
        glow(e, 185, 185, 1);
      }

      final (_, few) = await _draw(corners, 1);
      expect(few, 1);
      final (_, many) = await _draw(corners, 6);
      expect(many, 2);
    });

    test('are worth more pixels the more layers that saves', () async {
      void row(Flut5Engine e, {required bool isFull}) {
        for (final x in isFull ? [15.0, 50.0, 85.0, 120.0, 155.0] : [15.0]) {
          glow(e, x, 15, 1);
        }
        glow(e, 185, 185, 1);
      }

      final (_, alone) = await _draw((e) => row(e, isFull: false), 6);
      expect(alone, 2);
      final (_, joined) = await _draw((e) => row(e, isFull: true), 6);
      expect(joined, 1);
    });
  }, skip: _needsSkia);
}

const int _size = 200;

/// What [scene] looks like, and how many blur scopes it took.
Future<(Uint8List, int)> _draw(
  void Function(Flut5Engine e) scene,
  double pixelRatio, {
  int times = 1,
}) async {
  final engine = Flut5Engine()
    ..environment = const SketchEnvironment().withSize(
      Size.square(_size.toDouble()),
    );
  final queue = engine.renderQueue
    ..pixelRatio = pixelRatio
    ..liesOnScreenPixels = true;
  engine.background(const Color(0xFF203040));
  scene(engine);
  late ui.Picture picture;
  for (var i = 0; i < times; i++) {
    final recorder = ui.PictureRecorder();
    queue.execute(Canvas(recorder)..scale(pixelRatio));
    picture = recorder.endRecording();
  }
  final side = (_size * pixelRatio).round();
  final image = await picture.toImage(side, side);
  final bytes = (await image.toByteData())!.buffer.asUint8List();
  final scopes = queue.items.whereType<BlurBeginRenderItem>().length;
  queue.clear();
  picture.dispose();
  image.dispose();
  return (bytes, scopes);
}

int _worst(Uint8List a, Uint8List b) {
  var worst = 0;
  for (var i = 0; i < a.length; i++) {
    worst = math.max(worst, (a[i] - b[i]).abs());
  }
  return worst;
}
