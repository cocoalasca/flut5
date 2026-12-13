import 'package:flutter/widgets.dart';

import '../flut5_render_item.dart';
import '../flut5_soft_fill.dart';

/// A line or a point under `blur()`, drawn as what stands in for it instead of
/// through a layer of its own.
class SoftStrokeRenderItem(
  final Flut5SoftStandIn standIn,

  /// Fills with the colour of the stroke, blurred.
  final Paint paint,

  /// The box of the line or point, without its width.
  final Rect box, {

  /// How far the stroke and its blur reach out of [box].
  required final double reach,
}) extends Flut5RenderItem {
  @override
  Rect? get bounds => box;

  @override
  Rect? get inkBounds => box.inflate(reach);

  @override
  bool get keepsCanvasTransform => true;

  @override
  void execute(Canvas canvas) => standIn.paint(canvas, paint);
}
