import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import '../flut5_shape_mesh.dart';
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
}) extends ShapeRenderItem {
  /// Memoized — the path is immutable once queued, and bounds may be read
  /// repeatedly (e.g. overlapping `contentBoundsFrom` walks).
  @override
  late final Rect? bounds = path.getBounds();

  @override
  Path get outline => path;

  @override
  void draw(Canvas canvas, Paint paint) =>
      canvas.drawPath(Flut5TracedPath.realOf(path), paint);

  @override
  bool addShapeTo(Flut5ShapeMesh mesh, Paint paint) {
    final corners = this.corners, path = this.path;
    if (corners != null) return mesh.addPolygon(corners, paint);
    return path is Flut5TracedPath && mesh.addPath(path, paint);
  }
}
