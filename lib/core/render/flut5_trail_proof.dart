import 'dart:typed_data';
import 'dart:ui';

import 'flut5_shape_mesh.dart';
import 'flut5_trail_surface.dart';

/// A tiny trail whose pixels are known. A [Flut5TrailSurface] draws it before it
/// takes the trail of a sketch, to show that everything it needs works.
abstract final class Flut5TrailProof() {
  /// Pixels on each side.
  static const int side = 2;

  /// The frames to draw one after the other: the second one has several blend
  /// modes, which a surface may have a program of its own for.
  static List<Flut5ShapeMesh> frames() => [
    _frameOf([
      (_topLeft, BlendMode.srcOver, const Color(0x80FF0000)),
      (_topRight, BlendMode.srcOver, const Color(0xFF800000)),
    ]),
    _frameOf([
      (_topRight, BlendMode.srcOver, const Color(0xFF00FF00)),
      (_bottomLeft, BlendMode.plus, const Color(0xBF000055)),
    ]),
  ];

  static const Rect _topLeft = Rect.fromLTWH(0, 0, 1, 1);
  static const Rect _topRight = Rect.fromLTWH(1, 0, 1, 1);
  static const Rect _bottomLeft = Rect.fromLTWH(0, 1, 1, 1);

  static Flut5ShapeMesh _frameOf(List<(Rect, BlendMode, Color)> rects) {
    final frame = Flut5ShapeMesh(isFrame: true);
    for (final (rect, mode, color) in rects) {
      final isTaken = frame.addRect(
        rect,
        Paint()
          ..color = color
          ..blendMode = mode,
      );
      assert(isTaken);
    }
    return frame;
  }

  /// Premultiplied, from the top left to the bottom right.
  static const List<int> _expected = [
    ...[128, 0, 0, 128],
    ...[0, 255, 0, 255],
    ...[0, 0, 64, 191],
    ...[0, 0, 0, 0],
  ];

  /// Whether [pixels] show what has to be there after the [frames].
  static bool isIn(ByteData pixels) {
    for (final (i, expected) in _expected.indexed) {
      if ((pixels.getUint8(i) - expected).abs() > 2) return false;
    }
    return true;
  }
}
