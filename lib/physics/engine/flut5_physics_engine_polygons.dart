part of 'flut5_physics_engine.dart';

/// The polygon side of [Flut5PhysicsEngine]: creating rects and convex
/// polygons, and finding where they touch each other, particles and the
/// window edges. Pushing them apart once they touch is up to
/// [_ContactSolver]; only particles that hit a static polygon bounce off it
/// right here.
mixin _PhysicsPolygons {
  // Provided by Flut5PhysicsEngine and its other parts.
  List<Flut5PhysicsPolygon> get _polygons;
  List<Flut5PhysicsParticle> get _particles;
  void _register(Flut5PhysicsBody body);
  Flut5Vector get gravity;
  PhysicsRotationMode get rotationMode;
  double get friction;
  double get windowBoundsRestitution;
  _WindowLimits? _windowLimits();
  _ParticleState get _state;
  _ParticleGrid _freshGrid();
  Float64List get _reach;
  double get stepScale;
  int get collisionIterations;
  bool get sleeping;
  _FallingAsleep get _fallingAsleep;
  Float64List get _stepStartX;
  Float64List get _stepStartY;
  void _notifyCollision(
    Flut5PhysicsRigidBody a,
    Flut5PhysicsRigidBody b,
    double normalX,
    double normalY,
    double normalZ,
    double overlap,
  );

  /// Creates a [width] × [height] [Flut5PhysicsRect] centered on ([x], [y]),
  /// registers it and returns it. Make it a platform with
  /// `..isStatic = true`.
  Flut5PhysicsRect createRect(double x, double y, double width, double height) {
    final rect = Flut5PhysicsRect(x, y, width, height);
    _register(rect);
    _polygons.add(rect);
    return rect;
  }

  /// Creates a convex [Flut5PhysicsPolygon] at ([x], [y]) with [corners]
  /// relative to that point, registers it and returns it. Corners can go
  /// either way around; a concave shape throws an [ArgumentError] naming
  /// the corner that makes the dent.
  ///
  /// The polygon turns around its center of mass, so its `position` is
  /// moved there if [corners] aren't centered on ([x], [y]).
  Flut5PhysicsPolygon createPolygon(
    double x,
    double y,
    List<Flut5Vector> corners,
  ) {
    final polygon = Flut5PhysicsPolygon(x, y, corners);
    _register(polygon);
    _polygons.add(polygon);
    return polygon;
  }

  double _polygonRestitution = 1.0;

  /// How bouncy hits involving a polygon are — polygon against polygon or
  /// against a particle: the share of their approach speed that bounces
  /// back. `1` (default) is a perfectly elastic bounce, `0` stops them dead
  /// along the hit; above `1` every hit adds energy. Must be >= 0. Hits
  /// against the window edges use `windowBoundsRestitution` instead.
  double get polygonRestitution => _polygonRestitution;
  set polygonRestitution(double restitution) {
    if (restitution < 0) {
      throw ArgumentError.value(
        restitution,
        'restitution',
        'Restitution must be >= 0',
      );
    }
    _polygonRestitution = restitution;
  }

  /// Every polygon's shape where it is now; index i belongs to
  /// `_polygons[i]`. Refreshed before contacts are looked for.
  final List<_PolygonShape> _polygonShapes = [];

  /// Sweep-and-prune view of [_polygonShapes], kept sorted by `minX` via
  /// insertion sort for O(N + K) polygon–polygon broadphase.
  final List<_PolygonShape> _sapShapes = [];

  final _ContactManifold _manifold = _ContactManifold();
  final _Segment _clippedEdge = _Segment();

  /// How much shallower the second polygon's best edge must be before it is
  /// used as the reference edge instead of the first's. Without this, two
  /// nearly equal edges would take turns frame to frame and the contact
  /// would jitter.
  static const double _referenceTolerance = 0.05;

  /// Whether [_sapShapes] is sorted along y rather than x.
  bool _sweepsAlongY = false;

  /// Picks the sweep axis: the one the polygons are more spread out on, so
  /// a tall column doesn't test every polygon against every other. Swaps
  /// only on a clear difference, and returns `true` when the axis flipped so
  /// the caller performs a full O(N log N) sort instead of insertion sort.
  bool _chooseSweepAxis(List<_PolygonShape> shapes) {
    var lowX = double.infinity, highX = double.negativeInfinity;
    var lowY = double.infinity, highY = double.negativeInfinity;
    for (var i = 0; i < shapes.length; i++) {
      final shape = shapes[i];
      if (shape.minX < lowX) lowX = shape.minX;
      if (shape.maxX > highX) highX = shape.maxX;
      if (shape.minY < lowY) lowY = shape.minY;
      if (shape.maxY > highY) highY = shape.maxY;
    }
    final spreadX = highX - lowX, spreadY = highY - lowY;
    if (_sweepsAlongY ? spreadX > spreadY * 1.25 : spreadY > spreadX * 1.25) {
      _sweepsAlongY = !_sweepsAlongY;
      return true;
    }
    return false;
  }

  final _ContactSolver _contactSolver = _ContactSolver();

  /// How many parts [_ContactSolver] repeats a step in. With fewer than four,
  /// stacks don't come to rest.
  int get _solverParts => math.max(4, 2 * collisionIterations);

  /// How close two bodies must be to count as touching, as a share of their
  /// size. The solver then already knows of a contact that is about to close
  /// and keeps it from closing too far; without it, a contact at rest would
  /// come and go.
  static const double _nearness = 0.02;

  double _nearnessOf(double size) => math.min(1, _nearness * size);

  /// Whether nothing can move any polygon, and whether one is static.
  bool get _hasMovablePolygons => _polygons.any((polygon) => !polygon.isStatic);
  bool get _hasStaticPolygons => _polygons.any((polygon) => polygon.isStatic);

  /// Finds everything the polygons touch and pushes it apart. A particle that
  /// touches a static polygon is left to [_collideParticlesWithStaticPolygons].
  void _solvePolygonContacts() {
    _refreshPolygonShapes();
    final solver = _contactSolver;
    final parts = _solverParts;
    solver.start(
      _polygons.length,
      _particles.length,
      step: stepScale,
      parts: parts,
      rotationMode: rotationMode,
    );
    if (_polygons.length > 1) _findTouchingPolygons();
    if (_particles.isNotEmpty) _findParticlesTouchingPolygons();
    final limits = _windowLimits();
    if (limits != null) _findPolygonsAtWindowEdges(limits);
    solver.solve(
      friction: rotationMode == .physical ? friction : 0,
      step: stepScale,
      parts: parts,
      gravity: gravity,
    );
    for (final index in solver.particles) {
      _state.takeOne(index);
    }
    if (limits != null) _keepTurnedPolygonsInside(limits);
    _notifyPolygonCollisions();
    solver.finish();
  }

  /// Tests every pair of polygons that could touch, by sweeping over them
  /// along the wider axis: only those that overlap along it are compared.
  void _findTouchingPolygons() {
    final shapes = _sapShapes;
    _sortAlongSweepAxis(shapes);
    final alongY = _sweepsAlongY;
    for (var i = 0; i < shapes.length; i++) {
      final a = shapes[i];
      final end = (alongY ? a.maxY : a.maxX) + 1;
      final aRests = _restsForGood(a.polygon);
      for (var j = i + 1; j < shapes.length; j++) {
        final b = shapes[j];
        if ((alongY ? b.minY : b.minX) > end) break;
        if (a.polygon.isStatic && b.polygon.isStatic) continue;
        if (!a.boundsOverlap(b, 1)) continue;
        if (aRests && _restsForGood(b.polygon)) continue;
        // In the same order in every step, however they are sorted: it
        // decides which one's edge is used when both fit equally well.
        if (a.index < b.index) {
          _findPolygonContact(a, b);
        } else {
          _findPolygonContact(b, a);
        }
      }
    }
  }

  void _sortAlongSweepAxis(List<_PolygonShape> shapes) {
    final hasFlipped = _chooseSweepAxis(shapes);
    final alongY = _sweepsAlongY;
    if (hasFlipped) {
      shapes.sort(
        alongY
            ? (a, b) => a.minY.compareTo(b.minY)
            : (a, b) => a.minX.compareTo(b.minX),
      );
      return;
    }
    // Insertion sort by the leading edge — O(N) on coherent frames.
    for (var i = 1; i < shapes.length; i++) {
      final shape = shapes[i];
      final start = alongY ? shape.minY : shape.minX;
      var j = i - 1;
      while (j >= 0 && (alongY ? shapes[j].minY : shapes[j].minX) > start) {
        shapes[j + 1] = shapes[j];
        j--;
      }
      shapes[j + 1] = shape;
    }
  }

  void _findParticlesTouchingPolygons() {
    final grid = _freshGrid();
    for (final shape in _polygonShapes) {
      if (shape.polygon.isStatic) continue;
      _findParticlesNear(shape, grid);
      for (var i = 0; i < _particlesNearbyCount; i++) {
        _findParticleContact(shape, _particlesNearby[i]);
      }
    }
  }

  void _findPolygonsAtWindowEdges(_WindowLimits limits) {
    final (:left, :top, :right, :bottom) = limits;
    for (final shape in _polygonShapes) {
      if (shape.polygon.isStatic || shape.polygon.isSleeping) continue;
      final near = _nearnessOf(shape.innerRadius);
      if (shape.minX < left + near) _findEdgeContact(shape, .left, left, near);
      if (shape.maxX > right - near) {
        _findEdgeContact(shape, .right, right, near);
      }
      if (shape.minY < top + near) _findEdgeContact(shape, .top, top, near);
      if (shape.maxY > bottom - near) {
        _findEdgeContact(shape, .bottom, bottom, near);
      }
    }
  }

  /// Whether [body] is asleep, or static and not moving: two such bodies have
  /// nothing to do with each other.
  bool _restsForGood(Flut5PhysicsRigidBody body) =>
      body.isSleeping ||
      (body.inverseMass == 0 &&
          body.velocity.length2 == 0 &&
          body.angularVelocity == 0);

  /// The speed along the normal in [_manifold] up to which bodies that come
  /// together are at rest and don't bounce. Gravity brings them together with
  /// one step's worth of speed, and with two after a tiny hop: with less than
  /// that the hops would never end.
  double get _restingSpeed =>
      2 * (gravity.x * _manifold.normalX + gravity.y * _manifold.normalY).abs();

  /// Moves polygons that turned a lot in this step back into the window. The
  /// solver takes the way their corners go for a straight line.
  void _keepTurnedPolygonsInside(_WindowLimits limits) {
    final (:left, :top, :right, :bottom) = limits;
    for (var i = 0; i < _contactSolver.contactCount; i++) {
      final contact = _contactSolver.contactAt(i);
      if (contact.partnerKind != .windowEdge) continue;
      if (contact.a.turn.abs() <= 1e-3) continue;
      final shape = _polygonShapes[contact.polygon]..refresh();
      final position = shape.polygon.position;
      if (shape.minX < left) {
        position.x += left - shape.minX;
      } else if (shape.maxX > right) {
        position.x += right - shape.maxX;
      }
      if (shape.minY < top) {
        position.y += top - shape.minY;
      } else if (shape.maxY > bottom) {
        position.y += bottom - shape.maxY;
      }
    }
  }

  void _notifyPolygonCollisions() {
    for (var i = 0; i < _contactSolver.contactCount; i++) {
      final contact = _contactSolver.contactAt(i);
      final b = contact.b.body;
      if (b == null || !contact.isTouching) continue;
      _notifyCollision(
        contact.a.body!,
        b,
        contact.normalX,
        contact.normalY,
        0,
        math.max(0, contact.overlap),
      );
    }
  }

  /// Bounces particles off the static polygons they overlap. Like the window
  /// edges, these are part of every collision pass: they hold up what lies on
  /// them, and nothing pushes them back.
  void _collideParticlesWithStaticPolygons() {
    final grid = _freshGrid();
    for (final shape in _polygonShapes) {
      if (!shape.polygon.isStatic) continue;
      _findParticlesNear(shape, grid);
      for (var i = 0; i < _particlesNearbyCount; i++) {
        _bounceOffStaticPolygon(_particlesNearby[i], shape);
      }
    }
  }

  void _bounceOffStaticPolygon(int index, _PolygonShape shape) {
    final state = _state, polygon = shape.polygon;
    if (state.inverseMass[index] == 0) return;
    final isAsleep = state.rest[index] == _ParticleState.isAsleep;
    if (isAsleep && _restsForGood(polygon)) return;
    final x = state.x, y = state.y;
    final radius = state.radius[index];
    if (!shape.boundsTouchCircle(x[index], y[index], radius)) return;
    if (!_findNearestPoint(shape, x[index], y[index], radius)) return;
    if (isAsleep) state.wake(index);

    final normalX = _nearestNormalX, normalY = _nearestNormalY;
    final overlap = radius - _nearestDistance;
    x[index] += normalX * overlap;
    y[index] += normalY * overlap;

    // The polygon doesn't give way, but it may be moving.
    final speedX = state.speedX, speedY = state.speedY;
    final spin = polygon.angularVelocity;
    final surfaceX = polygon.velocity.x - spin * (_nearestY - polygon.y);
    final surfaceY = polygon.velocity.y + spin * (_nearestX - polygon.x);
    final approachSpeed =
        (surfaceX - speedX[index]) * normalX +
        (surfaceY - speedY[index]) * normalY;
    if (approachSpeed > 0) {
      final gravityAlong = gravity.x * normalX + gravity.y * normalY;
      final isResting = approachSpeed <= _restingFrames * gravityAlong.abs();
      final change = isResting
          ? approachSpeed
          : approachSpeed * (1 + _polygonRestitution);
      speedX[index] += normalX * change;
      speedY[index] += normalY * change;
      if (rotationMode == .physical && friction > 0) {
        _rubAgainstStaticPolygon(
          index,
          surfaceX,
          surfaceY,
          maxChange: friction * change,
          isResting: isResting,
        );
      }
    }
    _notifyCollision(polygon, _particles[index], normalX, normalY, 0, overlap);
  }

  /// Friction between particle [index] and the static polygon it just hit at
  /// the nearest point, where the polygon's surface moves at ([surfaceX],
  /// [surfaceY]). It changes the particle's speed by [maxChange] at most.
  ///
  /// If friction can hold the particle, it also takes back how far it slid in
  /// this step. By the time its contact is found, gravity has carried it down
  /// a slope a little already; left there, it would creep down any slope,
  /// however hard it grips.
  void _rubAgainstStaticPolygon(
    int index,
    double surfaceX,
    double surfaceY, {
    required double maxChange,
    required bool isResting,
  }) {
    final x = _state.x, y = _state.y;
    final speedX = _state.speedX, speedY = _state.speedY, spin = _state.spin;
    final tangentX = -_nearestNormalY, tangentY = _nearestNormalX;
    final radius = _state.turningRadius[index];
    final slip =
        (speedX[index] - surfaceX) * tangentX +
        (speedY[index] - surfaceY) * tangentY -
        spin[index] * radius;
    // Of a disc's slip a third comes off its speed, the rest off its spin.
    final wanted = radius > 0 ? -slip / 3 : -slip;
    final change = _within(maxChange, wanted);
    speedX[index] += tangentX * change;
    speedY[index] += tangentY * change;
    if (radius > 0) spin[index] -= 2 * change / radius;
    if (change != wanted) return;

    var back = 0.0;
    if (_state.softBody[index] != _ParticleState.isLoose) {
      final slidX = x[index] - _stepStartX[index] - surfaceX * stepScale;
      final slidY = y[index] - _stepStartY[index] - surfaceY * stepScale;
      back = -(slidX * tangentX + slidY * tangentY);
    } else if (isResting) {
      back = change * stepScale;
    }
    x[index] += tangentX * back;
    y[index] += tangentY * back;
  }

  /// How many frames of gravity a particle may close in on a static polygon by
  /// and still count as resting. One lying still closes in by exactly one, so
  /// without the bit on top rounding alone would make it bounce, again and
  /// again.
  static const double _restingFrames = 1.1;

  // The particles [_findParticlesNear] found last.
  Int32List _particlesNearby = Int32List(0);
  int _particlesNearbyCount = 0;

  /// Lists in [walls] the static polygons that are at most [reachInRadii] of
  /// its radius from a particle's center. Called from the particles part.
  // ignore: unused_element
  void _findPolygonsNearParticles(
    _ParticleGrid grid,
    _NearbyWalls walls,
    double reachInRadii,
  ) {
    if (_polygons.isEmpty) return;
    _refreshPolygonShapes();
    for (var i = 0; i < _polygonShapes.length; i++) {
      final shape = _polygonShapes[i];
      if (!shape.polygon.isStatic) continue;
      _findParticlesNear(shape, grid);
      for (var j = 0; j < _particlesNearbyCount; j++) {
        final index = _particlesNearby[j];
        final x = _state.x[index], y = _state.y[index];
        final radius = _reach[index];
        final reach = radius * reachInRadii;
        if (!shape.boundsTouchCircle(x, y, reach)) continue;
        if (!_findNearestPoint(shape, x, y, reach)) continue;
        final outX = _nearestNormalX, outY = _nearestNormalY;
        final surfaceAt = outX * _nearestX + outY * _nearestY;
        walls.add(
          index,
          x,
          y,
          outX,
          outY,
          surfaceAt + radius,
          shape.index + _NearbyWalls.windowEdges,
        );
      }
    }
  }

  /// Fills [_particlesNearby] with the particles [grid] has filed around
  /// [shape], and the ones too big for its cells.
  void _findParticlesNear(_PolygonShape shape, _ParticleGrid grid) {
    if (_particlesNearby.length < _particles.length) {
      _particlesNearby = Int32List(_particles.length * 2);
    }
    final nearby = _particlesNearby;
    var count = 0;
    // A filed particle's edge is at most half a cell from its center. The
    // other half is for how far particles may have moved since.
    final reach = grid.cellSize;
    if (grid.isHashed) {
      if (!grid.hashedBoxIsWalkable(
        shape.minX - reach,
        shape.minY - reach,
        shape.maxX + reach,
        shape.maxY + reach,
      )) {
        final filed = grid.filedParticles;
        for (var slot = 0; slot < grid.filedCount; slot++) {
          nearby[count++] = filed[slot];
        }
      } else {
        final c0 = grid.hashColumnAt(shape.minX - reach);
        final c1 = grid.hashColumnAt(shape.maxX + reach);
        final r0 = grid.hashRowAt(shape.minY - reach);
        final r1 = grid.hashRowAt(shape.maxY + reach);
        final hashHeads = grid.hashHeads;
        final hashNext = grid.hashNext;
        final cellX = grid.cellX;
        final cellY = grid.cellY;
        for (var row = r0; row <= r1; row++) {
          for (var col = c0; col <= c1; col++) {
            for (
              var p = hashHeads[grid.hashSlot(col, row)];
              p >= 0;
              p = hashNext[p]
            ) {
              if (cellX[p] == col && cellY[p] == row) nearby[count++] = p;
            }
          }
        }
      }
    } else {
      final firstColumn = grid.columnAt(shape.minX - reach);
      final lastColumn = grid.columnAt(shape.maxX + reach);
      final firstRow = grid.rowAt(shape.minY - reach);
      final lastRow = grid.rowAt(shape.maxY + reach);
      final cellStarts = grid.cellStarts;
      final filedParticles = grid.filedParticles;
      for (var row = firstRow; row <= lastRow; row++) {
        // The cells of one row are one run of the list.
        final rowStart = row * grid.columns;
        final runEnd = cellStarts[rowStart + lastColumn + 1];
        for (
          var slot = cellStarts[rowStart + firstColumn];
          slot < runEnd;
          slot++
        ) {
          final particle = filedParticles[slot];
          if (particle >= 0) nearby[count++] = particle;
        }
        if (grid.laterCount == 0) continue;
        for (var column = firstColumn; column <= lastColumn; column++) {
          var later = grid.laterFirst[rowStart + column];
          while (later >= 0) {
            nearby[count++] = later;
            later = grid.laterNext[later];
          }
        }
      }
    }
    final largeParticles = grid.largeParticles;
    for (var slot = 0; slot < grid.largeCount; slot++) {
      nearby[count++] = largeParticles[slot];
    }
    _particlesNearbyCount = count;
  }

  /// Lets go of the shapes once there are no polygons. No collision pass
  /// comes by then to do it, and each shape holds on to its polygon.
  void _dropPolygonShapes() {
    _polygonShapes.clear();
    _sapShapes.clear();
  }

  /// Brings [_polygonShapes] in line with [_polygons] and refreshes each.
  void _refreshPolygonShapes() {
    final polygons = _polygons;
    final shapes = _polygonShapes;
    final sap = _sapShapes;
    var membershipChanged = shapes.length != polygons.length;
    if (shapes.length > polygons.length) shapes.length = polygons.length;
    for (var i = 0; i < polygons.length; i++) {
      if (i == shapes.length) {
        shapes.add(_PolygonShape(polygons[i])..index = i);
        membershipChanged = true;
      } else {
        if (!identical(shapes[i].polygon, polygons[i])) {
          shapes[i].bind(polygons[i]);
          membershipChanged = true;
        }
        shapes[i].index = i;
      }
      shapes[i].refresh();
    }
    if (membershipChanged || sap.length != shapes.length) {
      sap
        ..clear()
        ..addAll(shapes);
    }
  }

  /// Polygon against polygon, with the separating axis test (SAT).
  ///
  /// 1. **Do they touch?** Each edge's outward direction is a candidate
  ///    gap. If the other polygon lies wholly outside any edge, they don't.
  /// 2. **Which way apart?** The edge the other polygon sinks into least is
  ///    the shortest way out: its normal, and how deep it sinks.
  /// 3. **Where?** [_findContactPoints] clips the edge that hit it.
  void _findPolygonContact(_PolygonShape a, _PolygonShape b) {
    final near = _nearnessOf(math.min(a.innerRadius, b.innerRadius));
    final separationA = _findShallowestEdge(a, b, near);
    if (separationA > near) return;
    final edgeA = _shallowestEdge;
    final separationB = _findShallowestEdge(b, a, near);
    if (separationB > near) return;
    final edgeB = _shallowestEdge;

    final referenceIsB = separationB > separationA + _referenceTolerance;
    final reference = referenceIsB ? b : a;
    final referenceEdge = referenceIsB ? edgeB : edgeA;
    final incident = referenceIsB ? a : b;
    if (!_findContactPoints(reference, referenceEdge, incident, near)) return;
    if (referenceIsB) _manifold.flipNormal(); // keep it pointing from a to b

    if (a.polygon.isSleeping) a.polygon.wake();
    if (b.polygon.isSleeping) b.polygon.wake();
    if (sleeping && !a.polygon.isStatic && !b.polygon.isStatic) {
      _fallingAsleep.joinPolygons(a.index, b.index);
    }
    _contactSolver.addPolygons(
      _manifold,
      a,
      b,
      restingSpeed: _restingSpeed,
      restitution: _polygonRestitution,
      step: stepScale,
    );
  }

  /// The edge [_findShallowestEdge] found last.
  int _shallowestEdge = 0;

  /// Finds the edge of [shape] that [other] sinks into least, kept in
  /// [_shallowestEdge], and returns how far: for each edge, how far
  /// [other]'s deepest corner lies outside it (negative = behind it). An
  /// answer above [near] means a gap — they don't touch — and the search stops
  /// there.
  double _findShallowestEdge(
    _PolygonShape shape,
    _PolygonShape other,
    double near,
  ) {
    final cornerX = shape.cornerX, cornerY = shape.cornerY;
    final normalsX = shape.normalX, normalsY = shape.normalY;
    final otherX = other.cornerX, otherY = other.cornerY;
    var bestSeparation = double.negativeInfinity;
    for (var i = 0; i < cornerX.length; i++) {
      final normalX = normalsX[i], normalY = normalsY[i];
      final edgeX = cornerX[i], edgeY = cornerY[i];
      var deepest = double.infinity;
      for (var j = 0; j < otherX.length; j++) {
        final outside =
            normalX * (otherX[j] - edgeX) + normalY * (otherY[j] - edgeY);
        if (outside < deepest) deepest = outside;
      }
      if (deepest > near) return deepest;
      if (deepest > bestSeparation) {
        bestSeparation = deepest;
        _shallowestEdge = i;
      }
    }
    return bestSeparation;
  }

  /// Fills [_manifold] with where [incident] touches [reference]'s
  /// [referenceEdge], returning whether it touches at all.
  ///
  /// The incident polygon's edge that faces the reference edge most
  /// directly is cut down to the reference edge's length; its ends that
  /// have sunk behind the reference edge, or are [near] it, are the contact
  /// points. A corner
  /// poking into a face gives one point, two flat faces give two.
  bool _findContactPoints(
    _PolygonShape reference,
    int referenceEdge,
    _PolygonShape incident,
    double near,
  ) {
    final normalX = reference.normalX[referenceEdge];
    final normalY = reference.normalY[referenceEdge];
    final referenceEnd = (referenceEdge + 1) % reference.count;
    final startX = reference.cornerX[referenceEdge];
    final startY = reference.cornerY[referenceEdge];
    final endX = reference.cornerX[referenceEnd];
    final endY = reference.cornerY[referenceEnd];

    var incidentEdge = 0;
    var mostFacing = double.infinity;
    for (var i = 0; i < incident.count; i++) {
      final facing =
          incident.normalX[i] * normalX + incident.normalY[i] * normalY;
      if (facing < mostFacing) {
        mostFacing = facing;
        incidentEdge = i;
      }
    }
    final incidentEnd = (incidentEdge + 1) % incident.count;
    final edge = _clippedEdge
      ..startX = incident.cornerX[incidentEdge]
      ..startY = incident.cornerY[incidentEdge]
      ..endX = incident.cornerX[incidentEnd]
      ..endY = incident.cornerY[incidentEnd];

    // Cut it to the stretch between the lines across the reference edge
    // through its two ends. The tangent runs along the edge, start to end.
    final tangentX = -normalY, tangentY = normalX;
    final startAlong = tangentX * startX + tangentY * startY;
    final endAlong = tangentX * endX + tangentY * endY;
    if (!edge.keepBehind(-tangentX, -tangentY, -startAlong)) return false;
    if (!edge.keepBehind(tangentX, tangentY, endAlong)) return false;

    _manifold.start(normalX, normalY);
    for (final (x, y) in [(edge.startX, edge.startY), (edge.endX, edge.endY)]) {
      final depth = normalX * (startX - x) + normalY * (startY - y);
      if (depth >= -near) _manifold.addPoint(x, y, depth);
    }
    return _manifold.pointCount > 0;
  }

  // What [_findNearestPoint] found last: the point on the outline, the
  // direction from it to the circle's center — out of the polygon — and how
  // far the center is from it, negative if it is inside.
  double _nearestX = 0, _nearestY = 0;
  double _nearestNormalX = 0, _nearestNormalY = 0;
  double _nearestDistance = 0;

  /// Finds the closest point on [shape]'s outline to ([centerX], [centerY]),
  /// returning whether it is within [reach].
  ///
  /// The edge the center lies farthest outside of decides it. If the center
  /// is behind every edge it is inside the polygon, and leaves through the
  /// nearest edge. Otherwise the closest point is on that edge — the
  /// center's shadow on it, clamped to its ends, so past an end it is a
  /// corner.
  bool _findNearestPoint(
    _PolygonShape shape,
    double centerX,
    double centerY,
    double reach,
  ) {
    final cornerX = shape.cornerX, cornerY = shape.cornerY;
    final normalsX = shape.normalX, normalsY = shape.normalY;

    var nearestEdge = 0;
    var outside = double.negativeInfinity;
    for (var i = 0; i < cornerX.length; i++) {
      final distance =
          normalsX[i] * (centerX - cornerX[i]) +
          normalsY[i] * (centerY - cornerY[i]);
      if (distance > reach) return false; // the whole circle is past this edge
      if (distance > outside) {
        outside = distance;
        nearestEdge = i;
      }
    }
    final edgeNormalX = normalsX[nearestEdge];
    final edgeNormalY = normalsY[nearestEdge];

    if (outside <= 0) {
      // Center inside: the way out is through the nearest edge.
      _nearestX = centerX - edgeNormalX * outside;
      _nearestY = centerY - edgeNormalY * outside;
      _nearestNormalX = edgeNormalX;
      _nearestNormalY = edgeNormalY;
      _nearestDistance = outside;
      return true;
    }
    final edgeEnd = nearestEdge + 1 == cornerX.length ? 0 : nearestEdge + 1;
    final startX = cornerX[nearestEdge];
    final startY = cornerY[nearestEdge];
    final edgeX = cornerX[edgeEnd] - startX;
    final edgeY = cornerY[edgeEnd] - startY;
    var along =
        ((centerX - startX) * edgeX + (centerY - startY) * edgeY) /
        (edgeX * edgeX + edgeY * edgeY);
    if (along < 0) {
      along = 0;
    } else if (along > 1) {
      along = 1;
    }
    final closestX = startX + edgeX * along;
    final closestY = startY + edgeY * along;
    final offsetX = centerX - closestX, offsetY = centerY - closestY;
    final distance = math.sqrt(offsetX * offsetX + offsetY * offsetY);
    if (distance > reach) return false; // near a corner, but not touching it

    _nearestX = closestX;
    _nearestY = closestY;
    _nearestNormalX = distance > 0 ? offsetX / distance : edgeNormalX;
    _nearestNormalY = distance > 0 ? offsetY / distance : edgeNormalY;
    _nearestDistance = distance;
    return true;
  }

  /// A polygon that can move against a particle: they touch where the
  /// polygon's outline is nearest to the particle's center.
  void _findParticleContact(_PolygonShape shape, int index) {
    final state = _state, polygon = shape.polygon;
    final x = state.x[index], y = state.y[index];
    final radius = state.radius[index];
    final reach = radius + _nearnessOf(radius);
    if (!shape.boundsTouchCircle(x, y, reach)) return;
    if (state.rest[index] != _ParticleState.isMoving &&
        _restsForGood(polygon)) {
      return;
    }
    if (!_findNearestPoint(shape, x, y, reach)) return;
    _manifold
      ..start(_nearestNormalX, _nearestNormalY)
      ..addPoint(_nearestX, _nearestY, radius - _nearestDistance);

    if (polygon.isSleeping) polygon.wake();
    state.wake(index);
    if (sleeping && state.inverseMass[index] != 0) {
      _fallingAsleep.joinPolygonAndParticle(shape.index, index);
    }
    state.giveBackOne(index);
    _contactSolver.addParticle(
      _manifold,
      shape,
      _particles[index],
      index,
      restingSpeed: _restingSpeed,
      restitution: _polygonRestitution,
      step: stepScale,
    );
  }

  /// A polygon against the window [edge] at [wall]: its corners past the wall,
  /// or [near] it, are the contact points — the two deepest, so a box lying
  /// flat on the floor is held at both ends.
  void _findEdgeContact(
    _PolygonShape shape,
    _WindowEdge edge,
    double wall,
    double near,
  ) {
    final outward = edge.outward;
    final isSideWall = edge.axis == 0;
    _manifold.start(isSideWall ? outward : 0, isSideWall ? 0 : outward);
    final corners = isSideWall ? shape.cornerX : shape.cornerY;
    for (var i = 0; i < shape.count; i++) {
      final overshoot = (corners[i] - wall) * outward;
      if (overshoot <= -near) continue;
      _manifold.addPoint(shape.cornerX[i], shape.cornerY[i], overshoot);
    }
    if (_manifold.pointCount == 0) return;
    _contactSolver.addWindowEdge(
      _manifold,
      shape,
      edge,
      restingSpeed: _restingSpeed,
      restitution: windowBoundsRestitution,
      step: stepScale,
    );
  }
}

/// A polygon's corners and edge normals where it is now, plus the box
/// around them. Refreshed from its position and angle before its contacts
/// are looked for. Edge i runs from corner i to
/// corner i + 1, and normal i points out of it.
final class _PolygonShape(var Flut5PhysicsPolygon polygon) {
  this {
    _measure();
  }

  static final Float64List _unmeasured = Float64List(0);

  Float64List cornerX = _unmeasured, cornerY = _unmeasured;
  Float64List normalX = _unmeasured, normalY = _unmeasured;

  // The same before the polygon is moved and turned. They never change.
  Float64List _localCornerX = _unmeasured, _localCornerY = _unmeasured;
  Float64List _localNormalX = _unmeasured, _localNormalY = _unmeasured;

  /// The distance from the center to the nearest edge.
  double innerRadius = 0;

  double minX = 0, minY = 0, maxX = 0, maxY = 0;
  int index = 0;
  double _lastX = double.nan;
  double _lastY = double.nan;
  double _lastAngle = double.nan;

  int get count => cornerX.length;

  /// Points this shape at [polygon], re-measuring if it is a different one.
  void bind(Flut5PhysicsPolygon polygon) {
    if (identical(polygon, this.polygon)) return;
    this.polygon = polygon;
    _lastX = double.nan;
    _measure();
  }

  /// Sizes the lists for [polygon] and works out its corners and edge normals
  /// before rotation.
  void _measure() {
    final local = polygon.localCorners;
    final count = local.length;
    cornerX = Float64List(count);
    cornerY = Float64List(count);
    normalX = Float64List(count);
    normalY = Float64List(count);
    _localCornerX = Float64List(count);
    _localCornerY = Float64List(count);
    _localNormalX = Float64List(count);
    _localNormalY = Float64List(count);
    innerRadius = double.infinity;
    for (var i = 0; i < count; i++) {
      final start = local[i], end = local[(i + 1) % count];
      _localCornerX[i] = start.x;
      _localCornerY[i] = start.y;
      final edgeX = end.x - start.x, edgeY = end.y - start.y;
      final length = math.sqrt(edgeX * edgeX + edgeY * edgeY);
      // Corners run clockwise on screen, so the edge turned a quarter
      // counter-clockwise points out of the shape.
      _localNormalX[i] = edgeY / length;
      _localNormalY[i] = -edgeX / length;
      innerRadius = math.min(
        innerRadius,
        _localNormalX[i] * start.x + _localNormalY[i] * start.y,
      );
    }
  }

  /// Turns and moves the corners and normals to where [polygon] is now.
  /// Skips all work when position and angle haven't changed (e.g. static or
  /// resting bodies) and avoids trig when [polygon.angle] is 0.
  void refresh() {
    final position = polygon.position;
    final centerX = position.x, centerY = position.y;
    final angle = polygon.angle;
    if (centerX == _lastX && centerY == _lastY && angle == _lastAngle) return;
    _lastX = centerX;
    _lastY = centerY;
    _lastAngle = angle;

    final cornerX = this.cornerX, cornerY = this.cornerY;
    final localCornerX = _localCornerX, localCornerY = _localCornerY;
    final count = cornerX.length;
    var minX = double.infinity, minY = double.infinity;
    var maxX = double.negativeInfinity, maxY = double.negativeInfinity;
    if (angle == 0.0) {
      for (var i = 0; i < count; i++) {
        final x = centerX + localCornerX[i];
        final y = centerY + localCornerY[i];
        cornerX[i] = x;
        cornerY[i] = y;
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
      normalX.setAll(0, _localNormalX);
      normalY.setAll(0, _localNormalY);
    } else {
      final normalX = this.normalX, normalY = this.normalY;
      final localNormalX = _localNormalX, localNormalY = _localNormalY;
      final cos = math.cos(angle), sin = math.sin(angle);
      for (var i = 0; i < count; i++) {
        final localX = localCornerX[i], localY = localCornerY[i];
        final x = centerX + localX * cos - localY * sin;
        final y = centerY + localX * sin + localY * cos;
        cornerX[i] = x;
        cornerY[i] = y;
        final outX = localNormalX[i], outY = localNormalY[i];
        normalX[i] = outX * cos - outY * sin;
        normalY[i] = outX * sin + outY * cos;
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
    if (!(centerX + centerY + angle).isFinite) {
      // Nowhere, for example because a sketch has divided by zero: it touches
      // nothing, or what it touches would get lost too.
      minX = minY = double.infinity;
      maxX = maxY = double.negativeInfinity;
    }
    this
      ..minX = minX
      ..minY = minY
      ..maxX = maxX
      ..maxY = maxY;
  }

  /// Whether the boxes around this shape and [other] overlap or are within
  /// [margin] — a cheap test that rules out most pairs before the exact one.
  bool boundsOverlap(_PolygonShape other, double margin) =>
      minX <= other.maxX + margin &&
      maxX >= other.minX - margin &&
      minY <= other.maxY + margin &&
      maxY >= other.minY - margin;

  /// Whether the box around this shape overlaps the box around a circle.
  bool boundsTouchCircle(double x, double y, double radius) =>
      x + radius >= minX &&
      x - radius <= maxX &&
      y + radius >= minY &&
      y - radius <= maxY;
}

/// A stretch of edge being cut down to where two polygons overlap.
final class _Segment() {
  double startX = 0, startY = 0, endX = 0, endY = 0;

  /// Cuts away the part of the segment in front of the line
  /// `normal · point = offset` (where `normal · point > offset`). Returns
  /// `false` if nothing is left.
  bool keepBehind(double normalX, double normalY, double offset) {
    final startAhead = normalX * startX + normalY * startY - offset;
    final endAhead = normalX * endX + normalY * endY - offset;
    if (startAhead > 0 && endAhead > 0) return false;
    if (startAhead > 0) {
      final cut = startAhead / (startAhead - endAhead);
      startX += (endX - startX) * cut;
      startY += (endY - startY) * cut;
    } else if (endAhead > 0) {
      final cut = endAhead / (endAhead - startAhead);
      endX += (startX - endX) * cut;
      endY += (startY - endY) * cut;
    }
    return true;
  }
}
