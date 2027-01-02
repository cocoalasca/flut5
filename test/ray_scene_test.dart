// Closest-hit searches of a ray scene: they have to give the answer of the
// plain search over every wall, and they have to get there without testing
// most of the scene.

import 'dart:math' as math;

import 'package:flut5/flut5.dart';
import 'package:flutter_test/flutter_test.dart';

const double _fieldWidth = 1200;
const double _fieldHeight = 700;

List<Flut5LineSegment> _randomWalls(
  math.Random random,
  int count,
  double length, {
  double top = 0,
  double height = _fieldHeight,
}) => [
  for (var i = 0; i < count; i++)
    () {
      final x = random.nextDouble() * _fieldWidth;
      final y = top + random.nextDouble() * height;
      final angle = random.nextDouble() * math.pi;
      return Flut5LineSegment(
        x,
        y,
        x + math.cos(angle) * length,
        y + math.sin(angle) * length,
      );
    }(),
];

/// Walls tested per ray, on average, by [castRays].
double _testedWallsPerRay(int rayCount, void Function() castRays) {
  final before = Flut5RayScene.debugTestedWallCount;
  castRays();
  return (Flut5RayScene.debugTestedWallCount - before) / rayCount;
}

/// The visibility polygon of the plain way: a ray to both ends of every wall
/// and past either side of them, each held against every wall.
List<Offset> _plainVisibility(
  List<Flut5LineSegment> walls,
  double x,
  double y,
  double maxRadius,
) {
  final angles = [
    for (final wall in walls)
      for (final end in [wall.start, wall.end])
        if (end.x != x || end.y != y)
          for (final aside in [-1e-5, 0.0, 1e-5])
            math.atan2(end.y - y, end.x - x) + aside,
    if (maxRadius.isFinite)
      for (var i = 0; i < 48; i++) -math.pi + i * math.pi / 24,
  ];
  for (var i = 0; i < angles.length; i++) {
    if (angles[i] < -math.pi) angles[i] += math.pi * 2;
    if (angles[i] >= math.pi) angles[i] -= math.pi * 2;
  }
  angles.sort();

  final corners = <Offset>[];
  var lastAngle = double.negativeInfinity;
  for (final angle in angles) {
    if (angle - lastAngle < 1e-9) continue;
    lastAngle = angle;
    final rayX = math.cos(angle), rayY = math.sin(angle);
    var reach = maxRadius;
    for (final wall in walls) {
      final wallX = wall.end.x - wall.start.x;
      final wallY = wall.end.y - wall.start.y;
      final startX = wall.start.x - x, startY = wall.start.y - y;
      final crossing = rayX * wallY - rayY * wallX;
      // Along the line of a wall only rounding says where they meet.
      if (crossing.abs() < 1e-9 * Offset(wallX, wallY).distance) continue;
      final distance = (startX * wallY - startY * wallX) / crossing;
      final along = (startX * rayY - startY * rayX) / crossing;
      if (along < -1e-9 || along > 1 + 1e-9 || distance < -1e-9) continue;
      reach = math.min(reach, distance);
    }
    if (reach.isFinite) corners.add(Offset(x + reach * rayX, y + reach * rayY));
  }
  return corners;
}

void main() {
  group('How much of the scene a closest hit looks at', () {
    test('a ray that hits nothing tests only walls beside its path', () {
      // Every wall lies in the lower half but one, far above: the rays cross
      // the scene's bounds in between and meet nothing.
      final walls = [
        ..._randomWalls(math.Random(5), 2000, 25, top: 400, height: 300),
        Flut5LineSegment(_fieldWidth, -100, _fieldWidth, -60),
      ];
      final scene = Flut5RayScene(walls);
      const rayCount = 200;

      final tested = _testedWallsPerRay(rayCount, () {
        for (var i = 0; i < rayCount; i++) {
          final hit = scene.castRayClosest(-50, 20.0 + i, 1, 0);
          expect(hit, isNull);
        }
      });

      // Such a ray once tested all 2,001 walls.
      expect(tested, lessThan(8));
    });

    test('a ray across open ground to a far wall tests few walls', () {
      final walls = [
        ..._randomWalls(math.Random(6), 2000, 25, top: 400, height: 300),
        Flut5LineSegment(_fieldWidth, 0, _fieldWidth, 300),
      ];
      final scene = Flut5RayScene(walls);
      const rayCount = 200;

      final tested = _testedWallsPerRay(rayCount, () {
        for (var i = 0; i < rayCount; i++) {
          final hit = scene.castRayClosest(-50, 20.0 + i, 1, 0);
          expect(hit!.distance, closeTo(_fieldWidth + 50, 1e-9));
        }
      });

      expect(tested, lessThan(8));
    });

    test('a ray inside a dense field tests a handful of walls', () {
      final walls = _randomWalls(math.Random(1), 2000, 25);
      final scene = Flut5RayScene(walls);
      const rayCount = 720;

      final tested = _testedWallsPerRay(rayCount, () {
        for (var i = 0; i < rayCount; i++) {
          final angle = i * math.pi * 2 / rayCount;
          scene.castRayClosest(
            600.0 + (i % 7) * 30,
            350.0 + (i % 5) * 20,
            math.cos(angle),
            math.sin(angle),
          );
        }
      });

      // Each ray once tested 159 of the 2,000 walls; it is 7 now.
      expect(tested, lessThan(20));
    });

    test('a fan and a visibility polygon stay near their rays as well', () {
      final walls = _randomWalls(math.Random(2), 2000, 25);
      final scene = Flut5RayScene(walls);

      final fanTested = _testedWallsPerRay(360, () {
        scene.castRayFan(600, 350, 360);
      });
      // Three rays towards each end of each wall.
      final polygonTested = _testedWallsPerRay(walls.length * 6, () {
        scene.visibilityPolygon(600, 350);
      });

      expect(fanTested, lessThan(20));
      // More than the tree would test, but with no search in front of them.
      expect(polygonTested, lessThan(30));
    });
  });

  group('The answer of a closest hit', () {
    final engine = Flut5Engine();

    /// Compares the scene with the plain search over every wall.
    void expectSameAsPlainSearch(
      List<Flut5LineSegment> walls,
      Flut5RayScene scene,
      double originX,
      double originY,
      double directionX,
      double directionY,
      String reason,
    ) {
      final plain = engine.castRayClosest(
        originX,
        originY,
        Flut5Vector(directionX, directionY),
        walls,
      );
      final hit = scene.castRayClosest(
        originX,
        originY,
        directionX,
        directionY,
      );
      if (plain == null) {
        expect(hit, isNull, reason: reason);
        return;
      }
      expect(hit, isNotNull, reason: reason);
      expect(hit!.point.x, closeTo(plain.x, 1e-6), reason: reason);
      expect(hit.point.y, closeTo(plain.y, 1e-6), reason: reason);
    }

    test('is the one of the plain search, in fields of every density', () {
      final random = math.Random(21);
      for (final (count, length) in [
        (1, 60.0),
        (5, 30.0),
        (200, 25.0),
        (2000, 25.0),
        (2000, 8.0),
        (500, 120.0),
        (300, 1500.0),
      ]) {
        final walls = _randomWalls(random, count, length);
        final scene = Flut5RayScene(walls);
        for (var i = 0; i < 400; i++) {
          final angle = random.nextDouble() * math.pi * 2;
          expectSameAsPlainSearch(
            walls,
            scene,
            random.nextDouble() * 1400 - 100,
            random.nextDouble() * 900 - 100,
            math.cos(angle),
            math.sin(angle),
            '$count walls of $length, ray $i',
          );
        }
      }
    });

    test('keeps the hit of a ray that just passes the end of a long wall', () {
      // A hit may lie a billionth of the wall's length past its end. For a
      // wall this long that is further out than the fixed margin of its box,
      // and a ray passing the end sideways then misses the box altogether.
      const wallLength = 3000.0;
      const sharesOfTheTolerance = [0.2, 0.5, 0.8];
      var raysPastTheEnd = 0;

      for (var turn = 0; turn < 24; turn++) {
        final wallAngle = 0.3 + turn * math.pi / 12;
        final alongX = math.cos(wallAngle);
        final alongY = math.sin(wallAngle);
        final wall = Flut5LineSegment(
          100,
          100,
          100 + alongX * wallLength,
          100 + alongY * wallLength,
        );
        final walls = [wall];
        final scene = Flut5RayScene(walls);

        for (final share in sharesOfTheTolerance) {
          final pastTheEnd = share * 1e-9 * wallLength;
          final targetX = wall.end.x + alongX * pastTheEnd;
          final targetY = wall.end.y + alongY * pastTheEnd;
          // Stand to either side of the end, so the ray passes it sideways.
          for (final side in const [1.0, -1.0]) {
            for (final distance in const [80.0, 500.0, 1700.0]) {
              final originX = targetX - alongY * side * distance;
              final originY = targetY + alongX * side * distance;
              final plain = engine.castRayClosest(
                originX,
                originY,
                Flut5Vector(targetX - originX, targetY - originY),
                walls,
              );
              if (plain == null) continue;
              raysPastTheEnd++;
              final hit = scene.castRayClosest(
                originX,
                originY,
                targetX - originX,
                targetY - originY,
              );
              final reason = 'turn $turn, share $share, side $side';
              expect(hit, isNotNull, reason: reason);
              expect(hit!.distance, closeTo(distance, 1e-4), reason: reason);
            }
          }
        }
      }

      // Rounding decides a few of them; most have to count as hits.
      expect(raysPastTheEnd, greaterThan(200));
    });

    test('is the same for rays along walls and from on top of them', () {
      final walls = <Flut5LineSegment>[
        for (var column = 0; column <= 20; column++)
          for (var row = 0; row < 20; row++) ...[
            if ((column * 7 + row * 3) % 4 != 0)
              Flut5LineSegment(
                column * 40.0,
                row * 40.0,
                column * 40.0,
                row * 40.0 + 40,
              ),
            if ((column * 5 + row * 11) % 4 != 0)
              Flut5LineSegment(
                row * 40.0,
                column * 40.0,
                row * 40.0 + 40,
                column * 40.0,
              ),
          ],
      ];
      final scene = Flut5RayScene(walls);
      final random = math.Random(4);
      const steps = [(1.0, 0.0), (0.0, 1.0), (-1.0, 0.0), (0.0, -1.0)];

      for (var i = 0; i < 3000; i++) {
        // Off the grid lines by a part of a cell, so no ray runs exactly
        // along a wall (the plain search and the scene may then pick
        // different walls of the same line).
        final originX = (i % 21) * 40.0 + 0.25 + random.nextDouble() * 39.5;
        final originY = (i % 19) * 40.0 + 0.25 + random.nextDouble() * 39.5;
        final (directionX, directionY) = steps[i % 4];
        expectSameAsPlainSearch(
          walls,
          scene,
          originX,
          originY,
          directionX,
          directionY,
          'ray $i',
        );
      }
    });
  });

  group('A visibility polygon', () {
    test('has its corners in order of their angle', () {
      final walls = _randomWalls(math.Random(8), 300, 60);
      final scene = Flut5RayScene(walls);
      for (final radius in [double.infinity, 250.0]) {
        final polygon = scene.visibilityPolygon(610, 340, maxRadius: radius);
        expect(polygon.length, greaterThan(300));
        final angles = [
          for (final corner in polygon)
            math.atan2(corner.y - 340, corner.x - 610),
        ];
        for (var i = 1; i < angles.length; i++) {
          // The turn from one to the next, as the first may be at -pi or pi.
          final turn = angles[i] - angles[i - 1];
          expect(math.sin(turn), greaterThan(-1e-9), reason: '$i');
        }
      }
    });

    test('ends where every ray held against every wall ends', () {
      final random = math.Random(12);
      final corridor = [
        Flut5LineSegment(0, 300, _fieldWidth, 300),
        Flut5LineSegment(0, 400, _fieldWidth, 400),
        Flut5LineSegment(500, 330, 500, 370),
      ];
      final fields = {
        'one wall': _randomWalls(random, 1, 200),
        'few walls': _randomWalls(random, 40, 80),
        'many short walls': _randomWalls(random, 400, 30),
        'long walls, many rows deep': _randomWalls(random, 60, 1500),
        'a corridor': corridor,
      };
      for (final MapEntry(key: name, value: walls) in fields.entries) {
        final scene = Flut5RayScene(walls);
        final wall = walls.first, start = wall.start, end = wall.end;
        final places = [
          for (var i = 0; i < 6; i++)
            Offset(
              random.nextDouble() * _fieldWidth,
              random.nextDouble() * _fieldHeight,
            ),
          // On a wall, next to it, next to its end, and in line with it.
          Offset((start.x + end.x) / 2, (start.y + end.y) / 2),
          Offset((start.x + end.x) / 2, (start.y + end.y) / 2 + 0.01),
          Offset(end.x, end.y + 0.01),
          Offset(2 * end.x - start.x, 2 * end.y - start.y),
        ];
        for (final Offset(dx: x, dy: y) in places) {
          for (final radius in [double.infinity, 200.0]) {
            final polygon = scene.visibilityPolygon(x, y, maxRadius: radius);
            final expected = _plainVisibility(walls, x, y, radius);
            final reason = '$name from ($x, $y), radius $radius';
            expect(polygon.length, expected.length, reason: reason);
            for (var i = 0; i < polygon.length; i++) {
              expect(
                polygon[i].x,
                closeTo(expected[i].dx, 1e-6),
                reason: reason,
              );
              expect(
                polygon[i].y,
                closeTo(expected[i].dy, 1e-6),
                reason: reason,
              );
            }
          }
        }
      }
    });

    test('has no dark wedge where a light is in line with a wall', () {
      double distanceTo(Flut5LineSegment wall, double x, double y) {
        final start = Offset(wall.start.x - x, wall.start.y - y);
        final along = Offset(wall.end.x - x, wall.end.y - y) - start;
        final share =
            -(start.dx * along.dx + start.dy * along.dy) /
            along.distanceSquared;
        return (start + along * share.clamp(0.0, 1.0)).distance;
      }

      void expectLit(List<Flut5LineSegment> walls, double x, double y) {
        final nearest = walls
            .map((wall) => distanceTo(wall, x, y))
            .reduce(math.min);
        final polygon = Flut5RayScene(walls)
            .visibilityPolygon(x, y, maxRadius: 300);
        for (final corner in polygon) {
          expect(
            Offset(corner.x - x, corner.y - y).distance,
            greaterThan(math.min(nearest, 300) - 1e-3),
            reason: 'from ($x, $y) towards (${corner.x}, ${corner.y})',
          );
        }
      }

      expectLit([Flut5LineSegment(500, 500, 250, 250)], 200, 200);
      // In line with the sides of a diamond, on all four of them.
      for (var size = 7.0; size < 40; size += 3) {
        final walls = [
          for (final (x, y) in [(1, 0), (0, 1), (-1, 0), (0, -1)])
            Flut5LineSegment(
              300 + size * x,
              300 + size * y,
              300 - size * y,
              300 + size * x,
            ),
        ];
        for (var away = 5.0; away < 200; away += 7) {
          for (final (sideX, sideY) in [(1, 1), (1, -1), (-1, 1), (-1, -1)]) {
            expectLit(walls, 300 + (size + away) * sideX, 300 + away * sideY);
            expectLit(walls, 300 + away * sideX, 300 + (size + away) * sideY);
          }
        }
      }
    });

    test('is the same whether walls share their corners in a row or not', () {
      final ring = [
        for (var i = 0; i < 12; i++)
          Flut5LineSegment(
            400 + 90 * math.cos(i * math.pi / 6),
            300 + 90 * math.sin(i * math.pi / 6),
            400 + 90 * math.cos((i + 1) % 12 * math.pi / 6),
            300 + 90 * math.sin((i + 1) % 12 * math.pi / 6),
          ),
      ];
      final apart = [for (var i = 0; i < 12; i++) ring[i * 5 % 12]];
      final expected = Flut5RayScene(apart).visibilityPolygon(200, 180);
      final polygon = Flut5RayScene(ring).visibilityPolygon(200, 180);
      expect(polygon.length, expected.length);
      for (var i = 0; i < polygon.length; i++) {
        expect(polygon[i].x, closeTo(expected[i].x, 1e-9));
        expect(polygon[i].y, closeTo(expected[i].y, 1e-9));
      }
    });

    test('a ray away from a wall it is in line with goes on', () {
      // The first wall is on a diagonal through the light, behind these rays.
      final scene = Flut5RayScene([
        Flut5LineSegment(500, 500, 250, 250),
        Flut5LineSegment(0, 20, 30, 0),
      ]);
      const angle = -3 * math.pi / 4;
      final x = math.cos(angle), y = math.sin(angle);
      expect(
        scene.castRayClosest(200, 200, x, y)!.distance,
        closeTo(265.87, 0.01),
      );
      expect(
        scene.castRay(200, 200, x, y).first.distance,
        closeTo(265.87, 0.01),
      );
    });

    test('leaves out a wall without a place', () {
      final walls = _randomWalls(math.Random(9), 20, 80);
      final scene = Flut5RayScene([
        ...walls,
        Flut5LineSegment(double.nan, 0, 10, double.nan),
      ]);
      final polygon = scene.visibilityPolygon(600, 350, maxRadius: 300);
      expect(polygon, isNotEmpty);
      for (final corner in polygon) {
        expect(corner.x.isFinite && corner.y.isFinite, isTrue);
      }
    });
  });
}
