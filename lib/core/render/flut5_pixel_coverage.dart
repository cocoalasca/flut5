import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show StrokeCap, StrokeJoin;

import 'flut5_mesh_contour.dart';

/// How much of each pixel a shape covers, worked out pixel by pixel.
///
/// That goes for any shape, unlike a mesh of triangles, which must not lie over
/// each other: an outline may be wider than what it goes around, and a contour
/// may cross itself. But it takes longer, so it is for the few shapes of a frame
/// that need it.
///
/// [start] it, [add] the contours, and [fill] or [outline] them. One object
/// serves for one shape after the other. Everything is in pixels.
class Flut5PixelCoverage() {
  /// A larger shape is left to the canvas.
  static const int _mostPixels = 1 << 18;

  /// The pixels it is about: [width] times [height] from ([left], [top]) on.
  int left = 0;
  int top = 0;
  int width = 0;
  int height = 0;

  /// How much of each is covered, from 0 to 1, row by row. Each row has
  /// [rowLength] of them, a few more than it is wide.
  Float32List values = Float32List(1 << 12);
  int get rowLength => width + 2;

  /// About how many pixels were looked at since the last [start].
  int work = 0;

  Float64List _points = Float64List(2 * 256);

  /// Per point which way the contour arrives there and leaves.
  Float64List _ways = Float64List(4 * 256);
  int _pointCount = 0;
  bool get isEmpty => _pointCount == 0;

  /// Where each contour ends, negative if it is open.
  final List<int> _ends = [];

  double _minX = 0, _minY = 0, _maxX = 0, _maxY = 0;

  void start() {
    _pointCount = 0;
    _ends.clear();
    _minX = _minY = double.infinity;
    _maxX = _maxY = double.negativeInfinity;
    work = 0;
  }

  /// Adds a [contour] that is measured and has found its ways. Its x axis
  /// points along ([xx], [yx]) in pixels, its y axis along ([xy], [yy]), and its
  /// origin is at ([dx], [dy]).
  void add(
    Flut5MeshContour contour,
    double xx,
    double yx,
    double xy,
    double yy,
    double dx,
    double dy,
  ) {
    final count = contour.count, first = _pointCount;
    if (2 * (first + count) > _points.length) {
      final room = 2 * (first + count);
      _points = Float64List(2 * room)..setAll(0, _points);
      _ways = Float64List(4 * room)..setAll(0, _ways);
    }
    final from = contour.points, points = _points, ways = _ways;
    final unit = 1 / math.sqrt(xx * xx + yx * yx);
    for (var i = 0, at = 2 * first; i < count; i++, at += 2) {
      final x = xx * from[2 * i] + xy * from[2 * i + 1] + dx;
      final y = yx * from[2 * i] + yy * from[2 * i + 1] + dy;
      points[at] = x;
      points[at + 1] = y;
      _minX = math.min(_minX, x);
      _minY = math.min(_minY, y);
      _maxX = math.max(_maxX, x);
      _maxY = math.max(_maxY, y);
      final ax = contour.arrivalX(i), ay = contour.arrivalY(i);
      final bx = contour.leaveX(i), by = contour.leaveY(i);
      ways[2 * at] = (xx * ax + xy * ay) * unit;
      ways[2 * at + 1] = (yx * ax + yy * ay) * unit;
      ways[2 * at + 2] = (xx * bx + xy * by) * unit;
      ways[2 * at + 3] = (yx * bx + yy * by) * unit;
    }
    _pointCount += count;
    _ends.add(contour.isClosed ? _pointCount : -_pointCount);
  }

  /// Makes room for everything up to [reach] around the points, filled with
  /// [value]. Returns whether there is something, and not too much.
  bool _makeRoom(double reach, double value) {
    if (_pointCount == 0) return false;
    final wide = _maxX - _minX + 2 * reach, high = _maxY - _minY + 2 * reach;
    if (!(wide * high < _mostPixels && wide < 8192 && high < 8192)) {
      return false;
    }
    left = (_minX - reach).floor();
    top = (_minY - reach).floor();
    width = (_maxX + reach).ceil() - left;
    height = (_maxY + reach).ceil() - top;
    final length = rowLength * height;
    if (length > values.length) {
      values = Float32List(math.max(2 * values.length, length));
    }
    values.fillRange(0, length, value);
    work += length;
    return true;
  }

  // ── Filled ────────────────────────────────────────────────────────────

  /// Fills all contours as one shape. What several of them go around, one way
  /// and the other, is outside if that adds up to nothing.
  bool fill() {
    if (!_makeRoom(0, 0)) return false;
    var from = 0;
    for (final end in _ends) {
      final to = end.abs();
      for (var i = from; i < to; i++) {
        _addSide(i, i + 1 == to ? from : i + 1);
      }
      from = to;
    }
    final values = this.values, rowLength = this.rowLength;
    for (var y = 0, at = 0; y < height; y++) {
      var sum = 0.0;
      for (final end = at + rowLength; at < end; at++) {
        sum += values[at];
        final covered = sum.abs();
        values[at] = covered < 1 ? covered : 1;
      }
    }
    return true;
  }

  /// Adds the line between two points to the pixels it goes through: by how much
  /// the area to the right of it grows from one pixel of a row to the next.
  void _addSide(int a, int b) {
    final points = _points, values = this.values, rowLength = this.rowLength;
    var x1 = points[2 * a] - left, y1 = points[2 * a + 1] - top;
    var x2 = points[2 * b] - left, y2 = points[2 * b + 1] - top;
    if (y1 == y2) return;
    final sign = y1 < y2 ? 1.0 : -1.0;
    if (sign < 0) {
      (x1, x2) = (x2, x1);
      (y1, y2) = (y2, y1);
    }
    final perRow = (x2 - x1) / (y2 - y1);
    var x = x1;
    final lastRow = math.min(y2.ceil(), height);
    for (var y = y1.floor(); y < lastRow; y++) {
      final high = math.min(y + 1.0, y2) - math.max(y.toDouble(), y1);
      final nextX = x + perRow * high;
      final share = sign * high;
      final low = math.min(x, nextX), far = math.max(x, nextX);
      final first = math.max(0, low.floor()), end = far.ceil();
      final at = y * rowLength + first;
      if (end <= first + 1) {
        final past = (x + nextX) / 2 - first;
        values[at] += share * (1 - past);
        values[at + 1] += share * past;
      } else {
        // It crosses several pixels of this row.
        final slope = 1 / (far - low);
        var before = 0.0;
        for (var i = first; i < end; i++) {
          // The area to the right of the line in this pixel.
          final from = math.max(low - i, 0.0), to = math.min(far - i, 1.0);
          final area =
              slope *
              (math.max(i - low, 0.0) + (to - from) * (1 - (to + from) / 2));
          values[y * rowLength + i] += share * (area - before);
          before = area;
        }
        values[y * rowLength + end] += share * (1 - before);
      }
      x = nextX;
    }
  }

  // ── Outlined ──────────────────────────────────────────────────────────

  static const int _goesOn = 0;
  static const int _isFlat = 1;
  static const int _isRound = 2;
  static const int _isCorner = 3;

  /// Miters longer than this many times the width are cut off.
  static const double _longestMiter = 4;

  /// Outlines all contours with a line that reaches [half] to either side.
  bool outline(double half, StrokeJoin join, StrokeCap cap) {
    final hasMiters = join == StrokeJoin.miter;
    final hasCorners = join != StrokeJoin.round;
    if (!_makeRoom(half * (hasMiters ? _longestMiter : 1.5) + 1, -1)) {
      return false;
    }
    final ending = cap == StrokeCap.round ? _isRound : _isFlat;
    final longer = cap == StrokeCap.square ? half : 0.0;
    var start = 0;
    for (final end in _ends) {
      final isClosed = end > 0;
      var from = start, to = end.abs();
      start = to;
      if (!isClosed && ending == _isFlat) {
        (from, to) = _withoutShortEnds(from, to);
      }
      final last = isClosed ? to : to - 1;
      for (var i = from; i < last; i++) {
        final next = i + 1 == to ? from : i + 1;
        final isFirst = !isClosed && i == from;
        final isCorner = hasCorners && !isFirst && _isSharp(i);
        final before = i == from ? to - 1 : i - 1;
        if (isCorner) _addCorner(before, i, next, half, hasMiters);
        _addEdge(
          i,
          next,
          half,
          starts: isFirst ? ending : (isCorner ? _isCorner : _goesOn),
          ends: !isClosed && next == to - 1 ? ending : _goesOn,
          longer: longer,
          before: before,
        );
      }
    }
    final values = this.values, length = rowLength * height;
    for (var at = 0; at < length; at++) {
      final covered = values[at] + 0.5;
      values[at] = covered > 0 ? (covered < 1 ? covered : 1) : 0;
    }
    return true;
  }

  /// Leaves out points within a pixel of a flat end. It is cut off along a
  /// straight line, which has to be longer than what fades out there.
  (int, int) _withoutShortEnds(int from, int to) {
    final points = _points;
    bool isShort(int a, int b) {
      final x = points[2 * b] - points[2 * a];
      final y = points[2 * b + 1] - points[2 * a + 1];
      return x * x + y * y < 1;
    }

    void move(int a, int b) {
      points[2 * b] = points[2 * a];
      points[2 * b + 1] = points[2 * a + 1];
    }

    while (to - from > 2 && isShort(from, from + 1)) {
      move(from, ++from);
    }
    while (to - from > 2 && isShort(to - 1, to - 2)) {
      move(to - 1, to - 2);
      to--;
    }
    return (from, to);
  }

  /// Whether point [i] is a corner and not a bend of a curve.
  bool _isSharp(int i) {
    final ways = _ways, at = 4 * i;
    return ways[at] * ways[at + 2] + ways[at + 1] * ways[at + 3] < 0.995;
  }

  /// Adds the line from point [a] to point [b], and unless that is a corner, a
  /// round join between it and the one from [before]. Where a curve bends that
  /// is as good as any.
  void _addEdge(
    int a,
    int b,
    double half, {
    required int starts,
    required int ends,
    required double longer,
    required int before,
  }) {
    final points = _points, values = this.values;
    final x1 = points[2 * a] - left, y1 = points[2 * a + 1] - top;
    final x2 = points[2 * b] - left, y2 = points[2 * b + 1] - top;
    final length = math.sqrt((x2 - x1) * (x2 - x1) + (y2 - y1) * (y2 - y1));
    final ux = (x2 - x1) / length, uy = (y2 - y1) / length;
    final beforeX = points[2 * a] - points[2 * before];
    final beforeY = points[2 * a + 1] - points[2 * before + 1];
    final reach = half + 1, isSteep = uy.abs() > 0.02;
    final far = reach + longer;
    final firstRow = math.max(0, (math.min(y1, y2) - far).floor());
    final endRow = math.min(height, (math.max(y1, y2) + far).ceil());
    final firstX = math.max(0, (math.min(x1, x2) - far).floor());
    final endX = math.min(width, (math.max(x1, x2) + far).ceil());
    for (var row = firstRow; row < endRow; row++) {
      final y = row + 0.5 - y1;
      var from = firstX, to = endX;
      if (isSteep) {
        final middle = x1 + y * ux / uy, wide = reach / uy.abs();
        from = math.max(from, (middle - wide).floor());
        to = math.min(to, (middle + wide).ceil());
      }
      if (to > from) work += to - from;
      for (var column = from; column < to; column++) {
        final x = column + 0.5 - x1;
        final along = x * ux + y * uy;
        var inside = half - (x * uy - y * ux).abs();
        if (along < 0) {
          if (starts == _isCorner) continue;
          if (starts == _isFlat) {
            inside = math.min(inside, along + longer);
          } else {
            if (starts == _goesOn && x * beforeX + y * beforeY <= 0) continue;
            inside = half - math.sqrt(x * x + y * y);
          }
        } else if (along > length) {
          if (ends == _goesOn) continue;
          inside = ends == _isFlat
              ? math.min(inside, length - along + longer)
              : half -
                    math.sqrt(
                      (x - x2 + x1) * (x - x2 + x1) +
                          (y - y2 + y1) * (y - y2 + y1),
                    );
        } else {
          if (starts == _isFlat) inside = math.min(inside, along + longer);
          if (ends == _isFlat) {
            inside = math.min(inside, length - along + longer);
          }
        }
        final at = row * rowLength + column;
        if (inside > values[at]) values[at] = inside;
      }
    }
  }

  /// Adds the join at the corner [i] between the lines from [before] and to
  /// [next].
  void _addCorner(int before, int i, int next, double half, bool isMiter) {
    final ways = _ways, points = _points;
    final ax = ways[4 * i], ay = ways[4 * i + 1];
    final bx = ways[4 * i + 2], by = ways[4 * i + 3];
    final open = 1 + ax * bx + ay * by;
    // Away from the turn, at a right angle to each edge.
    final side = ax * by - ay * bx > 0 ? 1.0 : -1.0;
    final fromX = side * ay, fromY = -side * ax;
    final toX = side * by, toY = -side * bx;
    final flat = math.sqrt(math.max(0, open / 2));
    final isPointed = isMiter && flat * _longestMiter >= 1;
    final outX = flat > 1e-3 ? (fromX + toX) / (2 * flat) : ax;
    final outY = flat > 1e-3 ? (fromY + toY) / (2 * flat) : ay;
    final beforeX = points[2 * i] - points[2 * before];
    final beforeY = points[2 * i + 1] - points[2 * before + 1];
    final nextX = points[2 * next] - points[2 * i];
    final nextY = points[2 * next + 1] - points[2 * i + 1];
    final x0 = points[2 * i] - left, y0 = points[2 * i + 1] - top;
    final reach = (isPointed ? half / flat : half) + 1;
    final firstRow = math.max(0, (y0 - reach).floor());
    final endRow = math.min(height, (y0 + reach).ceil());
    final firstX = math.max(0, (x0 - reach).floor());
    final endX = math.min(width, (x0 + reach).ceil());
    work += math.max(0, endX - firstX) * math.max(0, endRow - firstRow);
    for (var row = firstRow; row < endRow; row++) {
      final y = row + 0.5 - y0;
      for (var column = firstX; column < endX; column++) {
        final x = column + 0.5 - x0;
        if (x * beforeX + y * beforeY <= 0 || x * nextX + y * nextY >= 0) {
          continue;
        }
        var inside = half - math.max(x * fromX + y * fromY, x * toX + y * toY);
        if (!isPointed) {
          inside = math.min(inside, half * flat - x * outX - y * outY);
        }
        final at = row * rowLength + column;
        values[at] = math.max(values[at], inside);
      }
    }
  }
}
