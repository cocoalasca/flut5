part of 'flut5_shape_mesh.dart';

/// Triangles next to each other, as in a strip or a fan: terrain, ribbons,
/// discs of slices.
///
/// The renderer has to work out on the CPU what such a path covers, about a
/// millisecond for a hundred triangles. Here the fill is the contour around
/// them, and an outline is a line along each side, with a join at each corner.
/// Sides that two triangles share are drawn once, unless they are very thin.
extension Flut5MeshFacets on Flut5ShapeMesh {
  bool _addFacets(Flut5Facets facets, Paint paint) {
    if (paint.style == PaintingStyle.fill) return _fillFacets(facets);
    // The lines lie over each other where they meet.
    return _strokeHidesItself && _outlineFacets(facets, paint.strokeJoin);
  }

  /// Whether it can't take an outline of a strip or a fan with [stroke], however
  /// that looks. Then there is no need to try what is filled.
  bool refusesFacetLines(Paint stroke) {
    _readStroke(stroke);
    return !_strokeHidesItself && !_canAddPixels;
  }

  bool _fillFacets(Flut5Facets facets) {
    // What a canvas shows where triangles lie over each other depends on which
    // way each of them goes: it fills that part, or leaves a hole.
    if (!facets.isUnfolded) return false;
    final contour = Flut5MeshContours._followed..start();
    facets.goAround(contour.add);
    contour.isClosed = true;
    return _fillContour(keepsClear: true);
  }

  bool _outlineFacets(Flut5Facets facets, StrokeJoin join) {
    final count = facets.length == 0 ? 0 : facets.pointCount;
    _turn(0, 0, 1, 0);
    // Lines as thin as a pixel a canvas draws one by one, without joins. A side
    // that two triangles share comes twice, and looks stronger.
    final isThin = _lastStrokeWidth * _scale < Flut5ShapeMesh._thinnest + 1e-6;
    final isFan = facets.isFan;
    final least = _shortestSide / _scale;
    var first = 0.0;
    for (var point = 1; point < count; point++) {
      final across = point == 1
          ? 0.0
          : _addFacetSide(facets, isFan ? point - 1 : point - 2, point);
      // The last side of a fan that goes all the way around is its first one.
      final isAround = facets.isRing && point == count - 1;
      final isShared = facets.isRing || (point > 1 && point < count - 1);
      final length = isAround
          ? first
          : _addFacetSide(
              facets,
              isFan ? 0 : point - 1,
              point,
              times: isThin && isShared ? 2 : 1,
            );
      if (!(length < _longestSide && across < _longestSide)) return false;
      if (point == 1) {
        first = length;
      } else if (length <= least && across <= least) {
        // A triangle without any size is a dot, as lines have round ends.
        return false;
      }
    }
    if (isThin) return true;
    if (join == StrokeJoin.round) {
      final half = _lastStrokeWidth / 2;
      for (var point = 0; point < count; point++) {
        final x = facets.xOf(point), y = facets.yOf(point);
        if (!_addDisc(x, y, half, _lastStrokeColor)) return false;
      }
      return true;
    }
    for (var facet = 0; facet < facets.length; facet++) {
      _addFacetJoins(facets, facet, join);
    }
    return true;
  }

  // An outline has the distance to its nearer side as its first coordinate. The
  // other one has no say.

  static const double _noSay = -Flut5ShapeMesh._far - 16;

  void _outlineRim(double x, double y) =>
      _corner(x, y, -0.5, _noSay, _lastStrokeColor);

  /// A corner as far inside as [deep] says, in device pixels.
  void _outlineInside(double x, double y, double deep) =>
      _corner(x, y, deep, _noSay, _lastStrokeColor);

  /// A side isn't as long as this unless one of its ends is nowhere, for example
  /// because of a division by zero. That would take everything in the same mesh
  /// along with it.
  static const double _longestSide = 1e30;

  /// Adds a line from the point [from] to the point [to], that many [times].
  /// Returns how long it is.
  double _addFacetSide(Flut5Facets facets, int from, int to, {int times = 1}) {
    final x1 = facets.xOf(from), y1 = facets.yOf(from);
    final x2 = facets.xOf(to), y2 = facets.yOf(to);
    final length = Flut5ShapeMesh._distance(x1, y1, x2, y2);
    if (!(length > 0 && length < _longestSide)) return length;
    final half = _lastStrokeWidth / 2, reach = half + 0.5 / _scale;
    final outX = (y2 - y1) / length * reach, outY = (x1 - x2) / length * reach;
    _reserve(8 * times);
    for (var time = 0; time < times; time++) {
      _startStrip();
      _outlineRim(x1 + outX, y1 + outY);
      _outlineRim(x2 + outX, y2 + outY);
      _outlineInside(x1, y1, half * _scale);
      _outlineInside(x2, y2, half * _scale);
      _outlineRim(x1 - outX, y1 - outY);
      _outlineRim(x2 - outX, y2 - outY);
      _endStrip();
    }
    return length;
  }

  /// A canvas takes no notice of shorter lines than this, in device pixels.
  static const double _shortestSide = 1 / 4096;

  /// Adds what the outline of a triangle has outside of its three corners.
  void _addFacetJoins(Flut5Facets facets, int facet, StrokeJoin join) {
    final turn = facets.turnOf(facet);
    if (turn == 0) return;
    // Its own way around, where a strip alternates.
    final way = facets.isFan || facet.isEven ? turn : -turn;
    final least = _shortestSide / _scale;
    for (var index = 0; index < 3; index++) {
      final before = facets.cornerOf(facet, (index + 2) % 3);
      final at = facets.cornerOf(facet, index);
      final after = facets.cornerOf(facet, (index + 1) % 3);
      final x = facets.xOf(at), y = facets.yOf(at);
      final fromX = x - facets.xOf(before), fromY = y - facets.yOf(before);
      final toX = facets.xOf(after) - x, toY = facets.yOf(after) - y;
      final fromLength = math.sqrt(fromX * fromX + fromY * fromY);
      final toLength = math.sqrt(toX * toX + toY * toY);
      // A side that isn't there but for rounding has no direction. Without it
      // the other two are one line, there and back.
      if (fromLength < least || toLength < least) continue;
      final from = way / fromLength, to = way / toLength;
      _addFacetJoin(
        x,
        y,
        fromY * from,
        -fromX * from,
        toY * to,
        -toX * to,
        isPointed: join == StrokeJoin.miter,
      );
    }
  }

  /// Fills the gap at ([x], [y]) between two lines whose sides are that way:
  /// ([outX], [outY]) for the one that ends there, ([nextX], [nextY]) for the one
  /// that starts.
  void _addFacetJoin(
    double x,
    double y,
    double outX,
    double outY,
    double nextX,
    double nextY, {
    required bool isPointed,
  }) {
    final fringe = 0.5 / _scale, half = _lastStrokeWidth / 2;
    final reach = half + fringe, deep = half * _scale;
    final open = 1 + outX * nextX + outY * nextY;
    _reserve(9);
    _startStrip();
    _outlineRim(x + reach * outX, y + reach * outY);
    _outlineInside(x, y, deep);
    if (isPointed && open >= Flut5ShapeMesh._sharpest) {
      final far = reach / open;
      _outlineRim(x + far * (outX + nextX), y + far * (outY + nextY));
    } else {
      // Cut off straight, this far from the corner and in that direction.
      final cut = math.sqrt(math.max(0, open / 2));
      final isBack = cut < 1e-3;
      final wayX = isBack ? -outY : (outX + nextX) / (2 * cut);
      final wayY = isBack ? outX : (outY + nextY) / (2 * cut);
      final far = fringe / (1 + outX * wayX + outY * wayY);
      _outlineRim(
        x + half * outX + far * (outX + wayX),
        y + half * outY + far * (outY + wayY),
      );
      _outlineInside(x, y, deep * cut);
      _outlineRim(
        x + half * nextX + far * (nextX + wayX),
        y + half * nextY + far * (nextY + wayY),
      );
      _outlineInside(x, y, deep);
    }
    _outlineRim(x + reach * nextX, y + reach * nextY);
    _endStrip();
  }
}
