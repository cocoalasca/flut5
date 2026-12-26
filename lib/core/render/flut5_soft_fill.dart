import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui show ImageFilter;

import 'package:flutter/widgets.dart';

/// How the fill of a shape is drawn where a [MaskFilter] blurs it: under
/// `blur()`, and for soft shadows.
///
/// Rects are what both engines blur exactly and for next to nothing. Any other
/// shape is a render pass or a CPU mask of its own in the browser. On Impeller
/// it is a pass too or, if it is one convex contour, not a blur at all but a
/// ring of triangles that fades outwards, made for the shadows of Material
/// surfaces. The ring is as wide as the blur, so a blur that is large for the
/// shape takes it past the middle, where it has nothing left to fade. A
/// triangle 16 pixels wide with a blur of 8 then gives off 2.7 times its
/// light, around a core shaped like a star.
///
/// So a shape that is small for its blur is drawn as a blurred rect instead
/// ([Flut5SoftRect]). The glow of 300 triangles of 14 pixels then costs the
/// GPU 1 ms rather than 14 ms in the browser, and 1 ms rather than 29 ms on
/// Metal. [asIs] leaves the others to the engine where that comes out right,
/// and [Flut5SoftPath] has Impeller blur them for real.
sealed class const Flut5SoftFill() {
  static const Flut5SoftFill asIs = Flut5SoftAsIs();

  /// What is always safe: for concave shapes, and if nothing is known of one.
  static const Flut5SoftFill real = Flut5SoftPath();

  /// Impeller cuts off the bell curve of a blur it does for real. What is left
  /// looks like a whole one this much as wide, within 8 of 255 levels.
  ///
  /// Lines, dots and concave shapes have always had that look there, and keep
  /// it whatever stands in for them. Convex shapes get the full width, like
  /// the circles and rects Impeller blurs by formula, and like everything in
  /// the browser.
  static const double _realWidth = .88;

  /// How wide a blur of [sigma] comes out that the engine does for real.
  static double _realBlur(double sigma) =>
      onImpeller ? sigma * _realWidth : sigma;

  static final bool _impeller = ui.ImageFilter.isShaderFilterSupported;

  /// Turns the detection of Impeller on or off, or restores it with `null`.
  /// Test seam: `flutter test` runs Skia unless `--enable-impeller` is passed.
  @visibleForTesting
  static bool? debugImpeller;

  /// Whether fills are blurred by Impeller.
  static bool get onImpeller => debugImpeller ?? _impeller;

  /// How to draw [shape] blurred by [sigma]. [stretched] is whether the canvas
  /// is scaled more one way than another, or sheared: Impeller then stretches
  /// the blur with it, Skia doesn't.
  static Flut5SoftFill of(
    Flut5SoftShape shape,
    double sigma, {
    required bool stretched,
  }) {
    final blur = shape.convex ? sigma : _realBlur(sigma);
    if (shape.isSmallFor(blur) && (onImpeller || !stretched)) {
      return Flut5SoftRect(shape, blur);
    }
    if (!onImpeller || (shape.fitsRing(sigma) && !stretched)) return asIs;
    return shape.convex
        ? Flut5SoftPath(MaskFilter.blur(BlurStyle.normal, sigma / _realWidth))
        : real;
  }

  /// [of] the shape inside [path], moved by [offset].
  static Flut5SoftFill ofPath(
    Path path,
    Offset offset,
    double sigma, {
    required bool stretched,
  }) {
    // All Skia has to know is whether the shape is small, and no shape that
    // counts as that is larger.
    if (!onImpeller && path.getBounds().longestSide > sigma * 4) return asIs;
    final shape = Flut5SoftShape.path(path);
    return shape == null
        ? real
        : of(shape.shift(offset), sigma, stretched: stretched);
  }

  /// [of] a circle, for which both engines have a blur of their own. Impeller
  /// uses it for a path or an oval only if rounding leaves the box square, so
  /// a moving circle would flicker between that blur and another.
  static Flut5SoftFill ofCircle(Offset center, double radius) =>
      onImpeller ? Flut5SoftCircle(center, radius) : asIs;

  /// [of] the ellipse in [rect].
  static Flut5SoftFill ofEllipse(
    Rect rect,
    double sigma, {
    required bool stretched,
  }) => (rect.width.abs() - rect.height.abs()).abs() < .001
      ? ofCircle(rect.center, rect.width.abs() / 2)
      : of(Flut5SoftShape.ellipse(rect), sigma, stretched: stretched);

  /// [of] a rect, or of one whose corners are all rounded by [radius]. Both
  /// engines have a blur of their own for the first, and Impeller for both.
  static Flut5SoftFill ofRect(Rect rect, [double radius = 0]) =>
      onImpeller && rect.height.abs() > rect.width.abs()
      ? Flut5SoftUpright(rect, radius)
      : asIs;

  /// [of] a rounded rect.
  static Flut5SoftFill ofCard(
    RRect card,
    double sigma, {
    required bool stretched,
  }) => onImpeller && hasEvenCorners(card)
      ? ofRect(card.outerRect, card.tlRadiusX)
      : of(Flut5SoftShape.card(card), sigma, stretched: stretched);

  /// What stands in for the dot a point draws, or `null` if only a real blur
  /// is as good: the engines' own blurs of circles are too bright or half a
  /// pixel too small, which shows on dots.
  static Flut5SoftStandIn? ofDot(Offset center, double radius, double sigma) {
    if (!(radius > 0)) return null;
    final shape = Flut5SoftShape.ellipse(
      Rect.fromCircle(center: center, radius: radius),
    );
    final blur = _realBlur(sigma);
    return shape.isSmallFor(blur) ? Flut5SoftRect(shape, blur) : null;
  }

  /// What stands in for a line from [a] to [b] with the width and the ends of
  /// [stroke], or `null` if only a real blur is as good.
  ///
  /// With straight ends a line is a rect, and its round ends are lost in a
  /// blur of half its width. Impeller wants any line thin.
  static Flut5SoftRect? ofLine(Offset a, Offset b, Paint stroke, double sigma) {
    final cap = stroke.strokeCap, blur = _realBlur(sigma);
    final line = Flut5SoftShape.line(a, b, stroke.strokeWidth, cap);
    final thin = onImpeller || cap == StrokeCap.round;
    return line.isThinFor(thin ? blur : double.infinity)
        ? Flut5SoftRect(line, blur)
        : null;
  }

  /// Whether the corners of [card] are all rounded alike.
  static bool hasEvenCorners(RRect card) =>
      card.tlRadiusX == card.tlRadiusY &&
      card.tlRadius == card.trRadius &&
      card.tlRadius == card.brRadius &&
      card.tlRadius == card.blRadius;

  /// [path] with a second contour that encloses nothing, too far away for Skia
  /// to take it for a small shape. Those it blurs on the CPU, up to 15 % wider
  /// than asked for, and rounded rects by a formula for whole pixels. A pixel is
  /// [pixel] units large.
  static Path enlarged(Path path, double pixel) {
    final box = path.getBounds();
    final far = box.left + (smallToSkia + 16) * pixel;
    return Path.from(path)
      ..moveTo(far, box.top)
      ..lineTo(far, box.top + pixel / 8)
      ..close();
  }

  /// What fits into so many device pixels each way.
  static const double smallToSkia = 64;

  /// [path] with a second contour that encloses nothing: Impeller blurs
  /// whatever has more than one contour for real. Only for fills, a stroke
  /// would draw that contour.
  static Path outlined(Path path) {
    final middle = path.getBounds().center;
    return Path.from(path)
      ..moveTo(middle.dx, middle.dy)
      ..lineTo(middle.dx + .01, middle.dy)
      ..close();
  }
}

/// The shape itself, blurred by the engine.
class const Flut5SoftAsIs() extends Flut5SoftFill;

/// The shape as a path that Impeller blurs for real. A [blur] is wide enough
/// to come out right, `null` leaves it as narrow as such blurs are there.
class const Flut5SoftPath([final MaskFilter? blur]) extends Flut5SoftFill;

/// Something else in place of the shape.
sealed class const Flut5SoftStandIn() extends Flut5SoftFill {
  /// Draws it with a fill [paint] that has the blur.
  void paint(Canvas canvas, Paint paint);
}

/// A circle drawn as one, whatever path it came in.
class const Flut5SoftCircle(final Offset center, final double radius)
    extends Flut5SoftStandIn {
  @override
  void paint(Canvas canvas, Paint paint) =>
      canvas.drawCircle(center, radius, paint);
}

/// An upright rect, drawn lying on a canvas turned on its side.
///
/// Impeller's formula for the blur of a rect shortens the long side to keep
/// the light right. A wrong sign in it makes a rect longer instead that is
/// taller than wide, and that one gives off up to 1.8 times its light.
class const Flut5SoftUpright(final Rect rect, final double radius)
    extends Flut5SoftStandIn {
  /// Lets x and y change places.
  static final Float64List _onItsSide = Float64List(16)
    ..[1] = 1
    ..[4] = 1
    ..[10] = 1
    ..[15] = 1;

  @override
  void paint(Canvas canvas, Paint paint) {
    final lying = Rect.fromLTRB(rect.top, rect.left, rect.bottom, rect.right);
    canvas.save();
    canvas.transform(_onItsSide);
    if (radius > 0) {
      canvas.drawRRect(RRect.fromRectXY(lying, radius, radius), paint);
    } else {
      canvas.drawRect(lying, paint);
    }
    canvas.restore();
  }
}

/// A blurred rect in place of a small blurred shape or a thin line: one with
/// the same middle, the same spread in every direction and the same light.
/// That is all a large blur leaves of a shape.
class Flut5SoftRect._(
  final Rect _rect,

  /// From the rect's coordinates to the shape's, `null` if they are the same.
  final Float64List? _transform,

  /// How much of the shape's colour the rect has.
  final double _light,

  /// The rect's own blur, `null` if it is the shape's.
  final MaskFilter? _blur,
) extends Flut5SoftStandIn {
  factory Flut5SoftRect(Flut5SoftShape shape, double sigma) {
    // The spread of a rect is a twelfth of its side squared.
    var width = math.sqrt(12 * shape.along);
    var height = math.sqrt(12 * shape.across);
    var light = shape.area / (width * height);
    if (light > 1) {
      // An ellipse has 5 % more area than this rect, and the rect can't be
      // brighter than the shape's colour. So it gets larger.
      final grow = math.sqrt(light);
      width *= grow;
      height *= grow;
      light = 1;
    }
    return !Flut5SoftFill.onImpeller
        ? Flut5SoftRect._placed(shape, width, height, light)
        : shape.isSmallFor(sigma)
        ? Flut5SoftRect._square(shape, sigma, width * height, light)
        : Flut5SoftRect._bar(shape, sigma, width, height, light);
  }

  /// Impeller blurs squares exactly, but takes up to a fifth of the light from
  /// other rects. It stretches a blur with the canvas, though, so a square
  /// will do for every small shape: stretched until its spread, blur included,
  /// is that of the blurred shape.
  factory Flut5SoftRect._square(
    Flut5SoftShape shape,
    double sigma,
    double area,
    double light,
  ) {
    final blur = sigma * sigma;
    final along = math.sqrt(blur + shape.along);
    final across = math.sqrt(blur + shape.across);
    final spread = math.sqrt(along * across);
    final side = math.sqrt(area);
    return Flut5SoftRect._placed(
      shape,
      side,
      side,
      light,
      stretchAlong: along / spread,
      stretchAcross: across / spread,
      blur: MaskFilter.blur(
        BlurStyle.normal,
        math.sqrt(spread * spread - area / 12),
      ),
    );
  }

  /// For a line longer than its blur. Impeller's formula makes the ends of a
  /// thin rect round and too steep, 19 of 255 levels off at worst. Stretching
  /// the canvas along the line makes them softer. How much of it is best for
  /// which length was found by trying lines of all shapes against an exact
  /// blur: this leaves at most 10 levels.
  factory Flut5SoftRect._bar(
    Flut5SoftShape shape,
    double sigma,
    double length,
    double width,
    double light,
  ) {
    final stretch = math.min(math.max(.55 + .105 * length / sigma, .9), 1.42);
    return Flut5SoftRect._placed(
      shape,
      (length + .27 * sigma) / stretch,
      width,
      light,
      stretchAlong: stretch,
      blur: MaskFilter.blur(BlurStyle.normal, sigma),
    );
  }

  factory Flut5SoftRect._placed(
    Flut5SoftShape shape,
    double width,
    double height,
    double light, {
    double stretchAlong = 1,
    double stretchAcross = 1,
    MaskFilter? blur,
  }) {
    final cos = shape.cos, sin = shape.sin;
    final stretched = stretchAlong != 1 || stretchAcross != 1;
    // Impeller gets no upright rect, see [Flut5SoftUpright].
    final fits = width == height || !Flut5SoftFill.onImpeller;
    if (!stretched && (sin == 0 || (cos == 0 && fits))) {
      return Flut5SoftRect._(
        Rect.fromCenter(
          center: Offset(shape.x, shape.y),
          width: sin == 0 ? width : height,
          height: sin == 0 ? height : width,
        ),
        null,
        light,
        blur,
      );
    }
    return Flut5SoftRect._(
      Rect.fromCenter(center: Offset.zero, width: width, height: height),
      Float64List(16)
        ..[0] = cos * stretchAlong
        ..[1] = sin * stretchAlong
        ..[4] = -sin * stretchAcross
        ..[5] = cos * stretchAcross
        ..[10] = 1
        ..[12] = shape.x
        ..[13] = shape.y
        ..[15] = 1,
      light,
      blur,
    );
  }

  @override
  void paint(Canvas canvas, Paint paint) {
    final blur = _blur;
    // A shape that is a rect itself misses by a rounding error.
    final dimmed = _light < 1 - 1e-6;
    if (dimmed || blur != null) {
      paint = Paint.from(paint);
      if (dimmed) {
        final color = paint.color;
        paint.color = color.withValues(alpha: color.a * _light);
      }
      if (blur != null) paint.maskFilter = blur;
    }
    final transform = _transform;
    if (transform == null) {
      canvas.drawRect(_rect, paint);
      return;
    }
    canvas.save();
    canvas.transform(transform);
    canvas.drawRect(_rect, paint);
    canvas.restore();
  }
}

/// A filled shape the way a large blur sees it: where its middle is, how far
/// it spreads from there, and how much light it has.
class Flut5SoftShape(
  /// The centre of mass.
  final double x,
  final double y,

  /// How much light the shape has: its area.
  final double area,

  /// Mean squared distance from the middle, in the direction the shape
  /// spreads most and at a right angle to it.
  final double along,
  final double across,

  /// That direction.
  final double cos,
  final double sin,

  /// How far the middle is from the nearest edge, for a convex shape.
  final double inset, {
  final bool convex = true,

  /// Whether it has a corner sharper than 45 degrees.
  final bool pointed = false,
}) {
  /// From the spread along both axes ([xx], [yy]) and their product ([xy]).
  factory Flut5SoftShape._spread(
    double x,
    double y,
    double area,
    double inset, {
    required double xx,
    required double yy,
    double xy = 0,
    bool convex = true,
    bool pointed = false,
  }) {
    final mean = (xx + yy) / 2, half = (xx - yy) / 2;
    final apart = math.sqrt(half * half + xy * xy);
    // If it spreads evenly any direction will do, so take a steady one.
    final turn = apart < mean * 1e-6 ? 0.0 : math.atan2(xy, half) / 2;
    return Flut5SoftShape(
      x,
      y,
      area,
      mean + apart,
      math.max(mean - apart, 0),
      turn == 0 ? 1 : math.cos(turn),
      turn == 0 ? 0 : math.sin(turn),
      inset,
      convex: convex,
      pointed: pointed,
    );
  }

  factory Flut5SoftShape.ellipse(Rect rect) {
    final width = rect.width.abs(), height = rect.height.abs();
    final wide = width >= height;
    final long = wide ? width : height, short = wide ? height : width;
    return Flut5SoftShape(
      rect.center.dx,
      rect.center.dy,
      math.pi / 4 * width * height,
      long * long / 16,
      short * short / 16,
      wide ? 1 : 0,
      wide ? 0 : 1,
      short / 2,
    );
  }

  /// The line from [a] to [b], [width] wide, with ends like [cap].
  factory Flut5SoftShape.line(Offset a, Offset b, double width, StrokeCap cap) {
    final way = b - a, middle = (a + b) / 2;
    var length = way.distance;
    final cos = length == 0 ? 1.0 : way.dx / length;
    final sin = length == 0 ? 0.0 : way.dy / length;
    final square = width * width;
    final double area, along, across;
    if (cap == StrokeCap.round) {
      // The straight part and a half disc at either end.
      final ends = math.pi / 4 * square;
      area = length * width + ends;
      along =
          (length * length * length * width / 12 +
              ends * length * length / 4 +
              length * square * width / 6 +
              ends * square / 16) /
          area;
      across = (length * square * width / 12 + ends * square / 16) / area;
    } else {
      if (cap == StrokeCap.square) length += width;
      area = length * width;
      along = length * length / 12;
      across = square / 12;
    }
    final inset = math.min(length, width) / 2;
    // A line can be wider than it is long.
    return along >= across
        ? Flut5SoftShape(
            middle.dx,
            middle.dy,
            area,
            along,
            across,
            cos,
            sin,
            inset,
          )
        : Flut5SoftShape(
            middle.dx,
            middle.dy,
            area,
            across,
            along,
            -sin,
            cos,
            inset,
          );
  }

  /// A rounded rect: the rect without what its corners leave out.
  factory Flut5SoftShape.card(RRect card) {
    card = card.scaleRadii();
    final width = card.width.abs(), height = card.height.abs();
    final right = width / 2, bottom = height / 2;
    var area = width * height;
    var sumX = 0.0, sumY = 0.0, sumXY = 0.0;
    var sumXX = area * width * width / 12, sumYY = area * height * height / 12;

    /// Takes away what is left of a corner's box beside its quarter ellipse.
    void cut(double cornerX, double cornerY, Radius radius) {
      // For a quarter disc in a square of side 1: the area beside it, and the
      // integrals of u, of u² and of uv over that, measured from the corner.
      const part = 1 - math.pi / 4;
      const first = 5 / 6 - math.pi / 4;
      const second = 1 - 5 * math.pi / 16;
      const mixed = 19 / 24 - math.pi / 4;
      final scale = radius.x * radius.y;
      final toX = cornerX > 0 ? -radius.x : radius.x;
      final toY = cornerY > 0 ? -radius.y : radius.y;
      area -= scale * part;
      sumX -= scale * (cornerX * part + toX * first);
      sumY -= scale * (cornerY * part + toY * first);
      sumXX -=
          scale *
          (cornerX * cornerX * part +
              2 * cornerX * toX * first +
              toX * toX * second);
      sumYY -=
          scale *
          (cornerY * cornerY * part +
              2 * cornerY * toY * first +
              toY * toY * second);
      sumXY -=
          scale *
          (cornerX * cornerY * part +
              (cornerX * toY + cornerY * toX) * first +
              toX * toY * mixed);
    }

    cut(-right, -bottom, card.tlRadius);
    cut(right, -bottom, card.trRadius);
    cut(right, bottom, card.brRadius);
    cut(-right, bottom, card.blRadius);
    final x = sumX / area, y = sumY / area;
    return Flut5SoftShape._spread(
      card.center.dx + x,
      card.center.dy + y,
      area,
      // Corners that differ move the middle by up to a fifth of the way.
      math.min(width, height) * .4,
      xx: sumXX / area - x * x,
      yy: sumYY / area - y * y,
      xy: sumXY / area - x * y,
    );
  }

  /// The polygon through the first [count] corners of [xs] and [ys]. For
  /// `x, y` pairs in one list pass it as both, with a [firstY] of 1 and a
  /// [step] of 2.
  ///
  /// `null` unless all of its edges face the middle, once around: only then is
  /// it certain that no part of it lies on top of another.
  ///
  /// If the corners are only [sampled] from an outline, one of its own corners
  /// can lie between two of them.
  static Flut5SoftShape? polygon(
    List<double> xs,
    List<double> ys,
    int count, {
    int firstY = 0,
    int step = 1,
    bool sampled = false,
  }) {
    if (count < 3) return null;
    // From the first corner, so that nothing is lost far away from 0, 0.
    final originX = xs[0], originY = ys[firstY];
    var twice = 0.0, sumX = 0.0, sumY = 0.0;
    var sumXX = 0.0, sumYY = 0.0, sumXY = 0.0;
    var ax = 0.0, ay = 0.0;
    for (var i = 1; i < count; i++) {
      final bx = xs[i * step] - originX;
      final by = ys[firstY + i * step] - originY;
      final cross = ax * by - bx * ay;
      twice += cross;
      sumX += (ax + bx) * cross;
      sumY += (ay + by) * cross;
      sumXX += (ax * ax + ax * bx + bx * bx) * cross;
      sumYY += (ay * ay + ay * by + by * by) * cross;
      sumXY += (ax * by + 2 * ax * ay + 2 * bx * by + bx * ay) * cross;
      ax = bx;
      ay = by;
    }
    if (twice == 0 || !twice.isFinite) return null;
    final x = sumX / (3 * twice), y = sumY / (3 * twice);

    /// The direction from one corner to the next, wherever that is.
    (double, double) direction(int from) {
      final edgeX = xs[(from + 1) * step] - xs[from * step];
      final edgeY = ys[firstY + (from + 1) * step] - ys[firstY + from * step];
      final length = math.sqrt(edgeX * edgeX + edgeY * edgeY);
      return (edgeX / length, edgeY / length);
    }

    var inset = double.infinity;
    var passes = 0;
    var convex = true, pointed = false;
    var (lastX, lastY) = direction(count - 2);
    var (olderX, olderY) = direction(count - 3);
    // From the last corner, where the loop above ended, round to it again.
    for (var i = 0; i < count; i++) {
      final bx = xs[i * step] - originX;
      final by = ys[firstY + i * step] - originY;
      final edgeX = bx - ax, edgeY = by - ay;
      final length = math.sqrt(edgeX * edgeX + edgeY * edgeY);
      if (length > 0) {
        final distance = (edgeX * (y - ay) - edgeY * (x - ax)) / length;
        if (twice > 0 ? distance <= 0 : distance >= 0) return null;
        inset = math.min(inset, distance.abs());
        final wayX = edgeX / length, wayY = edgeY / length;
        // Corners on a straight edge may be off it by a rounding error.
        final bend = lastX * wayY - lastY * wayX;
        if ((twice > 0 ? -bend : bend) > .001) convex = false;
        // 45 degrees, or a rounding error less, are not sharper yet.
        final along = sampled
            ? olderX * wayX + olderY * wayY
            : lastX * wayX + lastY * wayY;
        if (along < -.72) pointed = true;
        olderX = lastX;
        olderY = lastY;
        lastX = wayX;
        lastY = wayY;
        // Once around means past the middle twice, left and right of it.
        if ((ay < y) != (by < y)) passes++;
      }
      ax = bx;
      ay = by;
    }
    if (passes != 2) return null;
    return Flut5SoftShape._spread(
      originX + x,
      originY + y,
      twice.abs() / 2,
      inset,
      xx: sumXX / (6 * twice) - x * x,
      yy: sumYY / (6 * twice) - y * y,
      xy: sumXY / (12 * twice) - x * y,
      convex: convex,
      pointed: pointed,
    );
  }

  /// The shape inside [path], going by points all along its outline. `null`
  /// for more than one contour, and where there is no [polygon] through them.
  static Flut5SoftShape? path(Path path) {
    final contours = path.computeMetrics().iterator;
    if (!contours.moveNext()) return null;
    final contour = contours.current;
    if (contours.moveNext()) return null;
    final length = contour.length;
    final start = contour.getTangentForOffset(0)?.position;
    final end = contour.getTangentForOffset(length)?.position;
    if (start == null || end == null) return null;
    // A fill closes the outline by a straight line.
    final back = start - end, whole = length + back.distance;
    const count = 32;
    final points = Float64List(count * 2);
    for (var i = 0; i < count; i++) {
      final at = whole / count * i;
      final point = at <= length
          ? contour.getTangentForOffset(at)?.position ?? end
          : end + back * ((at - length) / (whole - length));
      points[i * 2] = point.dx;
      points[i * 2 + 1] = point.dy;
    }
    return polygon(points, points, count, firstY: 1, step: 2, sampled: true);
  }

  Flut5SoftShape shift(Offset by) => Flut5SoftShape(
    x + by.dx,
    y + by.dy,
    area,
    along,
    across,
    cos,
    sin,
    inset,
    convex: convex,
    pointed: pointed,
  );

  /// Whether a blur of [sigma] leaves nothing of the shape but its middle, its
  /// spread and its light. From here on a rect is within 3 of 255 levels, about
  /// as close as the engines' own blurs are to an exact one.
  bool isSmallFor(double sigma) => _isLostIn(sigma, along);

  /// Whether Impeller's ring of triangles is as good as a blur of [sigma]: at
  /// most 30 of 255 levels off, and only at the corners.
  ///
  /// The ring fades evenly from outside of the shape to an inner outline. A
  /// fat shape does so too, also at its corners. But at a sharp tip, or the
  /// round end of a flat shape, the way to the inner outline is long, and most
  /// of what lies along it should be solid.
  bool fitsRing(double sigma) {
    final reach = sigma * 2.8;
    return convex &&
        !pointed &&
        reach <= inset * .85 &&
        reach * reach * along <= 4 * inset * inset * across;
  }

  /// [isSmallFor] in the narrow direction only.
  bool isThinFor(double sigma) => _isLostIn(sigma, across);

  /// A shape without any width has no rect to stand in for it.
  bool _isLostIn(double sigma, double spread) =>
      across > along * 1e-9 && sigma * sigma >= 1.75 * 1.75 * spread;
}
