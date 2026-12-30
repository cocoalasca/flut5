import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWasm, kIsWeb;
import 'package:flutter/widgets.dart';

import '../../../text/flut5_text_cache.dart';
import '../flut5_blur_layer.dart';
import '../flut5_blurred_figure.dart';
import '../flut5_blurred_shape.dart';
import '../flut5_glyph_grid.dart';
import '../flut5_paint_bounds.dart';
import '../flut5_render_item.dart';
import '../flut5_shape_mesh.dart';
import '../flut5_soft_fill.dart';
import '../flut5_soft_subject.dart';
import 'flut5_line_render_item.dart';
import 'flut5_marks_render_item.dart';
import 'flut5_scope_marker_render_item.dart';
import 'flut5_shape_render_item.dart';

/// Draws [items] blurred as one picture — the render-queue side of `blur()`.
///
/// Every draw made under `blur()` blurs on its own, the way Canvas 2D treats
/// every call under `ctx.filter = 'blur(…)'`. [items] holds more than one entry
/// only for a draw the queue splits into several items — a dashed shape's solid
/// fill and dashed stroke — which still blur together as one shape.
///
/// What always works is an offscreen layer that [layerPaint] blurs as it
/// composites. But a layer takes as long as some fifty plain shapes. So rects,
/// ellipses and lines are drawn by a shader that knows what the layer would
/// look like ([Flut5BlurredShape]). Other shapes with an outline come from an
/// image if they look the same from frame to frame, and so do labels
/// ([Flut5SoftSubject]).
///
/// Impeller sizes the layer from what is drawn into it, so there the layer
/// stays unbounded. Skia (web, and desktops without Impeller) does not: an
/// unbounded layer covers the whole canvas and is blurred whole, once per
/// blurred draw — measured 2.2 s for 300 blurred outlines on the CPU
/// rasterizer, 7.7 ms bounded. There the layer is bounded to what the items
/// paint ([_paintBounds]) plus the blur's own reach, which leaves the
/// picture unchanged.
class BlurRenderItem(
  final List<Flut5RenderItem> items,
  final Paint layerPaint, {

  /// The Gaussian sigma [layerPaint] blurs by, in the items' coordinates.
  final double sigma = 0,

  /// Where the shader's numbers are kept. Without it there are only layers.
  final Flut5BlurNumbers? numbers,

  /// The same as [items], for the shader that draws several shapes at once.
  /// [numbers] are for that one then.
  final Flut5BlurredFigure? figure,
}) extends Flut5RenderItem {
  @override
  late final Rect? bounds = figure?.box ?? _unionBounds(items);

  /// Whether layers need explicit bounds — false on Impeller.
  static final bool _boundLayers = !ui.ImageFilter.isShaderFilterSupported;

  /// Exposed to [Flut5RenderQueue] so Skia/Web blur scopes only compute
  /// content bounds when layer bounding is active.
  static bool get boundLayers => _boundLayers;

  @override
  bool get keepsCanvasTransform => true;

  @override
  bool get isFromSharpImage {
    for (final item in items) {
      if (item.isFromSharpImage) return true;
    }
    return false;
  }

  @override
  void execute(Canvas canvas) {
    if (_drawByShader(canvas) || _drawImage(canvas)) return;
    _drawInLayer(canvas);
  }

  /// The one thing to blur if it is a plain one, without a shadow.
  Flut5RenderItem? get _single => items.length == 1 ? items.first : null;

  /// Whether the GPU blends the draw as it is, without a look at the canvas.
  static bool _isSimple(BlendMode mode) =>
      mode == BlendMode.srcOver ||
      mode == BlendMode.plus ||
      mode == BlendMode.screen && !Flut5SoftFill.onImpeller;

  bool _drawByShader(Canvas canvas) {
    final numbers = this.numbers, mode = layerPaint.blendMode;
    if (numbers == null || !_isSimple(mode)) return false;
    final figure = this.figure;
    if (figure != null) {
      return figure.draw(
        canvas,
        numbers,
        sigma: sigma,
        mode: mode,
        opacity: layerPaint.color.a,
      );
    }
    final Flut5BlurredShape? shape;
    final Paint? fill, stroke;
    switch (_single) {
      case final ShapeRenderItem item when item.shadow == null:
        shape = item.blurredShape;
        fill = item.fillPaint;
        stroke = item.strokePaint;
      case LineRenderItem(
        :final p1,
        :final p2,
        :final strokePaint?,
        shadow: null,
      ):
        shape = Flut5BlurredShape.ofLine(p1, p2, strokePaint);
        // All a line has is what its stroke covers.
        fill = strokePaint;
        stroke = null;
      default:
        return false;
    }
    return shape != null &&
        shape.draw(
          canvas,
          numbers,
          fill: fill,
          stroke: stroke,
          sigma: sigma,
          mode: mode,
        );
  }

  /// What there may be an image of.
  late final Flut5SoftSubject? _subject =
      figure == null && _isSimple(layerPaint.blendMode)
      ? _single?.softSubject
      : null;

  bool _drawImage(Canvas canvas) {
    final subject = _subject;
    if (subject == null) return false;
    final scale = Flut5GlyphGrid.of(
      canvas,
      Flut5TextCache.instance.pixelRatio,
    ).devicePixelsPerUnit;
    final stamp = subject.stampAt(sigma, scale);
    if (stamp == null) return false;
    stamp.paint(
      canvas,
      subject.look,
      Offset.zero,
      subject.tint,
      layerPaint.blendMode,
    );
    return true;
  }

  @override
  int addToMesh(Flut5ShapeMesh mesh) {
    final item = _single;
    final hasShader =
        numbers != null && item is ShapeRenderItem && item.blurredShape != null;
    final subject = hasShader ? null : _subject;
    final stamp = subject?.stampAt(sigma, mesh.scale);
    return stamp != null &&
            mesh.addStamp(
              stamp,
              subject!.look,
              Offset.zero,
              subject.tint,
              layerPaint.blendMode,
            )
        ? 1
        : 0;
  }

  void _drawInLayer(Canvas canvas) {
    Flut5BlurLayer.open(
      canvas,
      _boundLayers ? _layerBounds(canvas) : null,
      layerPaint,
    );
    final text = _textInLayers;
    text?.openLayer();
    for (final item in items) {
      item.execute(canvas);
    }
    text?.closeLayer();
    Flut5BlurLayer.close(canvas);
  }

  /// The text that has to know when it is drawn into a layer, where a layer is
  /// only as large as what is drawn into it, whatever bounds it is given: on
  /// every engine but CanvasKit.
  static final Flut5GlyphAtlasBlitter? _textInLayers = kIsWeb && !kIsWasm
      ? null
      : Flut5GlyphAtlasBlitter.instance;

  /// The bounds of the layer. Anti-aliasing reaches up to a device pixel past
  /// the geometry, so two device pixels are added, measured in this canvas's
  /// units by its smallest scale.
  Rect? _layerBounds(Canvas canvas) {
    final minScale = _minCanvasScale(canvas);
    return minScale == null ? null : paintBounds(2 / minScale);
  }

  /// Everything [items] paint, with [aa] for edge anti-aliasing, and the blur
  /// spreads them over, or `null` when one of them can't say. A layer's bounds
  /// clip the blurred result too, so this reaches three sigmas past the paint,
  /// where Skia's kernel ends.
  Rect? paintBounds(double aa) {
    final figure = this.figure;
    if (figure != null) return figure.box.inflate(aa + 3 * sigma);
    Rect? result;
    for (final item in items) {
      final r = flut5PaintBounds(item, aa);
      if (r == null) return null;
      result = result == null ? r : result.expandToInclude(r);
    }
    return result?.inflate(3 * sigma);
  }
}

double? _minCanvasScale(Canvas canvas) {
  final m = canvas.getTransform();
  final a = m[0], b = m[1], c = m[4], d = m[5];
  final sum = a * a + b * b + c * c + d * d;
  final det = a * d - b * c;
  final root = math.sqrt(math.max(0.0, sum * sum - 4 * det * det));
  final minScale = math.sqrt(math.max(0.0, (sum - root) / 2));
  return (minScale > 1e-6 && minScale.isFinite) ? minScale : null;
}

Rect? _unionBounds(List<Flut5RenderItem> items) {
  Rect? result;
  for (final item in items) {
    final b = item.bounds;
    if (b == null) continue;
    result = result == null ? b : result.expandToInclude(b);
  }
  return result;
}

/// Opens a `beginBlur()` scope: everything up to the matching
/// [BlurEndRenderItem] draws into one layer that [layerPaint] blurs as a
/// whole when it closes.
class BlurBeginRenderItem(final Paint layerPaint, {final double sigma = 0})
    extends ScopeMarkerRenderItem {
  /// Paint bounds accumulated inside this scope (set on scope close on Skia/Web),
  /// in the coordinate space active at this item. `null` falls back to an
  /// unbounded layer unless [emptyScope] is true.
  Rect? contentBounds;

  /// Whether the scope contained zero paintable items (as distinct from a
  /// zero-area hairline whose geometry still inflates by stroke/AA/sigma).
  bool emptyScope = false;

  /// Whether there is a pixelate scope in this one.
  bool holdsPixelate = false;

  /// Whether something in it is one of [Flut5RenderItem.isFromSharpImage].
  bool holdsSharpImage = false;

  /// How small the smallest [MarksRenderItem] mark in it is, if there are so few
  /// shapes that blurring them takes longer than drawing them. `0` if not.
  double smallestOfFew = 0;

  /// Stands for [other] as well from now on, a scope that starts [offset] away
  /// from this one.
  void takeIn(BlurBeginRenderItem other, Offset offset) {
    final box = other.contentBounds!.shift(offset);
    contentBounds = contentBounds!.expandToInclude(box);
    holdsSharpImage |= other.holdsSharpImage;
    smallestOfFew = math.min(smallestOfFew, other.smallestOfFew);
  }

  @override
  bool get keepsCanvasTransform => true;

  @override
  void execute(Canvas canvas) {
    Flut5BlurLayer.open(
      canvas,
      BlurRenderItem._boundLayers ? layerBounds(canvas) : null,
      layerPaint,
    );
    noteLayerOpened();
  }

  /// Tells the text in the scope that it is drawn into a layer.
  void noteLayerOpened() => BlurRenderItem._textInLayers?.openLayer();
  void noteLayerClosed() => BlurRenderItem._textInLayers?.closeLayer();

  /// What the layer has to cover on [canvas], or `null` if that isn't known.
  Rect? layerBounds(Canvas canvas) {
    if (emptyScope) return Rect.zero;
    final content = contentBounds;
    if (content == null) return null;
    final minScale = _minCanvasScale(canvas);
    if (minScale == null) return null;
    // sqrt2 accounts for AA margin around rotated inner geometry.
    return content.inflate((2 * math.sqrt2) / minScale + 3 * sigma);
  }
}

/// Closes the innermost [BlurBeginRenderItem] scope.
class BlurEndRenderItem() extends ScopeMarkerRenderItem {
  @override
  bool get begins => false;

  @override
  void execute(Canvas canvas) {
    BlurRenderItem._textInLayers?.closeLayer();
    Flut5BlurLayer.close(canvas);
  }
}
