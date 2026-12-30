import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_blurred_shape.dart';
import 'package:flut5/core/render/flut5_glyph_grid.dart';
import 'package:flut5/core/render/flut5_soft_fill.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Rects, ellipses and lines under `blur()` are drawn by a shader that knows
/// what a blurred layer of them looks like. It has to look like that layer.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final fill = Paint()..color = const Color(0xFFFF8020);
  final faintFill = Paint()..color = const Color(0x8000C0FF);
  Paint stroke(double width, {StrokeJoin join = StrokeJoin.miter}) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeJoin = join
    ..strokeWidth = width
    ..color = const Color(0xFF2040FF);
  Paint line(StrokeCap cap) => stroke(7)..strokeCap = cap;

  const box = Rect.fromLTRB(-34, -21, 34, 21);
  final turned = Float32List.fromList([-30, -8, 22, -28, 30, 8, -22, 28]);
  final shapes = <String, Flut5RenderItem>{
    'a circle': CircleRenderItem(Offset.zero, 24, fill, stroke(5)),
    'an outlined circle': CircleRenderItem(Offset.zero, 24, null, stroke(4)),
    'an ellipse': EllipseRenderItem(box, fill, stroke(4)),
    'a rect': RectRenderItem(box, null, fill, stroke(6)),
    'a rect with a round join': RectRenderItem(
      box,
      null,
      fill,
      stroke(8, join: StrokeJoin.round),
    ),
    'a rounded rect': RectRenderItem(
      box,
      RRect.fromRectXY(box, 9, 9),
      faintFill,
      stroke(3),
    ),
    'a line with flat ends': LineRenderItem(
      const Offset(-30, -12),
      const Offset(28, 17),
      line(StrokeCap.butt),
    ),
    'a line with round ends': LineRenderItem(
      const Offset(-30, -12),
      const Offset(28, 17),
      line(StrokeCap.round),
    ),
    'a line with square ends': LineRenderItem(
      const Offset(-30, -12),
      const Offset(28, 17),
      line(StrokeCap.square),
    ),
  };

  // Impeller's own blur is further from a bell curve.
  final limit = Flut5SoftFill.onImpeller ? 20 : 12;

  // Tests in a browser have no shaders.
  group('Looks like a layer:', skip: kIsWeb, () {
    setUpAll(Flut5Shaders.load);
    for (final MapEntry(key: name, value: item) in shapes.entries) {
      for (final sigma in [1.5, 4.0, 11.0]) {
        test('$name, blurred by $sigma', () async {
          final numbers = Flut5BlurNumbers();
          final blurred = await _pixels(item, sigma, numbers);
          final layer = await _pixels(item, sigma, null);
          expect(numbers.count, 1, reason: 'the shader was not used');
          expect(_strongest(blurred), greaterThan(20));
          expect(_worst(blurred, layer), lessThanOrEqualTo(limit));
        });
      }
    }

    test('what is more than a colour goes into a layer', () async {
      final numbers = Flut5BlurNumbers();
      final shaded = Paint()
        ..shader = ui.Gradient.linear(Offset.zero, const Offset(20, 0), const [
          Color(0xFFFF0000),
          Color(0xFF0000FF),
        ]);
      final cutOff = stroke(6, join: StrokeJoin.bevel);
      await _pixels(
        CircleRenderItem(Offset.zero, 20, shaded, null),
        4,
        numbers,
      );
      await _pixels(RectRenderItem(box, null, fill, cutOff), 4, numbers);
      expect(numbers.count, 0);
    });
  });

  group('Corners', () {
    test('of a turned rect make a rect', () {
      final side = math.sqrt(52 * 52 + 20 * 20);
      final shape = Flut5BlurredShape.ofCorners(
        Float32List.fromList([0, 0, 52, -20, 62, 6, 10, 26]),
      )!;
      expect(shape.halfWidth, closeTo(side / 2, 1e-3));
      expect(shape.halfHeight, closeTo(math.sqrt(776) / 2, 1e-3));
      expect(shape.x, closeTo(31, 1e-3));
      expect(shape.y, closeTo(3, 1e-3));
      expect(shape.cos, closeTo(52 / side, 1e-6));
      expect(shape.sin, closeTo(-20 / side, 1e-6));
    });

    test('of anything else make none', () {
      for (final corners in [
        turned,
        Float32List.fromList([0, 0, 10, 0, 10, 0, 0, 0]),
        Float32List.fromList([0, 0, 10, 0, 14, 8, 0, 8]),
        Float32List.fromList([0, 0, 10, 0, 5, 8]),
      ]) {
        expect(Flut5BlurredShape.ofCorners(corners), isNull);
      }
    });
  });

  group('Numbers', skip: kIsWeb, () {
    setUpAll(Flut5Shaders.load);

    test('that are copied at once need one shader', () {
      final numbers = Flut5BlurNumbers(isReadLate: false);
      final first = numbers.take();
      for (var i = 0; i < 10; i++) {
        expect(numbers.take(), same(first));
      }
      expect(numbers.count, 1);
    });

    test('that are read late are left alone while a picture may show', () {
      final numbers = Flut5BlurNumbers(isReadLate: true);
      final shown = <Object?>{};
      for (var frame = 0; frame < 4; frame++) {
        for (var i = 0; i < 3; i++) {
          expect(shown.add(numbers.take()), isTrue);
        }
        numbers.noteFrameEnded(joinsTrail: false);
      }
      for (var frame = 0; frame < 50; frame++) {
        for (var i = 0; i < 3; i++) {
          numbers.take();
        }
        numbers.noteFrameEnded(joinsTrail: false);
      }
      expect(numbers.count, lessThanOrEqualTo(3 * 6));
    });

    test('of a trail are left alone for longer', () {
      final numbers = Flut5BlurNumbers(isReadLate: true);
      final shown = <Object?>{};
      for (var frame = 0; frame < 128; frame++) {
        expect(shown.add(numbers.take()), isTrue);
        numbers.noteFrameEnded(joinsTrail: true);
      }
      for (var frame = 0; frame < 300; frame++) {
        numbers.take();
        numbers.noteFrameEnded(joinsTrail: true);
      }
      expect(numbers.count, lessThanOrEqualTo(131));
    });

    test('that nobody needs any more are given back', () {
      final numbers = Flut5BlurNumbers(isReadLate: true);
      for (var i = 0; i < 1000; i++) {
        numbers.take();
      }
      expect(numbers.count, 1000);
      for (var frame = 0; frame < 20; frame++) {
        numbers.noteFrameEnded(joinsTrail: false);
      }
      expect(numbers.count, lessThanOrEqualTo(64));
    });
  });
}

const int _size = 160;

/// The pixels of [item] in the middle of a canvas, turned, blurred by [sigma]
/// by a shader with [numbers] or in a layer.
Future<Uint8List> _pixels(
  Flut5RenderItem item,
  double sigma,
  Flut5BlurNumbers? numbers,
) async {
  final layer = Paint()
    ..imageFilter = ui.ImageFilter.blur(
      sigmaX: sigma,
      sigmaY: sigma,
      tileMode: TileMode.decal,
    );
  final ratio = Flut5TextCache.instance.pixelRatio;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(ratio);
  Flut5GlyphGrid.beginReplay(canvas);
  canvas
    ..translate(_size / 2 + 0.3, _size / 2 - 0.2)
    ..rotate(0.4);
  BlurRenderItem([item], layer, sigma: sigma, numbers: numbers).execute(canvas);
  Flut5GlyphGrid.endReplay();
  final picture = recorder.endRecording();
  final image = await picture.toImage(
    (_size * ratio).ceil(),
    (_size * ratio).ceil(),
  );
  final bytes = (await image.toByteData())!.buffer.asUint8List();
  picture.dispose();
  image.dispose();
  return bytes;
}

int _strongest(Uint8List pixels) => pixels.reduce(math.max);

int _worst(Uint8List a, Uint8List b) {
  var worst = 0;
  for (var i = 0; i < a.length; i++) {
    worst = math.max(worst, (a[i] - b[i]).abs());
  }
  return worst;
}
