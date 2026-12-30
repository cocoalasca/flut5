import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../flut5_render_item.dart';
import '../flut5_shape_mesh.dart';
import '../../flut5_shadow.dart';

/// Blits [src] out of a decoded bitmap into [dst].
///
/// A bitmap is a GPU texture op, so — like text — it cannot merge into the
/// queue's shared [Path] batch. It is queued as its own item, with the
/// folded translate already baked into [dst] by
/// `Flut5RenderQueue.appendImage`, so surrounding shapes keep batching.
class ImageRenderItem({
  /// The bitmap to sample. Owned by the `Flut5Image` that queued it, which
  /// checks it is not disposed before enqueuing.
  required final ui.Image image,

  /// Source rectangle in image pixels.
  required final Rect src,

  /// Destination rectangle in canvas coordinates.
  required final Rect dst,

  /// Compositing mode captured from the engine at queue time, so `blendMode()`
  /// applies to images exactly as it does to shapes and text.
  required final BlendMode blendMode,

  /// Drop shadow cast beneath the image, or `null` for none.
  final Flut5ShadowSpec? shadow,

  /// Optional multiplicative tint colour (mirrors p5's `tint()`).
  final Color? tint,

  /// Sampling quality for this bitmap blit.
  final FilterQuality filterQuality = FilterQuality.medium,
}) extends Flut5RenderItem {
  /// Shared blit paint, reconfigured in place each draw — the same pattern as
  /// `TextRenderItem`'s tint paint, so a frame full of images allocates no
  /// [Paint]s.
  ///
  /// [FilterQuality.medium] matches Flutter's own `paintImage` default: it
  /// keeps a downscaled photo from aliasing, and costs nothing extra at 1:1.
  static final Paint _blitPaint = Paint()..filterQuality = FilterQuality.medium;
  static Color? _cachedTintColor;
  static ColorFilter? _cachedTintFilter;

  static ColorFilter? _tintFilterFor(Color? color) {
    if (color == null) return null;
    if (identical(_cachedTintColor, color) || _cachedTintColor == color) {
      return _cachedTintFilter;
    }
    _cachedTintColor = color;
    return _cachedTintFilter = ColorFilter.mode(color, BlendMode.modulate);
  }

  @override
  Rect? get bounds => dst;

  @override
  bool get keepsCanvasTransform => true;

  @override
  bool get isFromSharpImage =>
      filterQuality == FilterQuality.none || filterQuality == FilterQuality.low;

  @override
  int addToMesh(Flut5ShapeMesh mesh) {
    if (shadow != null || !mesh.takesMode(blendMode)) return 0;
    final color = tint?.toARGB32() ?? 0xFFFFFFFF;
    return mesh.addImage(image, src, dst, color, filterQuality) ? 1 : 0;
  }

  @override
  void execute(Canvas canvas) {
    shadow?.paintImage(canvas, image, src, dst);
    _blitPaint
      ..blendMode = blendMode
      ..filterQuality = filterQuality
      ..colorFilter = _tintFilterFor(tint);
    canvas.drawImageRect(image, src, dst, _blitPaint);
  }
}
