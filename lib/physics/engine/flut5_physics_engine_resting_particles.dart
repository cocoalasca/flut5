part of 'flut5_physics_engine.dart';

/// Keeps particles that press on each other from trembling.
///
/// In every step, gravity presses a particle into the one below, and a spring
/// can pull it several pixels into its neighbor. If it is only pushed back out
/// each time, the two tremble for good. So before the particles move, [hold]
/// works out how hard each contact has to push back for them not to get any
/// closer, and only the speed that is left moves them.
///
/// In a heap these pushes depend on each other, and one step is too short to
/// find them all. Each contact therefore remembers its own and starts with it
/// in the next step. Once the heap lies still, that is the right one already.
///
/// The collision passes still do all the rest: they find what touches, undo
/// overlaps and bounce what hits. [remember] takes note of it after each step.
final class _RestingParticles() {
  /// How far apart or into each other two particles may be and still lie on
  /// each other, as a share of the distance at which they touch. If only an
  /// overlap counted, a contact would be forgotten each time it is undone,
  /// and the particles would fall into each other again.
  static const double touchMargin = 0.01;

  /// How often [hold] goes over all contacts at most, and how much of the
  /// strongest pull the pushes may be off for it to stop sooner.
  static const int _sweeps = 3;
  static const double _closeEnough = 0.01;

  /// How often it does so where springs pull hard at the particles. There, any
  /// push that is still off shows, so it never stops sooner. With half as many,
  /// heaps of tangled chains take far longer to come to rest.
  static const int _thoroughSweeps = 8;

  /// What each particle lay on at the end of the last step, except for other
  /// particles: those are in [_NearbyPairs.pressing].
  _WallContacts _walls = _WallContacts(), _spareWalls = _WallContacts();

  // The contacts [hold] works on, side by side for speed: first the pairs,
  // then the walls. For each: its place where it is remembered, its particle
  // and what that touches, which is [_ParticleState.wall] for all walls.
  int _heldCount = 0, _heldPairs = 0;
  Int32List _contact = Int32List(0);
  Int32List _particle = Int32List(0), _partner = Int32List(0);

  // The numbers of each contact side by side in one list, [_numbersPerContact]
  // each, for speed: [_sweep] reads them from front to back several times.
  // These are their places among them.
  Float64List _numbers = Float64List(0);
  static const int _numbersPerContact = 8;

  // The direction from the particle to its partner, how fast the two may close
  // in, and how fast the partner's surface moves across it if it is a wall.
  static const int _normalX = 0, _normalY = 1, _mayClose = 2, _wallAcross = 3;

  // How hard the two are pushed apart and along each other so far, and how much
  // of either it takes to change their speed by one.
  static const int _pressure = 4, _grip = 5, _pushPerSpeed = 6, _rubPerSlip = 7;

  // For each particle: how much the forces of this step change its speed, how
  // fast its spin carries its surface along, and how much a push changes its
  // speed and that.
  // The speed before these forces is kept too.
  Float64List _pull = Float64List(0), _surfaceSpeed = Float64List(0);
  Float64List _beforeX = Float64List(0), _beforeY = Float64List(0);
  Float64List _speedPerPush = Float64List(0), _turnPerPush = Float64List(0);

  /// Which particles something pushes back in this step.
  Uint8List isHeld = Uint8List(0);

  /// Takes from the speed of [engine]'s particles what would only press them
  /// into something they already lie on. Comes after the forces of a step are
  /// in their speed and before that moves them. Works [thoroughly] for tight
  /// springs, and saves time without them.
  @_standsAlone
  void hold(Flut5PhysicsEngine engine, {required bool thoroughly}) {
    final particles = engine._state, pairs = engine._nearbyPairs;
    _makeRoomForParticles(particles.wall + 1);
    isHeld.fillRange(0, particles.wall + 1, 0);
    final contactCount = pairs.pressingCount + _walls.count;
    if (contactCount == 0) return;
    _makeRoomForContacts(contactCount);
    final turns = engine.rotationMode == .physical;
    final friction = turns ? engine.friction : 0.0;
    final strongestPull = _measureParticles(particles, turns: turns);
    if (_hasLostParticles) pairs.forgetPushesOfLost(particles);
    _listPairs(engine, hasFriction: friction > 0);
    _heldPairs = _heldCount;
    _listWalls(engine, hasFriction: friction > 0);
    if (_heldCount == 0) return;
    _repeatLastPushes(particles);
    final sweeps = thoroughly ? _thoroughSweeps : _sweeps;
    final closeEnough = thoroughly ? 0.0 : _closeEnough * strongestPull;
    for (var sweep = 0; sweep < sweeps; sweep++) {
      if (_sweep(particles, friction) <= closeEnough) break;
    }
    _notePushes(pairs);
    if (turns) _turnParticles(particles);
  }

  /// Whether [_ParticleState.isLost] is true for any of the particles.
  bool _hasLostParticles = false;

  /// Fills the lists of particles. Returns how much the forces of this step
  /// change the speed of the one they pull hardest.
  @pragma('vm:unsafe:no-bounds-checks')
  @_standsAlone
  double _measureParticles(_ParticleState particles, {required bool turns}) {
    final pullX = particles.pullX, pullY = particles.pullY;
    final speedX = particles.speedX, speedY = particles.speedY;
    final inverseMass = particles.inverseMass, rest = particles.rest;
    final softBody = particles.softBody;
    final x = particles.x, y = particles.y;
    final radius = particles.radius, spin = particles.spin;
    var strongestPull = 0.0, lost = 0.0;
    for (var i = 0; i < particles.count; i++) {
      if (softBody[i] != _ParticleState.isLoose) continue;
      final itsX = x[i], itsY = y[i], itsSpin = spin[i];
      final itsSpeedX = speedX[i], itsSpeedY = speedY[i];
      final sizes =
          itsX * itsX +
          itsY * itsY +
          itsSpeedX * itsSpeedX +
          itsSpeedY * itsSpeedY +
          itsSpin * itsSpin;
      lost += sizes * 0; // not zero if that is infinite or not a number
      final pull = math.sqrt(pullX[i] * pullX[i] + pullY[i] * pullY[i]);
      _pull[i] = pull;
      _beforeX[i] = itsSpeedX - pullX[i];
      _beforeY[i] = itsSpeedY - pullY[i];
      if (pull > strongestPull) strongestPull = pull;
      final speedPerPush = rest[i] == _ParticleState.isAsleep
          ? 0.0
          : inverseMass[i];
      _speedPerPush[i] = speedPerPush;
      final isTurning = turns && radius[i] > 0;
      _surfaceSpeed[i] = isTurning ? itsSpin * radius[i] : 0;
      // A solid disc: a push at its edge turns it by twice as much as it
      // moves it.
      _turnPerPush[i] = isTurning ? 2 * speedPerPush : 0;
    }
    final wall = particles.wall;
    _pull[wall] = _surfaceSpeed[wall] = 0;
    _beforeX[wall] = _beforeY[wall] = 0;
    _speedPerPush[wall] = _turnPerPush[wall] = 0;
    _hasLostParticles = lost != 0;
    return strongestPull;
  }

  /// Lists the pairs that touched at the end of the last step and still rest
  /// on each other.
  @pragma('vm:unsafe:no-bounds-checks')
  @_standsAlone
  void _listPairs(Flut5PhysicsEngine engine, {required bool hasFriction}) {
    final particles = engine._state, pairs = engine._nearbyPairs;
    final x = particles.x, y = particles.y, radius = particles.radius;
    final pressing = pairs.pressing, pairA = pairs.a, pairB = pairs.b;
    final pressures = pairs.pressure, grips = pairs.grip;
    final pushPerSpeed = pairs.pushPerSpeed, rubPerSlip = pairs.rubPerSlip;
    final beforeX = _beforeX, beforeY = _beforeY, pull = _pull;
    final bounces = engine.particleRestitution > 0;
    final perStep = 1 / engine.stepScale, gripShare = hasFriction ? 1.0 : 0.0;
    final numbers = _numbers;
    var held = 0, at = 0;
    for (var i = 0; i < pairs.pressingCount; i++) {
      final pair = pressing[i];
      final a = pairA[pair], b = pairB[pair];
      final dx = x[b] - x[a], dy = y[b] - y[a];
      final distance = math.sqrt(dx * dx + dy * dy);
      if (distance == 0) continue;
      final perDistance = 1 / distance;
      final normalX = dx * perDistance, normalY = dy * perDistance;
      if (bounces) {
        final closingSpeed =
            (beforeX[a] - beforeX[b]) * normalX +
            (beforeY[a] - beforeY[b]) * normalY;
        if (_isBouncing(closingSpeed, pull[a] + pull[b])) {
          pressures[pair] = grips[pair] = 0;
          continue;
        }
      }
      _contact[held] = pair;
      _particle[held] = a;
      _partner[held] = b;
      numbers[at + _normalX] = normalX;
      numbers[at + _normalY] = normalY;
      numbers[at + _mayClose] =
          math.max(0.0, distance - radius[a] - radius[b]) * perStep;
      numbers[at + _wallAcross] = 0;
      numbers[at + _pressure] = pressures[pair];
      numbers[at + _grip] = grips[pair] * gripShare;
      numbers[at + _pushPerSpeed] = pushPerSpeed[pair];
      numbers[at + _rubPerSlip] = rubPerSlip[pair];
      held++;
      at += _numbersPerContact;
    }
    _heldCount = held;
    if (!particles.hasSleepers) return;
    for (var i = 0; i < held; i++) {
      _measureEase(i, _particle[i], _partner[i]);
    }
  }

  /// Works out how hard the contact at [held], of [a] and [b], must be pushed
  /// and rubbed to change its speeds by one.
  void _measureEase(int held, int a, int b) {
    final perPush = _speedPerPush[a] + _speedPerPush[b];
    final at = held * _numbersPerContact;
    // Nothing can push two apart that both can't move.
    _numbers[at + _pushPerSpeed] = perPush == 0 ? 0 : 1 / perPush;
    _numbers[at + _rubPerSlip] = perPush == 0
        ? 0
        : 1 / (perPush + _turnPerPush[a] + _turnPerPush[b]);
  }

  /// Lists the walls that particles touched at the end of the last step and
  /// still rest on.
  @_standsAlone
  void _listWalls(Flut5PhysicsEngine engine, {required bool hasFriction}) {
    final particles = engine._state, walls = _walls;
    final x = particles.x, y = particles.y, radius = particles.radius;
    final perStep = 1 / engine.stepScale;
    for (var i = 0; i < walls.count; i++) {
      final a = walls.particle[i];
      final normalX = -walls.outX[i], normalY = -walls.outY[i];
      final gap = -(normalX * x[a] + normalY * y[a]) - walls.touchesAt[i];
      // How fast the wall moves along the normal and across it.
      var along = 0.0, across = 0.0;
      var bounciness = engine.windowBoundsRestitution;
      final polygonIndex = walls.wall[i] - _NearbyWalls.windowEdges;
      if (polygonIndex >= 0) {
        final polygon = engine._polygons[polygonIndex];
        final spin = polygon.angularVelocity;
        final touchX = x[a] + normalX * radius[a];
        final touchY = y[a] + normalY * radius[a];
        final speedX = polygon.velocity.x - spin * (touchY - polygon.y);
        final speedY = polygon.velocity.y + spin * (touchX - polygon.x);
        along = speedX * normalX + speedY * normalY;
        across = speedY * normalX - speedX * normalY;
        bounciness = engine.polygonRestitution;
      }
      final closingSpeed =
          _beforeX[a] * normalX + _beforeY[a] * normalY - along;
      // Whichever of the two is lost, the other one is not to follow it.
      final isLost = !(gap + closingSpeed + across + _surfaceSpeed[a]).isFinite;
      if (isLost || bounciness > 0 && _isBouncing(closingSpeed, _pull[a])) {
        walls.pressure[i] = walls.grip[i] = 0;
        continue;
      }
      // A wall that moves toward the particle leaves it less room.
      final mayClose = (gap > 0 ? gap * perStep : 0.0) + along;
      final held = _heldCount++;
      _contact[held] = i;
      _particle[held] = a;
      _partner[held] = particles.wall;
      final at = held * _numbersPerContact;
      _numbers[at + _normalX] = normalX;
      _numbers[at + _normalY] = normalY;
      _numbers[at + _mayClose] = mayClose;
      _numbers[at + _wallAcross] = across;
      _numbers[at + _pressure] = walls.pressure[i];
      _numbers[at + _grip] = hasFriction ? walls.grip[i] : 0;
      _measureEase(held, a, particles.wall);
    }
  }

  /// Whether two that close in with [closingSpeed], or part if it is negative,
  /// do so faster than the forces of one step, [pull], can make them: then they
  /// don't rest on each other but bounce, and that is for the collision passes.
  @pragma('vm:prefer-inline')
  static bool _isBouncing(double closingSpeed, double pull) =>
      _sizeOf(closingSpeed) > pull;

  /// Pushes each contact as hard as in the last step. At rest, that is all it
  /// takes.
  @pragma('vm:unsafe:no-bounds-checks')
  @_standsAlone
  void _repeatLastPushes(_ParticleState particles) {
    final speedX = particles.speedX, speedY = particles.speedY;
    final surfaceSpeed = _surfaceSpeed;
    final speedPerPush = _speedPerPush, turnPerPush = _turnPerPush;
    final particle = _particle, partner = _partner, numbers = _numbers;
    final count = _heldCount;
    for (var i = 0; i < count; i++) {
      final a = particle[i], b = partner[i];
      final at = i * _numbersPerContact;
      final normalX = numbers[at + _normalX], normalY = numbers[at + _normalY];
      final pressure = numbers[at + _pressure], grip = numbers[at + _grip];
      final pushX = normalX * pressure - normalY * grip;
      final pushY = normalY * pressure + normalX * grip;
      speedX[a] -= pushX * speedPerPush[a];
      speedY[a] -= pushY * speedPerPush[a];
      surfaceSpeed[a] -= grip * turnPerPush[a];
      speedX[b] += pushX * speedPerPush[b];
      speedY[b] += pushY * speedPerPush[b];
      surfaceSpeed[b] -= grip * turnPerPush[b];
    }
  }

  /// Remembers the pushes for the next step, and which particles they hold.
  @pragma('vm:unsafe:no-bounds-checks')
  @_standsAlone
  void _notePushes(_NearbyPairs pairs) {
    for (var i = 0; i < _heldCount; i++) {
      final contact = _contact[i];
      final at = i * _numbersPerContact;
      final pressure = _numbers[at + _pressure], grip = _numbers[at + _grip];
      if (i < _heldPairs) {
        pairs.pressure[contact] = pressure;
        pairs.grip[contact] = grip;
      } else {
        _walls.pressure[contact] = pressure;
        _walls.grip[contact] = grip;
      }
      if (pressure > 0) isHeld[_particle[i]] = isHeld[_partner[i]] = 1;
    }
  }

  /// Hands the particles the spin that the contacts gave them.
  @_standsAlone
  void _turnParticles(_ParticleState particles) {
    final spin = particles.spin, radius = particles.radius;
    for (var i = 0; i < particles.count; i++) {
      if (isHeld[i] == 0 || _turnPerPush[i] == 0) continue;
      spin[i] = _surfaceSpeed[i] / radius[i];
    }
  }

  /// Goes over all contacts once and corrects the push of each, so that its
  /// two sides neither close in nor slide, as far as friction can hold them.
  /// Returns how much that changed the closing speed of a contact at most.
  @pragma('vm:unsafe:no-bounds-checks')
  @_standsAlone
  double _sweep(_ParticleState particles, double friction) {
    final particle = _particle, partner = _partner;
    final numbers = _numbers;
    final speedX = particles.speedX, speedY = particles.speedY;
    final surfaceSpeed = _surfaceSpeed;
    final speedPerPush = _speedPerPush, turnPerPush = _turnPerPush;
    final count = _heldCount;
    final hasFriction = friction > 0;
    var furthestOff = 0.0;
    for (var i = 0; i < count; i++) {
      final a = particle[i], b = partner[i];
      final at = i * _numbersPerContact;
      final nx = numbers[at + _normalX], ny = numbers[at + _normalY];
      final speedAX = speedX[a], speedAY = speedY[a];
      final speedBX = speedX[b], speedBY = speedY[b];
      final closingX = speedAX - speedBX, closingY = speedAY - speedBY;

      final tooFast = closingX * nx + closingY * ny - numbers[at + _mayClose];
      final lastPressure = numbers[at + _pressure];
      final newPressure = math.max(
        0.0,
        lastPressure + tooFast * numbers[at + _pushPerSpeed],
      );
      numbers[at + _pressure] = newPressure;
      final push = newPressure - lastPressure;
      final perPushA = speedPerPush[a], perPushB = speedPerPush[b];
      final change = push * (perPushA + perPushB);
      furthestOff = math.max(furthestOff, _sizeOf(change));

      var pushX = nx * push, pushY = ny * push;
      if (hasFriction) {
        // How fast the partner's surface slides past the particle's.
        final surfaceA = surfaceSpeed[a], surfaceB = surfaceSpeed[b];
        final slip =
            numbers[at + _wallAcross] +
            closingX * ny -
            closingY * nx -
            surfaceA -
            surfaceB;
        final maxGrip = friction * newPressure;
        final lastGrip = numbers[at + _grip];
        final newGrip = math.max(
          -maxGrip,
          math.min(maxGrip, lastGrip - slip * numbers[at + _rubPerSlip]),
        );
        numbers[at + _grip] = newGrip;
        final rub = newGrip - lastGrip;
        pushX -= ny * rub;
        pushY += nx * rub;
        surfaceSpeed[a] = surfaceA - rub * turnPerPush[a];
        surfaceSpeed[b] = surfaceB - rub * turnPerPush[b];
      }
      speedX[a] = speedAX - pushX * perPushA;
      speedY[a] = speedAY - pushY * perPushA;
      speedX[b] = speedBX + pushX * perPushB;
      speedY[b] = speedBY + pushY * perPushB;
    }
    return furthestOff;
  }

  /// Notes what [engine]'s particles touch at the end of a step: the pairs of
  /// its last collision pass, and the walls beside them. Contacts that were
  /// there before keep their push.
  @_standsAlone
  void remember(Flut5PhysicsEngine engine) {
    final particles = engine._state;
    engine._nearbyPairs.keepPushesOfTouching(particles);
    final before = _walls, now = _spareWalls;
    now.start(particles.count);
    before._likely = 0;
    final walls = engine._findWallsTouchingParticles();
    for (var i = 0; i < walls.count; i++) {
      final particle = walls.particle[i];
      if (particles.inverseMass[particle] == 0) continue;
      if (particles.softBody[particle] != _ParticleState.isLoose) continue;
      final outX = walls.normalX[i], outY = walls.normalY[i];
      final surface = walls.limit[i];
      final gap =
          outX * particles.x[particle] + outY * particles.y[particle] - surface;
      if (gap > 2 * touchMargin * particles.radius[particle]) continue;
      now
        ..add(particle, walls.wall[i], before)
        ..placeWall(outX, outY, surface);
    }
    _walls = now;
    _spareWalls = before;
    if (engine.onCollision != null) _reportResting(engine);
  }

  /// Tells [Flut5PhysicsEngine.onCollision] about what lies on each other.
  /// Held in place, it no longer overlaps, so the collision passes miss it.
  void _reportResting(Flut5PhysicsEngine engine) {
    final particles = engine._state, pairs = engine._nearbyPairs;
    final x = particles.x, y = particles.y, radius = particles.radius;
    for (var i = 0; i < pairs.pressingCount; i++) {
      final pair = pairs.pressing[i];
      if (pairs.pressure[pair] == 0) continue;
      final a = pairs.a[pair], b = pairs.b[pair];
      final dx = x[b] - x[a], dy = y[b] - y[a];
      final distance = math.sqrt(dx * dx + dy * dy);
      if (distance == 0) continue;
      engine._notifyCollision(
        engine._particles[a],
        engine._particles[b],
        dx / distance,
        dy / distance,
        0,
        math.max(0, radius[a] + radius[b] - distance),
      );
    }
    final walls = _walls;
    for (var i = 0; i < walls.count; i++) {
      final polygon = walls.wall[i] - _NearbyWalls.windowEdges;
      if (polygon < 0 || walls.pressure[i] == 0) continue;
      engine._notifyCollision(
        engine._polygons[polygon],
        engine._particles[walls.particle[i]],
        walls.outX[i],
        walls.outY[i],
        0,
        0,
      );
    }
  }

  /// Keeps the walls usable when bodies leave the engine's lists: these tell
  /// where each body will be, or `-1` for one that goes.
  void renumber(Int32List newPolygons, Int32List newParticles) =>
      _walls.renumber(newPolygons, newParticles);

  /// Forgets all walls.
  void clear() => _walls.count = 0;

  void _makeRoomForParticles(int count) {
    if (_pull.length >= count) return;
    final capacity = count * 2;
    _pull = _NumberLists.doubles(capacity);
    _surfaceSpeed = _NumberLists.doubles(capacity);
    _beforeX = _NumberLists.doubles(capacity);
    _beforeY = _NumberLists.doubles(capacity);
    _speedPerPush = _NumberLists.doubles(capacity);
    _turnPerPush = _NumberLists.doubles(capacity);
    isHeld = Uint8List(capacity);
  }

  void _makeRoomForContacts(int contactCount) {
    if (_contact.length >= contactCount) return;
    final capacity = contactCount * 2;
    _contact = _NumberLists.integers(capacity);
    _particle = _NumberLists.integers(capacity);
    _partner = _NumberLists.integers(capacity);
    _numbers = _NumberLists.doubles(capacity * _numbersPerContact);
  }
}

/// The walls that particles touch — window edges and static polygons — and
/// how hard each pushed them back.
final class _WallContacts() {
  int count = 0;

  /// The particle of each contact, and its wall, with the number from
  /// [_NearbyWalls.wall].
  Int32List particle = Int32List(0), wall = Int32List(0);

  /// How hard the wall pushes the particle away, and how hard friction pushes
  /// it along the wall.
  Float64List pressure = Float64List(0), grip = Float64List(0);

  /// Which way is out of the wall, and what the particle's center measures
  /// along that direction, from the world's origin, when it touches.
  Float64List outX = Float64List(0), outY = Float64List(0);
  Float64List touchesAt = Float64List(0);

  /// The contacts of a particle are a chain: its first is in [_first], and the
  /// one after contact i at `_next[i]`; `-1` ends it.
  Int32List _first = Int32List(0), _next = Int32List(0);
  int _particleCount = 0;

  void start(int particleCount) {
    count = _likely = 0;
    _particleCount = particleCount;
    if (_first.length < particleCount) _first = Int32List(particleCount * 2);
    _first.fillRange(0, particleCount, -1);
  }

  /// Adds a contact, with the push it had in [before].
  void add(int particle, int wall, _WallContacts before) {
    final contact = count++;
    if (contact == this.particle.length) _grow(contact);
    this.particle[contact] = particle;
    this.wall[contact] = wall;
    final last = before._find(particle, wall);
    pressure[contact] = last < 0 ? 0 : before.pressure[last];
    grip[contact] = last < 0 ? 0 : before.grip[last];
    _next[contact] = _first[particle];
    _first[particle] = contact;
  }

  /// Notes where the wall of the contact added last is.
  void placeWall(double outX, double outY, double touchesAt) {
    this.outX[count - 1] = outX;
    this.outY[count - 1] = outY;
    this.touchesAt[count - 1] = touchesAt;
  }

  /// Where the search for the next contact begins.
  int _likely = 0;

  /// The place of a contact, or `-1`. They mostly come in the same order in
  /// every step, so it is likely the one after the last one found.
  int _find(int particle, int wall) {
    var contact = _likely;
    if (contact < count &&
        this.particle[contact] == particle &&
        this.wall[contact] == wall) {
      _likely++;
      return contact;
    }
    if (count == 0 || particle >= _particleCount) return -1;
    contact = _first[particle];
    while (contact >= 0 && this.wall[contact] != wall) {
      contact = _next[contact];
    }
    if (contact >= 0) _likely = contact + 1;
    return contact;
  }

  void renumber(Int32List newPolygons, Int32List newParticles) {
    _first.fillRange(0, _particleCount, -1);
    var kept = 0;
    for (var i = 0; i < count; i++) {
      final newParticle = newParticles[particle[i]];
      var newWall = wall[i];
      final polygon = newWall - _NearbyWalls.windowEdges;
      if (polygon >= 0) {
        if (newPolygons[polygon] < 0) continue;
        newWall = newPolygons[polygon] + _NearbyWalls.windowEdges;
      }
      if (newParticle < 0) continue;
      particle[kept] = newParticle;
      wall[kept] = newWall;
      pressure[kept] = pressure[i];
      grip[kept] = grip[i];
      outX[kept] = outX[i];
      outY[kept] = outY[i];
      touchesAt[kept] = touchesAt[i];
      _next[kept] = _first[newParticle];
      _first[newParticle] = kept++;
    }
    count = kept;
  }

  void _grow(int count) {
    final capacity = math.max(32, count * 2);
    particle = _NumberLists.integers(capacity)..setAll(0, particle);
    wall = _NumberLists.integers(capacity)..setAll(0, wall);
    pressure = _NumberLists.doubles(capacity)..setAll(0, pressure);
    grip = _NumberLists.doubles(capacity)..setAll(0, grip);
    outX = _NumberLists.doubles(capacity)..setAll(0, outX);
    outY = _NumberLists.doubles(capacity)..setAll(0, outY);
    touchesAt = _NumberLists.doubles(capacity)..setAll(0, touchesAt);
    _next = _NumberLists.integers(capacity)..setAll(0, _next);
  }
}
