import 'package:flutter/widgets.dart';

import '../flut5_shape_mesh.dart';
import 'flut5_shape_render_item.dart';

class EllipseRenderItem(
  final Rect rect,
  super.fillPaint,
  super.strokePaint, {
  super.shadow,
  super.soft,
  super.fillBlur,
}) extends ShapeRenderItem {
  @override
  Rect? get bounds => rect;

  @override
  Path get outline => Path()..addOval(rect);

  @override
  void draw(Canvas canvas, Paint paint) => canvas.drawOval(rect, paint);

  @override
  bool addShapeTo(Flut5ShapeMesh mesh, Paint paint) =>
      mesh.addEllipse(rect, paint);
}
