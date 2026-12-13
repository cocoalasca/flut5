import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../text/flut5_text_cache.dart';
import '../flut5_shadow.dart';
import 'flut5_render_item.dart';
import 'items/flut5_arc_render_item.dart';
import 'items/flut5_blur_render_item.dart';
import 'items/flut5_circle_run_render_item.dart';
import 'items/flut5_image_render_item.dart';
import 'items/flut5_line_render_item.dart';
import 'items/flut5_multi_line_render_item.dart';
import 'items/flut5_multi_point_render_item.dart';
import 'items/flut5_path_render_item.dart';
import 'items/flut5_rect_outline_render_item.dart';
import 'items/flut5_rect_run_render_item.dart';
import 'items/flut5_shape_render_item.dart';
import 'items/flut5_turned_render_item.dart';

/// Everything [item] can paint, in its own coordinates: its geometry grown by
/// its stroke's reach, its shadow's offset, spread and halo, and [aa] for edge
/// anti-aliasing. `null` when the extent isn't known up front, as with paints
/// that carry their own filters, so callers must assume it paints anywhere.
///
/// Used wherever a draw may be left out or a layer bounded because of where
/// the draw lands, so it errs on the large side.
Rect? flut5PaintBounds(Flut5RenderItem item, double aa) {
  if (item is BlurRenderItem) return item.paintBounds(aa);
  final ink = item.inkBounds;
  if (ink != null) return ink.inflate(aa);
  final parts = switch (item) {
    ShapeRenderItem(:final fillPaint, :final strokePaint, :final shadow) => (
      item.bounds,
      fillPaint,
      strokePaint,
      shadow,
    ),
    RectOutlineRenderItem(:final fillPaint, :final strokePaint) => (
      item.bounds,
      fillPaint,
      strokePaint,
      null,
    ),
    LineRenderItem(:final strokePaint, :final shadow) => (
      item.bounds,
      null,
      strokePaint,
      shadow,
    ),
    MultiLineRenderItem(:final linePaint, :final shadow) => (
      item.bounds,
      null,
      linePaint,
      shadow,
    ),
    MultiPointRenderItem(:final pointPaint, :final shadow) => (
      item.bounds,
      null,
      pointPaint,
      shadow,
    ),
    ImageRenderItem(:final dst, :final shadow) => (dst, null, null, shadow),
    CircleRunRenderItem() ||
    RectRunRenderItem() ||
    TurnedRenderItem() => (item.bounds, null, null, null),
    _ => null,
  };
  if (parts == null) return null;
  final (geometry, fill, stroke, shadow) = parts;
  if (geometry == null) return null;
  final fillBlur = item is ShapeRenderItem ? item.fillBlur : 0.0;
  if (_hasFilter(stroke) || (fillBlur == 0 && _hasFilter(fill))) return null;
  final box = Rect.fromLTRB(
    math.min(geometry.left, geometry.right),
    math.min(geometry.top, geometry.bottom),
    math.max(geometry.left, geometry.right),
    math.max(geometry.top, geometry.bottom),
  );
  final sharp = item is PathRenderItem || item is ArcRenderItem;
  final reach = stroke == null
      ? fillBlur * 3
      : flut5StrokeReach(stroke, stroke.strokeWidth, sharp: sharp);
  var result = box.inflate(reach + aa);
  if (shadow != null) {
    // The shadow redraws the shape shifted by its offset, spread by a stroke
    // of twice the spread (or a stroke that much wider), then blurred.
    final spreadReach = stroke == null
        ? shadow.spread * math.sqrt2
        : flut5StrokeReach(
            stroke,
            stroke.strokeWidth + shadow.spread * 2,
            sharp: sharp,
          );
    final halo = shadow.blur > 0
        ? 3 * Shadow.convertRadiusToSigma(shadow.blur)
        : 0.0;
    result = result.expandToInclude(
      box
          .shift(shadow.offset)
          .inflate(math.max(reach, spreadReach) + halo + aa),
    );
  }
  return result;
}

bool _hasFilter(Paint? paint) =>
    paint != null && (paint.maskFilter != null || paint.imageFilter != null);

/// How far a stroke of [width] painted with [stroke] can reach past the
/// outline: half its width, out to the corner of a square cap or of a right
/// angle. At a [sharp] corner, one under 90 degrees, out to a miter's tip.
double flut5StrokeReach(Paint stroke, double width, {bool sharp = false}) =>
    width /
    2 *
    (sharp && stroke.strokeJoin == StrokeJoin.miter ? _miterLimit : math.sqrt2);

/// How far a miter's tip may be from its corner, in halves of the stroke's
/// width. The default of a [Paint], which sketches can't change. It isn't read
/// from the paint because native Flutter answers 0 for it.
const double _miterLimit = 4;

/// Everything a block of text can paint, in the coordinates of its layout
/// [box]: glyphs reaching past their line, a stroke, and a shadow's halo.
Rect flut5TextInkBox(
  Rect box,
  double fontSize,
  double strokeWidth,
  Flut5ShadowSpec? shadow,
) {
  final ink = box.inflate(
    fontSize * Flut5TextCache.verticalInkReach + strokeWidth * 2 + 2,
  );
  if (shadow == null) return ink;
  final halo = shadow.blur > 0
      ? 3 * Shadow.convertRadiusToSigma(shadow.blur)
      : 0.0;
  return ink.expandToInclude(
    ink.shift(shadow.offset).inflate(shadow.spread + halo),
  );
}
