import 'dart:typed_data';
import 'dart:ui';

import '../flut5_glyph_grid.dart';
import '../flut5_render_item.dart';
import '../flut5_shape_mesh.dart';

/// A filled shape on a canvas that is scaled and turned for it alone.
///
/// The queue only builds this on the web. There a turned ellipse, rounded
/// rect or pie drawn this way goes to the same op as an upright one, while
/// the outline turned beforehand has to go through a path: 5,000 ellipses
/// take 11 ms a frame on CanvasKit instead of 23 ms as a path each, or 30 to
/// 39 ms merged into one.
class TurnedRenderItem(
  /// The shape in its own coordinates.
  final Flut5RenderItem shape,

  /// Cosine and sine of the turn, times the scale.
  final double a,
  final double b,

  /// Where the shape's origin goes.
  final double dx,
  final double dy,
) extends Flut5RenderItem {
  // The canvas reads the matrix at once, so every item can share one.
  static final Float64List _matrix = Float64List(16)
    ..[10] = 1
    ..[15] = 1;

  @override
  late final Rect? bounds = _turned(shape.bounds);

  @override
  bool get keepsCanvasTransform => true;

  @override
  bool get isFromSharpImage => shape.isFromSharpImage;

  Rect? _turned(Rect? box) {
    if (box == null) return null;
    final center = box.center;
    final x = a * center.dx - b * center.dy + dx;
    final y = b * center.dx + a * center.dy + dy;
    final halfWidth = box.width.abs() / 2, halfHeight = box.height.abs() / 2;
    final reachX = a.abs() * halfWidth + b.abs() * halfHeight;
    final reachY = b.abs() * halfWidth + a.abs() * halfHeight;
    return Rect.fromLTRB(x - reachX, y - reachY, x + reachX, y + reachY);
  }

  /// The transform as a matrix, good until the next call on any item.
  Float64List get matrix => _matrix
    ..[0] = a
    ..[1] = b
    ..[4] = -b
    ..[5] = a
    ..[12] = dx
    ..[13] = dy;

  @override
  void execute(Canvas canvas) => _onTurned(canvas, shape.execute);

  void _onTurned(Canvas canvas, void Function(Canvas canvas) draw) {
    canvas.save();
    canvas.transform(matrix);
    // What the shape reads of the canvas is only true for the shape.
    Flut5GlyphGrid.beforeItem(false);
    draw(canvas);
    canvas.restore();
  }

  @override
  int addRestToMesh(Flut5ShapeMesh mesh) {
    mesh.enter(a, b, dx, dy);
    final saves = shape.addRestToMesh(mesh);
    mesh.leave();
    return saves;
  }

  @override
  void executeUnderRest(Canvas canvas) =>
      _onTurned(canvas, shape.executeUnderRest);

  @override
  int addToMesh(Flut5ShapeMesh mesh) {
    // Besides the shape, it saves turning the canvas and back.
    mesh.enter(a, b, dx, dy);
    final saves = shape.addToMesh(mesh);
    mesh.leave();
    return saves == 0 ? 0 : saves + 1;
  }
}
