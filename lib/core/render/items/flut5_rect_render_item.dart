import 'package:flutter/widgets.dart';

import '../flut5_shape_mesh.dart';
import '../flut5_soft_fill.dart';
import 'flut5_shape_render_item.dart';

class RectRenderItem(
  final Rect rect,
  final RRect? rrect,
  super.fillPaint,
  super.strokePaint, {
  super.shadow,
  super.soft,
  super.fillBlur,
}) extends ShapeRenderItem {
  @override
  Rect? get bounds => rrect?.outerRect ?? rect;

  @override
  Path? get outline {
    final card = rrect;
    return card == null || Flut5SoftFill.hasEvenCorners(card)
        ? null
        : (Path()..addRRect(card));
  }

  @override
  void draw(Canvas canvas, Paint paint) {
    final card = rrect;
    if (card == null) {
      canvas.drawRect(rect, paint);
    } else {
      canvas.drawRRect(card, paint);
    }
  }

  @override
  bool addShapeTo(Flut5ShapeMesh mesh, Paint paint) {
    final card = rrect;
    return card == null ? mesh.addRect(rect, paint) : mesh.addCard(card, paint);
  }
}
