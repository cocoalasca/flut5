import 'dart:math' as math;

import 'package:flut5/flut5.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;

/// Vectors of every kind a sketch makes: flat, deep, short, long and zero.
List<Vector3> _samples() {
  final random = math.Random(7);
  double number(double reach) => (random.nextDouble() * 2 - 1) * reach;
  return [
    Vector3.zero(),
    Vector3(1, 0, 0),
    Vector3(0, -3, 0),
    for (var i = 0; i < 40; i++) Vector3(number(10), number(10), 0),
    for (var i = 0; i < 40; i++) Vector3(number(1e4), number(1), number(1e-3)),
  ];
}

Flut5Vector _copyOf(Vector3 v) => Flut5Vector(v.x, v.y, v.z);

void main() {
  group('Flut5Vector gives the numbers Vector3 gives', () {
    final samples = _samples();

    test('magnitude', () {
      for (final v in samples) {
        expect(_copyOf(v).mag(), v.length);
        expect(_copyOf(v).magSq(), v.length2);
      }
    });

    test('setMag, limit and normalizeVec', () {
      for (final v in samples) {
        for (final size in [0.0, 0.5, 3.0, 2000.0]) {
          final sized = v.clone();
          if (v.length != 0) sized.length = size;
          expect(_copyOf(v).setMag(size), sized);

          final limited = v.clone();
          if (v.length2 > size * size) {
            limited
              ..normalize()
              ..scale(size);
          }
          expect(_copyOf(v).limit(size), limited);
        }
        expect(_copyOf(v).normalizeVec(), v.normalized());
      }
    });

    test('mult and div', () {
      for (final v in samples) {
        expect(_copyOf(v).mult(1.7), v.scaled(1.7));
        expect(_copyOf(v).div(1.7), v.scaled(1 / 1.7));
        expect(_copyOf(v).div(0), v);
      }
    });

    test('dot, cross product and distance', () {
      for (final a in samples) {
        for (final b in samples) {
          expect(_copyOf(a).dot(b), a.dot(b));
          expect(_copyOf(a).crossProduct(b), a.cross(b));
          expect(_copyOf(a).crossProduct(_copyOf(b)), a.cross(b));
          expect(_copyOf(a).dist(b), a.distanceTo(b));
        }
      }
    });

    test('a vector crossed with itself is zero', () {
      for (final v in samples) {
        final vector = _copyOf(v);
        expect(vector.crossProduct(vector), Vector3.zero());
        expect(vector, v);
      }
    });
  });

  group('rotate2D', () {
    Vector3 turned(Vector3 v, double angle) => Vector3(
      v.x * math.cos(angle) - v.y * math.sin(angle),
      v.x * math.sin(angle) + v.y * math.cos(angle),
      v.z,
    );

    void expectTurns(List<double> angles) {
      final v = Vector3(3, -4, 5);
      for (final angle in angles) {
        expect(
          _copyOf(v).rotate2D(angle),
          turned(v, angle),
          reason: '$angle in $angles',
        );
      }
    }

    test('turns by the angle it is given, whichever came before', () {
      const a = math.pi / 4, b = -math.pi / 4, c = 1.0, d = 2.5;
      expectTurns([a, a, a]);
      expectTurns([a, b, a, b, b, a]);
      expectTurns([a, b, c, a, b, c]);
      expectTurns([a, b, c, b, a, d, c, c, d, a, a, b, d]);
      expectTurns([0, a, 0, b, 0, c]);

      final random = math.Random(3);
      expectTurns([
        for (var i = 0; i < 500; i++) [a, b, c, d, 0.1][random.nextInt(5)],
      ]);
      expectTurns([for (var i = 0; i < 500; i++) random.nextDouble() * 7]);
    });

    test('an angle that is no number does not stick', () {
      expect(Flut5Vector(1, 0).rotate2D(double.nan).x, isNaN);
      expect(Flut5Vector(1, 0).rotate2D(double.nan).x, isNaN);
      expectTurns([1, 2, 1]);
    });
  });
}
