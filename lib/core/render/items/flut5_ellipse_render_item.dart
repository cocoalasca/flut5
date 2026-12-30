import 'package:flutter/widgets.dart';

import '../flut5_blurred_shape.dart';
import '../flut5_shape_mesh.dart';
import '../flut5_soft_stamps.dart';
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
  Flut5BlurredShape get blurredShape => Flut5BlurredShape.ellipse(rect);

  @override
  Path get outline => Path()..addOval(rect);

  @override
  Flut5SoftLook get look => Flut5SoftLook(
    rect.left,
    rect.top,
    1,
    0,
    rect.width.abs(),
    rect.height.abs(),
    Flut5SoftLook.ellipse,
  );

  @override
  EllipseRenderItem repainted(Paint? fill, Paint? stroke) => EllipseRenderItem(
    rect,
    fill,
    stroke,
    shadow: fill == null ? null : shadow,
    soft: soft,
    fillBlur: fillBlur,
  );

  @override
  void draw(Canvas canvas, Paint paint) => canvas.drawOval(rect, paint);

  @override
  bool addShapeTo(Flut5ShapeMesh mesh, Paint paint) =>
      mesh.addEllipse(rect, paint);
}
