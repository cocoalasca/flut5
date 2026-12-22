import 'package:flutter/widgets.dart';

import '../flut5_shape_mesh.dart';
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
  void draw(Canvas canvas, Paint paint) =>
      canvas.drawCircle(center, radius, paint);

  @override
  bool addShapeTo(Flut5ShapeMesh mesh, Paint paint) =>
      mesh.addCircle(center.dx, center.dy, radius, paint);
}
