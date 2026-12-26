import 'package:flutter/widgets.dart';

import '../flut5_shape_mesh.dart';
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
  void draw(Canvas canvas, Paint paint) =>
      canvas.drawArc(rect, start, sweepAngle, useCenter, paint);

  @override
  bool addShapeTo(Flut5ShapeMesh mesh, Paint paint) =>
      mesh.addArc(rect, start, sweepAngle, useCenter, paint);
}
