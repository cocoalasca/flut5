import 'package:flutter/widgets.dart';

import '../flut5_render_item.dart';
import '../flut5_soft_fill.dart';
import '../../flut5_shadow.dart';

class RectRenderItem(
  final Rect rect,
  final RRect? rrect,
  final Paint? fillPaint,
  final Paint? strokePaint, {
  final Flut5ShadowSpec? shadow,

  /// Whether a blur of the fill comes out right as a rounded rect. `false`
  /// when unknown, which is always safe — see [Flut5SoftFill].
  final bool blursAsIs = false,
}) extends Flut5RenderItem {
  @override
  Rect? get bounds => rrect?.outerRect ?? rect;

  @override
  bool get keepsCanvasTransform => true;

  @override
  void execute(Canvas canvas) {
    final s = shadow;
    if (s != null) {
      s.paintShape(canvas, fillPaint, strokePaint, (p) => _draw(canvas, p));
    }
    if (fillPaint != null) _draw(canvas, fillPaint!);
    if (strokePaint != null) _draw(canvas, strokePaint!);
  }

  void _draw(Canvas canvas, Paint paint) {
    final card = rrect;
    if (card == null) {
      canvas.drawRect(rect, paint);
    } else if (blursAsIs ||
        !Flut5SoftFill.blurs(paint) ||
        Flut5SoftFill.hasEvenCorners(card)) {
      canvas.drawRRect(card, paint);
    } else {
      canvas.drawPath(Flut5SoftFill.outline(Path()..addRRect(card)), paint);
    }
  }
}
