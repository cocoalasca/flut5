import 'package:flutter/widgets.dart';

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
  void draw(Canvas canvas, Paint paint) =>
      canvas.drawCircle(center, radius, paint);

  @override
  bool addShapeTo(Flut5ShapeMesh mesh, Paint paint) =>
      mesh.addCircle(center.dx, center.dy, radius, paint);
}
