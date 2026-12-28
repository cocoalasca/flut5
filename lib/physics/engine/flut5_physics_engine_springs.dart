part of 'flut5_physics_engine.dart';

/// The spring side of [Flut5PhysicsEngine]: creating springs and the global
/// spring constant they share.
mixin _PhysicsSprings {
  // Provided by Flut5PhysicsEngine.
  List<Flut5PhysicsSpring> get _springs;
  Set<Flut5PhysicsParticle> get _removedParticles;
  void _register(Flut5PhysicsBody body);
  void _compact();
  double get stepScale;
  _ParticleState get _state;
  set _membersChanged(bool value);

  double _springConstant = 0.1;

  /// Global spring stiffness `k`, used by `springForce` and by every
  /// [Flut5PhysicsSpring] whose own `k` is unset. Must be >= 0; defaults to
  /// `0.1`. Sketches usually set it with `springConstant(k)`.
  ///
  /// Chains of particles with a mass of `1` hang still up to a `k` of about
  /// `1`. Stiffer ones overshoot more on every step and fly apart, unless
  /// `substeps` splits the step: `2` allow a `k` of `4`, `3` one of `9`.
  /// Lighter particles need more, as the same force moves them farther.
  double get springConstant => _springConstant;
  set springConstant(double k) {
    if (k < 0) {
      throw ArgumentError.value(k, 'k', 'Spring constant must be >= 0');
    }
    _springConstant = k;
  }

  /// Creates a [Flut5PhysicsSpring] between [a] and [b], registers it and
  /// returns it. Its rest length is their current distance.
  Flut5PhysicsSpring createSpring(
    Flut5PhysicsParticle a,
    Flut5PhysicsParticle b,
  ) {
    // A spring to a particle removed this frame would be dropped with it by
    // the pending compaction — settle that first.
    if (_removedParticles.contains(a) || _removedParticles.contains(b)) {
      _compact();
    }
    final spring = Flut5PhysicsSpring(a, b);
    _register(spring);
    _springs.add(spring);
    _membersChanged = true;
    return spring;
  }

  /// The two particles that each spring links, as places in [_state]: those of
  /// spring i are at `2 * i` and after it.
  Int32List _springEnds = Int32List(0);

  /// Looks up [_springEnds].
  void _findSpringEnds() {
    if (_springEnds.length < 2 * _springs.length) {
      _springEnds = Int32List(4 * _springs.length);
    }
    for (var i = 0; i < _springs.length; i++) {
      final spring = _springs[i];
      _springEnds[2 * i] = _state.placeOf(spring.a);
      _springEnds[2 * i + 1] = _state.placeOf(spring.b);
    }
  }

  /// Adds the force of every spring to its two particles, as
  /// [Flut5PhysicsSpring.accumulateForces] does it.
  @pragma('vm:unsafe:no-bounds-checks')
  @_standsAlone
  void _pullBySprings() {
    final springs = _springs, ends = _springEnds, state = _state;
    final x = state.x, y = state.y, z = state.z;
    final pullX = state.pullX, pullY = state.pullY, pullZ = state.pullZ;
    final inverseMass = state.inverseMass;
    final hasDepth = state.hasDepth, hasSleepers = state.hasSleepers;
    for (var i = 0; i < springs.length; i++) {
      final spring = springs[i];
      final a = ends[2 * i], b = ends[2 * i + 1];
      final dx = x[b] - x[a], dy = y[b] - y[a];
      final dz = hasDepth ? z[b] - z[a] : 0.0;
      final length = math.sqrt(dx * dx + dy * dy + dz * dz);
      // On top of each other, there is no direction to pull in.
      if (length == 0) continue;

      // Per unit of the (unnormalized) a→b vector.
      final pull =
          (spring.k ?? _springConstant) * (length - spring.restLength) / length;
      if (hasSleepers && pull != 0) {
        if (inverseMass[a] != 0) state.wake(a);
        if (inverseMass[b] != 0) state.wake(b);
      }
      final massA = inverseMass[a], massB = inverseMass[b];
      final forceX = dx * pull, forceY = dy * pull;
      pullX[a] += forceX * massA;
      pullY[a] += forceY * massA;
      pullX[b] -= forceX * massB;
      pullY[b] -= forceY * massB;
      if (hasDepth) {
        pullZ[a] += dz * pull * massA;
        pullZ[b] -= dz * pull * massB;
      }
    }
  }

  /// How stiff a spring must be to pull particles that lie on each other much
  /// harder together than their weight does: how much of a stretch it takes
  /// back in one step.
  static const double _tightSpring = 0.05;

  /// Whether there is a spring that tight.
  bool get _hasTightSprings {
    final leastPull = _tightSpring / (stepScale * stepScale);
    for (var i = 0; i < _springs.length; i++) {
      final spring = _springs[i];
      final k = spring.k ?? _springConstant;
      final easeOfMoving = spring.a.inverseMass + spring.b.inverseMass;
      if (k * easeOfMoving >= leastPull) return true;
    }
    return false;
  }

  /// Whether neither end of [spring] has been removed since the last
  /// [_compact].
  bool _springAttached(Flut5PhysicsSpring spring) =>
      !_removedParticles.contains(spring.a) &&
      !_removedParticles.contains(spring.b);
}
