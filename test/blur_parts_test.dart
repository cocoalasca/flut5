// A `beginBlur()` scope with only a few plain shapes is drawn without a layer.
// The picture has to look like the one a layer makes, and a scope that holds
// anything else has to stay one.
@TestOn('vm')
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_blur_parts.dart';
import 'package:flut5/core/render/flut5_blurred_figure.dart';
import 'package:flut5/core/render/flut5_blurred_shape.dart';
import 'package:flut5/core/render/flut5_scope_passes.dart';
import 'package:flut5/core/render/flut5_shape_mesh.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Scene = void Function(Flut5Engine e);

const Color _red = Color(0xFFFF4040);
const Color _green = Color(0xFF40FF40);
const Color _blue = Color(0xFF3060FF);
const Color _yellow = Color(0xFFFFD000);
const Color _white = Color(0xFFFFFFFF);

final bool _isImpeller = ui.ImageFilter.isShaderFilterSupported;

/// Impeller moves some layers by half a pixel, and that shows in small blurs.
final int _limit = _isImpeller ? 16 : 10;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    Flut5Shaders.debugLoadsShapes = true;
    return Flut5Shaders.load();
  });
  tearDownAll(() => Flut5Shaders.debugLoadsShapes = null);
  setUp(() {
    // With Skia the tests stand in for a browser.
    if (!_isImpeller) Flut5ShapeMesh.debugIsUsed = true;
  });
  tearDown(() {
    Flut5ShapeMesh.debugIsUsed = null;
    Flut5BlurParts.debugIsUsed = true;
  });

  final plain = <String, _Scene>{
    'a circle': (e) => e
      ..noStroke()
      ..fill(_red)
      ..circle(80, 80, 60),
    'a rect': (e) => e
      ..noStroke()
      ..fill(_green)
      ..rect(40, 50, 80, 50),
    'a rounded rect': (e) => e
      ..noStroke()
      ..fill(_green)
      ..rect(40, 50, 80, 50, 12),
    'an ellipse': (e) => e
      ..noStroke()
      ..fill(_yellow)
      ..ellipse(80, 80, 90, 40),
    'a line': (e) => e
      ..stroke(_white)
      ..strokeWeight(8)
      ..line(40, 60, 120, 90),
    'an outlined circle': (e) => e
      ..stroke(_white)
      ..strokeWeight(6)
      ..fill(_blue)
      ..circle(80, 80, 60),
    'only the outline of a rect': (e) => e
      ..stroke(_white)
      ..strokeWeight(6)
      ..noFill()
      ..rect(40, 50, 80, 50),
    'a circle in another ring': (e) => e
      ..noStroke()
      ..fill(_red)
      ..circle(80, 80, 40)
      ..stroke(_white)
      ..strokeWeight(5)
      ..noFill()
      ..circle(80, 80, 90),
    'lines, dots and equal circles': (e) => e
      ..stroke(_white)
      ..strokeWeight(5)
      ..line(20, 20, 60, 30)
      ..line(20, 40, 60, 50)
      ..strokeWeight(9)
      ..point(100, 30)
      ..point(120, 40)
      ..noStroke()
      ..fill(_yellow)
      ..circle(40, 100, 20)
      ..circle(80, 100, 20)
      ..circle(120, 100, 20),
    'square dots': (e) => e
      ..stroke(_white)
      ..strokeCap(StrokeCap.square)
      ..strokeWeight(16)
      ..point(60, 80)
      ..point(100, 80)
      ..strokeCap(StrokeCap.round),
    'rects that are turned': (e) => e
      ..noStroke()
      ..push()
      ..translate(50, 80)
      ..rotate(.6)
      ..fill(_green)
      ..rect(-25, -12, 50, 24)
      ..pop()
      ..push()
      ..translate(115, 80)
      ..rotate(-.6)
      ..stroke(_white)
      ..strokeWeight(4)
      ..fill(_red)
      ..rect(-20, -10, 40, 20)
      ..pop(),
    'shapes far from each other': (e) => e
      ..noStroke()
      ..fill(_red)
      ..circle(30, 30, 24)
      ..fill(_green)
      ..rect(110, 110, 30, 24),
    'shapes near each other': (e) => e
      ..noStroke()
      ..fill(_red)
      ..circle(50, 50, 50)
      ..fill(_green)
      ..rect(78, 40, 40, 30)
      ..fill(_blue)
      ..circle(80, 100, 40),
    'faint shapes near each other': (e) => e
      ..noStroke()
      ..fill(_red.withValues(alpha: .6))
      ..circle(50, 80, 50)
      ..fill(_green.withValues(alpha: .4))
      ..rect(78, 60, 40, 40),
    'shapes on top of each other': (e) => e
      ..noStroke()
      ..fill(_yellow)
      ..circle(80, 80, 100)
      ..fill(_white.withValues(alpha: .5))
      ..circle(70, 70, 40)
      ..fill(_blue)
      ..circle(70, 70, 16),
    'a shape below a larger faint one': (e) => e
      ..noStroke()
      ..fill(_red)
      ..circle(80, 80, 40)
      ..fill(_white.withValues(alpha: .5))
      ..rect(30, 30, 100, 100),
    'outlined shapes on top of each other': (e) => e
      ..stroke(_white)
      ..strokeWeight(6)
      ..fill(_blue)
      ..rect(25, 30, 110, 90)
      ..fill(_yellow)
      ..circle(80, 75, 40),
    'shapes on a canvas that turns and grows': (e) => e
      ..noStroke()
      ..fill(_green)
      ..push()
      ..translate(80, 80)
      ..rotate(.5)
      ..rect(-45, -30, 90, 60)
      ..fill(_red)
      ..scale(1.5)
      ..rect(-15, -10, 30, 20)
      ..pop(),
  };

  final others = <String, _Scene>{
    'shapes that cross': (e) => e
      ..noStroke()
      ..fill(_red)
      ..circle(60, 80, 50)
      ..fill(_green)
      ..rect(70, 60, 50, 40),
    'a triangle': (e) => e
      ..noStroke()
      ..fill(_red)
      ..triangle(40, 40, 120, 60, 60, 120),
    'text': (e) => e
      ..fill(_white)
      ..text('glow', 40, 80),
    'a gradient': (e) => e
      ..noStroke()
      ..fillGradient = const LinearGradient(colors: [_red, _blue])
      ..circle(80, 80, 60),
    'a shape that is stretched': (e) => e
      ..noStroke()
      ..fill(_red)
      ..scale(1, 1.5)
      ..circle(60, 50, 40),
    'shapes that add their light': (e) => e
      ..noStroke()
      ..blendMode(BlendMode.plus)
      ..fill(_red)
      ..circle(60, 80, 50)
      ..blendMode(BlendMode.srcOver),
    'many shapes': (e) {
      e
        ..noStroke()
        ..fill(_red);
      for (var i = 0; i < 12; i++) {
        e.circle(20 + i % 4 * 40, 30 + i ~/ 4 * 45, 14);
      }
    },
    'another scope': (e) => e
      ..noStroke()
      ..fill(_red)
      ..circle(50, 50, 30)
      ..beginBlur(3)
      ..circle(110, 110, 30)
      ..endBlur(),
  };

  _Scene inScope(_Scene scene, double radius) => (e) {
    e
      ..beginBlur(radius)
      ..push();
    scene(e);
    e
      ..pop()
      ..endBlur();
  };

  group('A blur scope looks as in a layer with', () {
    for (final MapEntry(key: name, value: scene) in plain.entries) {
      for (final radius in [3.0, 6.0, 12.0]) {
        test('$name, blurred by $radius', () async {
          final blurred = inScope(scene, radius);
          final alone = await _draw(blurred);
          final inMesh = await _draw(blurred, joinsMesh: true);
          Flut5BlurParts.debugIsUsed = false;
          final layer = await _draw(blurred);
          expect(layer.layers, 1);
          expect(_strongest(layer.pixels), greaterThan(20));
          for (final drawn in [alone, inMesh]) {
            expect(drawn.layers, 0);
            expect(
              _worst(drawn.pixels, layer.pixels),
              lessThanOrEqualTo(_limit),
            );
          }
        });
      }
    }

    test('something below and above it', () async {
      void scene(Flut5Engine e) {
        e
          ..noStroke()
          ..fill(_blue)
          ..rect(0, 40, 160, 60);
        inScope(plain['a circle']!, 6)(e);
        e
          ..fill(_white)
          ..circle(80, 80, 20);
      }

      final drawn = await _draw(scene);
      Flut5BlurParts.debugIsUsed = false;
      final layer = await _draw(scene);
      expect(drawn.layers, 0);
      expect(_worst(drawn.pixels, layer.pixels), lessThanOrEqualTo(_limit));
    });

    test('a canvas around it that is moved, turned and larger', () async {
      void scene(Flut5Engine e) {
        e
          ..push()
          ..translate(80, 20)
          ..rotate(.4)
          ..scale(1.4);
        inScope(
          (e) => e
            ..noStroke()
            ..fill(_red)
            ..rect(-10, 10, 40, 30)
            ..fill(_green)
            ..circle(45, 25, 24),
          6,
        )(e);
        e
          ..circle(0, 60, 12)
          ..pop()
          ..circle(150, 150, 12);
      }

      final drawn = await _draw(scene);
      Flut5BlurParts.debugIsUsed = false;
      final layer = await _draw(scene);
      expect(drawn.layers, 0);
      expect(_worst(drawn.pixels, layer.pixels), lessThanOrEqualTo(_limit));
    });
  });

  group('A blur scope stays a layer with', () {
    for (final MapEntry(key: name, value: scene) in others.entries) {
      test(name, () async {
        final blurred = inScope(scene, 5);
        for (final joinsMesh in [false, true]) {
          Flut5BlurParts.debugIsUsed = true;
          final drawn = await _draw(blurred, joinsMesh: joinsMesh);
          Flut5BlurParts.debugIsUsed = false;
          final layer = await _draw(blurred, joinsMesh: joinsMesh);
          expect(drawn.layers, greaterThan(0));
          expect(drawn.layers, layer.layers);
          // The first shapes don't share a path then, which has other edges.
          expect(_worst(drawn.pixels, layer.pixels), lessThanOrEqualTo(3));
        }
      });
    }

    // Where layers have all the pixels of the screen they take longer still.
    test('shapes that take the shader longer', skip: _isImpeller, () async {
      Flut5ScopePasses.debugUsesLayers = true;
      addTearDown(() => Flut5ScopePasses.debugUsesLayers = null);
      final large = inScope(
        (e) => e
          ..stroke(_white)
          ..strokeWeight(6)
          ..fill(_blue)
          ..circle(80, 80, 700),
        20,
      );
      expect((await _draw(large)).layers, 1);
    });

    test(
      'shapes that the canvas around it makes that large',
      skip: _isImpeller,
      () async {
        Flut5ScopePasses.debugUsesLayers = true;
        addTearDown(() => Flut5ScopePasses.debugUsesLayers = null);
        _Scene scaledBy(double scale) => (e) {
          e
            ..push()
            ..scale(scale);
          inScope(
            (e) => e
              ..stroke(_white)
              ..strokeWeight(.5)
              ..fill(_blue)
              ..circle(4, 4, 6),
            .5,
          )(e);
          e.pop();
        };
        expect((await _draw(scaledBy(10))).layers, 0);
        expect((await _draw(scaledBy(120))).layers, 1);
      },
    );
  });

  group('Shapes of a figure', () {
    final random = math.Random(5);
    double within(double from, double to) =>
        from + (to - from) * random.nextDouble();

    Flut5BlurredShape anyShape() {
      final angle = random.nextBool() ? 0.0 : within(0, 2 * math.pi);
      final wide = within(2, 30), kind = random.nextInt(4);
      final high = kind == 0 ? wide : within(2, 30);
      final radius = math.min(wide, high) * within(.1, 1);
      return Flut5BlurredShape(
        within(-30, 30),
        within(-30, 30),
        wide,
        high,
        cos: math.cos(angle),
        sin: math.sin(angle),
        radiusX: kind == 0 || kind == 1 ? wide : (kind == 2 ? radius : 0),
        radiusY: kind == 0 || kind == 1 ? high : (kind == 2 ? radius : 0),
      );
    }

    test('are only apart or in each other if all their points are', () {
      var apart = 0, inside = 0;
      for (var round = 0; round < 4000; round++) {
        final one = anyShape(), other = anyShape();
        final isApart = one.isApartFrom(other), holds = one.holds(other);
        if (!isApart && !holds) continue;
        isApart ? apart++ : inside++;
        for (var i = 0; i < 60; i++) {
          final x = within(-60, 60), y = within(-60, 60);
          if (!_covers(other, x, y, .999)) continue;
          expect(_covers(one, x, y, isApart ? .999 : 1.001), !isApart);
        }
      }
      expect(apart, greaterThan(200));
      expect(inside, greaterThan(50));
    });
  });
}

/// Whether the point at [px], [py] lies in [shape] made larger by [grow].
bool _covers(Flut5BlurredShape shape, double px, double py, double grow) {
  final dx = (px - shape.x) / grow, dy = (py - shape.y) / grow;
  final right = (dx * shape.cos + dy * shape.sin).abs();
  final down = (dy * shape.cos - dx * shape.sin).abs();
  if (right > shape.halfWidth || down > shape.halfHeight) return false;
  final bendX = right - (shape.halfWidth - shape.radiusX);
  final bendY = down - (shape.halfHeight - shape.radiusY);
  if (bendX <= 0 || bendY <= 0) return true;
  final x = bendX / shape.radiusX, y = bendY / shape.radiusY;
  return x * x + y * y <= 1;
}

/// That of the screen: how Impeller blurs depends on it.
final double _ratio = Flut5TextCache.instance.pixelRatio;
final int _size = (160 * _ratio).round();

/// What [scene] looks like on black, and how many blurred layers that takes.
///
/// If it [joinsMesh], the frame before it was full of shapes that a mesh can
/// take. The queue then keeps plain shapes as bare numbers.
Future<({Uint8List pixels, int layers})> _draw(
  _Scene scene, {
  bool joinsMesh = false,
}) async {
  final engine = Flut5Engine()
    ..environment = SketchEnvironment().withSize(const Size.square(160));
  final queue = engine.renderQueue
    ..pixelRatio = _ratio
    ..liesOnScreenPixels = true;
  if (joinsMesh) {
    engine.background(const Color(0xFF000000));
    for (var i = 0; i < 200; i++) {
      engine
        ..fill(Color.fromARGB(255, i, 40, 255 - i))
        ..circle(i % 20 * 8, i ~/ 20 * 14, 6);
    }
    final before = ui.PictureRecorder();
    queue
      ..execute(Canvas(before)..scale(_ratio))
      ..clear();
    before.endRecording().dispose();
  }
  engine.background(const Color(0xFF000000));
  scene(engine);
  final recorder = ui.PictureRecorder();
  queue.execute(Canvas(recorder)..scale(_ratio));
  final layers = queue.items.whereType<BlurBeginRenderItem>().length;
  final picture = recorder.endRecording();
  final image = await picture.toImage(_size, _size);
  final bytes = (await image.toByteData())!.buffer.asUint8List();
  image.dispose();
  picture.dispose();
  queue.clear();
  return (pixels: bytes, layers: layers);
}

int _worst(Uint8List one, Uint8List other) {
  var worst = 0;
  for (var i = 0; i < one.length; i++) {
    worst = math.max(worst, (one[i] - other[i]).abs());
  }
  return worst;
}

int _strongest(Uint8List pixels) {
  var strongest = 0;
  for (var i = 0; i < pixels.length; i++) {
    if (i % 4 != 3) strongest = math.max(strongest, pixels[i]);
  }
  return strongest;
}
