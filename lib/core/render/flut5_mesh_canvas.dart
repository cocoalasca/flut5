import 'dart:typed_data';
import 'dart:ui';

import '../../text/flut5_glyph_tint.dart';
import 'flut5_glyph_grid.dart';
import 'flut5_render_item.dart';
import 'flut5_shape_mesh.dart';

/// Stands in for a canvas while an item with images or text is drawn, and puts
/// what comes of it into a [Flut5ShapeMesh] as sprites.
///
/// That way whatever finds the places for glyphs and picks their rasters does
/// so for a mesh too. Anything that isn't a plain sprite makes it [fail]; the
/// item then has to be drawn on the real canvas.
class Flut5MeshCanvas(final Flut5ShapeMesh _mesh) implements Canvas {
  final Float64List _transform = Float64List(16)
    ..[10] = 1
    ..[15] = 1;
  int _calls = 0;
  bool _hasFailed = false;

  /// Says where the real canvas would draw: its x axis points along
  /// ([xx], [yx]) on the screen and its y axis along ([xy], [yy]).
  void place(double xx, double yx, double xy, double yy, double dx, double dy) {
    _transform
      ..[0] = xx
      ..[1] = yx
      ..[4] = xy
      ..[5] = yy
      ..[12] = dx
      ..[13] = dy;
  }

  /// Has [item] draw here. Returns how many canvas calls that would have
  /// taken, or 0 if the mesh can't take all of it.
  int record(Flut5RenderItem item) {
    _calls = 0;
    _hasFailed = false;
    Flut5GlyphGrid.beforeItem(false);
    item.execute(this);
    Flut5GlyphGrid.beforeItem(false);
    return _hasFailed ? 0 : _calls;
  }

  /// Gives up on the item. Told by those that know what comes next is no
  /// sprite and takes long to prepare.
  void fail() => _hasFailed = true;

  /// Whether an item had to be given up since this was last asked.
  bool takeFailure() {
    final hasFailed = _hasFailed;
    _hasFailed = false;
    return hasFailed;
  }

  @override
  Float64List getTransform() => _transform;

  @override
  void drawRawAtlas(
    Image atlas,
    Float32List rstTransforms,
    Float32List rects,
    Int32List? colors,
    BlendMode? blendMode,
    Rect? cullRect,
    Paint paint,
  ) {
    if (_hasFailed) return;
    if (!_isPlain(paint) ||
        colors != null && blendMode != BlendMode.modulate ||
        !_mesh.addSprites(
          atlas,
          rstTransforms,
          rects,
          colors,
          paint.filterQuality,
        )) {
      _hasFailed = true;
      return;
    }
    _calls++;
  }

  @override
  void drawImageRect(Image image, Rect src, Rect dst, Paint paint) {
    if (_hasFailed) return;
    // The tint of a text's raster. Of other colour filters nothing is known.
    final tint = Flut5GlyphTint.colorOf(paint);
    if (tint == null ||
        !_mesh.takesMode(paint.blendMode) ||
        paint.maskFilter != null ||
        paint.imageFilter != null ||
        !_mesh.addRaster(
          image,
          src,
          dst,
          tint.toARGB32(),
          paint.filterQuality,
        )) {
      _hasFailed = true;
      return;
    }
    _calls++;
  }

  bool _isPlain(Paint paint) =>
      _mesh.takesMode(paint.blendMode) &&
      paint.colorFilter == null &&
      paint.maskFilter == null &&
      paint.imageFilter == null &&
      paint.color.a == 1;

  @override
  void noSuchMethod(Invocation invocation) => _hasFailed = true;
}
