import 'dart:typed_data';
import 'dart:ui';

import '../flut5_render_item.dart';

/// A batch of filled rects that share one width, drawn as thick line segments
/// in a single [Canvas.drawRawPoints] call.
///
/// A segment with flat ends, stroked as wide as the rect, covers exactly the
/// rect, at any angle. The queue only builds this on the web, where Skia
/// turns each segment into the same rectangle op as a rect and blends it on
/// its own. Measured on CanvasKit, upright rects are byte-identical to one
/// `drawRect` each, and 5,000 of them take 2.5–3.0 ms a frame instead of
/// 9.3 ms, or 12–22 ms as one merged path.
class RectRunRenderItem(
  /// The rects' middle lines: the `(x, y)` pairs of both ends for each.
  final Float32List segments,

  /// The fill, as a line paint: stroke width of the rects' width, flat caps.
  final Paint segmentPaint,

  /// The box of every rect in the run.
  @override final Rect bounds,
) extends Flut5RenderItem {
  @override
  bool get keepsCanvasTransform => true;

  @override
  void execute(Canvas canvas) {
    if (segments.length == 4) {
      canvas.drawLine(
        Offset(segments[0], segments[1]),
        Offset(segments[2], segments[3]),
        segmentPaint,
      );
      return;
    }
    canvas.drawRawPoints(PointMode.lines, segments, segmentPaint);
  }
}
