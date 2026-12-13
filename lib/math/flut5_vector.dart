import 'dart:math' as math;
import 'dart:typed_data';

import 'package:vector_math/vector_math_64.dart' hide Colors;

/// Provides vector creation for the Flut5 Engine.
mixin Flut5VectorMixin {
  /// Creates a new [Flut5Vector]. All components default to 0.
  Flut5Vector createVector([double x = 0.0, double y = 0.0, double z = 0.0]) {
    return Flut5Vector(x, y, z);
  }
}

/// A 3D vector for the Flut5 Engine, extending [Vector3].
///
/// All mutation methods return `this` for chaining:
/// ```dart
/// v.add(other).mult(2).limit(5);
/// ```
// ignore: use_super_parameters
final class Flut5Vector._(final Float64List _s) extends Vector3 {
  this : super.fromFloat64List(_s);

  /// Creates a vector at ([x], [y], [z]).
  factory Flut5Vector(double x, double y, [double z = 0.0]) {
    final s = Float64List(3);
    s[0] = x;
    s[1] = y;
    s[2] = z;
    return Flut5Vector._(s);
  }

  /// Creates a zero vector.
  factory Flut5Vector.zero() => Flut5Vector._(Float64List(3));

  // Two-slot exact trig cache for [rotate2D] (e.g. steering ±45° sensors).
  // Static numbers and not an object: read from a large sketch loop, these
  // are the faster of the two.
  static double _rotAngle0 = double.nan;
  static double _rotCos0 = 1.0;
  static double _rotSin0 = 0.0;
  static double _rotAngle1 = double.nan;
  static double _rotCos1 = 1.0;
  static double _rotSin1 = 0.0;

  /// Angles [rotate2D] didn't find in the cache since it last kept one.
  static int _rotMisses = 0;

  /// One in this many new angles is kept. Where every vector has its own,
  /// keeping each one would cost more than working out its cosine and sine:
  /// compiled to JavaScript, writing a static number allocates.
  static const int _rotMissesPerKeep = 8;

  static void _noteRotation(double angle, double cosA, double sinA) {
    if (++_rotMisses < _rotMissesPerKeep) return;
    _rotMisses = 0;
    _rotAngle1 = _rotAngle0;
    _rotCos1 = _rotCos0;
    _rotSin1 = _rotSin0;
    _rotAngle0 = angle;
    _rotCos0 = cosA;
    _rotSin0 = sinA;
  }

  // ── Magnitude ───────────────────────────────────────────────────────────

  /// Returns the magnitude (length).
  @pragma('vm:prefer-inline')
  double mag() {
    final s = _s;
    final sz = s[2], sy = s[1], sx = s[0];
    return math.sqrt((sz * sz + sy * sy) + sx * sx);
  }

  /// Returns the squared magnitude. Faster than [mag] for comparisons.
  @pragma('vm:prefer-inline')
  double magSq() {
    final s = _s;
    final sz = s[2], sy = s[1], sx = s[0];
    return (sz * sz + sy * sy) + sx * sx;
  }

  /// Sets the magnitude to [len] in-place.
  @pragma('vm:prefer-inline')
  Flut5Vector setMag(double len) {
    final s = _s;
    final sx = s[0], sy = s[1], sz = s[2];
    final l2 = (sz * sz + sy * sy) + sx * sx;
    if (l2 == 0.0) return this;
    if (len == 0.0) {
      s[0] = 0.0;
      s[1] = 0.0;
      s[2] = 0.0;
      return this;
    }
    final factor = len / math.sqrt(l2);
    s[0] = sx * factor;
    s[1] = sy * factor;
    s[2] = sz * factor;
    return this;
  }

  /// Clamps the magnitude to [max] in-place.
  @pragma('vm:prefer-inline')
  Flut5Vector limit(double max) {
    final s = _s;
    final sx = s[0], sy = s[1], sz = s[2];
    final l2 = (sz * sz + sy * sy) + sx * sx;
    if (l2 > max * max) {
      final l = math.sqrt(l2);
      if (l != 0.0) {
        final inv = 1.0 / l;
        s[0] = (sx * inv) * max;
        s[1] = (sy * inv) * max;
        s[2] = (sz * inv) * max;
      }
    }
    return this;
  }

  // ── Arithmetic (in-place, chainable) ──────────────────────────────────

  /// Adds [other] in-place.
  @override
  Flut5Vector add(Vector3 other) {
    super.add(other);
    return this;
  }

  /// Subtracts [other] in-place.
  @override
  Flut5Vector sub(Vector3 other) {
    super.sub(other);
    return this;
  }

  /// Multiplies by [scalar] in-place.
  @pragma('vm:prefer-inline')
  Flut5Vector mult(double scalar) {
    final s = _s;
    s[0] *= scalar;
    s[1] *= scalar;
    s[2] *= scalar;
    return this;
  }

  /// Divides by [scalar] in-place. No-op if [scalar] is zero.
  @pragma('vm:prefer-inline')
  Flut5Vector div(double scalar) {
    if (scalar == 0) return this;
    final inv = 1.0 / scalar;
    final s = _s;
    s[0] *= inv;
    s[1] *= inv;
    s[2] *= inv;
    return this;
  }

  // ── Products ──────────────────────────────────────────────────────────

  /// Returns the dot product with [other].
  @override
  double dot(Vector3 other) => super.dot(other);

  /// Returns the cross product with [other] as a new [Flut5Vector].
  Flut5Vector crossProduct(Vector3 other) {
    final s = _s;
    final o = other.storage;
    final ax = s[0], ay = s[1], az = s[2];
    final bx = o[0], by = o[1], bz = o[2];
    return Flut5Vector(ay * bz - az * by, az * bx - ax * bz, ax * by - ay * bx);
  }

  // ── Geometry ──────────────────────────────────────────────────────────

  /// Returns the Euclidean distance to [other].
  double dist(Vector3 other) => distanceTo(other);

  /// Returns the 2D heading angle in radians.
  double heading() => math.atan2(_s[1], _s[0]);

  /// Rotates this 2D vector by [angle] radians in-place.
  @pragma('vm:prefer-inline')
  Flut5Vector rotate2D(double angle) {
    final double cosA;
    final double sinA;
    if (angle == _rotAngle0) {
      cosA = _rotCos0;
      sinA = _rotSin0;
    } else if (angle == _rotAngle1) {
      cosA = _rotCos1;
      sinA = _rotSin1;
    } else {
      cosA = math.cos(angle);
      sinA = math.sin(angle);
      _noteRotation(angle, cosA, sinA);
    }
    final s = _s;
    final vx = s[0];
    final vy = s[1];
    s[0] = vx * cosA - vy * sinA;
    s[1] = vx * sinA + vy * cosA;
    return this;
  }

  /// Linearly interpolates toward [other] by [t] (0–1) in-place.
  Flut5Vector lerp(Vector3 other, double t) {
    x += (other.x - x) * t;
    y += (other.y - y) * t;
    z += (other.z - z) * t;
    return this;
  }

  /// Normalises to unit length in-place. No-op if zero-length.
  @pragma('vm:prefer-inline')
  Flut5Vector normalizeVec() {
    final s = _s;
    final sx = s[0], sy = s[1], sz = s[2];
    final l2 = (sz * sz + sy * sy) + sx * sx;
    if (l2 == 0.0) return this;
    final inv = 1.0 / math.sqrt(l2);
    s[0] = sx * inv;
    s[1] = sy * inv;
    s[2] = sz * inv;
    return this;
  }

  // ── Copying & Factory ─────────────────────────────────────────────────

  /// Returns an exact copy of this vector.
  Flut5Vector copy() => Flut5Vector(_s[0], _s[1], _s[2]);

  /// One generator for [random2D] and [random3D]: making a new one per
  /// call costs more than the vector does.
  static final math.Random _random = math.Random();

  /// Creates a unit vector from a random 2D angle.
  static Flut5Vector random2D() {
    final angle = _random.nextDouble() * math.pi * 2;
    return Flut5Vector(math.cos(angle), math.sin(angle));
  }

  /// Creates a new [Flut5Vector]. Defaults to zero.
  static Flut5Vector createVector([
    double x = 0.0,
    double y = 0.0,
    double z = 0.0,
  ]) {
    return Flut5Vector(x, y, z);
  }

  /// Creates a unit vector from a random 3D direction.
  static Flut5Vector random3D() {
    final angle = _random.nextDouble() * math.pi * 2;
    final vz = _random.nextDouble() * 2 - 1;
    final vzBase = math.sqrt(1 - vz * vz);
    return Flut5Vector(vzBase * math.cos(angle), vzBase * math.sin(angle), vz);
  }

  /// Creates a vector from an [angle] (radians) with optional [length]. 2D only.
  static Flut5Vector fromAngle(double angle, [double length = 1.0]) {
    return Flut5Vector(length * math.cos(angle), length * math.sin(angle));
  }

  // ── Static helpers ────────────────────────────────────────────────────

  /// Returns a new vector: [a] + [b].
  static Flut5Vector addVectors(Vector3 a, Vector3 b) {
    return Flut5Vector(a.x + b.x, a.y + b.y, a.z + b.z);
  }

  /// Returns a new vector: [a] - [b].
  static Flut5Vector subVectors(Vector3 a, Vector3 b) {
    return Flut5Vector(a.x - b.x, a.y - b.y, a.z - b.z);
  }

  @override
  String toString() => 'Flut5Vector(${_s[0]}, ${_s[1]}, ${_s[2]})';
}
