part of 'flut5_shape_mesh.dart';

/// Shapes with any contour: arcs, custom shapes and lines with many corners.
///
/// What is filled has a band along its edge, half a device pixel to either
/// side, and triangles inside. An outline is a strip with a pair of corners
/// wherever it bends. Shapes whose parts would lie over each other are left to
/// the canvas, unless their colour hides that.
extension Flut5MeshContours on Flut5ShapeMesh {
  static final Flut5MeshContour _followed = Flut5MeshContour();

  /// How far straight pieces may be from a curve, in device pixels.
  static const double _tolerance = 1 / 32;

  /// Points closer than this to the one before, in device pixels, say nothing
  /// about the shape.
  static const double _apart = 1 / 64;

  /// Outlines of contours that lie over themselves may be drawn in a colour
  /// that looks the same twice.
  bool get _strokeHidesItself =>
      _lastStrokeColor >>> 24 == 0xFF && _lastStrokeMode == BlendMode.srcOver;
  bool get _fillHidesItself =>
      _lastFillColor >>> 24 == 0xFF && _lastFillMode == BlendMode.srcOver;

  Flut5MeshContour _startContour(double reach) => _followed
    ..start()
    ..tolerance = _tolerance / _scale
    ..reach = reach;

  /// Adds a piece of the ellipse in [rect] from the angle [start] on, filled or
  /// outlined as [paint] says. With [useCenter] it is a slice of a pie.
  bool addArc(
    Rect rect,
    double start,
    double sweep,
    bool useCenter,
    Paint paint,
  ) =>
      _addArc(rect, start, sweep, useCenter, paint) ||
      _addPixels(paint, (path) {
        final isPie = useCenter && rect.width > 0 && rect.height > 0;
        if (isPie) path.moveTo(rect.center.dx, rect.center.dy);
        path.arcTo(rect, start, sweep, !isPie);
        if (isPie) path.close();
      });

  bool _addArc(
    Rect rect,
    double start,
    double sweep,
    bool useCenter,
    Paint paint,
  ) {
    final isFilled = paint.style == PaintingStyle.fill;
    if (sweep.abs() >= 2 * math.pi) {
      // Outlined, a pie still has the lines to its middle.
      return (isFilled || !useCenter) && addEllipse(rect, paint);
    }
    _ownEdges++;
    if (!(isFilled ? _takesFill(paint) : _takesStroke(paint))) return false;
    final radiusX = rect.width / 2, radiusY = rect.height / 2;
    if (!(radiusX * _scale >= 1 && radiusY * _scale >= 1) ||
        !(math.max(radiusX, radiusY) * _scale <=
            Flut5ShapeMesh._largestCurve)) {
      return false;
    }
    final x = rect.left + radiusX, y = rect.top + radiusY;
    // With a thread of its own for drawing, hundreds of arcs are less work for
    // the app one by one. As quick as this they would stay below the time from
    // which Flut5MeshBalance finds that out.
    if (!isFilled &&
        !useCenter &&
        Flut5MeshBalance.ofPage == null &&
        paint.strokeCap == StrokeCap.round &&
        (radiusX - radiusY).abs() * _scale < 1 / 256 &&
        _addRoundArc(x, y, radiusX, start, sweep)) {
      return true;
    }
    final contour = _startContour(isFilled ? 0 : _lastStrokeWidth / 2);
    if (useCenter) contour.add(x, y);
    contour
      ..addArc(x, y, radiusX, radiusY, start, sweep)
      ..isClosed = useCenter || isFilled;
    return isFilled ? _fillContour() : _outlineContour(paint);
  }

  /// How far one piece of [_addRoundArc] turns at most. With more, its corners
  /// would leave the cell.
  static const double _mostTurn = math.pi / 4;

  /// Adds a piece of the outline around a circle with this [radius]: large pieces
  /// of what the shader knows as such an outline, and half a circle at each end.
  bool _addRoundArc(
    double x,
    double y,
    double radius,
    double start,
    double sweep,
  ) {
    final half = _lastStrokeWidth / 2, reach = half + 0.5 / _scale;
    final outer = radius + half, inner = radius - half;
    final turn = sweep.abs(), open = 2 * math.pi - turn;
    if (turn < 0.01 ||
        !(2 * half * _scale >= Flut5ShapeMesh._thinnest) ||
        !(inner * _scale >= 2) ||
        !(outer * _scale >= 3 && outer * _scale <= 62)) {
      return false;
    }
    // Nearly closed, its ends lie over each other.
    if (!_strokeHidesItself &&
        open < math.pi &&
        radius * math.sin(open / 2) < reach) {
      return false;
    }
    if (!(2 * half * _scale <= Flut5ShapeMesh._widestRing &&
            _startRing(outer, 2 * half)) &&
        !_startWideRing(outer, inner)) {
      return false;
    }
    final pieces = (turn / _mostTurn).ceil(), step = sweep / pieces;
    // The outer side goes around the circle: it touches it at both ends, and has
    // its corners in the middle of each piece.
    final far = radius + reach, near = radius - reach;
    final bent = far / math.cos(step / 2);
    _turn(x, y, 1, 0);
    _reserve(2 * pieces + 8 + 2 * 8);
    void add(double away, double cos, double sin) => _roundCorner(
      away * cos,
      away * sin,
      _cellX,
      _cellY,
      _units,
      _lastStrokeColor,
    );
    final startCos = math.cos(start), startSin = math.sin(start);
    final endCos = math.cos(start + sweep), endSin = math.sin(start + sweep);
    _startStrip();
    // An end has a corner in the middle of the line that it shares with the arc.
    // Without one here as well, a pixel right on that line could stay empty.
    add(radius, startCos, startSin);
    add(far, startCos, startSin);
    add(near, startCos, startSin);
    for (var i = 0; i < pieces; i++) {
      final angle = start + (i + 0.5) * step;
      final cos = math.cos(angle), sin = math.sin(angle);
      add(bent, cos, sin);
      add(near, cos, sin);
    }
    add(far, endCos, endSin);
    add(near, endCos, endSin);
    add(radius, endCos, endSin);
    _endStrip();
    final way = sweep.sign;
    _addRoundEnd(radius, startCos, startSin, -way);
    _addRoundEnd(radius, endCos, endSin, way);
    return true;
  }

  /// Adds half a circle at the end of an arc, on the side that [way] says.
  void _addRoundEnd(double radius, double cos, double sin, double way) {
    final half = _lastStrokeWidth / 2, reach = half + 0.5 / _scale;
    _startDisc(half);
    final units = reach * _units;
    final outX = -way * sin * reach, outY = way * cos * reach;
    _startStrip();
    for (var side = -1; side <= 1; side++) {
      final away = radius + side * reach, u = _cellX + side * units;
      final x = away * cos, y = away * sin;
      _corner(x, y, u, _cellY, _lastStrokeColor);
      _corner(x + outX, y + outY, u, _cellY + units, _lastStrokeColor);
    }
    _endStrip();
  }

  /// Adds the outline of an ellipse whose ends bend more tightly than it is
  /// wide. It has a hole with a corner at each end, or none at all.
  bool _addNarrowEllipse(Rect rect, Paint paint) {
    // Pixels are exact, where they may be used.
    if (paint.style == PaintingStyle.fill ||
        _canAddPixels ||
        !_takesStroke(paint)) {
      return false;
    }
    final radiusX = rect.width / 2, radiusY = rect.height / 2;
    final long = math.max(radiusX, radiusY), short = math.min(radiusX, radiusY);
    final half = _lastStrokeWidth / 2;
    if (!(2 * half * _scale >= Flut5ShapeMesh._thinnest) ||
        !(short * _scale >= 0.5 && long * _scale <= _longestNarrow)) {
      return false;
    }
    final uneven = long / short;
    final pieces = _piecesFor(long + half * uneven * uneven);
    // Along its longer side, whichever that is.
    final isUpright = radiusY > radiusX;
    _turn(
      rect.left + radiusX,
      rect.top + radiusY,
      isUpright ? 0 : 1,
      isUpright ? 1 : 0,
    );
    if (short > half) return _addNarrowRing(long, short, half, pieces);
    _addNarrowDisc(long, short, half, pieces);
    return true;
  }

  /// In device pixels. A longer one has few others beside it.
  static const double _longestNarrow = 128;

  /// Adds the outline around a hole. Returns `false` if that is so narrow that
  /// both of its sides are smoothed at once.
  bool _addNarrowRing(double long, double short, double half, int pieces) {
    final bulge = Flut5ShapeMesh._bulgeOf(pieces);
    final reach = half * bulge + 0.5 / _scale;
    if (reach >= short || reach * long <= short * short) return false;
    // Straight in from the points near an end, the inner side would be past the
    // middle line. There it is the corner of the hole. `steep` is how long the
    // way out from the first point is that isn't near one.
    final steep = reach * long / short;
    final cornerSine = math.sqrt(
      (steep * steep - short * short) / (long * long - short * short),
    );
    final corner =
        bulge *
        math.sqrt(1 - cornerSine * cornerSine) *
        (long - short * short / long);
    final circle = Flut5ShapeMesh._circleOf(pieces), color = _lastStrokeColor;
    final wide = 2 * half * _scale + 0.5;
    final high = Flut5ShapeMesh._high(wide);
    final edge = Flut5ShapeMesh._high(-0.5);
    // Each piece near an end takes four corners more.
    _reserve(6 * pieces + 4);
    _startStrip();
    var beforeX = 0.0, beforeY = 0.0;
    var wasNearEnd = false;
    for (var i = 0; i <= pieces; i++) {
      final at = i == pieces ? 0 : 2 * i;
      final cos = circle[at], sin = circle[at + 1];
      var outX = cos * short, outY = sin * long;
      final length = math.sqrt(outX * outX + outY * outY);
      outX *= reach / length;
      outY *= reach / length;
      final alongX = long * bulge * cos, alongY = short * bulge * sin;
      final farX = alongX + outX, farY = alongY + outY;
      final isNearEnd = length < steep;
      final nearX = !isNearEnd ? alongX - outX : (cos > 0 ? corner : -corner);
      final nearY = isNearEnd ? 0.0 : alongY - outY;
      if (isNearEnd && wasNearEnd) {
        // Between this point and the last one the inner side is a single corner,
        // further from the outer side than the outline is wide.
        final sideX = farX - beforeX, sideY = farY - beforeY;
        final away =
            ((nearX - beforeX) * sideY - (nearY - beforeY) * sideX).abs() /
            math.sqrt(sideX * sideX + sideY * sideY);
        final across = away * _scale - 0.5;
        _corner(beforeX, beforeY, -0.5, high, color);
        _corner(nearX, nearY, across, edge, color);
        _corner(farX, farY, -0.5, high, color);
        _corner(nearX, nearY, across, edge, color);
      }
      _corner(farX, farY, -0.5, high, color);
      _corner(nearX, nearY, wide, edge, color);
      beforeX = farX;
      beforeY = farY;
      wasNearEnd = isNearEnd;
    }
    _endStrip();
    return true;
  }

  /// Adds an outline that covers all of what it is around.
  void _addNarrowDisc(double long, double short, double half, int pieces) {
    final circle = Flut5ShapeMesh._circleOf(pieces);
    final bulge = Flut5ShapeMesh._bulgeOf(pieces);
    final color = _lastStrokeColor, fringe = 0.5 / _scale;
    final deep = (short + half) * _scale;
    final high = Flut5ShapeMesh._high(Flut5ShapeMesh._far);
    // From its edge to the middle line, which is as deep as it gets.
    final middle = long - short;
    _reserve(2 * pieces + 2);
    _startStrip();
    for (var i = 0; i <= pieces; i++) {
      final at = i == pieces ? 0 : 2 * i;
      final cos = circle[at], sin = circle[at + 1];
      final outX = cos * short, outY = sin * long;
      final out =
          (half * bulge + fringe) / math.sqrt(outX * outX + outY * outY);
      final x = long * bulge * cos + out * outX;
      final y = short * bulge * sin + out * outY;
      _corner(x, y, -0.5, high, color);
      _corner(middle * cos, 0, deep, high, color);
    }
    _endStrip();
  }

  /// Adds the polygon with these [corners], `x, y` pairs, whatever its form.
  bool _addAnyPolygon(Float32List corners, Paint paint) {
    final isFilled = paint.style == PaintingStyle.fill;
    if (!(isFilled ? _takesFill(paint) : _takesStroke(paint))) return false;
    final contour = _startContour(0);
    for (var i = 0; i + 1 < corners.length; i += 2) {
      contour.add(corners[i], corners[i + 1]);
    }
    contour.isClosed = true;
    return isFilled ? _fillContour() : _outlineContour(paint);
  }

  /// With skwasm the canvas is quicker with paths that go through more points
  /// than this if they cover few pixels, as they do in a pixelate scope.
  static const int _mostPointsForBlocks = 64;

  /// Adds the contours of [path], filled or outlined as [paint] says.
  bool addPath(Flut5TracedPath path, Paint paint) {
    if (kIsWasm && showsPixels && path.pointCount > _mostPointsForBlocks) return false;
    final vertexCount = _vertexCount, partCount = _partCount;
    if (_addPath(path, paint)) return true;
    if (!_canAddPixels) return false;
    _vertexCount = vertexCount;
    _partCount = partCount;
    return _addPathPixels(path, paint);
  }

  bool _addPath(Flut5TracedPath path, Paint paint) {
    _ownEdges++;
    final isFilled = paint.style == PaintingStyle.fill;
    if (!(isFilled ? _takesFill(paint) : _takesStroke(paint))) return false;
    final half = isFilled ? 0.0 : _lastStrokeWidth / 2;
    // What the contours have to keep clear of each other.
    final reach = isFilled ? 0.5 / _scale : 4 * half + 0.5 / _scale;
    if (!path.canTrace(
          apart: isFilled || !_strokeHidesItself ? 2 * reach : null,
        ) &&
        !(isFilled &&
            _fillHidesItself &&
            path.canTrace(apart: null) &&
            path.crossesClearly)) {
      return false;
    }
    final width = paint.strokeWidth;
    final isStraight = !isFilled && _hasThinSides(width) && path.isStraight;
    var isBetterAsPixels = false;
    return path.trace(
      _startContour(half),
      (contour, isClosed) {
        if (isBetterAsPixels) return false;
        contour.isClosed = isFilled || isClosed;
        if (isFilled) return _fillContour();
        final points = contour.points, count = contour.count;
        return isStraight &&
                _isOfThinSides(width, points, count, isClosed: isClosed)
            ? _addThinSides(points, count, isClosed: isClosed)
            : _outlineContour(paint);
      },
      takeOval: (oval, a, b, dx, dy) {
        // The width of an outline doesn't scale along.
        if (!isFilled && (a * a + b * b - 1).abs() > 1e-9) return false;
        enter(a, b, dx, dy);
        final isTaken =
            _addEllipse(oval, paint) || _addNarrowEllipse(oval, paint);
        leave();
        // At the ends of a narrow one the outline lies over itself.
        isBetterAsPixels =
            !isTaken && !isFilled && !_strokeHidesItself && _canAddPixels;
        return isTaken;
      },
      takeFacets: (facets, a, b, dx, dy) {
        if (!isFilled && (a * a + b * b - 1).abs() > 1e-9) return false;
        enter(a, b, dx, dy);
        final isTaken = _addFacets(facets, paint);
        leave();
        return isTaken;
      },
    );
  }

  // ── Filled ────────────────────────────────────────────────────────────

  static Float64List _outer = Float64List(2 * 64);
  static Float64List _inner = Float64List(2 * 64);

  /// Fills the contour. If it [keepsClear], one that comes closer than two device
  /// pixels to itself is left to the canvas: at a corner the band along the edge
  /// reaches in by up to one. Bands that lie over each other are darker than what
  /// they are to show, and the triangles between them reach out of the shape.
  bool _fillContour({bool keepsClear = false}) {
    final contour = _followed, fringe = 0.5 / _scale;
    if (!contour.measure(_apart / _scale) || contour.count < 3) {
      // A line or a dot has nothing inside.
      return contour.count < 3;
    }
    // The try alone writes over the shape that was traced last.
    _traced = null;
    if (contour.count <= Flut5ShapeMesh._mostContourPoints &&
        contour.traceConvex(_contour)) {
      _contourLength = contour.count;
      if (_addArea(_lastFillColor)) return true;
    }
    if (!contour.windsOnce()) return false;
    if (keepsClear && contour.comesBack(4 * fringe)) return false;
    final count = contour.count;
    if (2 * count > _outer.length) {
      _outer = Float64List(4 * count);
      _inner = Float64List(4 * count);
    }
    final outer = _outer, inner = _inner;
    if (!contour.move(fringe, outer) || !contour.move(-fringe, inner)) {
      return false;
    }
    final points = contour.points, way = contour.way;
    var sharpCorners = 0;
    contour.startPolygon();
    for (var i = 0; i < count; i++) {
      final x = inner[2 * i], y = inner[2 * i + 1];
      final side = contour.sharpSide(i);
      if (side != 0) sharpCorners++;
      if (side < 0 && x == points[2 * i] && y == points[2 * i + 1]) {
        final before = i == 0 ? count - 1 : i - 1, far = fringe * way;
        contour
          ..addCorner(
            x - far * contour.directionY(before),
            y + far * contour.directionX(before),
          )
          ..addCorner(x, y)
          ..addCorner(
            x - far * contour.directionY(i),
            y + far * contour.directionX(i),
          );
      } else {
        contour.addCorner(x, y);
      }
    }
    if (!contour.cut(_scale)) return false;
    _turn(0, 0, 1, 0);
    _reserve(2 * count + 4 * sharpCorners + 4 + 5 * contour.triangleCount);
    _addEdge(sharpCorners > 0);
    _addTriangles();
    return true;
  }

  /// Adds the band along the edge of the contour, between the copies of it in
  /// [_outer] and [_inner].
  void _addEdge(bool hasSharpCorners) {
    final contour = _followed, count = contour.count, points = contour.points;
    final outer = _outer, inner = _inner, color = _lastFillColor;
    final far = 0.5 / _scale * contour.way;
    final outside = Flut5ShapeMesh._high(-0.5);
    final inside = Flut5ShapeMesh._high(0.5);
    const away = Flut5ShapeMesh._far;
    _startStrip();
    for (var i = 0; i <= count; i++) {
      final at = i == count ? 0 : i;
      final x = points[2 * at], y = points[2 * at + 1];
      final outerX = outer[2 * at], outerY = outer[2 * at + 1];
      final innerX = inner[2 * at], innerY = inner[2 * at + 1];
      final side = hasSharpCorners ? contour.sharpSide(at) : 0;
      final before = at == 0 ? count - 1 : at - 1;
      if (side > 0 && outerX == x && outerY == y) {
        _corner(
          x + far * contour.directionY(before),
          y - far * contour.directionX(before),
          away,
          outside,
          color,
        );
        _corner(innerX, innerY, away, inside, color);
        if (i == count) break;
        _corner(x, y, away, outside, color);
        _corner(innerX, innerY, away, inside, color);
        _corner(
          x + far * contour.directionY(at),
          y - far * contour.directionX(at),
          away,
          outside,
          color,
        );
        _corner(innerX, innerY, away, inside, color);
      } else if (side < 0 && innerX == x && innerY == y) {
        _corner(outerX, outerY, away, outside, color);
        _corner(
          x - far * contour.directionY(before),
          y + far * contour.directionX(before),
          away,
          inside,
          color,
        );
        if (i == count) break;
        _corner(outerX, outerY, away, outside, color);
        _corner(x, y, away, inside, color);
        _corner(outerX, outerY, away, outside, color);
        _corner(
          x - far * contour.directionY(at),
          y + far * contour.directionX(at),
          away,
          inside,
          color,
        );
      } else {
        _corner(outerX, outerY, away, outside, color);
        _corner(innerX, innerY, away, inside, color);
      }
    }
    _endStrip();
  }

  /// Adds the triangles inside, as strips where they are next to each other.
  void _addTriangles() {
    final contour = _followed, triangles = contour.triangles;
    final end = 3 * contour.triangleCount;
    if (end == 0) return;
    var last = -1, beforeLast = -1;
    for (var at = 0; at < end; at += 3) {
      final a = triangles[at], b = triangles[at + 1], c = triangles[at + 2];
      final int corner;
      if (last == a) {
        corner = beforeLast == b ? c : (beforeLast == c ? b : -1);
      } else if (last == b) {
        corner = beforeLast == a ? c : (beforeLast == c ? a : -1);
      } else if (last == c) {
        corner = beforeLast == a ? b : (beforeLast == b ? a : -1);
      } else {
        corner = -1;
      }
      if (corner >= 0) {
        _addInside(corner);
        beforeLast = last;
        last = corner;
        continue;
      }
      if (last >= 0) _endStrip();
      // First the corner that the next triangle doesn't have.
      var first = a, second = b, third = c;
      if (at + 3 < end) {
        final d = triangles[at + 3], e = triangles[at + 4];
        final f = triangles[at + 5];
        if (a == d || a == e || a == f) {
          if (b == d || b == e || b == f) {
            first = c;
            second = a;
            third = b;
          } else {
            first = b;
            second = a;
          }
        }
      }
      _startStrip();
      _addInside(first);
      _addInside(second);
      _addInside(third);
      beforeLast = second;
      last = third;
    }
    _endStrip();
  }

  void _addInside(int corner) {
    final polygon = _followed.polygon;
    _corner(
      polygon[2 * corner],
      polygon[2 * corner + 1],
      Flut5ShapeMesh._far,
      Flut5ShapeMesh._high(0.5),
      _lastFillColor,
    );
  }

  // ── Outlined ──────────────────────────────────────────────────────────
  //
  // The two coordinates of a corner are its distances to the two sides of the
  // line. Only at an end one of them is the distance to that instead.

  static Uint8List _kinds = Uint8List(64);
  static Float64List _shares = Float64List(64);

  /// What an outline has at a point. Both sides meet in one corner each.
  static const int _isBend = 0;

  /// The inner sides meet, and the outer ones have a join between them.
  static const int _isJoin = 1;

  /// The line lies over itself on the inner side.
  static const int _isFold = 2;

  bool _outlineContour(Paint paint) {
    final contour = _followed, color = _lastStrokeColor;
    final half = _lastStrokeWidth / 2;
    if (!(2 * half * _scale >= Flut5ShapeMesh._thinnest)) return false;
    if (!contour.measure(_apart / _scale)) return false;
    final count = contour.count, isClosed = contour.isClosed;
    final cap = paint.strokeCap;
    if (count == 2) {
      final points = contour.points;
      return !isClosed &&
          _addLine(
            points[0],
            points[1],
            points[2],
            points[3],
            half,
            cap,
            color,
          );
    }
    final reach = half + 0.5 / _scale;
    final hidesItself = _strokeHidesItself;
    final pieces = _sortJoins(reach, paint.strokeJoin, cap, hidesItself);
    if (pieces == null || !hidesItself && contour.comesBack(2 * reach)) {
      if (hidesItself) return false;
      return isClosed
          ? _addTightRing(half, paint.strokeJoin)
          : _addTightLine(half, cap);
    }
    _wide = 2 * half * _scale + 0.5;
    _turn(0, 0, 1, 0);
    _reserve(2 * count + pieces);
    if (isClosed) {
      _startStrip();
      _findJointPair(0, reach, arrives: false);
      _addPair();
      for (var i = 1; i < count; i++) {
        _addJoint(i, half, paint.strokeJoin, goesOn: true);
      }
      _addJoint(0, half, paint.strokeJoin, goesOn: false);
      return true;
    }
    _addEnd(half, cap, isFirst: true);
    _startStrip();
    _addPair();
    if (_kinds[1] != _isBend) {
      _addJoint(1, half, paint.strokeJoin, goesOn: true);
    }
    for (var i = 2; i < count - 1; i++) {
      _addJoint(i, half, paint.strokeJoin, goesOn: true);
    }
    _endStrip();
    _addEnd(half, cap, isFirst: false);
    return true;
  }

  static Float64List _left = Float64List(2 * 64);
  static Float64List _right = Float64List(2 * 64);
  static Uint8List _leftGone = Uint8List(64);
  static Uint8List _rightGone = Uint8List(64);
  static final Flut5MeshContour _border = Flut5MeshContour();

  /// Adds an open line that bends more tightly than it is wide, without a pixel
  /// painted twice: at such a bend a whole stretch of its inner side is a single
  /// corner. Returns whether it doesn't lie over itself then.
  bool _addTightLine(double half, StrokeCap cap) {
    final contour = _followed, count = contour.count, last = count - 1;
    if (contour.isClosed || count < 4) return false;
    for (var i = 1; i < last; i++) {
      if (_isSharp(contour, i)) return false;
    }
    _makeRoomForSides(count);
    final fringe = 0.5 / _scale, reach = half + fringe;
    if (!contour.moveAside(-reach, _left, _leftGone) ||
        !contour.moveAside(reach, _right, _rightGone) ||
        !_bordersOnce(cap == StrokeCap.butt ? fringe : reach)) {
      return false;
    }
    _wide = 2 * half * _scale + 0.5;
    _turn(0, 0, 1, 0);
    _reserve(4 * count + 64 + 4 * _roundPieces(math.pi, reach));
    _hasSides = true;
    _addEnd(half, cap, isFirst: true);
    _startStrip();
    for (var i = 1; i < last; i++) {
      if (i > 1 && _hasTurn(i - 1, i)) _addSides(i, i - 1);
      _addSides(i, i);
    }
    _endStrip();
    _addEnd(half, cap, isFirst: false);
    _hasSides = false;
    return true;
  }

  /// [_addTightLine] for a closed one, around a hole that is still there.
  bool _addTightRing(double half, StrokeJoin join) {
    final contour = _followed, count = contour.count;
    if (!contour.windsOnce()) return false;
    for (var i = 0; i < count; i++) {
      if (contour.sharpSide(i) != 0 ||
          join != StrokeJoin.miter && _isSharp(contour, i)) {
        return false;
      }
    }
    _makeRoomForSides(count);
    // Outside and inside, here.
    final reach = half + 0.5 / _scale;
    if (!contour.move(reach, _left) ||
        !contour.move(-reach, _right) ||
        !_ringsOnce(_left, contour) ||
        !_ringsOnce(_right, contour)) {
      return false;
    }
    void findGone(Float64List side, Uint8List gone) {
      for (var i = 0; i < count; i++) {
        final next = i + 1 == count ? 0 : i + 1;
        final isGone =
            side[2 * i] == side[2 * next] &&
            side[2 * i + 1] == side[2 * next + 1];
        gone[i] = isGone ? 1 : 0;
      }
    }

    findGone(_left, _leftGone);
    findGone(_right, _rightGone);
    _wide = 2 * half * _scale + 0.5;
    _turn(0, 0, 1, 0);
    _reserve(4 * count + 8);
    _startStrip();
    _addSides(0, 0);
    for (var i = 1; i < count; i++) {
      if (_hasTurn(i - 1, i)) _addSides(i, i - 1);
      _addSides(i, i);
    }
    _addSides(0, count - 1);
    _endStrip();
    return true;
  }

  static void _makeRoomForSides(int count) {
    if (2 * count <= _left.length) return;
    _left = Float64List(4 * count);
    _right = Float64List(4 * count);
    _leftGone = Uint8List(2 * count);
    _rightGone = Uint8List(2 * count);
  }

  /// Whether the edges [a] and [b] need corners of their own where they meet.
  static bool _hasTurn(int a, int b) =>
      _leftGone[a] | _leftGone[b] | _rightGone[a] | _rightGone[b] != 0;

  /// Adds the corners on both sides of point [i], as those of [edge].
  void _addSides(int i, int edge) {
    final color = _lastStrokeColor, left = _left, right = _right;
    final leftX = left[2 * i], leftY = left[2 * i + 1];
    final rightX = right[2 * i], rightY = right[2 * i + 1];
    final toRight = _leftGone[edge] == 0
        ? _wide
        : _across(edge, leftX, leftY, right);
    final toLeft = _rightGone[edge] == 0
        ? _wide
        : _across(edge, rightX, rightY, left);
    _corner(leftX, leftY, -0.5, Flut5ShapeMesh._high(toRight), color);
    _corner(rightX, rightY, toLeft, Flut5ShapeMesh._high(-0.5), color);
  }

  /// How far a corner is from the [other] side of [edge], whose side here is
  /// gone. It is further away than the line is wide.
  double _across(int edge, double x, double y, Float64List other) {
    final contour = _followed;
    final away =
        (y - other[2 * edge + 1]) * contour.directionX(edge) -
        (x - other[2 * edge]) * contour.directionY(edge);
    return math.max(_wide, away.abs() * _scale - 0.5);
  }

  /// Whether a side of [contour] goes around once, the same way.
  bool _ringsOnce(Float64List side, Flut5MeshContour contour) {
    final border = _border..start();
    for (var i = 0; i < contour.count; i++) {
      border.add(side[2 * i], side[2 * i + 1]);
    }
    border.isClosed = true;
    return border.measure(_apart / _scale) &&
        border.windsOnce() &&
        border.way == contour.way;
  }

  /// Whether the two sides in [_left] and [_right], with ends that reach out by
  /// [atEnds], don't cross.
  bool _bordersOnce(double atEnds) {
    final contour = _followed, last = contour.count - 1;
    final border = _border..start();
    for (var i = 0; i <= last; i++) {
      border.add(_left[2 * i], _left[2 * i + 1]);
    }
    void addEnd(int i, double alongX, double alongY) {
      final (first, second) = i == 0 ? (_right, _left) : (_left, _right);
      for (final side in [first, second]) {
        border.add(
          side[2 * i] + atEnds * alongX,
          side[2 * i + 1] + atEnds * alongY,
        );
      }
    }

    addEnd(last, contour.arrivalX(last), contour.arrivalY(last));
    for (var i = last; i >= 0; i--) {
      border.add(_right[2 * i], _right[2 * i + 1]);
    }
    addEnd(0, -contour.leaveX(0), -contour.leaveY(0));
    border.isClosed = true;
    return border.measure(_apart / _scale) && border.windsOnce();
  }

  /// Whether a line has a corner at point [i] that shows, not just a bend of a
  /// curve.
  bool _isSharp(Flut5MeshContour contour, int i) =>
      contour.arrivalX(i) * contour.leaveX(i) +
          contour.arrivalY(i) * contour.leaveY(i) <
      _leastBend;

  /// The cosine of the largest angle between two pieces of a curve.
  static const double _leastBend = 0.8;

  /// Whether the sides are in [_left] and [_right].
  static bool _hasSides = false;

  /// Finds out what the outline has at each point. Returns how many corners
  /// more than two per point it takes at most, or `null` if the line would lie
  /// over itself and may not.
  int? _sortJoins(
    double reach,
    StrokeJoin join,
    StrokeCap cap,
    bool mayOverlap,
  ) {
    final contour = _followed, count = contour.count;
    if (count > _kinds.length) {
      _kinds = Uint8List(2 * count);
      _shares = Float64List(2 * count);
    }
    contour.findWays();
    final kinds = _kinds, shares = _shares, isClosed = contour.isClosed;
    final first = isClosed ? 0 : 1, last = isClosed ? count : count - 1;
    // A bend this slight has no join that shows.
    final slight = 4 * _tolerance / (reach * _scale);
    var pieces = 64 + 4 * _roundPieces(math.pi, reach);
    shares[0] = 0;
    shares[count - 1] = 0;
    for (var i = first; i < last; i++) {
      final ax = contour.arrivalX(i), ay = contour.arrivalY(i);
      final bx = contour.leaveX(i), by = contour.leaveY(i);
      final cross = ax * by - ay * bx, open = 1 + ax * bx + ay * by;
      if (open < 1e-6) {
        // It goes back the way it came.
        if (!mayOverlap) return null;
        kinds[i] = _isFold;
        shares[i] = 0;
        pieces += 22 + 2 * _roundPieces(math.pi, reach);
        continue;
      }
      // How much of the edges beside it the inner corner takes.
      shares[i] = cross / open * reach;
      final cut = 1 - math.sqrt(open / 2);
      if (cut < slight ||
          (join == StrokeJoin.miter && open >= Flut5ShapeMesh._sharpest)) {
        kinds[i] = _isBend;
      } else {
        kinds[i] = _isJoin;
        pieces += 16 + 2 * _roundPieces(math.pi, reach);
      }
    }
    // The edges have to be long enough for the inner corners.
    final atEnds = cap == StrokeCap.round ? 0.0 : 0.5 / _scale;
    for (var i = 0; i < contour.edgeCount; i++) {
      final next = i + 1 == count ? 0 : i + 1;
      final a = shares[i], b = shares[next];
      var needed = a * b > 0 ? (a + b).abs() : math.max(a.abs(), b.abs());
      if (!isClosed && (i == 0 || next == count - 1)) {
        needed += i == 0 && next == count - 1 ? 2 * atEnds : atEnds;
        if (contour.lengthOf(i) < atEnds) return null;
      }
      if (needed <= contour.lengthOf(i)) continue;
      if (!mayOverlap) return null;
      for (final point in [i, next]) {
        if (shares[point] == 0 || kinds[point] == _isFold) continue;
        kinds[point] = _isFold;
        shares[point] = 0;
        pieces += 22 + 2 * _roundPieces(math.pi, reach);
      }
    }
    return pieces;
  }

  /// How many straight pieces a turn by [angle] with this [radius] takes.
  int _roundPieces(double angle, double radius) => math.max(
    1,
    (angle * math.sqrt(radius * _scale / (8 * _tolerance))).ceil(),
  );

  // Where the two sides of the line are at some point of it.
  static double _leftX = 0;
  static double _leftY = 0;
  static double _rightX = 0;
  static double _rightY = 0;

  /// Finds the corners on both sides of ([x], [y]), at a right angle to the
  /// direction ([alongX], [alongY]).
  void _findPair(
    double x,
    double y,
    double alongX,
    double alongY,
    double reach,
  ) {
    _leftX = x - reach * alongY;
    _leftY = y + reach * alongX;
    _rightX = x + reach * alongY;
    _rightY = y - reach * alongX;
  }

  /// Finds the corners at point [i] on both sides of the edge that [arrives]
  /// there, or of the one that leaves.
  void _findJointPair(int i, double reach, {required bool arrives}) {
    if (_hasSides) {
      _leftX = _left[2 * i];
      _leftY = _left[2 * i + 1];
      _rightX = _right[2 * i];
      _rightY = _right[2 * i + 1];
      return;
    }
    final contour = _followed, kind = _kinds[i];
    final x = contour.points[2 * i], y = contour.points[2 * i + 1];
    final ax = contour.arrivalX(i), ay = contour.arrivalY(i);
    final bx = contour.leaveX(i), by = contour.leaveY(i);
    _findPair(x, y, arrives ? ax : bx, arrives ? ay : by, reach);
    if (kind == _isFold) return;
    final far = reach / (1 + ax * bx + ay * by);
    final meetX = far * (ay + by), meetY = far * (ax + bx);
    // At a join only the inner side goes to where the edges meet.
    if (kind == _isBend || _shares[i] > 0) {
      _leftX = x - meetX;
      _leftY = y + meetY;
    }
    if (kind == _isBend || _shares[i] < 0) {
      _rightX = x + meetX;
      _rightY = y - meetY;
    }
  }

  void _addLeft() => _corner(
    _leftX,
    _leftY,
    -0.5,
    Flut5ShapeMesh._high(_wide),
    _lastStrokeColor,
  );

  void _addRight() => _corner(
    _rightX,
    _rightY,
    _wide,
    Flut5ShapeMesh._high(-0.5),
    _lastStrokeColor,
  );

  void _addPair() {
    _addLeft();
    _addRight();
  }

  /// How far a corner on one side is from the other one, in device pixels.
  static double _wide = 0;

  void _addJoint(int i, double half, StrokeJoin join, {required bool goesOn}) {
    final reach = half + 0.5 / _scale;
    if (_kinds[i] == _isBend) {
      _findJointPair(i, reach, arrives: true);
      _addPair();
      if (!goesOn) _endStrip();
      return;
    }
    // What leads up to the first point after an end is there already.
    if (i != 1 || _followed.isClosed) {
      _findJointPair(i, reach, arrives: true);
      _addPair();
    }
    _endStrip();
    _addJoin(i, half, join);
    if (!goesOn) return;
    _startStrip();
    _findJointPair(i, reach, arrives: false);
    _addPair();
  }

  /// Fills the gap on the outer side of a corner, with [join] in it.
  void _addJoin(int i, double half, StrokeJoin join) {
    final contour = _followed, color = _lastStrokeColor;
    final fringe = 0.5 / _scale, reach = half + fringe;
    final x = contour.points[2 * i], y = contour.points[2 * i + 1];
    final ax = contour.arrivalX(i), ay = contour.arrivalY(i);
    final bx = contour.leaveX(i), by = contour.leaveY(i);
    final cross = ax * by - ay * bx, dot = ax * bx + ay * by, open = 1 + dot;
    // Away from the turn, at a right angle to each edge.
    final side = cross > 0 ? 1.0 : -1.0;
    final fromX = side * ay, fromY = -side * ax;
    final toX = side * by, toY = -side * bx;
    final deep = half * _scale, wide = 2 * deep + 0.5;
    void addMiddle(double depth) =>
        _corner(x, y, depth, Flut5ShapeMesh._high(depth), color);
    void addRim(double rimX, double rimY) =>
        _corner(x + rimX, y + rimY, wide, Flut5ShapeMesh._high(-0.5), color);
    if (_kinds[i] == _isFold) {
      // The middle may lie a hair beside the straight ends of both edges.
      for (final (awayX, awayY) in [(fromX, fromY), (toX, toY)]) {
        _startStrip();
        addRim(reach * awayX, reach * awayY);
        addMiddle(deep);
        addRim(-reach * awayX, -reach * awayY);
        _endStrip();
      }
    }
    if (_kinds[i] == _isJoin) {
      // Up to the corner of the inner sides.
      final far = reach / open;
      _startStrip();
      addRim(reach * fromX, reach * fromY);
      addMiddle(deep);
      _corner(
        x - side * far * (ay + by),
        y + side * far * (ax + bx),
        -0.5,
        Flut5ShapeMesh._high(wide),
        color,
      );
      addRim(reach * toX, reach * toY);
      _endStrip();
    }
    _startStrip();
    addRim(reach * fromX, reach * fromY);
    addMiddle(deep);
    if (join == StrokeJoin.round) {
      final angle = math.atan2(cross.abs(), dot);
      final pieces = _roundPieces(angle, reach);
      for (var piece = 1; piece < pieces; piece++) {
        final turn = side * angle * piece / pieces;
        final cos = reach * math.cos(turn), sin = reach * math.sin(turn);
        addRim(fromX * cos - fromY * sin, fromX * sin + fromY * cos);
        addMiddle(deep);
      }
    } else if (join == StrokeJoin.miter && open >= Flut5ShapeMesh._sharpest) {
      final far = reach / open;
      addRim(far * (fromX + toX), far * (fromY + toY));
      addMiddle(deep);
    } else {
      // Cut off from the corner of one edge to that of the other.
      final flat = math.sqrt(math.max(0, open / 2));
      final outX = flat > 1e-3 ? (fromX + toX) / (2 * flat) : ax;
      final outY = flat > 1e-3 ? (fromY + toY) / (2 * flat) : ay;
      final far = fringe / (1 + fromX * outX + fromY * outY);
      addRim(
        half * fromX + far * (fromX + outX),
        half * fromY + far * (fromY + outY),
      );
      addMiddle(deep * flat);
      addRim(half * toX + far * (toX + outX), half * toY + far * (toY + outY));
      addMiddle(deep);
    }
    addRim(reach * toX, reach * toY);
    _endStrip();
  }

  /// Adds an end of the line, and what lies between it and the next point.
  /// Leaves the sides of the line at that point in [_leftX] and the others.
  void _addEnd(double half, StrokeCap cap, {required bool isFirst}) {
    final contour = _followed, color = _lastStrokeColor;
    final i = isFirst ? 0 : contour.count - 1;
    final fringe = 0.5 / _scale, reach = half + fringe, deep = half * _scale;
    final x = contour.points[2 * i], y = contour.points[2 * i + 1];
    final alongX = isFirst ? contour.leaveX(i) : contour.arrivalX(i);
    final alongY = isFirst ? contour.leaveY(i) : contour.arrivalY(i);
    // Out of the line, and across it.
    final side = isFirst ? -1.0 : 1.0;
    final outX = side * alongX, outY = side * alongY;
    final acrossX = -outY, acrossY = outX;
    const away = Flut5ShapeMesh._far;
    final outside = Flut5ShapeMesh._high(-0.5);
    final far = switch (cap) {
      StrokeCap.butt => fringe,
      StrokeCap.round => 0.0,
      StrokeCap.square => half + fringe,
    };
    // Where the line itself begins, on both sides and in the middle. On the
    // inner side of a bend its first piece may be over before that.
    final near = cap == StrokeCap.round ? 0.0 : far - 2 * fringe;
    final next = isFirst ? 1 : i - 1;
    void findNext() => _findJointPair(next, reach, arrives: isFirst);
    double notPast(double cornerX, double cornerY) {
      final out = (cornerX - x) * outX + (cornerY - y) * outY;
      return math.max(near, math.min(out, far));
    }

    findNext();
    final nearLeft = notPast(_leftX, _leftY);
    final nearRight = notPast(_rightX, _rightY);
    final nearMiddle = notPast(
      contour.points[2 * next],
      contour.points[2 * next + 1],
    );
    final middleX = x + nearMiddle * outX, middleY = y + nearMiddle * outY;
    final leftX = x + nearLeft * outX - reach * alongY;
    final leftY = y + nearLeft * outY + reach * alongX;
    final rightX = x + nearRight * outX + reach * alongY;
    final rightY = y + nearRight * outY - reach * alongX;
    if (cap == StrokeCap.round) {
      final pieces = _roundPieces(math.pi, reach);
      _startStrip();
      for (var piece = 0; piece <= pieces; piece++) {
        if (piece > 0) _corner(x, y, away, Flut5ShapeMesh._high(deep), color);
        // At both ends exactly where the sides of the line start.
        final angle = math.pi * piece / pieces;
        final cos = piece == 0
            ? reach
            : (piece == pieces ? -reach : reach * math.cos(angle));
        final sin = piece == 0 || piece == pieces
            ? 0.0
            : reach * math.sin(angle);
        _corner(
          x + cos * acrossX + sin * outX,
          y + cos * acrossY + sin * outY,
          away,
          outside,
          color,
        );
      }
      _endStrip();
    } else {
      final farX = x + far * outX, farY = y + far * outY;
      final high = Flut5ShapeMesh._high(deep);
      double inside(double near) => (far - near) * _scale - 0.5;
      void addSide(double way, double nearX, double nearY, double near) {
        final sideX = way * reach * acrossX, sideY = way * reach * acrossY;
        _startStrip();
        _corner(farX + sideX, farY + sideY, -0.5, outside, color);
        _corner(farX, farY, -0.5, high, color);
        _corner(nearX, nearY, inside(near), outside, color);
        _corner(middleX, middleY, inside(nearMiddle), high, color);
        _endStrip();
      }

      addSide(side, leftX, leftY, nearLeft);
      addSide(-side, rightX, rightY, nearRight);
    }
    // The middle is a corner there, so it has to be one here as well.
    void findSides() {
      _leftX = leftX;
      _leftY = leftY;
      _rightX = rightX;
      _rightY = rightY;
    }

    _startStrip();
    findSides();
    _addLeft();
    findNext();
    _addLeft();
    _corner(middleX, middleY, deep, Flut5ShapeMesh._high(deep), color);
    _addRight();
    findSides();
    _addRight();
    _endStrip();
    findNext();
  }
}
