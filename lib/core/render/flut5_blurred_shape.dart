import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/painting.dart';

import 'flut5_glyph_grid.dart';
import 'flut5_placement.dart';
import 'flut5_shaders.dart';
import 'flut5_soft_fill.dart';

/// A shape that `shaders/flut5_blurred_shape.frag` draws blurred, fill and
/// outline together: a rect, a rounded rect, an ellipse or a line.
///
/// The other way is to draw it into a layer and have the engine blur that. A
/// layer takes 0.12 ms in the browser and 0.07 ms on Metal, however small it
/// is, and this 0.005 ms. The two are within 12 of 255 levels of each other, or
/// 20 on Impeller, whose blur is further from a bell curve.
class const Flut5BlurredShape(
  /// Its middle.
  final double x,
  final double y,

  /// From there to its edges.
  final double halfWidth,
  final double halfHeight, {

  /// Which way its x axis points.
  final double cos = 1,
  final double sin = 0,

  /// How far its round corners reach along both axes.
  final double radiusX = 0,
  final double radiusY = 0,
}) {
  /// The ellipse in [box].
  Flut5BlurredShape.ellipse(Rect box)
    : this.box(
        box,
        radiusX: box.width.abs() / 2,
        radiusY: box.height.abs() / 2,
      );

  Flut5BlurredShape.box(Rect box, {double radiusX = 0, double radiusY = 0})
    : this(
        (box.left + box.right) / 2,
        (box.top + box.bottom) / 2,
        box.width.abs() / 2,
        box.height.abs() / 2,
        radiusX: radiusX,
        radiusY: radiusY,
      );

  /// The rect with these [corners], `x, y` pairs, or `null` if they aren't
  /// those of one.
  static Flut5BlurredShape? ofCorners(Float32List corners) {
    if (corners.length != 8) return null;
    final alongX = corners[2] - corners[0], alongY = corners[3] - corners[1];
    final downX = corners[4] - corners[2], downY = corners[5] - corners[3];
    final backX = corners[6] - corners[4], backY = corners[7] - corners[5];
    final width = math.sqrt(alongX * alongX + alongY * alongY);
    final height = math.sqrt(downX * downX + downY * downY);
    if (!(width > 0 && height > 0)) return null;
    final slack = 1e-4 * (width + height);
    final isTurnedBack =
        (alongX + backX).abs() < slack && (alongY + backY).abs() < slack;
    final skew = (alongX * downX + alongY * downY).abs();
    if (!isTurnedBack || skew > slack * math.min(width, height)) return null;
    return Flut5BlurredShape(
      (corners[0] + corners[4]) / 2,
      (corners[1] + corners[5]) / 2,
      width / 2,
      height / 2,
      cos: alongX / width,
      sin: alongY / width,
    );
  }

  /// What [stroke] draws from [a] to [b], or `null` for a line of no length.
  static Flut5BlurredShape? ofLine(Offset a, Offset b, Paint stroke) {
    final alongX = b.dx - a.dx, alongY = b.dy - a.dy;
    final length = math.sqrt(alongX * alongX + alongY * alongY);
    if (!(length > 0)) return null;
    final half = stroke.strokeWidth / 2, cap = stroke.strokeCap;
    final radius = cap == StrokeCap.round ? half : 0.0;
    return Flut5BlurredShape(
      (a.dx + b.dx) / 2,
      (a.dy + b.dy) / 2,
      length / 2 + (cap == StrokeCap.butt ? 0 : half),
      half,
      cos: alongX / length,
      sin: alongY / length,
      radiusX: radius,
      radiusY: radius,
    );
  }

  /// The same on a canvas that isn't placed, if this one is on a canvas that
  /// [placement] places and scales by [scale].
  Flut5BlurredShape placedBy(Flut5Placement placement, double scale) =>
      identical(placement, Flut5Placement.none)
      ? this
      : Flut5BlurredShape(
          placement.xx * x + placement.xy * y + placement.dx,
          placement.yx * x + placement.yy * y + placement.dy,
          halfWidth * scale,
          halfHeight * scale,
          cos: (placement.xx * cos + placement.xy * sin) / scale,
          sin: (placement.yx * cos + placement.yy * sin) / scale,
          radiusX: radiusX * scale,
          radiusY: radiusY * scale,
        );

  /// Draws it on [canvas] with the colours of [fill] and [stroke], blurred by
  /// [sigma] and blended in [mode]. Returns whether that is possible: if not,
  /// nothing is drawn.
  ///
  /// The numbers for the shader come from [numbers].
  bool draw(
    Canvas canvas,
    Flut5BlurNumbers numbers, {
    required Paint? fill,
    required Paint? stroke,
    required double sigma,
    required BlendMode mode,
  }) {
    if (Flut5Shaders.blurredShape == null ||
        !isPlain(fill) ||
        !isPlain(stroke) ||
        stroke != null && !canOutline(stroke)) {
      return false;
    }
    final reach = stroke == null ? 0.0 : stroke.strokeWidth / 2;
    final far = reach + 3 * sigma;
    final wide = cos.abs() * halfWidth + sin.abs() * halfHeight + far;
    final high = sin.abs() * halfWidth + cos.abs() * halfHeight + far;
    if (!(x + y + wide + high).isFinite) return false;
    final pixels = Flut5GlyphGrid.evenPixelsPerUnit(canvas);
    if (pixels == null) return false;
    final shader = numbers.take();
    if (shader == null) return false;
    shader
      ..setFloat(0, x)
      ..setFloat(1, y)
      ..setFloat(2, cos)
      ..setFloat(3, sin)
      ..setFloat(4, halfWidth)
      ..setFloat(5, halfHeight)
      ..setFloat(6, radiusX)
      ..setFloat(7, radiusY)
      ..setFloat(8, reach)
      ..setFloat(9, stroke?.strokeJoin == StrokeJoin.round ? reach : 0);
    setBlur(shader, 10, sigma, pixels);
    _setColor(shader, 13, fill);
    _setColor(shader, 17, stroke);
    canvas.drawRect(
      Rect.fromLTRB(x - wide, y - high, x + wide, y + high),
      Paint()
        ..shader = shader
        ..isAntiAlias = false
        ..blendMode = mode,
    );
    return true;
  }

  /// Sets the three uniforms of `shaders/flut5_bell.glsl`, from [first] on, for a
  /// blur by [sigma] on a canvas with [pixels] of them in a unit.
  static void setBlur(
    ui.FragmentShader shader,
    int first,
    double sigma,
    double pixels,
  ) {
    final width = _widthOfBell(sigma);
    final end = _endOfBell(width * pixels) * math.sqrt1_2;
    shader
      ..setFloat(first, 1 / (width * math.sqrt2))
      ..setFloat(first + 1, end)
      ..setFloat(first + 2, 1 / _bell(end));
  }

  /// Whether [paint] is only a colour.
  static bool isPlain(Paint? paint) =>
      paint == null ||
      paint.shader == null &&
          paint.maskFilter == null &&
          paint.colorFilter == null &&
          paint.imageFilter == null;

  /// Not with one as thin as a pixel whatever the scale, nor with one that has
  /// its corners cut off.
  static bool canOutline(Paint stroke) =>
      stroke.strokeWidth > 0 && stroke.strokeJoin != StrokeJoin.bevel;

  static void _setColor(ui.FragmentShader shader, int first, Paint? paint) {
    final color = paint?.color, alpha = color?.a ?? 0;
    shader
      ..setFloat(first, (color?.r ?? 0) * alpha)
      ..setFloat(first + 1, (color?.g ?? 0) * alpha)
      ..setFloat(first + 2, (color?.b ?? 0) * alpha)
      ..setFloat(first + 3, alpha);
  }

  /// The sigma that the engine uses for a layer it is to blur by [sigma].
  /// Impeller makes wide blurs a little narrower: 20 comes out as 18.7.
  static double _widthOfBell(double sigma) {
    if (!Flut5SoftFill.onImpeller) return sigma;
    final most = math.min(sigma, 500.0);
    return most * (1 - 3.4e-3 * most + 3.4e-6 * most * most);
  }

  /// How far the engine follows the bell curve when it blurs a layer by [sigma]
  /// device pixels, in sigmas.
  ///
  /// Skia goes to 3. Impeller stops much earlier, which makes its blurs narrower
  /// than they should be. So that a shape under `blur()` looks like everything
  /// else there, this does the same: it takes so many whole pixels, of a layer
  /// it has scaled down before if the blur is wide.
  static double _endOfBell(double sigma) {
    if (!Flut5SoftFill.onImpeller) return 3;
    if (!(sigma > 0)) return 1;
    final reach = math.max(0.0, sigma - .5) * _impellerReach;
    final pixel = _pixelInImpeller(sigma, reach);
    // It takes half a pixel more. Small blurs of turned shapes are off by a part
    // of one, and a little more reach comes closest to those.
    final more = pixel == 1 ? .75 : .5;
    return ((reach / pixel).roundToDouble() + more) * pixel / sigma;
  }

  /// How many pixels wide one of the layer is that Impeller blurs, by [sigma] of
  /// the screen's and as far as [reach].
  static int _pixelInImpeller(double sigma, double reach) {
    if (sigma <= 4) return 1;
    final halvings = (math.log(sigma / 4) / math.ln2).round();
    final isStillShort = (reach / 8).round() <= 20;
    return 1 << math.min(halvings, isStillShort ? 3 : 4);
  }

  static const double _impellerReach = 1.7320508;

  /// The shader's own version of erf.
  static double _bell(double x) {
    final d = 1 + x * (.278393 + x * (.230389 + x * (.000972 + x * .078108)));
    return 1 - 1 / (d * d * d * d);
  }
}

/// The shaders that hold the numbers of a sketch's [Flut5BlurredShape]s, or of
/// its figures.
///
/// Native engines copy the numbers when a shape is drawn, so there one shader
/// does for all. Browsers read them when the picture is drawn, not when it is
/// recorded. There every shape needs its own, for as long as its picture may be
/// drawn again: until the next frames are on the screen or, if they join a
/// trail, until that is stored. The frames are the sketch's own: one that is
/// paused goes on being shown as it was last drawn.
class Flut5BlurNumbers({
  /// Whether numbers are read when a picture is drawn.
  final bool _isReadLate = kIsWeb,
  final ui.FragmentProgram? Function() _program = _shapes,
}) {
  static ui.FragmentProgram? _shapes() => Flut5Shaders.blurredShape;

  static const int _framesToKeep = 4;
  static const int _framesToKeepInTrail = 128;

  /// About 20 MB, and 256 shapes in every frame of a trail. What goes beyond
  /// that is blurred in layers.
  static const int _most = 1 << 15;

  /// Free ones that a sketch may have beyond those it used in its last frame,
  /// and how many are given back per frame until it has no more than that.
  static const int _mostSpare = 64;
  static const int _mostGivenBack = 256;

  final List<ui.FragmentShader> _free = [];

  /// Those in this frame, and those in the frames before that may be drawn
  /// again, oldest first.
  List<ui.FragmentShader> _used = [];
  final Queue<_UsedNumbers> _shown = Queue();
  int _count = 0;
  int _frame = 0;
  int _lastFrameInTrail = -1;

  /// How many shaders there are.
  @visibleForTesting
  int get count => _count;

  /// A shader that takes new numbers, or `null` if there are too many in use.
  ui.FragmentShader? take() {
    if (_free.isNotEmpty) {
      final shader = _free.removeLast();
      (_isReadLate ? _used : _free).add(shader);
      return shader;
    }
    if (_count == _most) return null;
    final shader = _program()?.fragmentShader();
    if (shader == null) return null;
    _count++;
    (_isReadLate ? _used : _free).add(shader);
    return shader;
  }

  /// Notes that a frame has ended, and whether it [joinsTrail].
  void noteFrameEnded({required bool joinsTrail}) {
    if (joinsTrail) _lastFrameInTrail = _frame;
    if (_count == 0 || !_isReadLate) {
      _frame++;
      return;
    }
    final spare = _used.length + _mostSpare;
    if (_used.isNotEmpty) {
      _shown.add(_UsedNumbers(_frame, _used));
      _used = [];
    }
    _frame++;
    while (_shown.isNotEmpty && !_isKept(_shown.first.frame)) {
      _free.addAll(_shown.removeFirst().shaders);
    }
    for (var i = 0; i < _mostGivenBack && _free.length > spare; i++) {
      _free.removeLast().dispose();
      _count--;
    }
  }

  /// Whether the picture of [frame] may still be drawn. A trail starts with the
  /// frame before the first one that joins it.
  bool _isKept(int frame) {
    final isInTrail = frame <= _lastFrameInTrail;
    final age = isInTrail ? _framesToKeepInTrail : _framesToKeep;
    return _frame - frame <= age;
  }
}

class const _UsedNumbers(
  final int frame,
  final List<ui.FragmentShader> shaders,
);
