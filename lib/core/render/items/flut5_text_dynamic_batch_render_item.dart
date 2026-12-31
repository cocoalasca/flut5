import 'package:flutter/widgets.dart';
import 'package:flut5/text/flut5_text_cache.dart';

import '../flut5_render_item.dart';
import '../flut5_shape_mesh.dart';

/// Coalesces consecutive plain `textDynamic` calls in one blend mode — across
/// strings, colours, sizes, translations, rotations, and uniform scales — into
/// batched `Canvas.drawRawAtlas` calls against [Flut5TextCache]'s glyph atlas.
class TextDynamicBatchRenderItem(
  final List<Flut5TextDynamicEntry> entries, {

  /// How all of it is blended: see [Flut5GlyphAtlasBlitter.canShareCalls].
  final BlendMode blendMode = BlendMode.srcOver,
}) extends Flut5RenderItem {
  @override
  late final Rect? bounds = _union((entry) => entry.layoutBounds());

  @override
  late final Rect? inkBounds = _union((entry) => entry.inkBounds());

  Rect? _union(Rect Function(Flut5TextDynamicEntry) boxOf) {
    Rect? union;
    for (var i = 0; i < entries.length; i++) {
      final box = boxOf(entries[i]);
      union = union == null ? box : union.expandToInclude(box);
    }
    return union;
  }

  @override
  bool get keepsCanvasTransform => true;

  @override
  bool get isFromSharpImage => true;

  @override
  int addToMesh(Flut5ShapeMesh mesh) =>
      mesh.isWorthAdding(_letterCount) ? mesh.canvas.record(this) : 0;

  int get _letterCount {
    var count = 0;
    for (final entry in entries) {
      count += entry.text.length;
    }
    return count;
  }

  @override
  void execute(Canvas canvas) {
    Flut5GlyphAtlasBlitter.instance.drawBatch(canvas, entries, blendMode);
  }
}
