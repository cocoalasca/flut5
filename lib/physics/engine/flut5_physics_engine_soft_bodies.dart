part of 'flut5_physics_engine.dart';

/// The soft-body side of [Flut5PhysicsEngine]: creating soft bodies and
/// pulling them back into shape. Their particles are stepped and collided
/// by the other parts like any particle.
///
/// Soft-body springs move their particles straight to where they should be
/// instead of pushing with a force: forces stiff enough to hold a body up
/// under gravity overshoot at one step per frame and blow it apart. Each
/// move is added to the particles' velocity too, so the body carries on
/// the way the springs pulled it — and since a pull never goes past the
/// rest length, the wobble dies down on its own. Areas and the rest shape
/// pull the same way.
mixin _PhysicsSoftBodies {
  // Provided by Flut5PhysicsEngine and its other parts.
  List<Flut5PhysicsSoftBody> get _softBodies;
  Set<Flut5PhysicsBody> get _registered;
  Set<Flut5PhysicsSoftBody> get _tornSoftBodies;
  void _register(Flut5PhysicsBody body);
  void _addParticle(Flut5PhysicsParticle particle);
  _ParticleState get _state;

  /// Creates a [width] × [height] [Flut5PhysicsSoftRect] centered on ([x],
  /// [y]) — a grid of particles held together by springs — registers it
  /// and its particles, and returns it.
  ///
  /// - [resolution]: particles along the longer side (default `8`, at
  ///   least `2`); the shorter side gets as many as keep the grid square.
  /// - [particleRadius]: each particle's `radius`. Defaults to half the gap
  ///   between neighbors, so they just touch.
  /// - [stiffness]: how firmly the body holds its shape, from `0` (loose
  ///   particles) to `1` (barely gives). Defaults to `0.3`.
  ///
  /// ```dart
  /// final jelly = physicsEngine.createSoftRect(
  ///   200, 100, 160, 100,
  ///   resolution: 10, particleRadius: 6, stiffness: 0.2,
  /// );
  /// ```
  Flut5PhysicsSoftRect createSoftRect(
    double x,
    double y,
    double width,
    double height, {
    int resolution = 8,
    double? particleRadius,
    double stiffness = 0.3,
  }) {
    final softRect = Flut5PhysicsSoftRect(
      x,
      y,
      width,
      height,
      resolution: resolution,
      particleRadius: particleRadius,
      stiffness: stiffness,
    );
    _addSoftBody(softRect);
    return softRect;
  }

  /// Creates a hollow soft body shaped like the closed outline through
  /// [corners], relative to ([x], [y]) — a blob, a star, a letter: any
  /// outline that doesn't cross itself — registers it and its particles,
  /// and returns it. See [Flut5PhysicsSoftBody.polygon].
  ///
  /// - [resolution]: particles around the outline. Every corner gets one;
  ///   the rest are spread along the edges. Defaults to one per corner.
  /// - [particleRadius]: each particle's `radius`. Defaults to half the
  ///   shortest gap around the outline, so neighbors just touch.
  /// - [stiffness]: how firmly it holds its shape, from `0` to `1`.
  ///   Defaults to `0.3`.
  ///
  /// ```dart
  /// final star = physicsEngine.createSoftPolygon(200, 100, [
  ///   for (var i = 0; i < 10; i++)
  ///     Flut5Vector.fromAngle(i * PI / 5, i.isEven ? 60 : 25),
  /// ], resolution: 40);
  /// ```
  Flut5PhysicsSoftBody createSoftPolygon(
    double x,
    double y,
    List<Flut5Vector> corners, {
    int? resolution,
    double? particleRadius,
    double stiffness = 0.3,
  }) => _addSoftBody(
    Flut5PhysicsSoftBody.polygon(
      x,
      y,
      corners,
      resolution: resolution,
      particleRadius: particleRadius,
      stiffness: stiffness,
    ),
  );

  /// Creates a round hollow soft body — a blob — of [radius] centered on
  /// ([x], [y]), with [resolution] particles around it (default `24`),
  /// registers it and its particles, and returns it. See
  /// [createSoftPolygon] for the rest.
  Flut5PhysicsSoftBody createSoftCircle(
    double x,
    double y,
    double radius, {
    int resolution = 24,
    double? particleRadius,
    double stiffness = 0.3,
  }) => _addSoftBody(
    Flut5PhysicsSoftBody.circle(
      x,
      y,
      radius,
      resolution: resolution,
      particleRadius: particleRadius,
      stiffness: stiffness,
    ),
  );

  /// Creates a soft body with your own structure, registers it and its
  /// particles, and returns it: a particle at each of [points] (relative to
  /// ([x], [y])), with [springs], [areas] and [outline] as indices into
  /// [points], and [keepShape] to pull it back to the shape [points] make.
  /// See [Flut5PhysicsSoftBody.new].
  Flut5PhysicsSoftBody createSoftBody(
    double x,
    double y,
    List<Flut5Vector> points, {
    List<(int, int)> springs = const [],
    List<List<int>> areas = const [],
    List<int> outline = const [],
    bool keepShape = true,
    double? particleRadius,
    double stiffness = 0.3,
  }) => _addSoftBody(
    Flut5PhysicsSoftBody(
      x,
      y,
      points,
      springs: springs,
      areas: areas,
      outline: outline,
      keepShape: keepShape,
      particleRadius: particleRadius,
      stiffness: stiffness,
    ),
  );

  /// Solver state aligned 1:1 with [_softBodies] — direct indexed lookup
  /// instead of an Expando weak-table probe per body per pass.
  final List<_SoftBodySolving> _softBodySolvings = [];

  /// Compacts [_softBodies] and [_softBodySolvings] together in one pass.
  void _compactSoftBodies() {
    var write = 0;
    for (var read = 0; read < _softBodies.length; read++) {
      final body = _softBodies[read];
      if (_registered.contains(body)) {
        if (write != read) {
          _softBodies[write] = body;
          _softBodySolvings[write] = _softBodySolvings[read];
        }
        write++;
      }
    }
    if (write < _softBodies.length) {
      _softBodies.length = write;
      _softBodySolvings.length = write;
    }
  }

  /// Registers [body] and its particles, and returns it.
  T _addSoftBody<T extends Flut5PhysicsSoftBody>(T body) {
    _register(body);
    _softBodies.add(body);
    for (final particle in body.particles) {
      _addParticle(particle);
    }
    _softBodySolvings.add(
      _SoftBodySolving(body, pullsPerPass: _pullsFor(body)),
    );
    return body;
  }

  /// A push spreads only a spring or two into a body per pull, so a body
  /// many springs across is pulled more often, to be about as firm as a
  /// coarse one at the same stiffness: once per four springs it takes to
  /// cross it.
  int _pullsFor(Flut5PhysicsSoftBody body) {
    var shortestSpring = double.infinity;
    for (final spring in body.springs) {
      if (spring.restLength > 0) {
        shortestSpring = math.min(shortestSpring, spring.restLength);
      }
    }
    if (!shortestSpring.isFinite) return 1;
    var left = double.infinity, right = double.negativeInfinity;
    var top = double.infinity, bottom = double.negativeInfinity;
    for (final particle in body.particles) {
      left = math.min(left, particle.x);
      right = math.max(right, particle.x);
      top = math.min(top, particle.y);
      bottom = math.max(bottom, particle.y);
    }
    final across = math.max(right - left, bottom - top);
    // A hair over, so a body exactly 8 springs across counts as 8, not 7.99…
    final springsAcross = (across / shortestSpring + 1e-6).floor();
    return math.max(1, springsAcross ~/ 4);
  }

  /// Looks up where the particles of every soft body are now, and what is left
  /// of the torn ones.
  void _findSoftBodyParts() {
    for (var i = 0; i < _softBodies.length; i++) {
      final isTorn = _tornSoftBodies.contains(_softBodies[i]);
      _softBodySolvings[i].findParts(isTorn ? _registered.contains : null);
    }
  }

  /// One collision pass's worth of pulling every soft body back into shape.
  void _reshapeSoftBodies() {
    for (var i = 0; i < _softBodySolvings.length; i++) {
      _softBodySolvings[i].reshape(_state);
    }
  }
}

/// Pulls one soft body back into shape.
///
/// Works on the engine's flat lists. The particles of a body follow each other
/// there, so a particle is known by its place among them.
final class _SoftBodySolving(
  final Flut5PhysicsSoftBody body, {

  /// How many times per collision pass its springs and areas are pulled.
  required final int pullsPerPass,
}) {
  this
    : _restX = Float64List.fromList([for (final p in body.particles) p.x]),
      _restY = Float64List.fromList([for (final p in body.particles) p.y]);

  // Where each particle was when the body was made: its rest shape.
  final Float64List _restX;
  final Float64List _restY;

  // The particles the body still has: how many, where the first one is in the
  // engine's lists, and where each was at rest, from their center of mass.
  // Then the masses that center is for.
  int _count = 0, _first = 0;
  Float64List _offsetX = Float64List(0), _offsetY = Float64List(0);
  Float64List _mass = Float64List(0);
  // Which of the body's particles each one is.
  Int32List _original = Int32List(0);

  // The two ends of each spring and its rest length.
  int _springCount = 0;
  Int32List _springA = Int32List(0), _springB = Int32List(0);
  Float64List _springLength = Float64List(0);

  // The particles around each area, one after another, where those of each
  // area begin, and its size at rest.
  int _areaCount = 0;
  Int32List _areaStart = Int32List(0), _areaParticle = Int32List(0);
  Float64List _areaSize = Float64List(0);

  // How fast each corner of the area being pulled changes its size, per pixel
  // it moves along x and y.
  Float64List _growthX = Float64List(0), _growthY = Float64List(0);

  // The body's center of mass and its angular momentum around it, before the
  // pulls of this pass.
  double _centerX = 0, _centerY = 0, _angularMomentum = 0;
  bool _hasPinned = false;

  /// Lists the particles, springs and areas that still hold. In a torn body,
  /// [isLeft] tells which particles it still has.
  void findParts(bool Function(Flut5PhysicsParticle particle)? isLeft) {
    final particles = body.particles;
    if (isLeft == null && _count > 0) {
      // Still whole, so only its place may have changed.
      _first = placeOfParticle(particles.first);
      return;
    }
    final newPlace = <Flut5PhysicsParticle, int>{};
    _original = Int32List(particles.length);
    for (var i = 0; i < particles.length; i++) {
      if (isLeft != null && !isLeft(particles[i])) continue;
      _original[newPlace.length] = i;
      newPlace[particles[i]] = newPlace.length;
    }
    _count = newPlace.length;
    _first = _count == 0 ? 0 : placeOfParticle(particles[_original[0]]);
    _offsetX = Float64List(_count);
    _offsetY = Float64List(_count);
    _mass = Float64List(_count);

    final springs = _apart([
      for (final spring in body.springs)
        if (newPlace.containsKey(spring.a) && newPlace.containsKey(spring.b))
          spring,
    ], (spring) => [spring.a, spring.b]);
    _springCount = springs.length;
    _springA = Int32List.fromList([for (final s in springs) newPlace[s.a]!]);
    _springB = Int32List.fromList([for (final s in springs) newPlace[s.b]!]);
    _springLength = Float64List.fromList([
      for (final spring in springs) spring.restLength,
    ]);

    final areas = _apart([
      for (final area in body.areas)
        if (area.particles.every(newPlace.containsKey)) area,
    ], (area) => area.particles);
    _areaCount = areas.length;
    _areaSize = Float64List.fromList([for (final area in areas) area.restArea]);
    _areaParticle = Int32List.fromList([
      for (final area in areas)
        for (final particle in area.particles) newPlace[particle]!,
    ]);
    _areaStart = Int32List(_areaCount + 1);
    var longest = 0;
    for (var i = 0; i < _areaCount; i++) {
      final length = areas[i].particles.length;
      _areaStart[i + 1] = _areaStart[i] + length;
      longest = math.max(longest, length);
    }
    _growthX = Float64List(longest);
    _growthY = Float64List(longest);
  }

  /// Orders [parts] so that the ones next to each other have none of their
  /// [particlesOf] in common.
  ///
  /// Each pull starts from where the one before has left its particles. When
  /// two in a row share one, the processor has to finish the first before it
  /// can begin the second; when they don't, it works on several at once.
  static List<T> _apart<T>(
    List<T> parts,
    List<Flut5PhysicsParticle> Function(T part) particlesOf,
  ) {
    final rounds = <List<T>>[];
    final roundsOf = <Flut5PhysicsParticle, Set<int>>{};
    for (final part in parts) {
      final taken = [
        for (final particle in particlesOf(part))
          roundsOf.putIfAbsent(particle, () => {}),
      ];
      var round = 0;
      while (taken.any((rounds) => rounds.contains(round))) {
        round++;
      }
      for (final rounds in taken) {
        rounds.add(round);
      }
      if (round == rounds.length) rounds.add([]);
      rounds[round].add(part);
    }
    return [for (final round in rounds) ...round];
  }

  /// One collision pass's worth of pulling the body back into shape.
  void reshape(_ParticleState state) {
    final stiffness = body.stiffness;
    if (stiffness == 0 || _count == 0) return;
    _measureSpin(state);
    for (var pull = 0; pull < pullsPerPass; pull++) {
      _pullSprings(state, stiffness);
      _keepAreas(state, stiffness);
    }
    // Once per pass however fine the body: it moves every particle at
    // once, so it needs no time to spread.
    if (body.keepShape) _keepRestShape(state, stiffness);
    _restoreSpin(state);
  }

  /// Measures the body's center of mass and its angular momentum around it,
  /// in the screen plane.
  @pragma('vm:unsafe:no-bounds-checks')
  @_standsAlone
  void _measureSpin(_ParticleState state) {
    final x = state.x, y = state.y;
    final speedX = state.speedX, speedY = state.speedY;
    final masses = state.mass, inverseMass = state.inverseMass;
    final knownMass = _mass, first = _first;
    var mass = 0.0, centerX = 0.0, centerY = 0.0;
    var massesChanged = false;
    _hasPinned = false;
    for (var i = 0; i < _count; i++) {
      final particle = first + i;
      final itsMass = masses[particle];
      if (inverseMass[particle] == 0) _hasPinned = true;
      if (itsMass != knownMass[i]) massesChanged = true;
      mass += itsMass;
      centerX += itsMass * x[particle];
      centerY += itsMass * y[particle];
    }
    if (massesChanged) _measureOffsets(state, mass);
    centerX /= mass;
    centerY /= mass;
    var angularMomentum = 0.0;
    for (var i = 0; i < _count; i++) {
      final particle = first + i;
      angularMomentum +=
          masses[particle] *
          ((x[particle] - centerX) * speedY[particle] -
              (y[particle] - centerY) * speedX[particle]);
    }
    _centerX = centerX;
    _centerY = centerY;
    _angularMomentum = angularMomentum;
  }

  /// Works out where each particle is at rest, from their center of mass.
  void _measureOffsets(_ParticleState state, double mass) {
    var centerX = 0.0, centerY = 0.0;
    for (var i = 0; i < _count; i++) {
      final itsMass = _mass[i] = state.mass[_first + i];
      centerX += itsMass * _restX[_original[i]];
      centerY += itsMass * _restY[_original[i]];
    }
    centerX /= mass;
    centerY /= mass;
    for (var i = 0; i < _count; i++) {
      _offsetX[i] = _restX[_original[i]] - centerX;
      _offsetY[i] = _restY[_original[i]] - centerY;
    }
  }

  /// Pulls each spring once, closing [stiffness] of the gap between its length
  /// and its rest length: moves its two ends along the line between them, the
  /// lighter one more.
  @pragma('vm:unsafe:no-bounds-checks')
  @_standsAlone
  void _pullSprings(_ParticleState state, double stiffness) {
    final x = state.x, y = state.y, z = state.z;
    final speedX = state.speedX, speedY = state.speedY, speedZ = state.speedZ;
    final inverseMass = state.inverseMass;
    final hasDepth = state.hasDepth, first = _first;
    final springA = _springA, springB = _springB, restLength = _springLength;
    final count = _springCount;
    for (var i = 0; i < count; i++) {
      final a = first + springA[i], b = first + springB[i];
      final xOfA = x[a], yOfA = y[a], xOfB = x[b], yOfB = y[b];
      final dx = xOfB - xOfA, dy = yOfB - yOfA;
      final dz = hasDepth ? z[b] - z[a] : 0.0;
      final length = math.sqrt(dx * dx + dy * dy + dz * dz);
      final massA = inverseMass[a], massB = inverseMass[b];
      final resistance = length * (massA + massB);
      // No direction to pull along, or both ends pinned.
      if (resistance == 0) continue;
      // Per unit of the (unnormalized) a→b vector: positive pulls them
      // together, negative pushes them apart.
      final pull = stiffness * (length - restLength[i]) / resistance;
      final pullA = pull * massA, pullB = pull * massB;
      final moveAX = dx * pullA, moveAY = dy * pullA;
      final moveBX = dx * pullB, moveBY = dy * pullB;
      x[a] = xOfA + moveAX;
      y[a] = yOfA + moveAY;
      x[b] = xOfB - moveBX;
      y[b] = yOfB - moveBY;
      // The body carries on the way it was pulled.
      speedX[a] += moveAX;
      speedY[a] += moveAY;
      speedX[b] -= moveBX;
      speedY[b] -= moveBY;
      if (hasDepth) {
        z[a] += dz * pullA;
        z[b] -= dz * pullB;
        speedZ[a] += dz * pullA;
        speedZ[b] -= dz * pullB;
      }
    }
  }

  /// Pulls each area once toward its size at rest, closing [stiffness] of the
  /// gap.
  ///
  /// Springs alone can't tell a shape from its mirror image — a cell folded
  /// inside out has the same side lengths — so a hard landing could flip
  /// part of a body over and leave it folded. An area's sign flips with it,
  /// and this pulls it back.
  ///
  /// Each particle moves square to the line between its two neighbors, which
  /// changes the area fastest: by half that line's length per pixel. The
  /// lighter ones move more.
  @pragma('vm:unsafe:no-bounds-checks')
  @_standsAlone
  void _keepAreas(_ParticleState state, double stiffness) {
    final x = state.x, y = state.y;
    final speedX = state.speedX, speedY = state.speedY;
    final inverseMass = state.inverseMass;
    final corners = _areaParticle, first = _first;
    final growthX = _growthX, growthY = _growthY;
    final starts = _areaStart, sizes = _areaSize, count = _areaCount;
    for (var area = 0; area < count; area++) {
      final start = starts[area], end = starts[area + 1];
      var doubleSize = 0.0, resistance = 0.0;
      final last = first + corners[end - 1];
      var current = first + corners[start];
      var previousX = x[last], previousY = y[last];
      var currentX = x[current], currentY = y[current];
      for (var i = start; i < end; i++) {
        final next = first + corners[i + 1 == end ? start : i + 1];
        final nextX = x[next], nextY = y[next];
        doubleSize += currentX * nextY - nextX * currentY;
        final alongX = 0.5 * (nextY - previousY);
        final alongY = 0.5 * (previousX - nextX);
        growthX[i - start] = alongX;
        growthY[i - start] = alongY;
        resistance +=
            inverseMass[current] * (alongX * alongX + alongY * alongY);
        previousX = currentX;
        previousY = currentY;
        currentX = nextX;
        currentY = nextY;
        current = next;
      }
      if (resistance == 0) continue; // squashed to a point: no way to grow

      final change = stiffness * (sizes[area] - doubleSize / 2) / resistance;
      for (var i = start; i < end; i++) {
        final particle = first + corners[i];
        final scale = change * inverseMass[particle];
        final moveX = growthX[i - start] * scale;
        final moveY = growthY[i - start] * scale;
        x[particle] += moveX;
        y[particle] += moveY;
        speedX[particle] += moveX;
        speedY[particle] += moveY;
      }
    }
  }

  /// Pulls every particle toward its place in the body's rest shape, closing
  /// [stiffness] of the gap — shape matching.
  ///
  /// The rest shape is first laid over the body: moved onto its center of
  /// mass and turned to fit the particles as closely as it can. So this
  /// only undoes bending and squashing, never where the body is or which
  /// way it faces. Springs and areas only reach a step or two through the
  /// body; this holds the whole shape at once, so it can't sag, fold or
  /// turn inside out.
  @pragma('vm:unsafe:no-bounds-checks')
  @_standsAlone
  void _keepRestShape(_ParticleState state, double stiffness) {
    final x = state.x, y = state.y;
    final speedX = state.speedX, speedY = state.speedY;
    final masses = state.mass, inverseMass = state.inverseMass;
    final offsetX = _offsetX, offsetY = _offsetY, first = _first;
    var centerX = _centerX, centerY = _centerY;
    // The pulls so far haven't moved the center, unless something is pinned.
    if (_hasPinned) (centerX, centerY) = _centerOf(state);

    // The turn that best lays the rest shape over the particles: summed
    // over every particle, how far its offset from the center now is
    // turned from its offset at rest, weighted by mass and distance.
    var turnedSine = 0.0, turnedCosine = 0.0;
    for (var i = 0; i < _count; i++) {
      final particle = first + i;
      final fromX = x[particle] - centerX, fromY = y[particle] - centerY;
      final mass = masses[particle];
      turnedSine += mass * (offsetX[i] * fromY - offsetY[i] * fromX);
      turnedCosine += mass * (offsetX[i] * fromX + offsetY[i] * fromY);
    }
    final length = math.sqrt(
      turnedSine * turnedSine + turnedCosine * turnedCosine,
    );
    final cosine = length > 0 ? turnedCosine / length : 1.0;
    final sine = length > 0 ? turnedSine / length : 0.0;

    for (var i = 0; i < _count; i++) {
      final particle = first + i;
      if (inverseMass[particle] == 0) continue;
      final goalX = centerX + offsetX[i] * cosine - offsetY[i] * sine;
      final goalY = centerY + offsetX[i] * sine + offsetY[i] * cosine;
      final moveX = (goalX - x[particle]) * stiffness;
      final moveY = (goalY - y[particle]) * stiffness;
      x[particle] += moveX;
      y[particle] += moveY;
      speedX[particle] += moveX;
      speedY[particle] += moveY;
    }
  }

  (double, double) _centerOf(_ParticleState state) {
    var mass = 0.0, centerX = 0.0, centerY = 0.0;
    for (var particle = _first; particle < _first + _count; particle++) {
      mass += state.mass[particle];
      centerX += state.mass[particle] * state.x[particle];
      centerY += state.mass[particle] * state.y[particle];
    }
    return (centerX / mass, centerY / mass);
  }

  /// Sets the body's angular momentum back to what [_measureSpin] found, by
  /// spinning it as a whole around its center of mass.
  @pragma('vm:unsafe:no-bounds-checks')
  @_standsAlone
  void _restoreSpin(_ParticleState state) {
    final x = state.x, y = state.y;
    final speedX = state.speedX, speedY = state.speedY;
    final masses = state.mass, inverseMass = state.inverseMass;
    final centerX = _centerX, centerY = _centerY;
    final first = _first, end = _first + _count;
    var angularMomentum = 0.0, inertia = 0.0;
    for (var particle = first; particle < end; particle++) {
      final fromX = x[particle] - centerX, fromY = y[particle] - centerY;
      final mass = masses[particle];
      angularMomentum +=
          mass * (fromX * speedY[particle] - fromY * speedX[particle]);
      if (inverseMass[particle] != 0) {
        inertia += mass * (fromX * fromX + fromY * fromY);
      }
    }
    if (inertia == 0) return;

    // Turning the body at this many radians per frame takes the gain back
    // out, without moving its center of mass.
    final correction = -(angularMomentum - _angularMomentum) / inertia;
    for (var particle = first; particle < end; particle++) {
      if (inverseMass[particle] == 0) continue;
      speedX[particle] -= correction * (y[particle] - centerY);
      speedY[particle] += correction * (x[particle] - centerX);
    }
  }
}
