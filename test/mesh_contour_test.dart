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

/// A flower about [size] units to every side, ready to be cut. Lines across it
/// have several pieces inside, whichever way.
Flut5MeshContour _flower(int pointCount, {double size = 100, double turn = 0}) {
  final contour = Flut5MeshContour()
    ..start()
    ..isClosed = true;
  for (var i = 0; i < pointCount; i++) {
    final angle = i * 2 * math.pi / pointCount;
    final reach = size * (1 + 0.6 * math.sin(5 * angle));
    contour.add(reach * math.cos(angle + turn), reach * math.sin(angle + turn));
  }
  expect(contour.measure(0.01), isTrue);
  expect(contour.windsOnce(), isTrue);
  contour.startPolygon();
  for (var i = 0; i < pointCount; i++) {
    contour.addCorner(contour.points[2 * i], contour.points[2 * i + 1]);
  }
  return contour;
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

  test('A bent shape with many points is cut into triangles that fill it', () {
    const pointCount = 240;
    final contour = _flower(pointCount);
    var area = 0.0;
    final points = contour.points;
    for (var i = 0, before = pointCount - 1; i < pointCount; before = i++) {
      final x = points[2 * i], y = points[2 * i + 1];
      area += (points[2 * before] * y - points[2 * before + 1] * x) / 2;
    }
    expect(contour.cut(1), isTrue);

    expect(contour.triangleCount, pointCount - 2);
    var filled = 0.0;
    for (var i = 0; i < contour.triangleCount; i++) {
      final [a, b, c] = [
        for (final corner in contour.triangles.sublist(3 * i, 3 * i + 3))
          math.Point(
            contour.polygon[2 * corner],
            contour.polygon[2 * corner + 1],
          ),
      ];
      final size = ((b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)) / 2;
      // None is turned over, so none lies outside of the shape.
      expect(size, greaterThan(-1e-9));
      filled += size;
    }
    expect(filled, closeTo(area, 1e-6));
  });

  test('A small bent shape with many points is left to the canvas', () {
    // The canvas is quick with small ones, and many of them may be in a frame.
    expect(_flower(240).cut(0.5), isFalse);
    expect(_flower(120).cut(0.5), isTrue);
    // How large it is on the screen counts, not in which units it is drawn, and
    // not which way it is turned.
    for (var turn = 0.0; turn < 1.3; turn += 0.1) {
      expect(_flower(240, size: 50, turn: turn).cut(2), isTrue);
      expect(_flower(240, size: 200, turn: turn).cut(0.25), isFalse);
    }
  });
}
