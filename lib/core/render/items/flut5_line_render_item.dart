import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import '../flut5_render_item.dart';
import '../flut5_shape_mesh.dart';
import '../../flut5_shadow.dart';

class LineRenderItem(
  final Offset p1,
  final Offset p2,
  final Paint? strokePaint, {
  final Flut5ShadowSpec? shadow,
}) extends Flut5RenderItem {
  @override
  Rect? get bounds => Rect.fromPoints(p1, p2);

  @override
  bool get keepsCanvasTransform => true;

  @override
  void execute(Canvas canvas) {
    final stroke = strokePaint;
    if (stroke == null) return;
    final shadow = this.shadow;
    if (shadow != null) {
      final line = Float32List.fromList([p1.dx, p1.dy, p2.dx, p2.dy]);
      shadow.paintLines(canvas, line, stroke);
    }
    canvas.drawLine(p1, p2, stroke);
  }

  @override
  int addToMesh(Flut5ShapeMesh mesh) {
    final stroke = strokePaint;
    if (stroke == null || shadow != null) return 0;
    return mesh.addLine(p1.dx, p1.dy, p2.dx, p2.dy, stroke) ? 1 : 0;
  }
}
