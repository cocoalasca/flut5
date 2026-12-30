import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/painting.dart';

import 'flut5_blurred_shape.dart';
import 'flut5_glyph_grid.dart';
import 'flut5_soft_fill.dart';

/// A few shapes that `shaders/flut5_blurred_figure.frag` blurs as one picture,
/// where their blurs run into each other or one lies on another.
///
/// Blurring a picture is the same as blurring its parts and adding them up. The
/// parts are filled shapes, each with what its colour has more than the one
/// below it, or less: an outline is the shape around it, and once more what lies
/// inside of it with that colour taken away. This works out as long as a shape
/// has one colour below all of it. So any two have to be apart from each other,
/// or one of them inside the other.
class Flut5BlurredFigure() {
  final List<_Layered> _shapes = [];
  Rect? _box;

  /// How many shapes the shader has room for. One with an outline takes two or
  /// three of them.
  static const int _most = 12;

  /// How many numbers each takes, and where the first one's are.
  static const int _size = 12;
  static const int _first = 4;

  /// Where its light starts among those.
  static const int _firstOfLight = 8;

  int _count = 0;

  /// What it covers without the blur.
  Rect get box => _box!;

  /// The one shape there is, if the engine can blur it by a formula of its own.
  ///
  /// That takes it a tenth of what the shader takes. Skia has one for circles and
  /// for upright rects. Those of Impeller look different from its layers.
  late final _Layered? _easy = _findEasy();

  _Layered? _findEasy() {
    if (Flut5SoftFill.onImpeller || _shapes.length != 1) return null;
    final only = _shapes.first, shape = only.shape;
    final isUpright = shape.sin == 0 || shape.cos == 0;
    final isRect = shape.radiusX == 0 || shape.radiusY == 0;
    return only.stroke == null && (shape.isCircle || isRect && isUpright)
        ? only
        : null;
  }

  /// Skia makes blurred circles this many pixels too small on the GPU.
  static const double _missing = kIsWeb ? .5 : 0;

  void _drawEasy(
    Canvas canvas,
    _Layered only,
    double sigma,
    BlendMode mode,
    double pixels,
    double opacity,
  ) {
    final shape = only.shape, middle = Offset(shape.x, shape.y);
    final color = only.fill.color;
    final paint = Paint()
      ..color = color.withValues(alpha: color.a * opacity)
      ..blendMode = mode
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma);
    shape.isCircle
        ? canvas.drawCircle(middle, shape.halfWidth + _missing / pixels, paint)
        : canvas.drawRect(shape.bounds, paint);
  }

  /// How long it takes to draw if it is blurred by [sigma], measured in what the
  /// shader takes for a square unit near the edge of a circle.
  double effort(double sigma) {
    if (_easy != null) return 0;
    final reach = 3 * sigma, around = box.inflate(reach);
    // Every pixel is blended, and looks at each shape.
    var effort = .9 * around.width * around.height;
    for (final it in _shapes) {
      if (it.stroke != null) {
        effort += it.outer.effort(reach) + it.inner.effort(reach);
      }
      if (it.stroke == null || !it.fill.isNone) {
        effort += it.shape.effort(reach);
      }
    }
    return effort;
  }

  /// Puts [shape], in the plain colours of [fill] and [stroke], on top of those
  /// there are. Returns whether that is possible. If not, the figure is of no use
  /// any more.
  bool add(Flut5BlurredShape shape, {Paint? fill, Paint? stroke}) {
    final reach = stroke == null ? 0.0 : stroke.strokeWidth / 2;
    final isRound = shape.radiusX > 0 && shape.radiusY > 0;
    final hasRoundJoin = stroke?.strokeJoin == StrokeJoin.round;
    final next = _Layered(
      shape,
      outer: stroke == null
          ? shape
          : isRound
          ? shape.grownBy(reach)
          : shape.grownBy(reach, radius: hasRoundJoin ? reach : 0),
      inner: stroke == null ? shape : shape.grownBy(-reach),
      fill: fill == null ? _Light.none : _Light.of(fill.color),
      stroke: stroke == null ? null : _Light.of(stroke.color),
    );
    _count += stroke == null
        ? 1
        : fill == null
        ? 2
        : 3;
    if (_count > _most) return false;
    for (final other in _shapes) {
      if (other.outer.isApartFrom(next.outer)) continue;
      if (other.inner.holds(next.outer)) {
        next.below = other.fill.over(next.below);
      } else if (next.inner.holds(other.outer)) {
        other.shining *= 1 - next.fill.alpha;
      } else {
        return false;
      }
    }
    _shapes.add(next);
    final box = next.outer.bounds;
    _box = _box?.expandToInclude(box) ?? box;
    return true;
  }

  /// Draws it on [canvas], blurred by [sigma] and blended in [mode]. Returns
  /// whether that is possible: if not, nothing is drawn. All of it is faded by
  /// [opacity], as a layer would do it.
  ///
  /// The numbers for the shader come from [numbers].
  bool draw(
    Canvas canvas,
    Flut5BlurNumbers numbers, {
    required double sigma,
    required BlendMode mode,
    double opacity = 1,
  }) {
    final pixels = Flut5GlyphGrid.evenPixelsPerUnit(canvas);
    final reach = box.inflate(3 * sigma);
    if (pixels == null || !reach.isFinite) return false;
    if (_easy case final only?) {
      _drawEasy(canvas, only, sigma, mode, pixels, opacity);
      return true;
    }
    final shader = numbers.take();
    if (shader == null) return false;
    Flut5BlurredShape.setBlur(shader, 0, sigma, pixels);
    final solids = _solids;
    shader.setFloat(3, solids.length / _size);
    for (var i = 0; i < solids.length; i++) {
      final isLight = i % _size >= _firstOfLight;
      shader.setFloat(_first + i, isLight ? solids[i] * opacity : solids[i]);
    }
    canvas.drawRect(
      reach,
      Paint()
        ..shader = shader
        ..isAntiAlias = false
        ..blendMode = mode,
    );
    return true;
  }

  /// The filled shapes it is the sum of, as the shader takes them.
  late final Float32List _solids = _addUp();

  Float32List _addUp() {
    final numbers = Float32List(_count * _size);
    var at = 0;
    void add(Flut5BlurredShape shape, _Light light) {
      if (light.isNone || shape.halfWidth <= 0 || shape.halfHeight <= 0) return;
      numbers
        ..[at] = shape.x
        ..[at + 1] = shape.y
        ..[at + 2] = shape.cos
        ..[at + 3] = shape.sin
        ..[at + 4] = shape.halfWidth
        ..[at + 5] = shape.halfHeight
        ..[at + 6] = shape.radiusX
        ..[at + 7] = shape.radiusY
        ..[at + 8] = light.red
        ..[at + 9] = light.green
        ..[at + 10] = light.blue
        ..[at + 11] = light.alpha;
      at += _size;
    }

    for (final it in _shapes) {
      final below = it.below, stroke = it.stroke;
      final filled = it.fill.over(below);
      // What each part has more than what is around it, from the outside in.
      if (stroke == null) {
        add(it.shape, filled.minus(below).times(it.shining));
        continue;
      }
      final outside = stroke.over(below), inside = stroke.over(filled);
      add(it.outer, outside.minus(below).times(it.shining));
      add(it.shape, inside.minus(outside).times(it.shining));
      add(it.inner, filled.minus(inside).times(it.shining));
    }
    return Float32List.sublistView(numbers, 0, at);
  }
}

/// A shape of a figure with its outline.
class _Layered(
  /// Along the middle of the outline.
  final Flut5BlurredShape shape, {

  /// What it covers with its outline, and what is left inside of that.
  required final Flut5BlurredShape outer,
  required final Flut5BlurredShape inner,
  required final _Light fill,
  required final _Light? stroke,
}) {
  /// What there is below all of it.
  _Light below = _Light.none;

  /// How much of it is seen through what lies on top of all of it.
  double shining = 1;
}

/// A premultiplied colour, or what one has more than another.
class const _Light(
  final double red,
  final double green,
  final double blue,
  final double alpha,
) {
  static const _Light none = _Light(0, 0, 0, 0);

  _Light.of(ui.Color color)
    : this(color.r * color.a, color.g * color.a, color.b * color.a, color.a);

  /// As one that isn't premultiplied.
  ui.Color get color => alpha == 0
      ? const ui.Color(0x00000000)
      : ui.Color.from(
          alpha: alpha,
          red: red / alpha,
          green: green / alpha,
          blue: blue / alpha,
        );

  bool get isNone => red == 0 && green == 0 && blue == 0 && alpha == 0;

  _Light over(_Light below) => _plus(below, 1 - alpha);
  _Light minus(_Light other) => _plus(other, -1);

  _Light _plus(_Light other, double share) => _Light(
    red + other.red * share,
    green + other.green * share,
    blue + other.blue * share,
    alpha + other.alpha * share,
  );

  _Light times(double share) =>
      _Light(red * share, green * share, blue * share, alpha * share);
}

/// How the shapes of a figure lie to each other. These err on the side of no.
extension Flut5BlurredShapePlaces on Flut5BlurredShape {
  /// The same with edges that are [reach] further out. [radius] is that of its
  /// corners then, or how round they were and [reach] more.
  Flut5BlurredShape grownBy(double reach, {double? radius}) =>
      Flut5BlurredShape(
        x,
        y,
        halfWidth + reach,
        halfHeight + reach,
        cos: cos,
        sin: sin,
        radiusX: radius ?? math.max(0, radiusX + (radiusX > 0 ? reach : 0)),
        radiusY: radius ?? math.max(0, radiusY + (radiusY > 0 ? reach : 0)),
      );

  bool get isCircle =>
      halfWidth == halfHeight && radiusX == halfWidth && radiusY == halfWidth;

  Rect get bounds {
    final wide = cos.abs() * halfWidth + sin.abs() * halfHeight;
    final high = sin.abs() * halfWidth + cos.abs() * halfHeight;
    return Rect.fromLTRB(x - wide, y - high, x + wide, y + high);
  }

  /// What this shape adds to [Flut5BlurredFigure.effort] if its edges reach
  /// [reach] to both sides.
  double effort(double reach) {
    if (!(halfWidth > 0 && halfHeight > 0)) return 0;
    final wide = halfWidth + reach, high = halfHeight + reach;
    final deepWide = math.max(0.0, halfWidth - reach);
    final deepHigh = math.max(0.0, halfHeight - reach);
    if (isCircle) return math.pi * (wide * wide - deepWide * deepWide);
    final edges = 4 * (wide * high - deepWide * deepHigh);
    if (radiusX == 0 || radiusY == 0) return edges;
    // Other round corners take more rows.
    final corners =
        4 *
        math.min(wide, radiusX + 2 * reach) *
        math.min(high, radiusY + 2 * reach);
    return edges + 3 * corners;
  }

  /// Where the point at [px], [py] is, seen from its middle along its axes.
  Offset _seen(double px, double py) {
    final dx = px - x, dy = py - y;
    return Offset(dx * cos + dy * sin, dy * cos - dx * sin);
  }

  bool isApartFrom(Flut5BlurredShape other) {
    if (isCircle && other.isCircle) {
      return _seen(other.x, other.y).distance >= halfWidth + other.halfWidth;
    }
    if (other.isCircle) return _isBoxApartFromCircle(other);
    if (isCircle) return other._isBoxApartFromCircle(this);
    return _hasGapTo(other) || other._hasGapTo(this);
  }

  bool _isBoxApartFromCircle(Flut5BlurredShape circle) {
    final middle = _seen(circle.x, circle.y);
    final right = math.max(0.0, middle.dx.abs() - halfWidth);
    final down = math.max(0.0, middle.dy.abs() - halfHeight);
    return right * right + down * down >= circle.halfWidth * circle.halfWidth;
  }

  /// Whether one of the sides of its box has all of [other]'s beyond it.
  bool _hasGapTo(Flut5BlurredShape other) {
    final middle = _seen(other.x, other.y);
    final along = (cos * other.cos + sin * other.sin).abs();
    final across = (cos * other.sin - sin * other.cos).abs();
    final wide = along * other.halfWidth + across * other.halfHeight;
    final high = across * other.halfWidth + along * other.halfHeight;
    return middle.dx.abs() >= halfWidth + wide ||
        middle.dy.abs() >= halfHeight + high;
  }

  /// Whether all of [other] lies inside of it.
  bool holds(Flut5BlurredShape other) {
    if (!(halfWidth > 0 && halfHeight > 0)) return false;
    final middle = _seen(other.x, other.y);
    if (other.isCircle) {
      final radius = other.halfWidth;
      if (isCircle) return middle.distance + radius <= halfWidth;
      if (radiusX == 0 || radiusY == 0) {
        return middle.dx.abs() + radius <= halfWidth &&
            middle.dy.abs() + radius <= halfHeight;
      }
    }
    final sideX = other.cos * other.halfWidth,
        sideY = other.sin * other.halfWidth;
    final downX = -other.sin * other.halfHeight;
    final downY = other.cos * other.halfHeight;
    return _covers(other.x + sideX + downX, other.y + sideY + downY) &&
        _covers(other.x + sideX - downX, other.y + sideY - downY) &&
        _covers(other.x - sideX + downX, other.y - sideY + downY) &&
        _covers(other.x - sideX - downX, other.y - sideY - downY);
  }

  bool _covers(double px, double py) {
    final seen = _seen(px, py);
    final right = seen.dx.abs(), down = seen.dy.abs();
    if (right > halfWidth || down > halfHeight) return false;
    final bendX = right - (halfWidth - radiusX);
    final bendY = down - (halfHeight - radiusY);
    if (bendX <= 0 || bendY <= 0) return true;
    final x = bendX / radiusX, y = bendY / radiusY;
    return x * x + y * y <= 1;
  }
}
