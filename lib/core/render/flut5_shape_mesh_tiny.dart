part of 'flut5_shape_mesh.dart';

/// Shapes that are smaller than a pixel, where pixels are large: under a filter.
/// What is thinner than one is drawn as wide as one and fainter, so that it gives
/// off as much light. These need [Flut5ShapeMesh.addsTiny].
extension Flut5MeshTiny on Flut5ShapeMesh {
  /// [color] with [share] of its opacity.
  static int _faded(int color, double share) =>
      ((color >>> 24) * math.min(share, 1)).round() << 24 | color & 0xFFFFFF;

  bool _addTinyBox(
    double x,
    double y,
    double halfWidth,
    double halfHeight,
    double cos,
    double sin,
    int color, [
    double share = 1,
  ]) {
    if (!addsTiny) return false;
    final wide = 2 * halfWidth * _scale, high = 2 * halfHeight * _scale;
    if (!showsPixels && pixelRatio > 0 && wide <= 2 && high <= 2) {
      final isUpright = (sin == 0 || cos == 0) && !_isTurned;
      final isSideways = (sin != 0) != (_yx != 0);
      final side = math.sqrt(wide * high);
      _addSpeck(
        x,
        y,
        isUpright ? (isSideways ? high : wide) : side,
        isUpright ? (isSideways ? wide : high) : side,
        _faded(color, share),
      );
      return true;
    }
    final least = 0.5 / _scale * (1 + 1e-9);
    if (wide < 1) {
      share *= wide;
      halfWidth = least;
    }
    if (high < 1) {
      share *= high;
      halfHeight = least;
    }
    final faded = _faded(color, share);
    return faded >>> 24 == 0 ||
        _addBox(x, y, halfWidth, halfHeight, cos, sin, faded);
  }

  /// Whether something tiny at pixel ([x], [y]) may be on a canvas. So far out
  /// that it can't be, or at no number at all, its pixels can't be counted.
  static bool _mayShow(double x, double y) =>
      x.abs() < _farthestPixel && y.abs() < _farthestPixel;
  static const double _farthestPixel = 1e6;

  /// Adds a rect around ([x], [y]) that is [wide] and [high] pixels large, by
  /// how much it covers of each. Its edges are too near to each other for the
  /// distances to them to tell: it would get brighter and darker on its way from
  /// one pixel to the next.
  void _addSpeck(double x, double y, double wide, double high, int color) {
    final ratio = pixelRatio, toUnits = 1 / ratio;
    final middleX = (_xx * x + _xy * y + _dx) * ratio;
    final middleY = (_yx * x + _yy * y + _dy) * ratio;
    if (!_mayShow(middleX, middleY)) return;
    final left = middleX - wide / 2, right = middleX + wide / 2;
    final top = middleY - high / 2, bottom = middleY + high / 2;
    final deep = Flut5ShapeMesh._high(Flut5ShapeMesh._far);
    _reserve(6 * 9);
    for (var row = top.floor(); row < bottom; row++) {
      final covered = math.min(bottom, row + 1) - math.max(top, row);
      for (var column = left.floor(); column < right; column++) {
        final across = math.min(right, column + 1) - math.max(left, column);
        _addBlock(
          column * toUnits,
          row * toUnits,
          (column + 1) * toUnits,
          (row + 1) * toUnits,
          covered * across - 0.5,
          deep,
          color,
        );
      }
    }
  }

  bool _addTinyEllipse(Rect rect, Paint paint) {
    if (!addsTiny) return false;
    final x = (rect.left + rect.right) / 2, y = (rect.top + rect.bottom) / 2;
    final radiusX = rect.width.abs() / 2, radiusY = rect.height.abs() / 2;
    return _addTinyDot(x, y, radiusX, radiusY, paint) ||
        _addTinyOval(x, y, radiusX, radiusY, paint);
  }

  /// Half the width of the outline that [paint] draws, `0` if it fills.
  static double _halfStroke(Paint paint) =>
      paint.style == PaintingStyle.fill ? 0 : paint.strokeWidth / 2;

  /// Whether an oval with these radii, outline included, is too small for the
  /// shapes of the mesh, and [paint] is one it takes.
  bool _isTinyOval(double outerX, double outerY, double half, Paint paint) {
    final short = math.min(outerX, outerY) * _scale;
    final long = math.max(outerX, outerY) * _scale;
    return (short < 1 || long < 2) &&
        (half == 0 ? _takesFill(paint) : _takesStroke(paint));
  }

  /// A circle or an ellipse as the canvas draws a single one: a pixel is covered
  /// by how far its middle is from the edge. That is more than such a circle
  /// really covers, and in blocks it shows.
  bool _addTinyDot(
    double x,
    double y,
    double radiusX,
    double radiusY,
    Paint paint,
  ) {
    if (!addsTiny || !showsPixels || !(pixelRatio > 0)) return false;
    final half = _halfStroke(paint);
    if (!_isTinyOval(radiusX + half, radiusY + half, half, paint)) return false;
    final outerX = (radiusX + half) * _scale,
        outerY = (radiusY + half) * _scale;
    if (outerX > _mostUneven * outerY || outerY > _mostUneven * outerX) {
      return false;
    }
    final innerX = half == 0 ? 0.0 : (radiusX - half) * _scale;
    final innerY = half == 0 ? 0.0 : (radiusY - half) * _scale;
    final isHollow = innerX > 0 && innerY > 0;
    final color = Flut5ShapeMesh._colorOf(paint);
    final ratio = pixelRatio, toUnits = 1 / ratio;
    final middleX = (_xx * x + _xy * y + _dx) * ratio;
    final middleY = (_yx * x + _yy * y + _dy) * ratio;
    if (!_mayShow(middleX, middleY)) return true;
    final cos = _xx * ratio / _scale, sin = _yx * ratio / _scale;
    final reach = math.max(outerX, outerY) + 0.5;
    final left = (middleX - reach).floor(), right = (middleX + reach).ceil();
    final top = (middleY - reach).floor(), bottom = (middleY + reach).ceil();
    final deep = Flut5ShapeMesh._high(Flut5ShapeMesh._far);
    _reserve(6 * (right - left) * (bottom - top));
    for (var row = top; row < bottom; row++) {
      final down = row + 0.5 - middleY;
      for (var column = left; column < right; column++) {
        final across = column + 0.5 - middleX;
        final alongX = across * cos + down * sin;
        final alongY = down * cos - across * sin;
        var covered = _insideOval(alongX, alongY, outerX, outerY);
        if (isHollow) {
          covered *= 1 - _insideOval(alongX, alongY, innerX, innerY);
        }
        if (covered < 1 / 512) continue;
        _addBlock(
          column * toUnits,
          row * toUnits,
          (column + 1) * toUnits,
          (row + 1) * toUnits,
          covered - 0.5,
          deep,
          color,
        );
      }
    }
    return true;
  }

  /// The canvas draws ellipses that are longer than this many times their width
  /// as paths.
  static const double _mostUneven = 4;

  /// How much of a pixel is inside an oval around the origin, `0` to `1`, going
  /// by how far its middle at ([x], [y]) is from the edge.
  static double _insideOval(
    double x,
    double y,
    double radiusX,
    double radiusY,
  ) {
    final double inside;
    if (radiusX == radiusY) {
      inside = radiusX - math.sqrt(x * x + y * y);
    } else {
      final partX = x / radiusX, partY = y / radiusY;
      final steepX = 2 * partX / radiusX, steepY = 2 * partY / radiusY;
      final steep = math.sqrt(steepX * steepX + steepY * steepY);
      inside = (1 - partX * partX - partY * partY) / math.max(steep, 1e-6);
    }
    return (inside + 0.5).clamp(0, 1);
  }

  /// A circle or an ellipse, as a rect with the same area.
  bool _addTinyOval(
    double x,
    double y,
    double radiusX,
    double radiusY,
    Paint paint,
  ) {
    if (!addsTiny) return false;
    final half = _halfStroke(paint);
    final outerX = radiusX + half, outerY = radiusY + half;
    if (!_isTinyOval(outerX, outerY, half, paint)) return false;
    final innerX = math.max(radiusX - half, 0);
    final innerY = math.max(radiusY - half, 0);
    final share = half == 0 ? 1.0 : 1 - innerX * innerY / (outerX * outerY);
    // That of a square with the area of a circle, to the circle's diameter.
    const side = 0.886226925;
    return _addTinyBox(
      x,
      y,
      outerX * side,
      outerY * side,
      1,
      0,
      Flut5ShapeMesh._colorOf(paint),
      share,
    );
  }

  /// Whether an outline of this [width] with straight sides is one that the
  /// canvas draws side by side: they are drawn over each other at the corners,
  /// and don't meet in a point.
  bool _hasThinSides(double width) =>
      showsPixels && width * _scale < Flut5ShapeMesh._thinnest;

  /// Whether that goes for the outline through [count] of the `x, y` pairs in
  /// [points] too. Where its sides are short, it is one band.
  bool _isOfThinSides(
    double width,
    List<double> points,
    int count, {
    required bool isClosed,
  }) {
    if (!_hasThinSides(width)) return false;
    final least = _shortestThinSide / _scale, end = 2 * count;
    for (var i = 0; i < (isClosed ? end : end - 2); i += 2) {
      final next = i + 2 == end ? 0 : i + 2;
      final alongX = points[next] - points[i];
      final alongY = points[next + 1] - points[i + 1];
      if (alongX * alongX + alongY * alongY < least * least) return false;
    }
    return true;
  }

  static const double _shortestThinSide = 1.5;

  /// Adds the lines between [count] of the `x, y` pairs in [points], in the
  /// colour of the last outline.
  bool _addThinSides(List<double> points, int count, {required bool isClosed}) {
    final color = _lastStrokeColor, last = 2 * count - 2;
    for (var from = isClosed ? last : 0, to = isClosed ? 0 : 2; to <= last;) {
      if (!_addThinSide(
        points[from],
        points[from + 1],
        points[to],
        points[to + 1],
        color,
      )) {
        return false;
      }
      from = to;
      to += 2;
    }
    return true;
  }

  /// Adds a line that is as long as the canvas draws it: a cap has the size it
  /// would have if the line weren't drawn wider than it is.
  bool _addThinLine(double x1, double y1, double x2, double y2, Paint paint) {
    if (!_hasThinSides(paint.strokeWidth)) return false;
    final cap = paint.strokeCap == StrokeCap.butt ? 0.0 : paint.strokeWidth / 2;
    return _addThinSide(x1, y1, x2, y2, _lastStrokeColor, cap);
  }

  /// Adds a line that is a pixel wide, with a [cap] of that length at each end.
  bool _addThinSide(
    double x1,
    double y1,
    double x2,
    double y2,
    int color, [
    double cap = 0,
  ]) {
    final alongX = x2 - x1, alongY = y2 - y1;
    final length = math.sqrt(alongX * alongX + alongY * alongY);
    if (length == 0) return false;
    final half = 0.5 / _scale * (1 + 1e-9);
    return _addBox(
      (x1 + x2) / 2,
      (y1 + y2) / 2,
      length / 2 + cap,
      half,
      alongX / length,
      alongY / length,
      color,
    );
  }

  bool _addThinTriangle(
    double ax,
    double ay,
    double bx,
    double by,
    double cx,
    double cy,
    int color,
  ) =>
      _addThinSide(ax, ay, bx, by, color) &&
      _addThinSide(bx, by, cx, cy, color) &&
      _addThinSide(cx, cy, ax, ay, color);

  /// Whether the shapes to come have sides that aren't along those of pixels.
  bool get _isTurned => _yx != 0 && _xx != 0;

  /// The outline of a rect that is turned by the angle with this [cos] and
  /// [sin].
  bool _addThinFrame(
    double x,
    double y,
    double halfWidth,
    double halfHeight,
    double cos,
    double sin,
    int color,
  ) {
    final sideX = halfWidth * cos, sideY = halfWidth * sin;
    final downX = -halfHeight * sin, downY = halfHeight * cos;
    final ax = x - sideX - downX, ay = y - sideY - downY;
    final bx = x + sideX - downX, by = y + sideY - downY;
    final cx = x + sideX + downX, cy = y + sideY + downY;
    final dx = x - sideX + downX, dy = y - sideY + downY;
    return _addThinSide(ax, ay, bx, by, color) &&
        _addThinSide(bx, by, cx, cy, color) &&
        _addThinSide(cx, cy, dx, dy, color) &&
        _addThinSide(dx, dy, ax, ay, color);
  }

  /// [_addThinFrame] for a mark, see [Flut5MeshMarks._addTurnedMark].
  bool _addThinTurnedMark(
    double x,
    double y,
    double sideX,
    double sideY,
    double halfHeight,
    int color,
  ) {
    final halfWidth = math.sqrt(sideX * sideX + sideY * sideY);
    final cos = sideX / halfWidth, sin = sideY / halfWidth;
    return _addThinFrame(x, y, halfWidth, halfHeight, cos, sin, color);
  }

  bool _addTinyCard(RRect card, Paint paint) =>
      addsTiny &&
      Flut5SoftFill.hasEvenCorners(card) &&
      _addTinyRect(card.outerRect, card.tlRadiusX, paint);

  bool _addTinyRect(Rect rect, double radius, Paint paint) {
    if (!addsTiny) return false;
    final x = (rect.left + rect.right) / 2, y = (rect.top + rect.bottom) / 2;
    final halfWidth = rect.width.abs() / 2, halfHeight = rect.height.abs() / 2;
    if (paint.style == PaintingStyle.fill) {
      return _takesFill(paint) &&
          _addTinyBox(x, y, halfWidth, halfHeight, 1, 0, _lastFillColor);
    }
    if (!_takesStroke(paint)) return false;
    final width = _lastStrokeWidth, half = width / 2, color = _lastStrokeColor;
    if (radius > 0) {
      _traceCard(x, y, halfWidth, halfHeight, radius, reach: radius + half);
      if (_addOutline(half, color)) return true;
      // Sharp corners would show.
      if (radius * _scale > 1) return false;
    }
    if (_addFrame(x, y, halfWidth, halfHeight, 1, 0, width, color)) return true;
    final real = paint.strokeWidth / 2;
    final outerX = halfWidth + real, outerY = halfHeight + real;
    final innerX = math.max(halfWidth - real, 0);
    final innerY = math.max(halfHeight - real, 0);
    return _addTinyBox(
      x,
      y,
      outerX,
      outerY,
      1,
      0,
      Flut5ShapeMesh._colorOf(paint),
      1 - innerX * innerY / (outerX * outerY),
    );
  }

  bool _addTinyLine(double x1, double y1, double x2, double y2, Paint paint) {
    if (!addsTiny) return false;
    final alongX = x2 - x1, alongY = y2 - y1;
    final length = math.sqrt(alongX * alongX + alongY * alongY);
    final more =
        paint.strokeWidth *
        switch (paint.strokeCap) {
          StrokeCap.butt => 0,
          StrokeCap.square => 1,
          StrokeCap.round => 0.785398163,
        };
    final turns = length > 0;
    return _addTinyBox(
      (x1 + x2) / 2,
      (y1 + y2) / 2,
      (length + more) / 2,
      paint.strokeWidth / 2,
      turns ? alongX / length : 1,
      turns ? alongY / length : 0,
      Flut5ShapeMesh._colorOf(paint),
    );
  }
}
