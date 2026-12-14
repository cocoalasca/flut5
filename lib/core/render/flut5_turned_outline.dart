import 'dart:math' as math;
import 'dart:ui';

/// Adds round outlines to a path that is turned, scaled and moved against
/// them, without a path of their own in between.
///
/// `path.addPath(Path()..addOval(rect), Offset.zero, matrix4: turn)` does the
/// same, but takes a second path and a matrix per shape, which in the browser
/// costs more than anything else about it. These are the curves Skia makes of
/// the same shapes, so the outline doesn't change.
abstract final class Flut5TurnedOutline() {
  /// What makes a conic curve a quarter of an ellipse.
  static const double _quarter = math.sqrt1_2;

  /// Adds the ellipse in [rect], which goes to
  /// `(a * x - b * y + dx, b * x + a * y + dy)`, clockwise.
  static void addOval(
    Path path,
    Rect rect,
    double a,
    double b,
    double dx,
    double dy,
  ) {
    final middleX = (rect.left + rect.right) / 2;
    final middleY = (rect.top + rect.bottom) / 2;
    final x = a * middleX - b * middleY + dx;
    final y = b * middleX + a * middleY + dy;
    final across = (rect.right - rect.left).abs() / 2;
    final down = (rect.bottom - rect.top).abs() / 2;
    // From the middle to the right-hand side, and to the bottom.
    final ux = a * across, uy = b * across;
    final vx = -b * down, vy = a * down;
    path
      ..moveTo(x + ux, y + uy)
      ..conicTo(x + ux + vx, y + uy + vy, x + vx, y + vy, _quarter)
      ..conicTo(x - ux + vx, y - uy + vy, x - ux, y - uy, _quarter)
      ..conicTo(x - ux - vx, y - uy - vy, x - vx, y - vy, _quarter)
      ..conicTo(x + ux - vx, y + uy - vy, x + ux, y + uy, _quarter)
      ..close();
  }

  /// Adds [card] the same way, clockwise. Starts at the lower end of the left
  /// side, as Skia does.
  static void addRRect(
    Path path,
    RRect card,
    double a,
    double b,
    double dx,
    double dy,
  ) {
    final r = card.scaleRadii();
    void side(double x, double y) =>
        path.lineTo(a * x - b * y + dx, b * x + a * y + dy);
    void corner(double x1, double y1, double x2, double y2) => path.conicTo(
      a * x1 - b * y1 + dx,
      b * x1 + a * y1 + dy,
      a * x2 - b * y2 + dx,
      b * x2 + a * y2 + dy,
      _quarter,
    );

    final startY = r.bottom - _radius(r.blRadiusY);
    path.moveTo(a * r.left - b * startY + dx, b * r.left + a * startY + dy);
    side(r.left, r.top + _radius(r.tlRadiusY));
    corner(r.left, r.top, r.left + _radius(r.tlRadiusX), r.top);
    side(r.right - _radius(r.trRadiusX), r.top);
    corner(r.right, r.top, r.right, r.top + _radius(r.trRadiusY));
    side(r.right, r.bottom - _radius(r.brRadiusY));
    corner(r.right, r.bottom, r.right - _radius(r.brRadiusX), r.bottom);
    side(r.left + _radius(r.blRadiusX), r.bottom);
    corner(r.left, r.bottom, r.left, startY);
    path.close();
  }

  /// A release build lets negative radii through. Skia makes sharp corners of
  /// them.
  static double _radius(double radius) => radius > 0 ? radius : 0;
}
