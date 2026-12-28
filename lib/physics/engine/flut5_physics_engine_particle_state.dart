part of 'flut5_physics_engine.dart';

/// Every particle's numbers in flat lists, while [Flut5PhysicsEngine.update]
/// runs.
///
/// A step reads each particle many times: for its springs, its soft body, its
/// neighbors, the walls. From the particle itself that is slow, as its
/// position and velocity are objects of their own, all over the memory. So
/// [take] copies them here once, everything works on these lists, and
/// [giveBack] hands the result back at the end. Index i holds the engine's
/// particle i.
final class _ParticleState(
  /// The engine's own list, which this one's numbers are for.
  final List<Flut5PhysicsParticle> _particles,
) {
  int count = 0;

  /// Whether any particle is, moves or is pushed out of the screen plane.
  /// Without it, [z], [speedZ] and [pullZ] are all zero and never read.
  bool hasDepth = false;

  /// Where each particle is.
  Float64List x = Float64List(0), y = Float64List(0), z = Float64List(0);

  /// How fast it moves, in pixels per frame.
  Float64List speedX = Float64List(0), speedY = Float64List(0);
  Float64List speedZ = Float64List(0);

  /// The acceleration that forces give it in this step, without gravity.
  Float64List pullX = Float64List(0), pullY = Float64List(0);
  Float64List pullZ = Float64List(0);

  /// How far it has turned, and how fast it turns.
  Float64List angle = Float64List(0), spin = Float64List(0);

  Float64List radius = Float64List(0), damping = Float64List(0);

  /// The radius that friction turns it by: none for a soft body's particle,
  /// which the body holds.
  Float64List turningRadius = Float64List(0);

  /// How much a push of one at its edge changes how fast it turns, if friction
  /// can turn it. A solid disc turns by twice as much as it moves.
  Float64List spinPerRub = Float64List(0);

  /// Its mass, and how easily it moves: `1 / mass`, or `0` for a static one.
  Float64List mass = Float64List(0), inverseMass = Float64List(0);

  /// The average radius, without the ones that have none.
  double averageRadius = 0;

  /// Whether the size or mass of any particle has changed since the last
  /// update.
  bool haveChanged = false;

  /// How many particles are not part of a soft body.
  int looseCount = 0;

  /// Which soft body it is part of, as a number of its own for each, or
  /// [isLoose].
  Int32List softBody = Int32List(0);

  /// Whether it can move: [isMoving], [isPinned] or [isAsleep]. Two that
  /// can't move can't collide.
  Uint8List rest = Uint8List(0);

  static const int isLoose = -1;
  static const int isMoving = 0, isPinned = 1, isAsleep = 2;

  /// Whether any particle was asleep when the update began.
  bool hasSleepers = false;

  // Particles that springs pull at but that the engine doesn't move: they were
  // made without it. Their numbers come after those of the engine's own.
  final List<Flut5PhysicsParticle> _guests = [];

  /// Notes that the engine's particles are other ones from now on.
  void changeMembers() {
    _guests.clear();
    for (var i = 0; i < _particles.length; i++) {
      notePlaceOfParticle(_particles[i], i);
    }
  }

  /// Keeps the lists comparable when particles leave the engine's: [newPlaces]
  /// tells where each one will be, or `-1` for one that goes.
  void renumber(Int32List newPlaces) {
    var left = 0;
    for (var i = 0; i < count; i++) {
      if (newPlaces[i] < 0) continue;
      radius[left] = radius[i];
      inverseMass[left] = inverseMass[i];
      left++;
    }
    count = left;
  }

  void clear() {
    count = 0;
    _guests.clear();
  }

  /// Where the numbers of [particle] are in the lists.
  int placeOf(Flut5PhysicsParticle particle) {
    final place = placeOfParticle(particle);
    if (place >= 0 &&
        place < _particles.length &&
        identical(_particles[place], particle)) {
      return place;
    }
    var guest = _guests.indexWhere((guest) => identical(guest, particle));
    if (guest < 0) {
      guest = _guests.length;
      _guests.add(particle);
    }
    return _particles.length + guest;
  }

  /// Copies the numbers of every particle into the lists.
  void take(Flut5Vector gravity) {
    final lastCount = count;
    count = _particles.length;
    final needed = count + _guests.length + 1;
    if (x.length < needed) _grow(needed * 2);
    hasDepth = gravity.z != 0;
    hasSleepers = false;
    haveChanged = false;
    looseCount = 0;
    _takeMotion();
    _takeTraits(lastCount);
    for (var guest = 0; guest < _guests.length; guest++) {
      _takeGuest(count + guest, _guests[guest]);
    }
    _placeWall();
  }

  /// Copies where each particle is, how fast it moves and what pulls at it.
  @pragma('vm:unsafe:no-bounds-checks')
  @_standsAlone
  void _takeMotion() {
    final particles = _particles, count = this.count;
    // Locals for the lists: checking anew for each number which list it goes to
    // would take about as long as copying it.
    final x = this.x, y = this.y, z = this.z;
    final speedX = this.speedX, speedY = this.speedY, speedZ = this.speedZ;
    final pullX = this.pullX, pullY = this.pullY, pullZ = this.pullZ;
    var hasDepth = this.hasDepth;
    for (var i = 0; i < count; i++) {
      final particle = particles[i];
      final position = particle.position, velocity = particle.velocity;
      final acceleration = particle.acceleration;
      x[i] = position.x;
      y[i] = position.y;
      speedX[i] = velocity.x;
      speedY[i] = velocity.y;
      final forceX = acceleration.x, forceY = acceleration.y;
      pullX[i] = forceX;
      pullY[i] = forceY;
      final depth = position.z, speedInDepth = velocity.z;
      final forceInDepth = acceleration.z;
      if (depth != 0 || speedInDepth != 0 || forceInDepth != 0) hasDepth = true;
      z[i] = depth;
      speedZ[i] = speedInDepth;
      pullZ[i] = forceInDepth;
      // The step uses the forces up.
      if (forceX != 0 || forceY != 0 || forceInDepth != 0) {
        acceleration.setZero();
      }
    }
    this.hasDepth = hasDepth;
  }

  /// Copies what each particle is like. There were [lastCount] the last time.
  ///
  /// Apart from [_takeMotion], as the processor's cache can't hold the same
  /// place of that many long lists at once.
  @pragma('vm:unsafe:no-bounds-checks')
  @_standsAlone
  void _takeTraits(int lastCount) {
    final particles = _particles, count = this.count;
    final angle = this.angle, spin = this.spin, radius = this.radius;
    final turningRadius = this.turningRadius, spinPerRub = this.spinPerRub;
    final damping = this.damping, mass = this.mass;
    final inverseMass = this.inverseMass, softBody = this.softBody;
    final rest = this.rest;
    var bodyNumber = isLoose;
    var radiusSum = 0.0, sizedCount = 0;
    Flut5PhysicsSoftBody? lastBody;
    for (var i = 0; i < count; i++) {
      final particle = particles[i];
      angle[i] = particle.angle;
      spin[i] = particle.angularVelocity;
      final itsRadius = particle.radius;
      final itsInverseMass = particle.inverseMass;
      if (i < lastCount &&
          (radius[i] != itsRadius || inverseMass[i] != itsInverseMass)) {
        haveChanged = true;
      }
      radius[i] = itsRadius;
      if (itsRadius > 0 && itsRadius.isFinite) {
        radiusSum += itsRadius;
        sizedCount++;
      }
      damping[i] = particle.damping;
      mass[i] = particle.mass;
      inverseMass[i] = itsInverseMass;
      if (particle.isSleeping) {
        hasSleepers = true;
        rest[i] = isAsleep;
      } else {
        rest[i] = itsInverseMass == 0 ? _restOfAwake(i) : isMoving;
      }

      // The particles of a soft body follow each other.
      final body = particle.softBody;
      if (body == null) {
        looseCount++;
        softBody[i] = isLoose;
        turningRadius[i] = itsRadius;
        spinPerRub[i] = itsRadius > 0 ? 2 * itsInverseMass / itsRadius : 0;
        continue;
      }
      if (!identical(body, lastBody)) {
        lastBody = body;
        bodyNumber++;
      }
      softBody[i] = bodyNumber;
      turningRadius[i] = spinPerRub[i] = 0;
    }
    averageRadius = sizedCount == 0 ? 0 : radiusSum / sizedCount;
  }

  /// The place of something that nothing moves, after all others. It stands
  /// for whatever wall a particle touches, where two particles are expected.
  int get wall => count + _guests.length;

  void _placeWall() {
    speedX[wall] = speedY[wall] = speedZ[wall] = spin[wall] = 0;
    pullX[wall] = pullY[wall] = pullZ[wall] = 0;
    inverseMass[wall] = radius[wall] = turningRadius[wall] = 0;
    rest[wall] = isPinned;
  }

  void _takeGuest(int i, Flut5PhysicsParticle guest) {
    x[i] = guest.position.x;
    y[i] = guest.position.y;
    z[i] = guest.position.z;
    pullX[i] = guest.acceleration.x;
    pullY[i] = guest.acceleration.y;
    pullZ[i] = guest.acceleration.z;
    if (z[i] != 0) hasDepth = true;
    inverseMass[i] = guest.inverseMass;
    rest[i] = isMoving;
  }

  int _restOfAwake(int i) {
    final isStill =
        speedX[i] == 0 && speedY[i] == 0 && speedZ[i] == 0 && spin[i] == 0;
    return inverseMass[i] == 0 && isStill ? isPinned : isMoving;
  }

  /// Hands everything that a step changes back to the particles.
  @pragma('vm:unsafe:no-bounds-checks')
  @_standsAlone
  void giveBack() {
    final particles = _particles, count = this.count;
    final x = this.x, y = this.y, angle = this.angle, spin = this.spin;
    final speedX = this.speedX, speedY = this.speedY;
    for (var i = 0; i < count; i++) {
      final particle = particles[i];
      particle.position
        ..x = x[i]
        ..y = y[i];
      particle.velocity
        ..x = speedX[i]
        ..y = speedY[i];
      particle.angle = angle[i];
      particle.angularVelocity = spin[i];
      if (!hasDepth) continue;
      particle.position.z = z[i];
      particle.velocity.z = speedZ[i];
    }
    for (var guest = 0; guest < _guests.length; guest++) {
      final i = count + guest;
      _guests[guest].acceleration.setValues(pullX[i], pullY[i], pullZ[i]);
    }
  }

  /// Hands particle [i] back in the middle of a step, for code that works on
  /// the body itself. [takeOne] fetches what that changed.
  void giveBackOne(int i) {
    final particle = _particles[i];
    particle.position
      ..x = x[i]
      ..y = y[i];
    particle.velocity
      ..x = speedX[i]
      ..y = speedY[i];
    particle.angle = angle[i];
    particle.angularVelocity = spin[i];
  }

  void takeOne(int i) {
    final particle = _particles[i];
    final position = particle.position, velocity = particle.velocity;
    x[i] = position.x;
    y[i] = position.y;
    speedX[i] = velocity.x;
    speedY[i] = velocity.y;
    angle[i] = particle.angle;
    spin[i] = particle.angularVelocity;
  }

  /// Whether particle [i] has no real place, speed or spin any more: not a
  /// number, for example because a sketch has divided by zero, or too large to
  /// reckon with. It must not touch others, or they would get lost too.
  bool isLost(int i) {
    final sizes =
        x[i] * x[i] +
        y[i] * y[i] +
        speedX[i] * speedX[i] +
        speedY[i] * speedY[i] +
        spin[i] * spin[i];
    return !sizes.isFinite;
  }

  /// Wakes particle [i] if it is asleep.
  void wake(int i) {
    if (rest[i] != isAsleep) return;
    _particles[i].wake();
    rest[i] = _restOfAwake(i);
  }

  /// Adds the forces of a step of [time] frames and [gravity] to each
  /// particle's speed. Leaves in [pullX], [pullY] and [pullZ] how much that
  /// changed it.
  @pragma('vm:unsafe:no-bounds-checks')
  @_standsAlone
  void speedUp(Flut5Vector gravity, double time) {
    final gravityX = gravity.x * time, gravityY = gravity.y * time;
    final gravityZ = gravity.z * time;
    for (var i = 0; i < count; i++) {
      if (rest[i] == isAsleep || inverseMass[i] == 0) {
        pullX[i] = pullY[i] = pullZ[i] = 0;
        continue;
      }
      final forceX = pullX[i] * time, forceY = pullY[i] * time;
      speedX[i] = speedX[i] + forceX + gravityX;
      speedY[i] = speedY[i] + forceY + gravityY;
      pullX[i] = forceX + gravityX;
      pullY[i] = forceY + gravityY;
      if (!hasDepth) continue;
      final forceZ = pullZ[i] * time;
      speedZ[i] = speedZ[i] + forceZ + gravityZ;
      pullZ[i] = forceZ + gravityZ;
    }
  }

  /// Moves and turns each particle for a step of [time] frames, after
  /// [speedUp]. Uses the forces up.
  @pragma('vm:unsafe:no-bounds-checks')
  @_standsAlone
  void move(Flut5PhysicsEngine world, double time) {
    final mode = world.rotationMode;
    var lastDamping = 1.0, kept = 1.0;
    final spinKept = mode == .cosmetic
        ? _keptIn(time, world.cosmeticSpinDecay)
        : 1.0;
    pullX.fillRange(0, count, 0);
    pullY.fillRange(0, count, 0);
    if (hasDepth) pullZ.fillRange(0, count, 0);
    for (var i = 0; i < count; i++) {
      if (rest[i] != isMoving) continue;
      if (inverseMass[i] == 0) {
        // Pinned: it only moves as it was told to.
        x[i] += speedX[i] * time;
        y[i] += speedY[i] * time;
        if (hasDepth) z[i] += speedZ[i] * time;
        angle[i] += spin[i] * time;
        continue;
      }
      if (damping[i] != lastDamping) {
        lastDamping = damping[i];
        kept = _keptIn(time, lastDamping);
      }
      final newSpeedX = speedX[i] * kept, newSpeedY = speedY[i] * kept;
      speedX[i] = newSpeedX;
      speedY[i] = newSpeedY;
      x[i] += newSpeedX * time;
      y[i] += newSpeedY * time;
      if (hasDepth) {
        final newSpeedZ = speedZ[i] * kept;
        speedZ[i] = newSpeedZ;
        z[i] += newSpeedZ * time;
      }
      switch (mode) {
        case .none:
          continue;
        case .cosmetic:
          // Keep part of the spin and take the rest from the spin of rolling
          // along a floor (one radius of travel per radian, scaled), so spin
          // follows speed with a lag and coasts to a stop when the particle
          // does.
          final rollingSpin = radius[i] > 0
              ? newSpeedX / radius[i] * world.cosmeticSpinScale
              : 0.0;
          spin[i] = spin[i] * spinKept + rollingSpin * (1 - spinKept);
        case .physical:
          spin[i] *= kept;
      }
      angle[i] += spin[i] * time;
    }
  }

  /// What [time] frames leave of something of which one frame leaves [kept].
  static double _keptIn(double time, double kept) =>
      time == 1 || kept == 1 ? kept : math.pow(kept, time).toDouble();

  void _grow(int capacity) {
    x = _NumberLists.doubles(capacity);
    y = _NumberLists.doubles(capacity);
    z = _NumberLists.doubles(capacity);
    speedX = _NumberLists.doubles(capacity);
    speedY = _NumberLists.doubles(capacity);
    speedZ = _NumberLists.doubles(capacity);
    pullX = _NumberLists.doubles(capacity);
    pullY = _NumberLists.doubles(capacity);
    pullZ = _NumberLists.doubles(capacity);
    angle = _NumberLists.doubles(capacity);
    spin = _NumberLists.doubles(capacity);
    radius = _NumberLists.doubles(capacity);
    turningRadius = _NumberLists.doubles(capacity);
    spinPerRub = _NumberLists.doubles(capacity);
    damping = _NumberLists.doubles(capacity);
    mass = _NumberLists.doubles(capacity);
    inverseMass = _NumberLists.doubles(capacity);
    softBody = _NumberLists.integers(capacity);
    rest = Uint8List(capacity);
  }
}
