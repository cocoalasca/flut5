import 'package:flutter/widgets.dart';

import '../flut5_render_item.dart';
import '../flut5_soft_fill.dart';
import '../../flut5_shadow.dart';

class EllipseRenderItem(
  final Rect rect,
  final Paint? fillPaint,
  final Paint? strokePaint, {
  final Flut5ShadowSpec? shadow,

  /// Whether a blur of the fill comes out right as an oval. `false` when
  /// unknown, which is always safe — see [Flut5SoftFill].
  final bool blursAsIs = false,
}) extends Flut5RenderItem {
  @override
  Rect? get bounds => rect;

  @override
  bool get keepsCanvasTransform => true;

  @override
  void execute(Canvas canvas) {
    final s = shadow;
    if (s != null) {
      s.paintShape(canvas, fillPaint, strokePaint, (p) => _draw(canvas, p));
    }
    if (fillPaint != null) _draw(canvas, fillPaint!);
    if (strokePaint != null) canvas.drawOval(rect, strokePaint!);
  }

  void _draw(Canvas canvas, Paint paint) {
    if (blursAsIs || !Flut5SoftFill.blurs(paint)) {
      canvas.drawOval(rect, paint);
    } else {
      canvas.drawPath(Flut5SoftFill.outline(Path()..addOval(rect)), paint);
    }
  }
}
