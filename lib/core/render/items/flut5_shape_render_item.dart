import 'package:flutter/widgets.dart';

import '../../flut5_shadow.dart';
import '../flut5_render_item.dart';
import '../flut5_shape_mesh.dart';
import '../flut5_soft_fill.dart';

/// A shape with a fill, an outline and a shadow, each of them optional.
abstract class ShapeRenderItem(
  final Paint? fillPaint,
  final Paint? strokePaint, {
  final Flut5ShadowSpec? shadow,

  /// How the fill is drawn where it is blurred: the shadow's copy of it or,
  /// without a shadow, the fill itself. `null` if nothing is known of it.
  final Flut5SoftFill? soft,

  /// How much [fillPaint] blurs the fill by itself.
  final double fillBlur = 0,
}) extends Flut5RenderItem {
  /// Draws the shape with [paint], filled or as an outline.
  void draw(Canvas canvas, Paint paint);

  /// The shape as a path, or `null` if Impeller has a blur of its own for it.
  Path? get outline => null;

  /// Adds the shape to [mesh] the way [draw] draws it, and returns whether it
  /// could.
  bool addShapeTo(Flut5ShapeMesh mesh, Paint paint) => false;

  @override
  int addToMesh(Flut5ShapeMesh mesh) {
    if (shadow != null || soft != null) return 0;
    final fill = fillPaint, stroke = strokePaint;
    if (fill != null && !addShapeTo(mesh, fill)) return 0;
    if (stroke != null && !addShapeTo(mesh, stroke)) return 0;
    return (fill == null ? 0 : 1) + (stroke == null ? 0 : 1);
  }

  @override
  bool get keepsCanvasTransform => true;

  @override
  void execute(Canvas canvas) {
    final shadow = this.shadow, fill = fillPaint, stroke = strokePaint;
    if (shadow != null) {
      shadow.paintShape(
        canvas,
        fill,
        stroke,
        (paint) => _fill(canvas, paint, soft),
      );
    }
    if (fill != null) _fill(canvas, fill, shadow == null ? soft : null);
    if (stroke != null) draw(canvas, stroke);
  }

  void _fill(Canvas canvas, Paint paint, Flut5SoftFill? soft) {
    if (paint.maskFilter == null || paint.style == PaintingStyle.stroke) {
      draw(canvas, paint);
      return;
    }
    switch (soft ?? Flut5SoftFill.real) {
      case final Flut5SoftStandIn standIn:
        standIn.paint(canvas, paint);
      case Flut5SoftAsIs():
        draw(canvas, paint);
      case Flut5SoftPath(:final blur):
        final path = Flut5SoftFill.onImpeller ? outline : null;
        if (path == null) {
          draw(canvas, paint);
          return;
        }
        if (blur != null) paint = Paint.from(paint)..maskFilter = blur;
        canvas.drawPath(Flut5SoftFill.outlined(path), paint);
    }
  }
}
