import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import '../flut5_render_item.dart';
import '../flut5_shape_mesh.dart';

/// Points or lines in the order they were drawn, whatever paints they take
/// turns with.
///
/// Elsewhere the queue looks for points of one paint that can share a canvas
/// call without changing what lies on top of what. A mesh takes all of them in
/// one call as they are, so the search would be for nothing: it took a third of
/// the time of a sketch with 20,000 points of many colours.
class PaintRunsRenderItem(
  /// The `(x, y)` pairs of points, or of both ends of lines.
  final Float32List coords,

  /// [PointMode.points] or [PointMode.lines].
  final PointMode mode,

  /// The runs of one paint each.
  final List<PaintRun> runs,
) extends Flut5RenderItem {
  @override
  late final Rect? bounds = _bounds();

  @override
  bool get keepsCanvasTransform => true;

  int get _numbersPerMark => mode == PointMode.points ? 2 : 4;

  Rect? _bounds() {
    double left = double.infinity, top = double.infinity;
    double right = double.negativeInfinity, bottom = double.negativeInfinity;
    var start = 0;
    for (final run in runs) {
      final reach = run.paint.strokeWidth * math.sqrt1_2;
      for (var i = start; i < run.end; i += 2) {
        final x = coords[i], y = coords[i + 1];
        left = math.min(left, x - reach);
        top = math.min(top, y - reach);
        right = math.max(right, x + reach);
        bottom = math.max(bottom, y + reach);
      }
      start = run.end;
    }
    return left > right ? null : Rect.fromLTRB(left, top, right, bottom);
  }

  /// Draws each run as the queue would have drawn it by itself.
  @override
  void execute(Canvas canvas) {
    var start = 0;
    for (final run in runs) {
      final fill = run.fill;
      if (fill == null || run.end - start > _numbersPerMark) {
        canvas.drawRawPoints(
          mode,
          Float32List.sublistView(coords, start, run.end),
          run.paint,
        );
      } else if (mode == PointMode.points) {
        canvas.drawCircle(
          Offset(coords[start], coords[start + 1]),
          run.paint.strokeWidth / 2,
          fill,
        );
      } else {
        canvas.drawRect(_rectAt(start, run.paint.strokeWidth / 2), fill);
      }
      start = run.end;
    }
  }

  /// The rect that the upright line at [start] is the middle of.
  Rect _rectAt(int start, double half) {
    final x1 = coords[start], y1 = coords[start + 1];
    final x2 = coords[start + 2], y2 = coords[start + 3];
    return y1 == y2
        ? Rect.fromLTRB(x1, y1 - half, x2, y1 + half)
        : Rect.fromLTRB(x1 - half, y1, x1 + half, y2);
  }

  @override
  int addToMesh(Flut5ShapeMesh mesh) {
    final coords = this.coords, numbersPerMark = _numbersPerMark;
    final isPoints = mode == PointMode.points;
    var start = 0, saves = 0;
    for (var i = 0; i < runs.length; i++) {
      final run = runs[i], end = run.end, paint = run.paint;
      final bool isAdded;
      if (!isPoints) {
        isAdded = run.fill != null && end - start == numbersPerMark
            ? mesh.addRect(_rectAt(start, paint.strokeWidth / 2), run.fill!)
            : mesh.addLines(coords, paint, start, end);
      } else if (paint.strokeCap == StrokeCap.round) {
        isAdded = mesh.addCircles(
          coords,
          paint.strokeWidth / 2,
          paint,
          start,
          end,
        );
      } else {
        isAdded = mesh.addSquares(coords, paint.strokeWidth, paint, start, end);
      }
      if (!isAdded) return 0;
      saves += Flut5ShapeMesh.callsFor((end - start) ~/ numbersPerMark);
      start = end;
    }
    return saves;
  }
}

/// Points or lines of one [paint] in a [PaintRunsRenderItem].
class PaintRun(
  final Paint paint,

  /// The fill of the circles or rects that these stand for, if they do.
  final Paint? fill,

  /// Where the next run starts in the coordinates.
  final int end,
);
