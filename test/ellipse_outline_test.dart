// The outline of an ellipse in a mesh, next to one drawn sixteen times as large
// and scaled down, which is exact. The narrower the ellipse, the more an outline
// differs from what is between two ellipses, and the ends of its hole are
// corners.
//
// `flutter test --platform chrome` has no shaders, so this only runs on the VM.
@TestOn('vm')
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_shape_mesh.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const int _side = 96;
const int _enlarged = 16;

Future<Uint8List> _pixelsOf(
  double scale,
  int side,
  void Function(Canvas canvas) draw,
) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..drawColor(const Color(0xFFFFFFFF), BlendMode.src)
    ..scale(scale);
  draw(canvas);
  final picture = recorder.endRecording();
  final image = await picture.toImage(side, side);
  picture.dispose();
  final bytes = (await image.toByteData())!.buffer.asUint8List();
  image.dispose();
  return bytes;
}

/// How far a mesh with the outline of an ellipse of [width] and [height] is
/// from the exact one: at worst, and in total for each unit of the outline.
Future<({double worst, double mean})> _errorOf(
  double width,
  double height,
  double weight,
  double turn,
) async {
  const pixelRatio = 2.0;
  final rect = Rect.fromCenter(
    center: Offset.zero,
    width: width,
    height: height,
  );
  final paint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = weight;
  const x = 24.3, y = 24.6;
  final cos = math.cos(turn), sin = math.sin(turn);
  final mesh = Flut5ShapeMesh()
    ..place(cos, sin, -sin, cos, x, y, scale: pixelRatio);
  expect(mesh.addEllipse(rect, paint), isTrue, reason: 'taken');
  final pixels = await _pixelsOf(pixelRatio, _side, mesh.draw);
  final large = await _pixelsOf(
    pixelRatio * _enlarged,
    _side * _enlarged,
    (canvas) => canvas
      ..translate(x, y)
      ..rotate(turn)
      ..drawOval(rect, paint),
  );
  var worst = 0.0, sum = 0.0;
  for (var row = 0; row < _side; row++) {
    for (var column = 0; column < _side; column++) {
      var exact = 0;
      for (var j = 0; j < _enlarged; j++) {
        final start = (row * _enlarged + j) * _side * _enlarged;
        for (var i = 0; i < _enlarged; i++) {
          exact += large[4 * (start + column * _enlarged + i)];
        }
      }
      final off =
          (pixels[4 * (row * _side + column)] - exact / _enlarged / _enlarged)
              .abs();
      worst = math.max(worst, off);
      sum += off;
    }
  }
  return (worst: worst, mean: sum / (width + height));
}

void main() {
  setUpAll(() async {
    Flut5Shaders.debugLoadsShapes = true;
    await Flut5Shaders.load();
  });

  for (final (name, share) in [
    ('round', 0.8),
    ('oval', 0.54),
    ('narrow', 0.3),
    ('flat', 0.12),
  ]) {
    test('The outline of a $name ellipse is as wide everywhere', () async {
      for (final turn in [0.0, 0.7]) {
        for (final width in [7.0, 12.0, 21.0, 38.0]) {
          for (final weight in [0.6, 1.3, 2.6]) {
            final height = width * share;
            // A hole that is all but gone is left to the canvas.
            final gap = height - weight;
            if (gap > -0.1 && gap < 0.6) continue;
            final off = await _errorOf(width, height, weight, turn);
            final what = '$width x $height, $weight wide, turned by $turn';
            // At a corner of the hole a pixel may be off by more than others.
            expect(off.worst, lessThan(110), reason: 'worst: $what');
            expect(off.mean, lessThan(90), reason: 'mean: $what');
          }
        }
      }
    });
  }
}
