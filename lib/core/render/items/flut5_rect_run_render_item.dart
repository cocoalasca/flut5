import 'dart:typed_data';
import 'dart:ui';

import '../flut5_render_item.dart';
import '../flut5_shape_mesh.dart';

/// A batch of filled rects that share one width, drawn in a single
/// [Canvas.drawRawPoints] call: as thick lines, or squares as square points.
///
/// A line with flat ends, as thick as the rect is wide, covers exactly the
/// rect, at any angle. A point with square ends covers a square that isn't
/// turned. The queue only builds this on the web, where Skia turns each line
/// and each point into the same rectangle op as a rect and blends it on its
/// own. Measured on CanvasKit, upright rects are byte-identical to one
/// `drawRect` each, and 5,000 of them take 2.5–3.0 ms a frame instead of
/// 9.3 ms, or 12–22 ms as one merged path. Squares take 9 to 20 % less as
/// points than as lines, for each of which Skia works out a rect first.
class RectRunRenderItem(
  /// The `(x, y)` pairs of both ends of each rect's middle line, or of the
  /// centre of each square.
  final Float32List points,

  /// [PointMode.lines], or [PointMode.points] for squares.
  final PointMode mode,

  /// The fill as a stroke, as wide as the rects, with flat caps for lines and
  /// square ones for points.
  final Paint strokePaint,

  /// The box of every rect in the run.
  @override final Rect bounds,
) extends Flut5RenderItem {
  @override
  bool get keepsCanvasTransform => true;

  @override
  void execute(Canvas canvas) {
    if (points.length == 4 && mode == PointMode.lines) {
      canvas.drawLine(
        Offset(points[0], points[1]),
        Offset(points[2], points[3]),
        strokePaint,
      );
      return;
    }
    canvas.drawRawPoints(mode, points, strokePaint);
  }

  @override
  int addToMesh(Flut5ShapeMesh mesh) {
    final isSquares = mode == PointMode.points;
    final isAdded = isSquares
        ? mesh.addSquares(points, strokePaint.strokeWidth, strokePaint)
        : mesh.addLines(points, strokePaint);
    if (!isAdded) return 0;
    return Flut5ShapeMesh.callsFor(points.length >> (isSquares ? 1 : 2));
  }
}
