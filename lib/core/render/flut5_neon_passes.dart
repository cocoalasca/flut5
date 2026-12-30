import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/painting.dart';

import '../../text/flut5_letter_pass.dart';
import '../../text/flut5_text_cache.dart';
import 'flut5_neon_ink.dart';
import 'flut5_neon_look.dart';
import 'flut5_neon_marks.dart';
import 'flut5_render_item.dart';
import 'items/flut5_circle_render_item.dart';
import 'items/flut5_ellipse_render_item.dart';
import 'items/flut5_line_render_item.dart';
import 'items/flut5_marks_render_item.dart';
import 'items/flut5_multi_line_render_item.dart';
import 'items/flut5_multi_point_render_item.dart';
import 'items/flut5_path_render_item.dart';
import 'items/flut5_rect_outline_render_item.dart';
import 'items/flut5_rect_render_item.dart';
import 'items/flut5_shape_render_item.dart';
import 'items/flut5_text_dynamic_batch_render_item.dart';
import 'items/flut5_text_dynamic_render_item.dart';
import 'items/flut5_text_render_item.dart';

/// What the passes over a `beginNeon()` group have in common.
class Flut5NeonStrokes(
  final Flut5NeonLook look,
  final Flut5NeonInks _inks, {

  /// How many pixels there are in a unit of the group.
  required final double pixelRatio,
}) {
  final Map<MarksRenderItem, Flut5NeonMarks> _marks = Map.identity();

  Flut5NeonMarks marksOf(MarksRenderItem item) =>
      _marks[item] ??= Flut5NeonMarks(item);

  /// The ink for a [stroke] that the group shows [scale] times as large.
  Flut5NeonInk inkOf(Paint stroke, double scale) =>
      _inks.of(stroke, look, scale, pixelRatio * scale);

  /// The paint of the stroke in [item], or `null` if it has none.
  static Paint? strokeOf(Flut5RenderItem item) => switch (item) {
    ShapeRenderItem(:final strokePaint) => strokePaint,
    LineRenderItem(:final strokePaint) => strokePaint,
    MultiLineRenderItem(:final linePaint) => linePaint,
    MultiPointRenderItem(:final pointPaint) => pointPaint,
    RectOutlineRenderItem(:final strokePaint) => strokePaint,
    TextRenderItem(:final strokePaint) => strokePaint,
    TextDynamicRenderItem(:final strokePaint) => strokePaint,
    _ => null,
  };

  /// Whether the text [item] has an outline with a gradient that its paint
  /// doesn't know of.
  static bool hasTextGradient(Flut5RenderItem item) => switch (item) {
    TextRenderItem(:final strokeGradient) => strokeGradient != null,
    TextDynamicRenderItem(:final strokeGradient) => strokeGradient != null,
    _ => false,
  };

  /// Whether no corner of [item] reaches out further than that of a rect.
  static bool _isBlunt(Flut5RenderItem item) =>
      item is RectRenderItem ||
      item is RectOutlineRenderItem ||
      item is PathRenderItem && !item.hasSharpCorners;

  /// Only the stroke of [item], drawn with [paint] instead: that [pass] of it, if
  /// it is text. It has no shadow: light casts none.
  static Flut5RenderItem _withStroke(
    Flut5RenderItem item,
    Paint paint, {
    int pass = Flut5LetterPass.outline,
  }) => switch (item) {
    ShapeRenderItem() => item.repainted(null, paint),
    LineRenderItem() => LineRenderItem(item.p1, item.p2, paint),
    MultiLineRenderItem() => MultiLineRenderItem(item.coords, paint),
    MultiPointRenderItem() => MultiPointRenderItem(item.coords, paint),
    RectOutlineRenderItem() => RectOutlineRenderItem(
      item.geometry,
      null,
      paint,
    ),
    TextRenderItem() => item.outlined(paint, pass: pass),
    TextDynamicRenderItem() => item.outlined(paint, pass: pass),
    _ => throw ArgumentError.value(item, 'item', 'has no stroke'),
  };

  /// What is left of [item] without its stroke, or `null` if that is nothing.
  Flut5RenderItem? fillsOf(Flut5RenderItem item) {
    switch (item) {
      case MarksRenderItem():
        return marksOf(item).fills;
      case TextDynamicBatchRenderItem(:final entries):
        if (!entries.any((entry) => entry.strokePaint != null)) return item;
        final filled = [
          for (final entry in entries)
            if (entry.fillPaint != null) entry.filledOnly,
        ];
        return filled.isEmpty ? null : TextDynamicBatchRenderItem(filled);
      case LineRenderItem() || MultiLineRenderItem() || MultiPointRenderItem():
        return null;
      case RectOutlineRenderItem(:final fillPaint, :final geometry):
        return fillPaint == null
            ? null
            : PathRenderItem(
                geometry.rects,
                fillPaint,
                null,
                hasSharpCorners: false,
              );
      case ShapeRenderItem(:final fillPaint, :final strokePaint):
        if (strokePaint == null) return item;
        return fillPaint == null ? null : item.repainted(fillPaint, null);
      case TextRenderItem(:final fillPaint, :final strokePaint):
        if (strokePaint == null) return item;
        return fillPaint == null ? null : item.filledOnly;
      case TextDynamicRenderItem(:final fillPaint, :final strokePaint):
        if (strokePaint == null) return item;
        return fillPaint == null ? null : item.filledOnly;
      default:
        return item;
    }
  }

  /// How wide the widest stroke in [item] is, or -1 if it has none.
  double widestIn(Flut5RenderItem item) {
    if (item is MarksRenderItem) return marksOf(item).widest;
    if (item is TextDynamicBatchRenderItem) {
      var widest = -1.0;
      for (final entry in item.entries) {
        if (entry.strokePaint == null) continue;
        widest = math.max(widest, entry.strokeWidth * entry.foldScale);
      }
      return widest;
    }
    return strokeOf(item)?.strokeWidth ?? -1;
  }

  /// The mode the strokes in [item] blend with, or `null` if it has none.
  BlendMode? modeOf(Flut5RenderItem item) {
    if (item is MarksRenderItem) {
      return marksOf(item).widest < 0 ? null : item.mode;
    }
    if (item is TextDynamicBatchRenderItem) {
      return item.entries.any((entry) => entry.strokePaint != null)
          ? BlendMode.srcOver
          : null;
    }
    return strokeOf(item)?.blendMode;
  }

  // ── Light ─────────────────────────────────────────────────────────────

  /// Adds the light of [item]'s strokes to [out], not blurred yet. The group shows them [scale] times as large, may draw the light on
  /// only [leastPixels] pixels in one of its units, and blurs it by [blur].
  void addGlowTo(
    List<Flut5RenderItem> out,
    Flut5RenderItem item,
    double scale, {
    required double leastPixels,
    required double blur,
  }) {
    if (item is MarksRenderItem) {
      marksOf(item).addGlowTo(
        out,
        look,
        scale: scale,
        leastPixels: leastPixels * scale,
        blur: blur,
      );
      return;
    }
    if (item is TextDynamicBatchRenderItem) {
      _addTextBatch(
        out,
        item,
        (entry, stroke) => _letterGlow(stroke, scale * entry.foldScale),
      );
      return;
    }
    final stroke = strokeOf(item);
    if (stroke == null) return;
    if (_isText(item)) {
      final own = item is TextDynamicRenderItem ? item.foldScale : 1;
      out.add(_withStroke(item, _letterGlow(stroke, scale * own)));
      return;
    }
    final paint = inkOf(
      stroke,
      scale,
    ).glow(keepsCorners: _isBlunt(item));
    out.add(
      _filledGlow(item, paint) ??
          _withStroke(_lengthened(item, look.spread / scale), paint),
    );
  }

  static bool _isText(Flut5RenderItem item) =>
      item is TextRenderItem || item is TextDynamicRenderItem;

  /// The light of a circle or an ellipse that leaves nothing free inside of it,
  /// or `null` if it isn't one. Skia leaves a hole in the middle of a circle
  /// whose outline is wider than that.
  static Flut5RenderItem? _filledGlow(Flut5RenderItem item, Paint stroke) {
    final half = stroke.strokeWidth / 2;
    Paint fill() => Paint.from(stroke)..style = PaintingStyle.fill;
    if (item is CircleRenderItem) {
      return item.radius > half
          ? null
          : CircleRenderItem(item.center, item.radius + half, fill(), null);
    }
    if (item is EllipseRenderItem) {
      final short = math.min(item.rect.width.abs(), item.rect.height.abs());
      return short > 2 * half
          ? null
          : EllipseRenderItem(item.rect.inflate(half), fill(), null);
    }
    return null;
  }

  /// [item] with [more] at both ends if it is made of lines with flat ends: they
  /// have light in front of them as well.
  static Flut5RenderItem _lengthened(Flut5RenderItem item, double more) {
    if (more == 0) return item;
    if (item is LineRenderItem &&
        item.strokePaint?.strokeCap == StrokeCap.butt) {
      final way = item.p2 - item.p1, length = way.distance;
      if (length == 0) return item;
      final step = way * (more / length);
      return LineRenderItem(item.p1 - step, item.p2 + step, item.strokePaint);
    }
    if (item is MultiLineRenderItem &&
        item.linePaint.strokeCap == StrokeCap.butt) {
      final ends = Float32List.fromList(item.coords);
      for (var at = 0; at + 3 < ends.length; at += 4) {
        final alongX = ends[at + 2] - ends[at];
        final alongY = ends[at + 3] - ends[at + 1];
        final length = math.sqrt(alongX * alongX + alongY * alongY);
        if (length == 0) continue;
        final moreX = alongX * more / length, moreY = alongY * more / length;
        ends[at] -= moreX;
        ends[at + 1] -= moreY;
        ends[at + 2] += moreX;
        ends[at + 3] += moreY;
      }
      return MultiLineRenderItem(ends, item.linePaint);
    }
    return item;
  }

  /// The light of letters whose outline is drawn with [stroke] and shown [scale]
  /// times as large.
  ///
  /// Letters are kept as images, one set for each width of their outline. So
  /// that light which grows or shrinks doesn't take a new one in every frame, it
  /// does so in steps. Nobody sees them once it is blurred.
  Paint _letterGlow(Paint stroke, double scale) {
    final ink = inkOf(stroke, scale);
    var width = ink.glow(keepsCorners: false).strokeWidth;
    if (look.blur >= 1 && scale > 0 && scale.isFinite) {
      // A power of two, so that a scale that changes doesn't change it as well.
      final exponent = (math.log(.5 / scale) / math.ln2).floor();
      final step = math.pow(2, exponent).toDouble();
      width = math.max(1, (width / step).round()) * step;
    }
    return ink.letterGlow(width);
  }

  void _addTextBatch(
    List<Flut5RenderItem> out,
    TextDynamicBatchRenderItem item,
    Paint? Function(Flut5TextDynamicEntry entry, Paint stroke) paintOf, {
    int pass = Flut5LetterPass.outline,
  }) {
    final outlined = <Flut5TextDynamicEntry>[];
    for (final entry in item.entries) {
      final stroke = entry.strokePaint;
      final paint = stroke == null ? null : paintOf(entry, stroke);
      if (paint != null) outlined.add(entry.outlined(paint, pass: pass));
    }
    if (outlined.isNotEmpty) out.add(TextDynamicBatchRenderItem(outlined));
  }

  // ── Tubes ─────────────────────────────────────────────────────────────

  /// Adds what the tubes in [item] get in [round] of [rounds] to [out].
  void addTubesTo(
    List<Flut5RenderItem> out,
    Flut5RenderItem item,
    double scale,
    int round,
    int rounds,
  ) {
    if (item is MarksRenderItem) {
      marksOf(item)
          .addTubesTo(out, look, round, rounds, pixels: pixelRatio * scale);
      return;
    }
    if (item is TextDynamicBatchRenderItem) {
      if (round == 0) _addTextBatch(out, item, (_, stroke) => stroke);
      if (round == rounds - 1) {
        _addTextBatch(
          out,
          item,
          (entry, stroke) => inkOf(stroke, scale * entry.foldScale).core,
          pass: Flut5LetterPass.core,
        );
      }
      return;
    }
    final stroke = strokeOf(item);
    if (stroke == null) return;
    final ink = inkOf(stroke, scale);
    if (_isText(item)) {
      if (round == 0) out.add(_withStroke(item, stroke));
      if (round < rounds - 1) return;
      final hasGradient = hasTextGradient(item) || stroke.shader != null;
      final core = hasGradient ? ink.gradientCore : ink.core;
      if (core != null) {
        out.add(_withStroke(item, core, pass: Flut5LetterPass.core));
      }
    } else if (stroke.shader == null) {
      ink.drawTubes(
        round,
        rounds,
        (paint) => out.add(_withStroke(item, paint)),
      );
    } else {
      if (round == 0) out.add(_withStroke(item, stroke));
      final veil = ink.veilIn(round, rounds);
      if (veil != null) out.add(_withStroke(item, veil));
    }
  }
}
