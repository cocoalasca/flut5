import 'package:flutter/widgets.dart';

import '../flut5_blurred_shape.dart';
import '../flut5_shape_mesh.dart';
import '../flut5_soft_stamps.dart';
import 'flut5_shape_render_item.dart';

class CircleRenderItem(
  final Offset center,
  final double radius,
  super.fillPaint,
  super.strokePaint, {
  super.shadow,
  super.fillBlur,
}) extends ShapeRenderItem {
  @override
  Rect? get bounds => Rect.fromCircle(center: center, radius: radius);

  @override
  Flut5BlurredShape get blurredShape => Flut5BlurredShape(
    center.dx,
    center.dy,
    radius,
    radius,
    radiusX: radius,
    radiusY: radius,
  );

  @override
  bool get hasOwnBlur => true;

  @override
  Flut5SoftLook get look => Flut5SoftLook(
    center.dx,
    center.dy,
    1,
    0,
    radius,
    radius,
    Flut5SoftLook.circle,
  );

  @override
  CircleRenderItem repainted(Paint? fill, Paint? stroke) => CircleRenderItem(
    center,
    radius,
    fill,
    stroke,
    shadow: fill == null ? null : shadow,
    fillBlur: fillBlur,
  );

  @override
  void draw(Canvas canvas, Paint paint) =>
      canvas.drawCircle(center, radius, paint);

  @override
  bool addShapeTo(Flut5ShapeMesh mesh, Paint paint) =>
      mesh.addCircle(center.dx, center.dy, radius, paint);
}
