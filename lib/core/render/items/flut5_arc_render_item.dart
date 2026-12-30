import 'package:flutter/widgets.dart';

import '../flut5_shape_mesh.dart';
import '../flut5_soft_stamps.dart';
import 'flut5_shape_render_item.dart';

class ArcRenderItem(
  final Rect rect,
  final double start,
  final double sweepAngle,
  final bool useCenter,
  super.fillPaint,
  super.strokePaint, {
  super.shadow,
  super.fillBlur,
}) extends ShapeRenderItem {
  @override
  Rect? get bounds => rect;

  @override
  Path get exactOutline {
    final path = Path();
    if (useCenter) path.moveTo(rect.center.dx, rect.center.dy);
    return path
      ..arcTo(rect, start, sweepAngle, !useCenter)
      ..close();
  }

  @override
  Flut5SoftLook? get look => !start.isFinite || !sweepAngle.isFinite
      ? null
      : Flut5SoftLook(
          rect.left,
          rect.top,
          1,
          0,
          rect.width.abs(),
          rect.height.abs(),
          [
            useCenter ? 3 : 4,
            (start * _anglesPerRadian).round(),
            (sweepAngle * _anglesPerRadian).round(),
          ],
        );

  /// Angles that are closer than this look the same.
  static const double _anglesPerRadian = 4096;

  @override
  ArcRenderItem repainted(Paint? fill, Paint? stroke) => ArcRenderItem(
    rect,
    start,
    sweepAngle,
    useCenter,
    fill,
    stroke,
    shadow: fill == null ? null : shadow,
    fillBlur: fillBlur,
  );

  @override
  void draw(Canvas canvas, Paint paint) =>
      canvas.drawArc(rect, start, sweepAngle, useCenter, paint);

  @override
  bool addShapeTo(Flut5ShapeMesh mesh, Paint paint) =>
      mesh.addArc(rect, start, sweepAngle, useCenter, paint);
}
