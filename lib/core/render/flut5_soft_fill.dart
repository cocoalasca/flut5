import 'dart:ui' as ui show ImageFilter;

import 'package:flutter/widgets.dart';

/// Gets the blurred fill of a single convex shape right on Impeller.
///
/// `blur()` and soft shadows blur a fill with the [MaskFilter] of its paint.
/// When that fill is one convex contour, Impeller doesn't blur it: it draws a
/// ring of triangles around the shape that fades outwards, made for the
/// shadows of Material surfaces. The ring is as wide as the blur, so a blur
/// that is large for the shape takes it past the middle, where it has nothing
/// left to fade. A triangle 16 pixels wide with a blur of 8 gives off 2.7
/// times its light, around a core shaped like a star. On a canvas scaled more
/// one way than the other the ring is wrong for small blurs too.
///
/// Anything of more than one contour is blurred for real. So a shape the ring
/// is wrong for gets a second contour, which encloses nothing ([outline]).
/// Measured on Metal that takes 0.055 ms a shape and the ring 0.004 ms, so the
/// ring stays where it is as good ([ringHolds]).
///
/// Rects, circles and rounded rects whose corners are all alike have blurs of
/// their own, and Skia has none of this.
abstract final class Flut5SoftFill() {
  static final bool _impeller = ui.ImageFilter.isShaderFilterSupported;

  /// Turns the detection of Impeller on or off, or restores it with `null`.
  /// Test seam: `flutter test` runs Skia unless `--enable-impeller` is passed.
  @visibleForTesting
  static bool? debugImpeller;

  /// Whether fills are blurred by Impeller.
  static bool get onImpeller => debugImpeller ?? _impeller;

  /// Whether the ring is as good as a blur of [sigma], for a shape whose
  /// middle is [inset] away from its nearest edge.
  static bool ringHolds(double sigma, double inset) => sigma * 2.8 <= inset;

  /// Whether filling a shape with [paint] takes [outline] to come out right,
  /// unless the ring holds or the shape has a blur of its own.
  static bool blurs(Paint paint) =>
      paint.maskFilter != null &&
      paint.style == PaintingStyle.fill &&
      onImpeller;

  /// [path] with a second contour that encloses nothing. Only for fills: a
  /// stroke would draw that contour.
  static Path outline(Path path) {
    final middle = path.getBounds().center;
    return Path.from(path)
      ..moveTo(middle.dx, middle.dy)
      ..lineTo(middle.dx + .01, middle.dy)
      ..close();
  }

  /// Whether the corners of [card] are all rounded alike, so that Impeller
  /// has a blur for it.
  static bool hasEvenCorners(RRect card) =>
      card.tlRadiusX == card.tlRadiusY &&
      card.tlRadius == card.trRadius &&
      card.tlRadius == card.brRadius &&
      card.tlRadius == card.blRadius;

  /// How far the centre of mass of a convex polygon is from its nearest edge.
  ///
  /// The corners are the first [count] of [xs] and [ys]. For `x, y` pairs in
  /// one list pass it as both, with a [firstY] of 1 and a [step] of 2.
  static double insetOf(
    List<double> xs,
    List<double> ys,
    int count, {
    int firstY = 0,
    int step = 1,
  }) {
    if (count < 3) return 0;
    final originX = xs[0], originY = ys[firstY];
    var doubleArea = 0.0, middleX = 0.0, middleY = 0.0;
    var fromX = 0.0, fromY = 0.0;
    for (var i = 1; i < count; i++) {
      final toX = xs[i * step] - originX;
      final toY = ys[firstY + i * step] - originY;
      final cross = fromX * toY - fromY * toX;
      doubleArea += cross;
      middleX += (fromX + toX) * cross;
      middleY += (fromY + toY) * cross;
      fromX = toX;
      fromY = toY;
    }
    if (doubleArea == 0) return 0;
    middleX /= 3 * doubleArea;
    middleY /= 3 * doubleArea;

    var nearest = double.infinity;
    // From the last corner, where the loop above ended, round to it again.
    for (var i = 0; i < count; i++) {
      final toX = xs[i * step] - originX;
      final toY = ys[firstY + i * step] - originY;
      final edge = Offset(toX - fromX, toY - fromY);
      final length = edge.distance;
      if (length > 0) {
        final cross = edge.dx * (middleY - fromY) - edge.dy * (middleX - fromX);
        final distance = cross.abs() / length;
        if (distance < nearest) nearest = distance;
      }
      fromX = toX;
      fromY = toY;
    }
    return nearest;
  }
}
