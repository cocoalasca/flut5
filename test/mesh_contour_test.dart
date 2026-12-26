import 'dart:math' as math;

import 'package:flut5/core/render/flut5_mesh_contour.dart';
import 'package:flutter_test/flutter_test.dart';

/// Whether two edges with a right angle or more between them, either way
/// around, come closer than [apart]: each compared with each.
bool _comesBackByAll(Flut5MeshContour contour, double apart) {
  final edges = contour.edgeCount, count = contour.count;
  final turns = [0.0];
  double turnTo(int before, int after) => math
      .atan2(
        contour.directionX(before) * contour.directionY(after) -
            contour.directionY(before) * contour.directionX(after),
        contour.directionX(before) * contour.directionX(after) +
            contour.directionY(before) * contour.directionY(after),
      )
      .abs();
  for (var i = 1; i < edges; i++) {
    turns.add(turns.last + turnTo(i - 1, i));
  }
  final total = contour.isClosed
      ? turns.last + turnTo(edges - 1, 0)
      : double.infinity;
  math.Point<double> pointOf(int i) => math.Point(
    contour.points[2 * (i % count)],
    contour.points[2 * (i % count) + 1],
  );
  double toEdge(math.Point<double> from, int edge) {
    final start = pointOf(edge), along = pointOf(edge + 1) - start;
    final way = from - start;
    final share =
        ((way.x * along.x + way.y * along.y) /
                along.squaredDistanceTo(const math.Point(0, 0)))
            .clamp(0.0, 1.0);
    return (way - along * share).magnitude;
  }

  bool cross(int a, int b) {
    double side(
      math.Point<double> p,
      math.Point<double> q,
      math.Point<double> r,
    ) => (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x);
    final p = pointOf(a),
        q = pointOf(a + 1),
        r = pointOf(b),
        s = pointOf(b + 1);
    return side(p, q, r) * side(p, q, s) < 0 &&
        side(r, s, p) * side(r, s, q) < 0;
  }

  const rightAngle = math.pi / 2 - 0.01;
  for (var i = 0; i < edges; i++) {
    for (var j = i + 2; j < edges; j++) {
      final turned = turns[j] - turns[i];
      if (turned < rightAngle || total - turned < rightAngle) continue;
      if (contour.isClosed && i == 0 && j == edges - 1) continue;
      if (cross(i, j) ||
          toEdge(pointOf(i), j) < apart ||
          toEdge(pointOf(i + 1), j) < apart ||
          toEdge(pointOf(j), i) < apart ||
          toEdge(pointOf(j + 1), i) < apart) {
        return true;
      }
    }
  }
  return false;
}

void main() {
  test('A line comes back where any two of its edges are near', () {
    final random = math.Random(11);
    final contour = Flut5MeshContour();
    var near = 0, compared = 0;
    for (var line = 0; line < 4000; line++) {
      contour
        ..start()
        ..isClosed = random.nextBool();
      final bend = random.nextDouble() * random.nextDouble() * 2;
      final isSteady = random.nextBool();
      final step = 1 + random.nextDouble() * 12;
      var x = 100.0, y = 100.0, way = random.nextDouble() * 7;
      for (var i = 4 + random.nextInt(50); i > 0; i--) {
        contour.add(x, y);
        way += isSteady ? bend / 2 : (random.nextDouble() - 0.5) * 2 * bend;
        x += math.cos(way) * step;
        y += math.sin(way) * step;
      }
      if (!contour.measure(0.01) || contour.edgeCount < 3) continue;
      // One that goes left and right too often counts as coming back.
      if (contour.comesBack(-1e9)) continue;
      final apart = random.nextDouble() * 10;
      final expected = _comesBackByAll(contour, apart);
      expect(contour.comesBack(apart), expected, reason: 'line $line');
      compared++;
      if (expected) near++;
    }
    expect(near, greaterThan(500));
    expect(compared - near, greaterThan(500));
  });
}
