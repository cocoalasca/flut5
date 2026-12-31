import 'dart:typed_data';

/// The triangles of a strip, each of three points in a row, or of a fan, each
/// of the first point and two in a row. The points are `x, y` pairs in
/// [numbers], [pointCount] of them from [start] on.
class Flut5Facets(
  final Float64List numbers,
  final int start,
  final int pointCount, {
  required final bool isFan,
}) {
  /// How many triangles there are.
  int get length => pointCount < 3 ? 0 : pointCount - 2;

  double xOf(int point) => numbers[start + 2 * point];
  double yOf(int point) => numbers[start + 2 * point + 1];

  /// The point that the corner [index], 0 to 2, of a triangle is.
  int cornerOf(int facet, int index) => isFan && index == 0 ? 0 : facet + index;

  /// Which way a triangle goes around, `1` or `-1`, or `0` if it has no area. In
  /// a flat strip every other one goes the other way: they count as one way.
  int turnOf(int facet) {
    final a = cornerOf(facet, 0), b = facet + 1, c = facet + 2;
    final x = xOf(a), y = yOf(a);
    final area = (xOf(b) - x) * (yOf(c) - y) - (yOf(b) - y) * (xOf(c) - x);
    if (area == 0) return 0;
    return (area > 0) == (isFan || facet.isEven) ? 1 : -1;
  }

  /// Whether all triangles turn the same way. If not, some of them lie over
  /// others. Those without an area have no say.
  bool get isUnfolded {
    if (length == 0) return true;
    // What [turnOf] says of each, straight from the numbers: every strip and
    // fan that is drawn comes through here.
    final numbers = this.numbers, isFan = this.isFan;
    var at = start;
    final end = at + 2 * pointCount;
    var ax = numbers[at++], ay = numbers[at++];
    var bx = numbers[at++], by = numbers[at++];
    var way = 1, turn = 0.0;
    while (at < end) {
      final cx = numbers[at++], cy = numbers[at++];
      final next = way * ((bx - ax) * (cy - ay) - (by - ay) * (cx - ax));
      if (next * turn < 0) return false;
      if (next != 0) turn = next.sign;
      if (!isFan) {
        ax = bx;
        ay = by;
        way = -way;
      }
      bx = cx;
      by = cy;
    }
    return true;
  }

  /// Whether it is a fan that goes all the way around, so that the last triangle
  /// and the first one share a side.
  late final bool isRing =
      isFan &&
      pointCount > 3 &&
      (xOf(1) - xOf(pointCount - 1)).abs() < 1e-6 &&
      (yOf(1) - yOf(pointCount - 1)).abs() < 1e-6;

  /// Calls [add] with the points around all triangles, which have to be
  /// [isUnfolded].
  void goAround(void Function(double x, double y) add) {
    void addPoint(int point) => add(xOf(point), yOf(point));
    if (isFan) {
      final end = isRing ? pointCount - 1 : pointCount;
      for (var point = isRing ? 1 : 0; point < end; point++) {
        addPoint(point);
      }
      return;
    }
    for (var point = 0; point < pointCount; point += 2) {
      addPoint(point);
    }
    // Back along the other side, from its last point on.
    for (var point = pointCount - 1; point > 0; point--) {
      if (point.isOdd) addPoint(point);
    }
  }
}
