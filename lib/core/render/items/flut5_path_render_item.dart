import 'package:flutter/widgets.dart';

import '../flut5_render_item.dart';
import '../flut5_soft_fill.dart';
import '../../flut5_shadow.dart';

class PathRenderItem(
  final Path path,
  final Paint? fillPaint,
  final Paint? strokePaint, {
  final Flut5ShadowSpec? shadow,

  /// Whether a blur of the fill comes out right with [path] as it is. `false`
  /// when unknown, which is always safe — see [Flut5SoftFill].
  final bool blursAsIs = false,
}) extends Flut5RenderItem {
  /// Memoized — the path is immutable once queued, and bounds may be read
  /// repeatedly (e.g. overlapping `contentBoundsFrom` walks).
  @override
  late final Rect? bounds = path.getBounds();

  @override
  bool get keepsCanvasTransform => true;

  @override
  void execute(Canvas canvas) {
    final s = shadow;
    if (s != null) {
      s.paintShape(canvas, fillPaint, strokePaint, (p) => _draw(canvas, p));
    }
    if (fillPaint != null) _draw(canvas, fillPaint!);
    if (strokePaint != null) canvas.drawPath(path, strokePaint!);
  }

  void _draw(Canvas canvas, Paint paint) => canvas.drawPath(
    blursAsIs || !Flut5SoftFill.blurs(paint)
        ? path
        : Flut5SoftFill.outline(path),
    paint,
  );
}
