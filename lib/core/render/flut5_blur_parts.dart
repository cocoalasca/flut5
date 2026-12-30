import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import 'flut5_blurred_figure.dart';
import 'flut5_blurred_shape.dart';
import 'flut5_mark_list.dart';
import 'flut5_paint_bounds.dart';
import 'flut5_placement.dart';
import 'flut5_render_item.dart';
import 'flut5_scope_passes.dart';
import 'flut5_shaders.dart';
import 'items/flut5_blur_render_item.dart';
import 'items/flut5_circle_render_item.dart';
import 'items/flut5_circle_run_render_item.dart';
import 'items/flut5_ellipse_render_item.dart';
import 'items/flut5_line_render_item.dart';
import 'items/flut5_marks_render_item.dart';
import 'items/flut5_multi_line_render_item.dart';
import 'items/flut5_multi_point_render_item.dart';
import 'items/flut5_rect_render_item.dart';
import 'items/flut5_shape_render_item.dart';
import 'items/flut5_transform_render_item.dart';

/// Finds out how to blur the shapes of a `beginBlur()` scope without a layer.
///
/// A layer takes ten times as long as a few blurred shapes that a shader draws
/// ([Flut5BlurredFigure]). Many scopes hold no more than that: a glow, a soft
/// shadow, some lights.
///
/// Shapes that are far from each other are drawn one by one. Those so near that
/// they blur into each other make a figure together. A scope that holds anything
/// else stays a layer.
class Flut5BlurParts._(final double _sigma) {
  /// What draws the same as a scope blurred by [sigma] that holds [items] from
  /// [first] on. `null` if only a layer does.
  ///
  /// [layerPaint] is that of the layer, for a canvas where the shader can't draw.
  /// [pixelRatio] is how many pixels there are in a unit of the sketch, and
  /// [scaleAround] tells how much larger what comes before [first] makes
  /// everything, `null` if that isn't the same in every direction.
  static List<Flut5RenderItem>? of(
    List<Flut5RenderItem> items,
    int first, {
    required double sigma,
    required double pixelRatio,
    required double? Function() scaleAround,
    required Paint layerPaint,
    required Flut5BlurNumbers numbers,
  }) {
    if (!isUsed) return null;
    if (items.length - first > _mostItems) return null;
    final parts = Flut5BlurParts._(sigma);
    for (var at = first; at < items.length; at++) {
      if (!parts._add(items[at])) return null;
    }
    final scale = scaleAround();
    if (scale == null) return null;
    return parts._drawnWith(layerPaint, numbers, pixelRatio * scale);
  }

  /// How much larger [items] make everything from [first] on, or `null` if that
  /// isn't the same in every direction.
  static double? scaleBefore(List<Flut5RenderItem> items, int first) {
    var now = Flut5Placement.none;
    final saved = <Flut5Placement>[];
    for (var at = 0; at < first; at++) {
      final item = items[at];
      if (item is TransformRenderItem) now = now.changedBy(item, saved);
    }
    return now.evenScale;
  }

  /// Whether there is a shader for this.
  static bool get isUsed => debugIsUsed && Flut5Shaders.blurredFigure != null;

  /// Off, each scope stays a layer, for tests to compare with.
  @visibleForTesting
  static bool debugIsUsed = true;

  /// How many pixels a figure may take to shade, as [Flut5BlurredFigure.effort]
  /// counts them. The GPU takes 0.04 ns for each on an M3 Pro, and a layer 0.06 to
  /// 0.09 ms. So this leaves some room for GPUs that have less to spare.
  static const double _mostEffort = 1.2e6;

  /// What it may take on top of that for each pixel a layer would have, where
  /// layers have as many as the screen.
  static double get _effortPerPixel => Flut5ScopePasses.usesLayers ? 0 : 2;

  /// More shapes than this take about as long as a layer.
  static const int mostShapes = 8;
  static const int _mostItems = 4 * mostShapes;

  /// How far shapes have to be from each other to be drawn one by one, in blur
  /// radii. Where two that are further apart both reach, there is less than half a
  /// percent of either.
  static const double _leastGap = 3;

  final List<_Part> _parts = [];
  Flut5Placement _now = Flut5Placement.none;
  final List<Flut5Placement> _saved = [];

  List<Flut5RenderItem>? _drawnWith(
    Paint layerPaint,
    Flut5BlurNumbers numbers,
    double pixels,
  ) {
    final drawn = <Flut5RenderItem>[];
    for (final group in _groups) {
      final figure = Flut5BlurredFigure();
      for (final part in group) {
        if (!figure.add(part.shape, fill: part.fill, stroke: part.stroke)) {
          return null;
        }
      }
      final box = figure.box.inflate(3 * _sigma);
      final spared = _effortPerPixel * box.width * box.height;
      final effort = figure.effort(_sigma) - spared;
      if (effort * pixels * pixels > _mostEffort) return null;
      drawn.add(
        BlurRenderItem(
          [for (final part in group) ...part.placedItems],
          layerPaint,
          sigma: _sigma,
          numbers: numbers,
          figure: figure,
        ),
      );
    }
    return drawn;
  }

  /// The parts by which ones are near each other, directly or through others, in
  /// the order they were drawn.
  Iterable<List<_Part>> get _groups {
    final parts = _parts, group = [for (var i = 0; i < parts.length; i++) i];
    for (var i = 1; i < parts.length; i++) {
      for (var j = 0; j < i; j++) {
        if (group[i] == group[j] || !parts[i].box.overlaps(parts[j].box)) {
          continue;
        }
        final from = group[i], to = group[j];
        for (var k = 0; k <= i; k++) {
          if (group[k] == from) group[k] = to;
        }
      }
    }
    final groups = <int, List<_Part>>{};
    for (var i = 0; i < parts.length; i++) {
      (groups[group[i]] ??= []).add(parts[i]);
    }
    return groups.values;
  }

  bool _add(Flut5RenderItem item) {
    switch (item) {
      case TransformRenderItem():
        _now = _now.changedBy(item, _saved);
        return true;
      case MarksRenderItem():
        return _addMarks(item);
      case CircleRunRenderItem(:final centres, :final pointPaint):
        return _addPoints(centres, pointPaint);
      case MultiPointRenderItem(shadow: null, :final coords, :final pointPaint):
        return _addPoints(coords, pointPaint);
      case MultiLineRenderItem(shadow: null, :final coords, :final linePaint):
        return _addLines(coords, linePaint);
      case LineRenderItem(shadow: null, :final strokePaint?):
        return _addLine(item, strokePaint);
      case ShapeRenderItem(shadow: null, fillBlur: 0):
        return _addShape(item);
      default:
        return false;
    }
  }

  bool _addShape(ShapeRenderItem item) {
    final shape = item.blurredShape, stroke = item.strokePaint;
    return shape != null &&
        (stroke == null || _canOutline(item, stroke)) &&
        _addPart(item, shape, fill: item.fillPaint, stroke: stroke);
  }

  /// The shader has the outline of an ellipse as wide everywhere as it is along
  /// the flat sides. The ends of a flat one bend too sharply for that.
  bool _canOutline(ShapeRenderItem item, Paint stroke) {
    if (!Flut5BlurredShape.canOutline(stroke)) return false;
    if (item is! EllipseRenderItem) return true;
    final radiusX = item.rect.width.abs() / 2;
    final radiusY = item.rect.height.abs() / 2;
    if (radiusX == radiusY) return true;
    final short = math.min(radiusX, radiusY), long = math.max(radiusX, radiusY);
    final scale = _now.evenScale;
    return scale != null &&
        short * short / long >= stroke.strokeWidth / 2 + _sigma / scale;
  }

  /// All a line has is what its stroke covers.
  bool _addLine(LineRenderItem item, Paint stroke) {
    final shape = Flut5BlurredShape.ofLine(item.p1, item.p2, stroke);
    return shape != null && _addPart(item, shape, fill: stroke);
  }

  bool _addPart(
    Flut5RenderItem item,
    Flut5BlurredShape shape, {
    Paint? fill,
    Paint? stroke,
  }) {
    final scale = _now.evenScale, box = flut5PaintBounds(item, 0);
    if (_parts.length == mostShapes ||
        scale == null ||
        box == null ||
        !_isPlain(fill) ||
        !_isPlain(stroke)) {
      return false;
    }
    final around = _now.boxOf(box).inflate(_leastGap / 2 * _sigma);
    if (!around.isFinite) return false;
    if (stroke != null && scale != 1) {
      stroke = Paint.from(stroke)..strokeWidth = stroke.strokeWidth * scale;
    }
    final placed = shape.placedBy(_now, scale);
    _parts.add(_Part(item, _now, placed, fill, stroke, around));
    return true;
  }

  /// Whether [paint] is only a colour that covers what is below it.
  static bool _isPlain(Paint? paint) =>
      paint == null ||
      Flut5BlurredShape.isPlain(paint) && paint.blendMode == BlendMode.srcOver;

  /// Adds dots as large as [stroke] is wide.
  bool _addPoints(Float32List points, Paint stroke) {
    if (points.length > 2 * mostShapes) return false;
    if (stroke.strokeCap != StrokeCap.round) return false;
    final fill = _fillLike(stroke), radius = stroke.strokeWidth / 2;
    for (var at = 0; at < points.length; at += 2) {
      final middle = Offset(points[at], points[at + 1]);
      final dot = CircleRenderItem(middle, radius, fill, null);
      if (!_addShape(dot)) return false;
    }
    return true;
  }

  bool _addLines(Float32List ends, Paint stroke) {
    if (ends.length > 4 * mostShapes) return false;
    for (var at = 0; at < ends.length; at += 4) {
      final from = Offset(ends[at], ends[at + 1]);
      final to = Offset(ends[at + 2], ends[at + 3]);
      if (!_addLine(LineRenderItem(from, to, stroke), stroke)) return false;
    }
    return true;
  }

  static Paint _fillLike(Paint stroke) =>
      Paint.from(stroke)..style = PaintingStyle.fill;

  bool _addMarks(MarksRenderItem marks) {
    if (marks.count > 2 * mostShapes) return false;
    final words = marks.words, numbers = marks.numbers;
    var at = marks.firstNumber;
    for (var word = marks.firstWord; word < marks.wordEnd; word += 2) {
      var kind = words[word];
      Paint? fill, stroke;
      if (!Flut5MarkList.isOutline(kind) && !Flut5MarkList.isLine(kind)) {
        fill = _paintOf(words[word + 1], marks.mode);
        final next = at + Flut5MarkList.sizes[kind];
        // A shape with an outline is two marks.
        if (word + 2 < marks.wordEnd &&
            Flut5MarkList.goesAround(words[word + 2], kind) &&
            _isSame(numbers, at, next, Flut5MarkList.sizes[kind])) {
          word += 2;
          at = next;
          kind = words[word];
        }
      }
      if (Flut5MarkList.isOutline(kind) || Flut5MarkList.isLine(kind)) {
        stroke = _paintOf(words[word + 1], marks.mode)
          ..style = PaintingStyle.stroke
          ..strokeWidth = numbers[at + Flut5MarkList.sizes[kind] - 1];
      }
      if (!_addMark(kind, numbers, at, fill, stroke)) return false;
      at += Flut5MarkList.sizes[kind];
    }
    return true;
  }

  static Paint _paintOf(int color, BlendMode mode) => Paint()
    ..color = Color(color & 0xFFFFFFFF)
    ..blendMode = mode;

  static bool _isSame(List<double> numbers, int one, int other, int count) {
    for (var i = 0; i < count; i++) {
      if (numbers[one + i] != numbers[other + i]) return false;
    }
    return true;
  }

  bool _addMark(
    int kind,
    List<double> numbers,
    int at,
    Paint? fill,
    Paint? stroke,
  ) {
    final a = numbers[at], b = numbers[at + 1], c = numbers[at + 2];
    switch (kind) {
      case Flut5MarkList.dot || Flut5MarkList.ring:
        return _addShape(CircleRenderItem(Offset(a, b), c, fill, stroke));
      case Flut5MarkList.box || Flut5MarkList.frame:
        final box = Rect.fromLTRB(a, b, c, numbers[at + 3]);
        return _addShape(RectRenderItem(box, null, fill, stroke));
      case Flut5MarkList.oval || Flut5MarkList.hoop:
        final box = Rect.fromLTRB(a, b, c, numbers[at + 3]);
        return _addShape(EllipseRenderItem(box, fill, stroke));
      case Flut5MarkList.card || Flut5MarkList.cardFrame:
        final radius = Radius.circular(numbers[at + 4]);
        final card = RRect.fromLTRBR(a, b, c, numbers[at + 3], radius);
        return _addShape(RectRenderItem(Rect.zero, card, fill, stroke));
      case Flut5MarkList.turnedBox || Flut5MarkList.turnedFrame:
        return _addTurned(numbers, at, fill, stroke);
      case Flut5MarkList.triangle || Flut5MarkList.triangleFrame:
        return false;
      default:
        stroke!.strokeCap = StrokeCap.values[kind - Flut5MarkList.line];
        final to = Offset(c, numbers[at + 3]);
        return _addLine(LineRenderItem(Offset(a, b), to, stroke), stroke);
    }
  }

  /// A rect that is turned is one on a canvas that is.
  bool _addTurned(List<double> numbers, int at, Paint? fill, Paint? stroke) {
    final sideX = numbers[at + 2], sideY = numbers[at + 3];
    final half = math.sqrt(sideX * sideX + sideY * sideY);
    if (!(half > 0)) return false;
    final cos = sideX / half, sin = sideY / half;
    final box = Rect.fromCenter(
      center: Offset.zero,
      width: 2 * half,
      height: 2 * numbers[at + 4],
    );
    final around = _now;
    _now = Flut5Placement(
      cos,
      sin,
      -sin,
      cos,
      numbers[at],
      numbers[at + 1],
    ).after(around);
    final isAdded = _addShape(RectRenderItem(box, null, fill, stroke));
    _now = around;
    return isAdded;
  }
}

/// A shape in a scope.
class _Part(
  final Flut5RenderItem _item,
  final Flut5Placement _placement,

  /// Where it lies in the scope, as are the paints for it there.
  final Flut5BlurredShape shape,
  final Paint? fill,
  final Paint? stroke,

  /// What it covers in the scope, with half the gap around it.
  final Rect box,
) {
  /// What draws it in the scope.
  List<Flut5RenderItem> get placedItems =>
      identical(_placement, Flut5Placement.none)
      ? [_item]
      : [
          TransformRenderItem.push(),
          TransformRenderItem.matrix(_placement.storage),
          _item,
          TransformRenderItem.pop(),
        ];
}
