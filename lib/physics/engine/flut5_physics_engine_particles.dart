part of 'flut5_physics_engine.dart';

/// The particle side of [Flut5PhysicsEngine]: creating particles and
/// colliding them with each other.
mixin _PhysicsParticles {
  // Provided by Flut5PhysicsEngine and its other parts.
  List<Flut5PhysicsParticle> get _particles;
  void _register(Flut5PhysicsBody body);
  PhysicsRotationMode get rotationMode;
  double get friction;
  _WindowLimits? _windowLimits();
  bool get _hasStaticPolygons;
  void Function(Flut5PhysicsCollisionEvent event)? get onCollision;
  void _findPolygonsNearParticles(
    _ParticleGrid grid,
    _NearbyWalls walls,
    double reachInRadii,
  );
  set _membersChanged(bool value);
  set collisionIterations(int iterations);
  void _notifyCollision(
    Flut5PhysicsRigidBody a,
    Flut5PhysicsRigidBody b,
    double normalX,
    double normalY,
    double normalZ,
    double overlap,
  );

  /// Creates a [Flut5PhysicsParticle] at ([x], [y]), registers it and
  /// returns it.
  Flut5PhysicsParticle createParticle(double x, double y) {
    final particle = Flut5PhysicsParticle(x, y);
    _addParticle(particle);
    return particle;
  }

  /// Registers [particle] and adds it to the particle list.
  void _addParticle(Flut5PhysicsParticle particle) {
    _register(particle);
    _particles.add(particle);
    _membersChanged = true;
  }

  bool _particleCollision = true;

  /// Whether two particles could touch in this step: with collisions on, that
  /// takes at least two particles and a radius on one of them.
  bool get _particlesCanCollide {
    if (!_particleCollision || _particles.length < 2) return false;
    for (var i = 0; i < _particles.length; i++) {
      if (_particles[i].radius > 0) return true;
    }
    return false;
  }

  /// Makes particles bounce off each other. On by default, so this is only
  /// needed to set [iterations] or after [noParticleCollision].
  ///
  /// Two particles touch when the distance between their centers is less
  /// than the sum of their `radius`es, so a particle with radius `0` only
  /// collides with ones that have a radius. On contact they are pushed apart
  /// until they just touch — the lighter one moving more — or, in a crowd
  /// where many overlap deeply, a share of the way, so that a deep pile comes
  /// to rest. If they were approaching, they also exchange an impulse along
  /// the line between their centers: heavier particles push lighter ones
  /// around, and how much of their approach speed bounces back is
  /// [particleRestitution]. They also grip each other and start to spin,
  /// unless [Flut5PhysicsEngine.rotationMode] says otherwise. Particles of the
  /// same soft body never collide with each other — its springs keep them
  /// apart.
  ///
  /// The engine keeps a list of the particles that are near each other, and
  /// looks for new neighbors only around those that have moved away from where
  /// they were. So the cost grows with how many particles are close together
  /// and how fast they move, not with how many there are.
  ///
  /// [iterations], if given, sets
  /// [Flut5PhysicsEngine.collisionIterations]: how many collision passes run
  /// per frame (default `2`). Turn collisions off again with
  /// [noParticleCollision].
  void particleCollision({int? iterations}) {
    if (iterations != null) collisionIterations = iterations;
    _particleCollision = true;
  }

  /// Turns off collisions between particles, e.g. for sparks or rain whose
  /// `radius` is only there for the window edges and polygons.
  void noParticleCollision() => _particleCollision = false;

  double _particleRestitution = 1.0;

  /// How bouncy collisions between particles are: the share of their
  /// approach speed that bounces back. `1` (default) is a perfectly elastic
  /// bounce, `0` makes them stick together along the hit; above `1` every
  /// hit adds energy. Must be >= 0. Sketches usually set it with
  /// `particleRestitution(e)`.
  double get particleRestitution => _particleRestitution;
  set particleRestitution(double restitution) {
    if (restitution < 0) {
      throw ArgumentError.value(
        restitution,
        'restitution',
        'Restitution must be >= 0',
      );
    }
    _particleRestitution = restitution;
  }

  /// Every particle's numbers, while a step runs.
  late final _ParticleState _state = _ParticleState(_particles);

  /// The pairs of particles to test in a collision pass.
  final _NearbyPairs _nearbyPairs = _NearbyPairs();

  /// How deep two particles may overlap, as a share of the smaller radius, to
  /// be pushed apart on the spot. Deeper overlaps go to [_particlePushes].
  static const double _shallowOverlap = 0.2;

  /// What pushes particles out of deep overlaps.
  final _GatheredPushes _particlePushes = _GatheredPushes(fullPushes: 3);

  /// How close particles are noticed, as a radius for each, and how far apart
  /// they are pushed. Both are the radius itself, unless [_holdsParticles].
  Float64List _reach = Float64List(0), _apartRadius = Float64List(0);

  /// Whether [_restingParticles] is at work. While it is, particles have a
  /// margin, see [_RestingParticles.touchMargin]: they are noticed a bit
  /// before they touch, and between those that lie on something, a small
  /// overlap is left alone.
  bool _holdsParticles = false;

  /// What particles lie on.
  final _RestingParticles _restingParticles = _RestingParticles();

  /// What [_separateCrowd] must not push particles into.
  final _NearbyWalls _nearbyWalls = _NearbyWalls();

  /// Works out [_reach] and [_apartRadius] for this step.
  @_standsAlone
  void _measureReach() {
    final state = _state;
    if (_reach.length < state.count) {
      _reach = _NumberLists.doubles(state.x.length);
      _apartRadius = _NumberLists.doubles(state.x.length);
    }
    if (!_holdsParticles) {
      _reach.setRange(0, state.count, state.radius);
      _apartRadius.setRange(0, state.count, state.radius);
      return;
    }
    const margin = _RestingParticles.touchMargin;
    final reach = _reach, apartRadius = _apartRadius;
    final radius = state.radius, softBody = state.softBody;
    final isHeld = _restingParticles.isHeld;
    for (var i = 0; i < state.count; i++) {
      final isLoose = softBody[i] == _ParticleState.isLoose;
      reach[i] = isLoose ? radius[i] * (1 + margin) : radius[i];
      apartRadius[i] = isHeld[i] == 1 ? radius[i] * (1 - margin) : radius[i];
    }
  }

  /// The grid to find particles in, each less than half a cell from where it
  /// is filed.
  _ParticleGrid _freshGrid() =>
      (_nearbyPairs..refreshGrid(_state, _reach)).grid;

  /// Separates every overlapping pair of particles and bounces the ones that
  /// are closing in on each other: one collision pass.
  void _collideParticles() {
    _particlePushes.start(_state.count);
    final isUsual =
        !_state.hasDepth && !_state.hasSleepers && onCollision == null;
    final hasDeep = isUsual ? _collideUsualPairs() : _collidePairs();
    if (hasDeep) _separateCrowd();
  }

  /// A collision pass for particles in the plane that are all awake, when
  /// nobody wants to know who collides. Returns whether some overlap deeply.
  ///
  /// Does the same as [_collidePairs], in half the time. More goes into this
  /// loop than into any other: without the rare cases there is no call in it,
  /// and numbers can stay in the processor's registers.
  @pragma('vm:unsafe:no-bounds-checks')
  @_standsAlone
  bool _collideUsualPairs() {
    final state = _state, pairs = _nearbyPairs;
    final a = pairs.a, b = pairs.b, reachSquared = pairs.reachSquared;
    final pushPerSpeed = pairs.pushPerSpeed, rubPerSlip = pairs.rubPerSlip;
    final touching = pairs.touching, count = pairs.count;
    final x = state.x, y = state.y;
    final speedX = state.speedX, speedY = state.speedY, spin = state.spin;
    final inverseMass = state.inverseMass, spinPerRub = state.spinPerRub;
    final radius = state.radius, turningRadius = state.turningRadius;
    final apartRadius = _apartRadius;
    final contacts = _particlePushes.contacts;
    final pushX = _particlePushes.x, pushY = _particlePushes.y;
    final bounce = -(1 + _particleRestitution);
    final friction = rotationMode == .physical ? this.friction : 0.0;
    final hasFriction = friction > 0;
    var touchingCount = 0;
    var hasDeep = false;
    for (var pair = 0; pair < count; pair++) {
      final one = a[pair], other = b[pair];
      final xOfA = x[one], yOfA = y[one], xOfB = x[other], yOfB = y[other];
      var dx = xOfB - xOfA;
      final dy = yOfB - yOfA;
      var distanceSquared = dx * dx + dy * dy;
      if (distanceSquared >= reachSquared[pair]) continue;
      touching[touchingCount++] = pair;
      if (distanceSquared == 0) {
        // On top of each other: split them along x.
        dx = _hair;
        distanceSquared = _hair * _hair;
      }
      final distance = math.sqrt(distanceSquared);
      final perDistance = 1 / distance;
      final normalX = dx * perDistance, normalY = dy * perDistance;
      final radiusA = radius[one], radiusB = radius[other];
      if (radiusA + radiusB <= distance) continue;

      // Move them apart.
      contacts[one]++;
      contacts[other]++;
      final massA = inverseMass[one], massB = inverseMass[other];
      final perMass = pushPerSpeed[pair];
      final apart = math.max(
        0.0,
        apartRadius[one] + apartRadius[other] - distance,
      );
      final moveA = apart * (massA * perMass), moveB = apart - moveA;
      if (apart > _shallowOverlap * math.min(radiusA, radiusB)) {
        hasDeep = true;
        pushX[one] -= normalX * moveA;
        pushY[one] -= normalY * moveA;
        pushX[other] += normalX * moveB;
        pushY[other] += normalY * moveB;
      } else {
        x[one] = xOfA - normalX * moveA;
        y[one] = yOfA - normalY * moveA;
        x[other] = xOfB + normalX * moveB;
        y[other] = yOfB + normalY * moveB;
      }

      // Bounce them apart, and let friction rub.
      final speedAX = speedX[one], speedAY = speedY[one];
      final speedBX = speedX[other], speedBY = speedY[other];
      final fromAToBX = speedBX - speedAX, fromAToBY = speedBY - speedAY;
      final partingSpeed = fromAToBX * normalX + fromAToBY * normalY;
      final impulse = math.max(0.0, bounce * partingSpeed * perMass);
      var impulseX = normalX * impulse, impulseY = normalY * impulse;
      if (hasFriction) {
        final spinA = spin[one], spinB = spin[other];
        final slip =
            fromAToBY * normalX -
            fromAToBX * normalY -
            (spinA * turningRadius[one] + spinB * turningRadius[other]);
        final maxRub = friction * impulse;
        final rub = math.max(
          -maxRub,
          math.min(maxRub, -slip * rubPerSlip[pair]),
        );
        spin[one] = spinA - rub * spinPerRub[one];
        spin[other] = spinB - rub * spinPerRub[other];
        impulseX -= normalY * rub;
        impulseY += normalX * rub;
      }
      speedX[one] = speedAX - impulseX * massA;
      speedY[one] = speedAY - impulseY * massA;
      speedX[other] = speedBX + impulseX * massB;
      speedY[other] = speedBY + impulseY * massB;
    }
    pairs.touchingCount = touchingCount;
    return hasDeep;
  }

  /// How far apart two particles in the very same place count as, to have a
  /// direction to push them in.
  static const double _hair = 1e-9;

  /// Like [_collideUsualPairs], for all cases: with depth, for particles that
  /// are asleep and with reports to [onCollision].
  @pragma('vm:unsafe:no-bounds-checks')
  @_standsAlone
  bool _collidePairs() {
    final state = _state, pairs = _nearbyPairs;
    final pushes = _particlePushes;
    final a = pairs.a, b = pairs.b, reachSquared = pairs.reachSquared;
    final pushPerSpeed = pairs.pushPerSpeed, touching = pairs.touching;
    final inverseMass = state.inverseMass;
    final x = state.x, y = state.y, z = state.z, rest = state.rest;
    final radius = state.radius, apartRadius = _apartRadius;
    final contacts = pushes.contacts;
    final pushX = pushes.x, pushY = pushes.y, pushZ = pushes.z;
    final hasDepth = state.hasDepth, isReported = onCollision != null;
    var touchingCount = 0;
    var hasDeep = false;
    for (var pair = 0; pair < pairs.count; pair++) {
      final one = a[pair], other = b[pair];
      var dx = x[other] - x[one];
      final dy = y[other] - y[one];
      final dz = hasDepth ? z[other] - z[one] : 0.0;
      // Squared lengths: no square root for the ones that aren't touching.
      var distanceSquared = dx * dx + dy * dy + dz * dz;
      if (distanceSquared >= reachSquared[pair]) continue;
      if (rest[one] + rest[other] > 0 && !_wakeForCollision(one, other)) {
        continue;
      }
      touching[touchingCount++] = pair;

      // The unit vector from one to the other. Exactly on top of each other
      // there is no direction between them; split them along x so they don't
      // stay stuck together.
      if (distanceSquared == 0) {
        dx = _hair;
        distanceSquared = _hair * _hair;
      }
      final distance = math.sqrt(distanceSquared);
      final perDistance = 1 / distance;
      final normalX = dx * perDistance, normalY = dy * perDistance;
      final normalZ = dz * perDistance;
      final radiusA = radius[one], radiusB = radius[other];
      final overlap = radiusA + radiusB - distance;
      // Close enough to lie on each other, but not a collision.
      if (overlap <= 0) continue;

      // Move them apart until they just touch, the lighter one more. A deep
      // overlap waits in [_particlePushes] for the end of the pass. In a pile
      // that is too deep for the passes to hold up, pushing particles all the
      // way for every neighbor in turn throws them around.
      contacts[one]++;
      contacts[other]++;
      final apart = math.max(
        0.0,
        apartRadius[one] + apartRadius[other] - distance,
      );
      final moveA = apart * (inverseMass[one] * pushPerSpeed[pair]);
      final moveB = apart - moveA;
      if (apart > _shallowOverlap * math.min(radiusA, radiusB)) {
        hasDeep = true;
        pushX[one] -= normalX * moveA;
        pushY[one] -= normalY * moveA;
        pushX[other] += normalX * moveB;
        pushY[other] += normalY * moveB;
        if (hasDepth) {
          pushZ[one] -= normalZ * moveA;
          pushZ[other] += normalZ * moveB;
        }
      } else {
        x[one] -= normalX * moveA;
        y[one] -= normalY * moveA;
        x[other] += normalX * moveB;
        y[other] += normalY * moveB;
        if (hasDepth) {
          z[one] -= normalZ * moveA;
          z[other] += normalZ * moveB;
        }
      }
      _bounceApart(state, pairs, pair, one, other, normalX, normalY, normalZ);
      if (isReported) {
        _notifyCollision(
          _particles[one],
          _particles[other],
          normalX,
          normalY,
          normalZ,
          overlap,
        );
      }
    }
    pairs.touchingCount = touchingCount;
    return hasDeep;
  }

  /// Wakes [a] and [b] if one of them can move. Otherwise returns `false`: two
  /// that are both pinned or asleep have nothing to do with each other.
  bool _wakeForCollision(int a, int b) {
    final rest = _state.rest;
    if (rest[a] != _ParticleState.isMoving &&
        rest[b] != _ParticleState.isMoving) {
      return false;
    }
    _state
      ..wake(a)
      ..wake(b);
    // Both pinned, but one of them on its way.
    return _state.inverseMass[a] + _state.inverseMass[b] > 0;
  }

  /// Pushes particles out of the overlaps that were too deep to undo one by
  /// one: moves them by what [_particlePushes] gathered in this pass, then
  /// does the same once more for what is left of the pass's overlaps.
  ///
  /// Shared pushes are gentle, and each round only passes them on to the next
  /// particle. With one round alone a pile would sink deeper into itself than
  /// it does with full pushes. The second only measures distances, so it
  /// costs far less than another collision pass.
  @_standsAlone
  void _separateCrowd() {
    final walls = _nearbyWalls..count = 0;
    if (_hasStaticPolygons) {
      const reachInRadii = _NearbyWalls.reachInRadii;
      _findPolygonsNearParticles(_nearbyPairs.grid, walls, reachInRadii);
    }
    _particlePushes.workOutShares(_state.count);
    _moveByGatheredPushes(walls);
    _gatherPushesOfPairs();
    _moveByGatheredPushes(walls);
  }

  /// Lists the window edges and static polygons that particles lie on, or are
  /// about to.
  _NearbyWalls _findWallsTouchingParticles() {
    final walls = _nearbyWalls..count = 0;
    const reachInRadii = 1 + 2 * _RestingParticles.touchMargin;
    if (_hasStaticPolygons) {
      _findPolygonsNearParticles(_freshGrid(), walls, reachInRadii);
    }
    _findWindowEdgesNearParticles(walls, reachInRadii);
    return walls;
  }

  /// Lists in [walls] the window edges that are at most [reachInRadii] of its
  /// radius from a particle's center.
  @_standsAlone
  void _findWindowEdgesNearParticles(_NearbyWalls walls, double reachInRadii) {
    final limits = _windowLimits();
    if (limits == null) return;
    final (:left, :top, :right, :bottom) = limits;
    final positionX = _state.x, positionY = _state.y;
    final radius = _reach;
    for (var i = 0; i < _state.count; i++) {
      final x = positionX[i], y = positionY[i], r = radius[i];
      final reach = r * reachInRadii;
      // Most particles are nowhere near an edge.
      if (x - reach >= left &&
          x + reach <= right &&
          y - reach >= top &&
          y + reach <= bottom) {
        continue;
      }
      if (x - reach < left) walls.add(i, x, y, 1, 0, left + r, 0);
      if (x + reach > right) walls.add(i, x, y, -1, 0, r - right, 2);
      if (y - reach < top) walls.add(i, x, y, 0, 1, top + r, 1);
      if (y + reach > bottom) walls.add(i, x, y, 0, -1, r - bottom, 3);
    }
  }

  /// Gathers in [_particlePushes] what would separate each pair of this pass
  /// that still overlaps.
  @pragma('vm:unsafe:no-bounds-checks')
  @_standsAlone
  void _gatherPushesOfPairs() {
    final x = _state.x, y = _state.y, z = _state.z;
    final hasDepth = _state.hasDepth;
    final radius = _apartRadius;
    final pushX = _particlePushes.x, pushY = _particlePushes.y;
    final pushZ = _particlePushes.z;
    final pairs = _nearbyPairs;
    final touching = pairs.touching, pushPerSpeed = pairs.pushPerSpeed;
    final inverseMass = _state.inverseMass;
    for (var i = 0; i < pairs.touchingCount; i++) {
      final pair = touching[i];
      final a = pairs.a[pair], b = pairs.b[pair];
      final dx = x[b] - x[a], dy = y[b] - y[a];
      final dz = hasDepth ? z[b] - z[a] : 0.0;
      final distanceSquared = dx * dx + dy * dy + dz * dz;
      if (distanceSquared == 0) continue;
      // Per unit of the (unnormalized) a→b vector, and zero if the first round
      // has separated them. Not a branch: it would often be guessed wrong.
      final apart = math.max(
        0.0,
        (radius[a] + radius[b]) / math.sqrt(distanceSquared) - 1,
      );
      final moveA = apart * (inverseMass[a] * pushPerSpeed[pair]);
      final moveB = apart - moveA;
      pushX[a] -= dx * moveA;
      pushY[a] -= dy * moveA;
      pushX[b] += dx * moveB;
      pushY[b] += dy * moveB;
      if (hasDepth) {
        pushZ[a] -= dz * moveA;
        pushZ[b] += dz * moveB;
      }
    }
  }

  /// Moves every particle by its share of [_particlePushes], and empties
  /// those. Neither a window edge nor one of [walls] lets a particle in, but
  /// one that is in there already may stay as deep as it is: pushing it out is
  /// for the collision with the wall, which has to find it there.
  @pragma('vm:unsafe:no-bounds-checks')
  @_standsAlone
  void _moveByGatheredPushes(_NearbyWalls walls) {
    final (:left, :top, :right, :bottom) = _windowLimits() ?? _noLimits;
    final x = _state.x, y = _state.y, reach = _reach;
    final pushes = _particlePushes, share = pushes.share;
    final pushX = pushes.x, pushY = pushes.y;
    for (var i = 0; i < _state.count; i++) {
      final itsShare = share[i], itsReach = reach[i];
      final fromX = x[i], fromY = y[i];
      x[i] = math.min(
        math.max(fromX + pushX[i] * itsShare, math.min(fromX, left + itsReach)),
        math.max(fromX, right - itsReach),
      );
      y[i] = math.min(
        math.max(fromY + pushY[i] * itsShare, math.min(fromY, top + itsReach)),
        math.max(fromY, bottom - itsReach),
      );
      pushX[i] = pushY[i] = 0;
    }
    if (_state.hasDepth) {
      final z = _state.z, pushZ = pushes.z;
      for (var i = 0; i < _state.count; i++) {
        z[i] += pushZ[i] * share[i];
        pushZ[i] = 0;
      }
    }
    walls.holdBack(x, y);
  }

  static const _WindowLimits _noLimits = (
    left: double.negativeInfinity,
    top: double.negativeInfinity,
    right: double.infinity,
    bottom: double.infinity,
  );

  /// If [a] and [b], which are [pair] in [_nearbyPairs], are closing in along
  /// the normal, bounces them off each other: an equal and opposite impulse
  /// along it, sized by their masses and [particleRestitution]. Only the
  /// velocity along the normal changes, so particles that graze each other keep
  /// sliding past — unless [rotationMode] is [PhysicsRotationMode.physical],
  /// where friction then grips them and sets them spinning. See
  /// [_PhysicsRotation] for how friction works.
  @pragma('vm:prefer-inline')
  @pragma('vm:unsafe:no-bounds-checks')
  void _bounceApart(
    _ParticleState state,
    _NearbyPairs pairs,
    int pair,
    int a,
    int b,
    double normalX,
    double normalY,
    double normalZ,
  ) {
    final speedX = state.speedX, speedY = state.speedY;
    final inverseMassA = state.inverseMass[a];
    final inverseMassB = state.inverseMass[b];
    final fromAToBX = speedX[b] - speedX[a], fromAToBY = speedY[b] - speedY[a];
    // How fast b moves away from a along the normal (a dot product).
    var separatingSpeed = fromAToBX * normalX + fromAToBY * normalY;
    if (normalZ != 0) {
      final speedZ = state.speedZ;
      separatingSpeed += (speedZ[b] - speedZ[a]) * normalZ;
    }
    // Nothing if they are moving apart already. There is so little left to do
    // that an impulse of zero is cheaper than a branch, which the processor
    // guesses wrong in a crowd.
    final impulse = math.max(
      0.0,
      -(1 + _particleRestitution) * separatingSpeed * pairs.pushPerSpeed[pair],
    );
    var impulseX = normalX * impulse, impulseY = normalY * impulse;
    if (normalZ != 0) {
      state.speedZ[a] -= normalZ * impulse * inverseMassA;
      state.speedZ[b] += normalZ * impulse * inverseMassB;
    }
    if (rotationMode == .physical) {
      // Rotation is in the screen plane, so friction acts along the tangent:
      // the normal turned a quarter clockwise.
      final spin = state.spin, spinPerRub = state.spinPerRub;
      final radiusA = state.turningRadius[a], radiusB = state.turningRadius[b];
      // How fast b's surface slides past a's where they touch: their speed
      // along the tangent, minus what their spins carry the surfaces along.
      final slip =
          fromAToBY * normalX -
          fromAToBX * normalY -
          (spin[a] * radiusA + spin[b] * radiusB);
      final maxRub = friction * impulse;
      final rub = math.max(
        -maxRub,
        math.min(maxRub, -slip * pairs.rubPerSlip[pair]),
      );
      impulseX -= normalY * rub;
      impulseY += normalX * rub;
      // Both turn the same way: friction pushes their touching surfaces in
      // opposite directions, but those surfaces are on opposite sides of each.
      spin[a] -= rub * spinPerRub[a];
      spin[b] -= rub * spinPerRub[b];
    }
    speedX[a] -= impulseX * inverseMassA;
    speedY[a] -= impulseY * inverseMassA;
    speedX[b] += impulseX * inverseMassB;
    speedY[b] += impulseY * inverseMassB;
  }
}
