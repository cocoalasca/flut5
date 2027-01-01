import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import '../flut5_blurred_shape.dart';
import '../flut5_shape_mesh.dart';
import '../flut5_soft_stamps.dart';
import '../flut5_traced_path.dart';
import 'flut5_shape_render_item.dart';

class PathRenderItem(
  final Path path,
  super.fillPaint,
  super.strokePaint, {
  super.shadow,
  super.soft,
  super.fillBlur,

  /// The corners as `x, y` pairs, if [path] is a single closed polygon and a
  /// [Flut5ShapeMesh] could take it.
  final Float32List? corners,

  /// Whether there may be corners under 90 degrees in it, whose outline reaches
  /// far out.
  var bool hasSharpCorners = true,
}) extends ShapeRenderItem {
  /// Memoized — the path is immutable once queued, and bounds may be read
  /// repeatedly (e.g. overlapping `contentBoundsFrom` walks).
  @override
  late final Rect? bounds = path.getBounds();

  @override
  Path get outline => Flut5TracedPath.realOf(path);

  @override
  Flut5BlurredShape? get blurredShape {
    final corners = this.corners;
    return corners == null ? null : Flut5BlurredShape.ofCorners(corners);
  }

  @override
  Flut5SoftLook? get look {
    final corners = this.corners, path = this.path;
    if (corners != null) return Flut5SoftLook.polygon(7, corners);
    return path is Flut5TracedPath ? path.look : null;
  }

  /// The queue fills its paths anew in every frame.
  @override
  PathRenderItem get kept => PathRenderItem(
    Path.from(Flut5TracedPath.realOf(path)),
    fillPaint,
    strokePaint,
    shadow: shadow,
    soft: soft,
    fillBlur: fillBlur,
    hasSharpCorners: hasSharpCorners,
  );

  /// The canvas goes from corner to corner, too.
  @override
  int get calls {
    final path = this.path;
    return path is Flut5TracedPath
        ? Flut5ShapeMesh.callsFor(path.pointCount)
        : 1;
  }

  @override
  PathRenderItem repainted(Paint? fill, Paint? stroke) => PathRenderItem(
    path,
    fill,
    stroke,
    shadow: fill == null ? null : shadow,
    soft: soft,
    fillBlur: fillBlur,
    corners: corners,
    hasSharpCorners: hasSharpCorners,
  );

  /// The same shape for when its shadow is drawn already.
  PathRenderItem get withoutShadow => PathRenderItem(
    path,
    fillPaint,
    strokePaint,
    corners: corners,
    hasSharpCorners: hasSharpCorners,
  );

  @override
  void draw(Canvas canvas, Paint paint) =>
      canvas.drawPath(Flut5TracedPath.realOf(path), paint);

  @override
  bool addShapeTo(Flut5ShapeMesh mesh, Paint paint) {
    final corners = this.corners, path = this.path;
    if (path is! Flut5TracedPath) {
      return corners != null && mesh.addPolygon(corners, paint);
    }
    // It is drawn as a whole: what is filled goes where the outline has to go.
    final stroke = strokePaint;
    if (path.hasFacets && stroke != null && mesh.refusesFacetLines(stroke)) {
      return false;
    }
    if (mesh.addKeptFigure(path, corners, paint)) return true;
    return corners != null
        ? mesh.addPolygon(corners, paint)
        : mesh.addPath(path, paint);
  }
}
