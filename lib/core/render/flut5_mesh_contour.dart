import 'dart:math' as math;
import 'dart:typed_data';

/// One contour of a shape as points, and what it takes to make triangles of
/// what it encloses: its edges, copies of it moved in and out, and triangles
/// between its points.
///
/// Curves become straight pieces that stay within [tolerance] of them. One
/// object serves for one contour after the other.
class Flut5MeshContour() {
  /// More points than this take longer than a canvas call for the shape.
  static const int mostPoints = 1024;

  /// The most corners of a polygon that has to be cut into triangles one by one,
  /// which takes ever longer the more there are.
  static const int _mostToClip = 128;

  /// The same for one that covers at least [_largeArea] device pixels: a browser
  /// takes many times as long for those as for small ones, and longer than this.
  static const int _mostToClipIfLarge = 256;
  static const double _largeArea = 32768;

  /// Where the points are, `x, y` pairs.
  Float64List points = Float64List(2 * 64);
  int count = 0;
  bool isClosed = false;

  /// How far a straight piece may be from its curve.
  double tolerance = 1 / 64;

  /// How far an outline around the contour reaches to either side. The outer
  /// side of a bend is longer, and takes more pieces.
  double reach = 0;

  /// Where curves start and end: the number of the point, negative and one less
  /// for an end, and which way the curve goes there. The straight pieces beside
  /// it go a little elsewhere.
  Int32List _curveEnds = Int32List(32);
  Float64List _curveDirections = Float64List(2 * 32);
  int _curveEndCount = 0;

  void start() {
    count = 0;
    isClosed = false;
    _curveEndCount = 0;
  }

  /// Turns the directions of all curves by the angle of ([a], [b]).
  void turnCurves(double a, double b) {
    final directions = _curveDirections;
    for (var at = 0; at < 2 * _curveEndCount; at += 2) {
      final x = directions[at], y = directions[at + 1];
      directions[at] = a * x - b * y;
      directions[at + 1] = b * x + a * y;
    }
  }

  void _noteCurveStart(double x, double y) => _noteCurve(count - 1, x, y);
  void _noteCurveEnd(double x, double y) => _noteCurve(-count, x, y);

  void _noteCurve(int end, double x, double y) {
    if (x == 0 && y == 0) return;
    if (_curveEndCount == _curveEnds.length) {
      _curveEnds = Int32List(2 * _curveEndCount)..setAll(0, _curveEnds);
      _curveDirections = Float64List(4 * _curveEndCount)
        ..setAll(0, _curveDirections);
    }
    _curveEnds[_curveEndCount] = end;
    _curveDirections[2 * _curveEndCount] = x;
    _curveDirections[2 * _curveEndCount + 1] = y;
    _curveEndCount++;
  }

  void add(double x, double y) {
    final at = 2 * count;
    if (at == points.length) {
      points = Float64List(2 * at)..setAll(0, points);
    }
    points[at] = x;
    points[at + 1] = y;
    count++;
  }

  // ── Curves ────────────────────────────────────────────────────────────
  //
  // Straight pieces between points of a curve all lie on its inner side, and
  // make a shape too small. So the points in between move out a little, until
  // there is as much on either side.

  /// Pieces for a curve that takes [least] of them by itself and turns by
  /// [turn], which its outline has to follow as well.
  int _pieces(double least, double turn) {
    final forTurn = turn * math.sqrt(reach / (8 * tolerance));
    final pieces = math.max(least, forTurn);
    // It isn't a number if a point of the curve is none. The points in between
    // aren't either then, and [measure] finds them.
    if (!(pieces < mostPoints)) return mostPoints;
    return pieces > 1 ? pieces.ceil() : 1;
  }

  static double _turnBetween(double ax, double ay, double bx, double by) {
    final cross = ax * by - ay * bx, dot = ax * bx + ay * by;
    return cross == 0 && dot >= 0 ? 0 : math.atan2(cross, dot).abs();
  }

  void quadTo(double cx, double cy, double x, double y) {
    final x0 = points[2 * count - 2], y0 = points[2 * count - 1];
    _noteCurveStart(cx - x0, cy - y0);
    final bendX = x0 - 2 * cx + x, bendY = y0 - 2 * cy + y;
    final bend = math.sqrt(bendX * bendX + bendY * bendY);
    final pieces = _pieces(
      math.sqrt(bend / (4 * tolerance)),
      reach == 0 ? 0 : _turnBetween(cx - x0, cy - y0, x - cx, y - cy),
    );
    final out = 1 / (6 * pieces * pieces);
    for (var i = 1; i < pieces; i++) {
      final t = i / pieces, s = 1 - t;
      final a = s * s, b = 2 * s * t, c = t * t;
      add(
        a * x0 + b * cx + c * x - out * bendX,
        a * y0 + b * cy + c * y - out * bendY,
      );
    }
    add(x, y);
    _noteCurveEnd(x - cx, y - cy);
  }

  void conicTo(double cx, double cy, double x, double y, double weight) {
    final x0 = points[2 * count - 2], y0 = points[2 * count - 1];
    _noteCurveStart(cx - x0, cy - y0);
    final bendX = x0 - 2 * cx + x, bendY = y0 - 2 * cy + y;
    final bend = math.sqrt(bendX * bendX + bendY * bendY);
    final pieces = _pieces(
      math.sqrt(math.max(1.0, weight) * bend / (4 * tolerance)),
      reach == 0 ? 0 : _turnBetween(cx - x0, cy - y0, x - cx, y - cy),
    );
    var beforeX = x0, beforeY = y0;
    var atX = x0, atY = y0;
    for (var i = 1; i <= pieces; i++) {
      final t = i / pieces, s = 1 - t;
      final a = s * s, b = 2 * s * t * weight, c = t * t;
      final unit = 1 / (a + b + c);
      final nextX = (a * x0 + b * cx + c * x) * unit;
      final nextY = (a * y0 + b * cy + c * y) * unit;
      if (i > 1) {
        add(
          atX - (beforeX - 2 * atX + nextX) / 12,
          atY - (beforeY - 2 * atY + nextY) / 12,
        );
      }
      beforeX = atX;
      beforeY = atY;
      atX = nextX;
      atY = nextY;
    }
    add(x, y);
    _noteCurveEnd(x - cx, y - cy);
  }

  void cubicTo(double ax, double ay, double bx, double by, double x, double y) {
    final x0 = points[2 * count - 2], y0 = points[2 * count - 1];
    _noteCurveStart(ax - x0, ay - y0);
    final firstX = x0 - 2 * ax + bx, firstY = y0 - 2 * ay + by;
    final secondX = ax - 2 * bx + x, secondY = ay - 2 * by + y;
    final bend = math.sqrt(
      math.max(
        firstX * firstX + firstY * firstY,
        secondX * secondX + secondY * secondY,
      ),
    );
    final pieces = _pieces(
      math.sqrt(0.75 * bend / tolerance),
      reach == 0
          ? 0
          : _turnBetween(ax - x0, ay - y0, bx - ax, by - ay) +
                _turnBetween(bx - ax, by - ay, x - bx, y - by),
    );
    final out = 1 / (2 * pieces * pieces);
    for (var i = 1; i < pieces; i++) {
      final t = i / pieces, s = 1 - t;
      final a = s * s * s, b = 3 * s * s * t, c = 3 * s * t * t, d = t * t * t;
      add(
        a * x0 + b * ax + c * bx + d * x - out * (s * firstX + t * secondX),
        a * y0 + b * ay + c * by + d * y - out * (s * firstY + t * secondY),
      );
    }
    add(x, y);
    _noteCurveEnd(x - bx, y - by);
  }

  /// Adds a piece of an ellipse around ([x], [y]), both ends included.
  void addArc(
    double x,
    double y,
    double radiusX,
    double radiusY,
    double start,
    double sweep,
  ) {
    final radius = math.max(radiusX, radiusY);
    final turn = sweep.abs();
    // On an ellipse the pieces near its ends turn by more than the others.
    final uneven = radius / math.max(1e-9, math.min(radiusX, radiusY));
    final pieces = _pieces(
      turn * math.sqrt(radius / (8 * tolerance)),
      turn * math.min(uneven, 8),
    );
    final step = sweep / pieces, bulge = 1 + step * step / 12;
    final isWhole = turn >= 2 * math.pi;
    for (var i = 0; i <= pieces; i++) {
      final isEnd = !isWhole && (i == 0 || i == pieces);
      final size = isEnd ? 1.0 : bulge;
      final cos = math.cos(start + step * i), sin = math.sin(start + step * i);
      add(x + size * radiusX * cos, y + size * radiusY * sin);
      if (!isEnd) continue;
      final alongX = -sweep * radiusX * sin, alongY = sweep * radiusY * cos;
      i == 0 ? _noteCurveStart(alongX, alongY) : _noteCurveEnd(alongX, alongY);
    }
  }

  // ── Edges ─────────────────────────────────────────────────────────────

  /// Per edge, which starts at the point of the same number: its direction as
  /// a unit vector, and its length.
  Float64List _edges = Float64List(3 * 64);
  int edgeCount = 0;

  /// `1` if the points go around clockwise on the screen, or `-1`.
  double way = 1;
  bool isConvex = false;

  double directionX(int edge) => _edges[3 * edge];
  double directionY(int edge) => _edges[3 * edge + 1];
  double lengthOf(int edge) => _edges[3 * edge + 2];

  /// Leaves out points closer than [apart] to the one before, and measures the
  /// edges. Returns whether there are any.
  bool measure(double apart) {
    final points = this.points;
    final least = apart * apart;
    var kept = 0, curveEnd = 0;
    for (var i = 0; i < count; i++) {
      // Those before this point stay where the last one kept is.
      for (; curveEnd < _curveEndCount; curveEnd++) {
        final end = _curveEnds[curveEnd];
        if ((end < 0 ? -end - 1 : end) >= i) break;
        _curveEnds[curveEnd] = end < 0 ? -kept : kept - 1;
      }
      final x = points[2 * i], y = points[2 * i + 1];
      if (kept > 0) {
        final dx = x - points[2 * kept - 2], dy = y - points[2 * kept - 1];
        final far = dx * dx + dy * dy;
        // A mesh has 32-bit numbers, which end at 1e38. This one is squared.
        if (!(far < 1e60)) return false;
        if (far < least) continue;
      }
      points[2 * kept] = x;
      points[2 * kept + 1] = y;
      kept++;
    }
    while (isClosed && kept > 1) {
      final dx = points[0] - points[2 * kept - 2];
      final dy = points[1] - points[2 * kept - 1];
      if (dx * dx + dy * dy >= least) break;
      kept--;
    }
    for (; curveEnd < _curveEndCount; curveEnd++) {
      _curveEnds[curveEnd] = _curveEnds[curveEnd] < 0 ? -kept : kept - 1;
    }
    count = kept;
    edgeCount = isClosed ? kept : kept - 1;
    if (kept < 2 || kept > mostPoints) return false;
    if (3 * kept > _edges.length) _edges = Float64List(6 * kept);
    final edges = _edges;
    for (var i = 0; i < edgeCount; i++) {
      final next = i + 1 == kept ? 0 : i + 1;
      final dx = points[2 * next] - points[2 * i];
      final dy = points[2 * next + 1] - points[2 * i + 1];
      final length = math.sqrt(dx * dx + dy * dy);
      edges[3 * i] = dx / length;
      edges[3 * i + 1] = dy / length;
      edges[3 * i + 2] = length;
    }
    return true;
  }

  /// Per point: which way the contour arrives there, and which way it leaves, as
  /// unit vectors.
  Float64List _ways = Float64List(4 * 64);
  double arrivalX(int point) => _ways[4 * point];
  double arrivalY(int point) => _ways[4 * point + 1];
  double leaveX(int point) => _ways[4 * point + 2];
  double leaveY(int point) => _ways[4 * point + 3];

  /// Finds [arrivalX] and the others: along the edges, or along the curves they
  /// stand for.
  void findWays() {
    if (4 * count > _ways.length) _ways = Float64List(8 * count);
    final ways = _ways, edges = _edges, last = count - 1;
    for (var i = 0; i < count; i++) {
      final before = 3 * (i > 0 ? i - 1 : (isClosed ? last : 0));
      final after = 3 * (i < last || isClosed ? i : last - 1);
      ways[4 * i] = edges[before];
      ways[4 * i + 1] = edges[before + 1];
      ways[4 * i + 2] = edges[after];
      ways[4 * i + 3] = edges[after + 1];
    }
    for (var i = 0; i < _curveEndCount; i++) {
      final end = _curveEnds[i], x = _curveDirections[2 * i];
      final y = _curveDirections[2 * i + 1];
      // The last point may be the first again.
      final point = end < 0 ? -end - 1 : end;
      final at = 4 * (point >= count ? 0 : point) + (end < 0 ? 0 : 2);
      final unit = 1 / math.sqrt(x * x + y * y);
      final along = (x * ways[at] + y * ways[at + 1]) * unit;
      // Where points were left out there may be another curve.
      if (!(along > 0.8)) continue;
      ways[at] = x * unit;
      ways[at + 1] = y * unit;
    }
  }

  /// Writes every point to [into], and after each how far it moves when the
  /// contour grows by 1: four numbers a point. Returns whether the contour is
  /// convex, goes around once and has no corner that would be cut off
  /// ([sharpSide]). Only then this is all it takes to move it.
  bool traceConvex(Float64List into) {
    final count = this.count, edges = _edges, points = this.points;
    if (!isClosed || count < 3) return false;
    var way = 0.0;
    // How often it turns from going right to going left, or back.
    var turnsBack = 0;
    var fromX = edges[3 * count - 3], fromY = edges[3 * count - 2];
    var wasRight = fromX > 0;
    for (var i = 0; i < count; i++) {
      final toX = edges[3 * i], toY = edges[3 * i + 1];
      final cross = fromX * toY - fromY * toX;
      final open = 1 + fromX * toX + fromY * toY;
      if (open < _sharp) return false;
      if (cross > 1e-6 || cross < -1e-6) {
        if (cross * way < 0) return false;
        way = cross;
      }
      final isRight = toX > 0;
      if (isRight != wasRight) turnsBack++;
      wasRight = isRight;
      into[4 * i] = points[2 * i];
      into[4 * i + 1] = points[2 * i + 1];
      into[4 * i + 2] = (fromY + toY) / open;
      into[4 * i + 3] = -(fromX + toX) / open;
      fromX = toX;
      fromY = toY;
    }
    if (turnsBack != 2 || way == 0) return false;
    if (way < 0) {
      for (var at = 2; at < 4 * count; at += 4) {
        into[at] = -into[at];
        into[at + 1] = -into[at + 1];
      }
    }
    return true;
  }

  /// Finds out which way the points go around. Returns whether they do so once
  /// and without crossing.
  bool windsOnce() {
    final count = this.count, edges = _edges, points = this.points;
    if (!isClosed || count < 3) return false;
    var turns = 0.0;
    var hasLeft = false, hasRight = false;
    var fromX = edges[3 * count - 3], fromY = edges[3 * count - 2];
    for (var i = 0; i < count; i++) {
      final toX = edges[3 * i], toY = edges[3 * i + 1];
      final cross = fromX * toY - fromY * toX, dot = fromX * toX + fromY * toY;
      if (cross > 1e-6) {
        hasRight = true;
      } else if (cross < -1e-6) {
        hasLeft = true;
      } else if (dot < 0) {
        // It goes back the way it came.
        return false;
      }
      turns += math.atan2(cross, dot);
      fromX = toX;
      fromY = toY;
    }
    way = turns > 0 ? 1 : -1;
    if ((turns.abs() - 2 * math.pi).abs() > 0.01) return false;
    isConvex = !(hasLeft && hasRight);
    if (isConvex) return true;
    if (!_findStretches()) return false;
    for (var a = 0; a < _stretchCount; a++) {
      for (var b = a + 1; b < _stretchCount; b++) {
        if (_stretchesCross(points, a, b)) return false;
      }
    }
    return true;
  }

  // Stretches of the contour that keep going to the right, or to the left. No
  // two edges of one cross, and those of two are quickly compared.

  static const int _mostStretches = 32;
  final Int32List _stretchEnds = Int32List(_mostStretches);
  final Float64List _stretchBoxes = Float64List(4 * _mostStretches);
  int _stretchCount = 0;

  bool _findStretches() {
    final count = this.count, points = this.points;
    _stretchCount = 0;
    var side = 0.0;
    var left = points[0], right = left, top = points[1], bottom = top;
    for (var i = 0; i < edgeCount; i++) {
      final next = i + 1 == count ? 0 : i + 1;
      final x = points[2 * next], y = points[2 * next + 1];
      final fromX = points[2 * i], fromY = points[2 * i + 1];
      final step = x - fromX;
      if ((step < 0 && side > 0) || (step > 0 && side < 0)) {
        if (!_endStretch(i, left, top, right, bottom)) return false;
        left = right = fromX;
        top = bottom = fromY;
      }
      if (step != 0) side = step;
      if (x < left) left = x;
      if (x > right) right = x;
      if (y < top) top = y;
      if (y > bottom) bottom = y;
    }
    return _endStretch(edgeCount, left, top, right, bottom);
  }

  bool _endStretch(
    int end,
    double left,
    double top,
    double right,
    double bottom,
  ) {
    final stretch = _stretchCount;
    if (stretch == _mostStretches) return false;
    _stretchEnds[stretch] = end;
    _stretchBoxes[4 * stretch] = left;
    _stretchBoxes[4 * stretch + 1] = top;
    _stretchBoxes[4 * stretch + 2] = right;
    _stretchBoxes[4 * stretch + 3] = bottom;
    _stretchCount++;
    return true;
  }

  int _startOf(int stretch) => stretch == 0 ? 0 : _stretchEnds[stretch - 1];

  bool _stretchesCross(Float64List points, int a, int b) {
    final boxes = _stretchBoxes, i = 4 * a, j = 4 * b;
    if (boxes[i] > boxes[j + 2] ||
        boxes[j] > boxes[i + 2] ||
        boxes[i + 1] > boxes[j + 3] ||
        boxes[j + 1] > boxes[i + 3]) {
      return false;
    }
    final startA = _startOf(a), endA = _stretchEnds[a];
    final startB = _startOf(b), endB = _stretchEnds[b];
    final stepA = points[2 * (endA % count)] >= points[2 * startA] ? 1 : -1;
    final stepB = points[2 * (endB % count)] >= points[2 * startB] ? 1 : -1;
    // Both from left to right, edge by edge.
    var edgeA = stepA > 0 ? startA : endA - 1;
    var edgeB = stepB > 0 ? startB : endB - 1;
    while (edgeA >= startA && edgeA < endA && edgeB >= startB && edgeB < endB) {
      if (_edgesCross(points, edgeA, edgeB)) return true;
      final rightA = _rightOf(points, edgeA), rightB = _rightOf(points, edgeB);
      if (rightA <= rightB) edgeA += stepA;
      if (rightB <= rightA) edgeB += stepB;
    }
    return false;
  }

  double _rightOf(Float64List points, int edge) => math.max(
    points[2 * edge],
    points[2 * (edge + 1 == count ? 0 : edge + 1)],
  );

  /// Whether two edges have a point in common, other than where they are next
  /// to each other.
  bool _edgesCross(Float64List points, int a, int b) {
    final count = this.count;
    final nextA = a + 1 == count ? 0 : a + 1,
        nextB = b + 1 == count ? 0 : b + 1;
    if (nextA == b || nextB == a) return false;
    final ax = points[2 * a], ay = points[2 * a + 1];
    final bx = points[2 * nextA], by = points[2 * nextA + 1];
    final cx = points[2 * b], cy = points[2 * b + 1];
    final dx = points[2 * nextB], dy = points[2 * nextB + 1];
    final c = (bx - ax) * (cy - ay) - (by - ay) * (cx - ax);
    final d = (bx - ax) * (dy - ay) - (by - ay) * (dx - ax);
    if (c * d > 0) return false;
    final e = (dx - cx) * (ay - cy) - (dy - cy) * (ax - cx);
    final f = (dx - cx) * (by - cy) - (dy - cy) * (bx - cx);
    if (e * f > 0) return false;
    if (c == 0 && d == 0) {
      // On one line. They only touch if they overlap along it.
      return math.max(ax, bx) >= math.min(cx, dx) &&
          math.max(cx, dx) >= math.min(ax, bx) &&
          math.max(ay, by) >= math.min(cy, dy) &&
          math.max(cy, dy) >= math.min(ay, by);
    }
    return true;
  }

  /// Whether it comes closer than [apart] to where it was before, having turned
  /// by a right angle or more since then. An outline half as wide would lie
  /// over itself there.
  bool comesBack(double apart) {
    final points = this.points, count = this.count, edgeCount = this.edgeCount;
    if (!_findStretches()) return true;
    final turns = _measureTurns();
    final total = isClosed
        ? turns[edgeCount - 1] + _turnAt(_edges, edgeCount - 1, 0)
        : double.infinity;
    final ends = _stretchEnds, boxes = _stretchBoxes;
    // The first edge that has turned enough since edge `i`. It only ever moves
    // on, as the turns add up.
    var first = 2, firstStretch = 0;
    for (var i = 0; i + 2 < edgeCount; i++) {
      final before = turns[i];
      if (first < i + 2) first = i + 2;
      while (first < edgeCount && turns[first] - before < _rightAngle) {
        first++;
      }
      if (first == edgeCount) return false;
      while (ends[firstStretch] <= first) {
        firstStretch++;
      }
      final x1 = points[2 * i], y1 = points[2 * i + 1];
      final x2 = points[2 * i + 2], y2 = points[2 * i + 3];
      final left = (x1 < x2 ? x1 : x2) - apart;
      final right = (x1 < x2 ? x2 : x1) + apart;
      final top = (y1 < y2 ? y1 : y2) - apart;
      final bottom = (y1 < y2 ? y2 : y1) + apart;
      var j = first;
      for (var stretch = firstStretch; j < edgeCount; stretch++) {
        final end = ends[stretch], box = 4 * stretch;
        if (boxes[box] > right ||
            boxes[box + 2] < left ||
            boxes[box + 1] > bottom ||
            boxes[box + 3] < top) {
          j = end;
          continue;
        }
        var x3 = points[2 * j], y3 = points[2 * j + 1];
        while (j < end) {
          if (total - (turns[j] - before) < _rightAngle ||
              (isClosed && i + edgeCount == j + 1)) {
            // From here on it is near because it closes.
            j = edgeCount;
            break;
          }
          final next = j + 1 == count ? 0 : j + 1;
          final x4 = points[2 * next], y4 = points[2 * next + 1];
          if ((x3 > right && x4 >= x3) || (x3 < left && x4 <= x3)) {
            // Nothing more comes near before it turns back.
            j = end;
            break;
          }
          if (!((x3 > right && x4 > right) ||
                  (x3 < left && x4 < left) ||
                  (y3 > bottom && y4 > bottom) ||
                  (y3 < top && y4 < top)) &&
              (_edgesCross(points, i, j) ||
                  _isNear(x1, y1, x3, y3, x4, y4, apart) ||
                  _isNear(x2, y2, x3, y3, x4, y4, apart) ||
                  _isNear(x3, y3, x1, y1, x2, y2, apart) ||
                  _isNear(x4, y4, x1, y1, x2, y2, apart))) {
            return true;
          }
          x3 = x4;
          y3 = y4;
          j++;
        }
      }
    }
    return false;
  }

  Float64List _measureTurns() {
    final edges = _edges, edgeCount = this.edgeCount;
    if (edgeCount > _turns.length) _turns = Float64List(2 * edgeCount);
    final turns = _turns..[0] = 0;
    var turned = 0.0, fromX = edges[0], fromY = edges[1];
    for (var i = 1; i < edgeCount; i++) {
      final toX = edges[3 * i], toY = edges[3 * i + 1];
      final cross = fromX * toY - fromY * toX, dot = fromX * toX + fromY * toY;
      if (cross != 0 || dot < 0) turned += math.atan2(cross, dot).abs();
      turns[i] = turned;
      fromX = toX;
      fromY = toY;
    }
    return turns;
  }

  /// Per edge: how much the contour has turned since the first one, whichever
  /// way.
  Float64List _turns = Float64List(64);
  static const double _rightAngle = math.pi / 2 - 0.01;

  static double _turnAt(Float64List edges, int before, int after) =>
      _turnBetween(
        edges[3 * before],
        edges[3 * before + 1],
        edges[3 * after],
        edges[3 * after + 1],
      );

  /// Whether ([x], [y]) is closer than [apart] to the line between two points.
  static bool _isNear(
    double x,
    double y,
    double x1,
    double y1,
    double x2,
    double y2,
    double apart,
  ) {
    final alongX = x2 - x1, alongY = y2 - y1;
    final length = alongX * alongX + alongY * alongY;
    var share = 0.0;
    if (length > 0) {
      share = ((x - x1) * alongX + (y - y1) * alongY) / length;
      share = share < 0 ? 0 : (share > 1 ? 1 : share);
    }
    final dx = x - x1 - share * alongX, dy = y - y1 - share * alongY;
    return dx * dx + dy * dy < apart * apart;
  }

  // ── Moved in and out ──────────────────────────────────────────────────

  /// The edges that are still there when the contour is moved, as a list that
  /// goes around, and per edge where it begins.
  Int32List _nextEdge = Int32List(64);
  Int32List _previousEdge = Int32List(64);
  Float64List _starts = Float64List(2 * 64);

  /// Corners sharper than 60 degrees are cut off where they would reach out:
  /// what covers a pixel there is thinner than one.
  static const double _sharp = 0.5;

  /// Whether the corner at point [i] is that sharp, and the side it points to:
  /// `1` out of the shape, `-1` into it, and `0` if it isn't sharp.
  int sharpSide(int i) {
    final edges = _edges, before = 3 * (i == 0 ? count - 1 : i - 1), at = 3 * i;
    final dot = edges[before] * edges[at] + edges[before + 1] * edges[at + 1];
    if (1 + dot >= _sharp) return 0;
    final cross = edges[before] * edges[at + 1] - edges[before + 1] * edges[at];
    return cross * way > 0 ? 1 : -1;
  }

  /// Writes to [into] where every point goes when the contour is moved
  /// outwards by [by]. Edges that would turn around go, and the points at their
  /// ends come to lie where the edges beside them meet. Points at corners that
  /// are [sharpSide] in that direction stay where they are.
  ///
  /// Returns whether something of the contour is left.
  bool move(double by, Float64List into) {
    final count = this.count, edges = _edges, points = this.points;
    if (count > _nextEdge.length) {
      _nextEdge = Int32List(2 * count);
      _previousEdge = Int32List(2 * count);
      _starts = Float64List(4 * count);
    }
    final next = _nextEdge, previous = _previousEdge, starts = _starts;
    final side = by > 0 ? 1 : -1;
    for (var i = 0; i < count; i++) {
      next[i] = i + 1 == count ? 0 : i + 1;
      previous[i] = i == 0 ? count - 1 : i - 1;
      if (sharpSide(i) == side) {
        starts[2 * i] = points[2 * i];
        starts[2 * i + 1] = points[2 * i + 1];
      } else if (!_meet(previous[i], i, by, i)) {
        return false;
      }
    }
    var left = count, first = 0, unchanged = 0, edge = 0;
    while (unchanged < left) {
      final after = next[edge];
      final along =
          (starts[2 * after] - starts[2 * edge]) * edges[3 * edge] +
          (starts[2 * after + 1] - starts[2 * edge + 1]) * edges[3 * edge + 1];
      if (along >= -1e-9) {
        unchanged++;
        edge = after;
        continue;
      }
      if (--left < 3) return false;
      final before = previous[edge];
      next[before] = after;
      previous[after] = before;
      if (edge == first) first = after;
      if (!_meet(before, after, by, after)) return false;
      unchanged = 0;
      edge = before;
    }
    // Every point between two edges that are left lies where those meet.
    edge = first;
    do {
      final after = next[edge];
      final x = starts[2 * after], y = starts[2 * after + 1];
      for (var i = edge + 1; ; i++) {
        final point = i >= count ? i - count : i;
        into[2 * point] = x;
        into[2 * point + 1] = y;
        if (point == after) break;
      }
      edge = after;
    } while (edge != first);
    return true;
  }

  /// [move] for a contour that is open: writes to [into] where every point goes
  /// when all edges move to the right of their direction by [by]. Those that turn
  /// around are marked with `1` in [gone].
  ///
  /// Returns whether both ends are left.
  bool moveAside(double by, Float64List into, Uint8List gone) {
    final count = this.count, edges = _edges, points = this.points;
    if (count > _nextEdge.length) {
      _nextEdge = Int32List(2 * count);
      _previousEdge = Int32List(2 * count);
      _starts = Float64List(4 * count);
    }
    way = 1;
    final next = _nextEdge, previous = _previousEdge, starts = _starts;
    final last = count - 1;
    for (var i = 0; i < count; i++) {
      next[i] = i + 1;
      previous[i] = i - 1;
      gone[i] = 0;
      if (i == 0 || i == last) {
        final alongX = i == 0 ? leaveX(0) : arrivalX(last);
        final alongY = i == 0 ? leaveY(0) : arrivalY(last);
        starts[2 * i] = points[2 * i] + by * alongY;
        starts[2 * i + 1] = points[2 * i + 1] - by * alongX;
      } else if (!_meet(i - 1, i, by, i)) {
        return false;
      }
    }
    for (var edge = 0; edge < last;) {
      final after = next[edge];
      final along =
          (starts[2 * after] - starts[2 * edge]) * edges[3 * edge] +
          (starts[2 * after + 1] - starts[2 * edge + 1]) * edges[3 * edge + 1];
      if (along >= -1e-9) {
        edge = after;
        continue;
      }
      if (edge == 0 || after == last) return false;
      final before = previous[edge];
      gone[edge] = 1;
      next[before] = after;
      previous[after] = before;
      if (!_meet(before, after, by, after)) return false;
      edge = before;
    }
    for (var edge = 0, point = 0; edge < last; edge = next[edge]) {
      final after = next[edge];
      if (edge == 0) {
        into[0] = starts[0];
        into[1] = starts[1];
      }
      for (point = edge + 1; point <= after; point++) {
        into[2 * point] = starts[2 * after];
        into[2 * point + 1] = starts[2 * after + 1];
      }
    }
    return true;
  }

  /// Works out where edges [a] and [b] meet once both are moved outwards by
  /// [by], and keeps it as the start of [of].
  bool _meet(int a, int b, double by, int of) {
    final edges = _edges, points = this.points, outwards = by * way;
    final ax = edges[3 * a], ay = edges[3 * a + 1];
    final bx = edges[3 * b], by_ = edges[3 * b + 1];
    final dot = ax * bx + ay * by_;
    final startX = points[2 * b], startY = points[2 * b + 1];
    if (a + 1 == b || (b == 0 && a == count - 1)) {
      if (1 + dot < 1e-4) return false;
      final far = outwards / (1 + dot);
      _starts[2 * of] = startX + far * (ay + by_);
      _starts[2 * of + 1] = startY - far * (ax + bx);
      return true;
    }
    final end = a + 1 == count ? 0 : a + 1;
    final fromX = points[2 * end] + outwards * ay;
    final fromY = points[2 * end + 1] - outwards * ax;
    final toX = startX + outwards * by_, toY = startY - outwards * bx;
    final cross = ax * by_ - ay * bx;
    if (cross.abs() < 1e-3) {
      if (dot < 0) return false;
      _starts[2 * of] = (fromX + toX) / 2;
      _starts[2 * of + 1] = (fromY + toY) / 2;
      return true;
    }
    final along = ((toX - fromX) * by_ - (toY - fromY) * bx) / cross;
    _starts[2 * of] = fromX + along * ax;
    _starts[2 * of + 1] = fromY + along * ay;
    return true;
  }

  // ── Triangles ─────────────────────────────────────────────────────────

  /// The polygon to cut up, as `x, y` pairs, and the triangles it is cut into,
  /// three corners each.
  Float64List polygon = Float64List(2 * 64);
  int polygonLength = 0;
  Int32List triangles = Int32List(3 * 64);
  int triangleCount = 0;

  void startPolygon() => polygonLength = 0;

  /// Adds a corner, unless it is the last one again.
  void addCorner(double x, double y) {
    final at = 2 * polygonLength;
    if (at > 0 && polygon[at - 2] == x && polygon[at - 1] == y) return;
    if (at == polygon.length) {
      polygon = Float64List(2 * at)..setAll(0, polygon);
    }
    polygon[at] = x;
    polygon[at + 1] = y;
    polygonLength++;
  }

  /// Cuts [polygon] into [triangles], unless that would take too long for its
  /// size at [scale] device pixels per unit. Returns whether it could.
  bool cut(double scale) {
    final polygon = this.polygon;
    while (polygonLength > 1 &&
        polygon[0] == polygon[2 * polygonLength - 2] &&
        polygon[1] == polygon[2 * polygonLength - 1]) {
      polygonLength--;
    }
    final length = polygonLength;
    triangleCount = 0;
    if (length < 3) return true;
    if (3 * length > triangles.length) triangles = Int32List(6 * length);
    if (isConvex) {
      // A strip from one side to the other.
      var a = 0, b = 1;
      for (var i = 2; i < length; i++) {
        final c = i.isOdd ? (i + 1) >> 1 : length - (i >> 1);
        _addTriangle(a, b, c);
        a = b;
        b = c;
      }
      return true;
    }
    if (_cutAlong(0) || _cutAlong(1)) return true;
    if (length > _mostToClip) {
      if (length > _mostToClipIfLarge) return false;
      if (_polygonArea() * scale * scale < _largeArea) return false;
    }
    return _clip();
  }

  /// How much [polygon] encloses, the same whichever way it is turned.
  double _polygonArea() {
    var twice = 0.0;
    for (var i = 2; i < polygonLength; i++) {
      twice += _area(0, i - 1, i);
    }
    return twice / 2;
  }

  void _addTriangle(int a, int b, int c) {
    final at = 3 * triangleCount++;
    triangles[at] = a;
    triangles[at + 1] = b;
    triangles[at + 2] = c;
  }

  /// Twice the area of a triangle, above 0 if it goes around as the polygon.
  double _area(int a, int b, int c) {
    final polygon = this.polygon;
    final x = polygon[2 * a], y = polygon[2 * a + 1];
    return way *
        ((polygon[2 * b] - x) * (polygon[2 * c + 1] - y) -
            (polygon[2 * b + 1] - y) * (polygon[2 * c] - x));
  }

  Int32List _stack = Int32List(64);

  /// Cuts up a polygon of which every line across [axis] (0 for x) has one
  /// piece inside: ribbons, waves, hills, most leaves. Takes one step per
  /// corner. Returns whether it is one.
  bool _cutAlong(int axis) {
    final polygon = this.polygon, length = polygonLength;
    var first = 0, last = 0;
    for (var i = 1; i < length; i++) {
      final place = polygon[2 * i + axis];
      if (place < polygon[2 * first + axis]) first = i;
      if (place > polygon[2 * last + axis]) last = i;
    }
    for (var i = first; i != last;) {
      final next = i + 1 == length ? 0 : i + 1;
      if (polygon[2 * next + axis] < polygon[2 * i + axis]) return false;
      i = next;
    }
    for (var i = last; i != first;) {
      final next = i + 1 == length ? 0 : i + 1;
      if (polygon[2 * next + axis] > polygon[2 * i + axis]) return false;
      i = next;
    }
    if (length > _stack.length) _stack = Int32List(2 * length);
    final stack = _stack;
    triangleCount = 0;
    // The corners of both sides in order, and those not yet used up.
    var ahead = first + 1 == length ? 0 : first + 1;
    var behind = first == 0 ? length - 1 : first - 1;
    var depth = 1;
    stack[0] = first;
    var topIsAhead = true;
    for (var step = 1; step < length; step++) {
      final bool isAhead;
      if (ahead == last && behind == last) {
        isAhead = !topIsAhead;
      } else if (ahead == last) {
        isAhead = false;
      } else if (behind == last) {
        isAhead = true;
      } else {
        isAhead = polygon[2 * ahead + axis] <= polygon[2 * behind + axis];
      }
      final corner = isAhead ? ahead : behind;
      if (depth == 1) {
        stack[depth++] = corner;
      } else if (isAhead != topIsAhead || corner == last) {
        // It sees all of the other side.
        for (var i = 0; i + 1 < depth; i++) {
          if (topIsAhead) {
            _addTriangle(stack[i], stack[i + 1], corner);
          } else {
            _addTriangle(stack[i + 1], stack[i], corner);
          }
        }
        stack[0] = stack[depth - 1];
        stack[1] = corner;
        depth = 2;
      } else {
        while (depth > 1) {
          final near = stack[depth - 1], far = stack[depth - 2];
          final area = isAhead
              ? _area(far, near, corner)
              : _area(near, far, corner);
          if (area < 0) break;
          _addTriangle(far, near, corner);
          depth--;
        }
        stack[depth++] = corner;
      }
      topIsAhead = isAhead;
      if (corner == last) break;
      if (isAhead) {
        ahead = ahead + 1 == length ? 0 : ahead + 1;
      } else {
        behind = behind == 0 ? length - 1 : behind - 1;
      }
    }
    return true;
  }

  /// Cuts off one corner after the other.
  bool _clip() {
    final length = polygonLength;
    if (length > _nextEdge.length) {
      _nextEdge = Int32List(2 * length);
      _previousEdge = Int32List(2 * length);
      _starts = Float64List(4 * length);
    }
    final next = _nextEdge, previous = _previousEdge;
    for (var i = 0; i < length; i++) {
      next[i] = i + 1 == length ? 0 : i + 1;
      previous[i] = i == 0 ? length - 1 : i - 1;
    }
    triangleCount = 0;
    var left = length, corner = 0, misses = 0;
    while (left > 3) {
      final before = previous[corner], after = next[corner];
      if (_area(before, corner, after) >= 0 &&
          _isClear(before, corner, after)) {
        _addTriangle(before, corner, after);
        next[before] = after;
        previous[after] = before;
        left--;
        misses = 0;
        corner = after;
        continue;
      }
      if (++misses > left) return false;
      corner = after;
    }
    _addTriangle(previous[corner], corner, next[corner]);
    return true;
  }

  /// Whether no other corner lies in the triangle between three.
  bool _isClear(int before, int corner, int after) {
    final next = _nextEdge, polygon = this.polygon;
    final ax = polygon[2 * before], ay = polygon[2 * before + 1];
    final bx = polygon[2 * corner], by = polygon[2 * corner + 1];
    final cx = polygon[2 * after], cy = polygon[2 * after + 1];
    for (var i = next[after]; i != before; i = next[i]) {
      final x = polygon[2 * i], y = polygon[2 * i + 1];
      if (way * ((bx - ax) * (y - ay) - (by - ay) * (x - ax)) >= 0 &&
          way * ((cx - bx) * (y - by) - (cy - by) * (x - bx)) >= 0 &&
          way * ((ax - cx) * (y - cy) - (ay - cy) * (x - cx)) >= 0 &&
          !(x == ax && y == ay) &&
          !(x == cx && y == cy)) {
        return false;
      }
    }
    return true;
  }
}
