import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../flut5_shadow.dart';
import 'flut5_paint_bounds.dart';
import 'flut5_placement.dart';
import 'flut5_render_item.dart';
import 'flut5_scope_pass.dart';
import 'flut5_scope_passes.dart';
import 'flut5_soft_fill.dart';
import 'items/flut5_blur_render_item.dart';
import 'items/flut5_path_render_item.dart';
import 'items/flut5_scope_marker_render_item.dart';
import 'items/flut5_transform_render_item.dart';

/// Gives the soft shadows of large outlines and fills a blur scope each, before
/// the items of a frame are drawn.
///
/// Skia blurs a shape it has no formula for by drawing it as a mask first, and it
/// draws a path that is larger than a tile of its atlas on the CPU, pixel by
/// pixel over all of its box: 0.7 ms for an outline across the canvas, 3 ms for
/// a batch of 100 cards, which is one such path too. A blur scope draws the same
/// shapes with the GPU, on larger pixels if the blur is wide.
///
/// There is no limit to how many: each takes less time than the mask it
/// replaces. Sixty outlines, half as wide as the canvas and one over the other,
/// took a browser 40 ms and take it 25.
///
/// The picture stays the same: nothing is covered twice with one opaque colour,
/// so what is blurred is the same as that mask, and the layer has the opacity of
/// the shadow.
abstract final class Flut5ShadowLayers() {
  /// Smaller ones are kept as stamps or fit into the atlas.
  static const double _leastPixels = 512;

  static bool get _isUsed => Flut5ScopePasses.usesLayers;

  /// Puts scopes in place of shadows in [items]. There are [pixelRatio] pixels in
  /// a unit of the canvas. Returns how many there are.
  static int open(List<Flut5RenderItem> items, {required double pixelRatio}) {
    if (!_isUsed) return 0;
    List<Flut5RenderItem>? drawn;
    var count = 0, depth = 0;
    var now = Flut5Placement.none;
    final saved = <Flut5Placement>[];
    for (var at = 0; at < items.length; at++) {
      final item = items[at];
      if (item is TransformRenderItem) {
        now = now.changedBy(item, saved);
      } else if (item is ScopeMarkerRenderItem) {
        depth += item.begins ? 1 : -1;
      } else if (depth == 0 && item is PathRenderItem) {
        final shadow = item.shadow, scale = now.evenScale;
        if (shadow != null &&
            scale != null &&
            _suits(item, shadow, scale * pixelRatio)) {
          drawn ??= items.sublist(0, at);
          _add(drawn, item, shadow);
          count++;
          continue;
        }
      }
      drawn?.add(item);
    }
    if (drawn != null) {
      items
        ..clear()
        ..addAll(drawn);
    }
    return count;
  }

  static bool _suits(
    PathRenderItem item,
    Flut5ShadowSpec shadow,
    double scale,
  ) {
    final box = item.bounds;
    // What is grown by a spread is drawn twice and shows that.
    final isPlain = item.fillPaint == null
        ? item.strokePaint != null
        : shadow.spread == 0 && item.soft is! Flut5SoftStandIn;
    return isPlain &&
        shadow.blur > 0 &&
        box != null &&
        box.isFinite &&
        (box.longestSide + 6 * shadow.sigma) * scale >= _leastPixels;
  }

  static void _add(
    List<Flut5RenderItem> drawn,
    PathRenderItem item,
    Flut5ShadowSpec shadow,
  ) {
    final sigma = shadow.sigma, offset = shadow.offset;
    final isFilled = item.fillPaint != null;
    final solid =
        Paint.from(
            isFilled
                ? shadow.fillPaint
                : shadow.strokeShadowPaint(item.strokePaint!),
          )
          ..color = shadow.color.withValues(alpha: 1)
          ..maskFilter = null;
    final isMoved = offset != Offset.zero;
    if (isMoved) {
      drawn
        ..add(TransformRenderItem.push())
        ..add(TransformRenderItem.translate(offset.dx, offset.dy));
    }
    final reach = isFilled
        ? 0.0
        : flut5StrokeReach(solid, solid.strokeWidth, sharp: true);
    drawn
      ..add(
        BlurBeginRenderItem(
          Flut5ScopePass.blurPaint(sigma, opacity: shadow.color.a),
          sigma: sigma,
        )..contentBounds = item.bounds!.inflate(math.max(reach, 1)),
      )
      ..add(
        PathRenderItem(
          item.path,
          isFilled ? solid : null,
          isFilled ? null : solid,
          corners: item.corners,
          hasSharpCorners: item.hasSharpCorners,
        ),
      )
      ..add(BlurEndRenderItem());
    if (isMoved) drawn.add(TransformRenderItem.pop());
    drawn.add(item.withoutShadow);
  }
}
