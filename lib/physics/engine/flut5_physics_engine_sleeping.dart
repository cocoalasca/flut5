part of 'flut5_physics_engine.dart';

/// Remembers where sleeping and static bodies are, to wake the sleepers that
/// lose what they lie on.
///
/// A sleeping body skips everything, so it can't notice by itself that the
/// platform under it was removed, moved or tilted, or that the body below it
/// woke up and left. [wakeDisturbed] looks for that once per update.
final class _SleepWatch() {
  /// Where each sleeping or static body was at the end of the last update.
  final Map<Flut5PhysicsRigidBody, _RestingPlace> _places = HashMap.identity();

  // What held for every body when they were last seen to be at rest.
  double _gravityX = 0, _gravityY = 0, _gravityZ = 0;
  double _friction = 0;
  PhysicsRotationMode _rotationMode = .none;
  _WindowLimits? _window;

  bool get isEmpty => _places.isEmpty;

  void clear() => _places.clear();

  /// Wakes every sleeper.
  void wakeAll() {
    for (final body in _places.keys) {
      if (body.isSleeping) body.wake();
    }
  }

  /// Wakes the sleepers whose surroundings changed since the last update: all
  /// of them when [world]'s gravity, friction or window edges did, otherwise
  /// those that touch a body that was removed, moved or woken up — and the
  /// ones that touch those, and so on up the pile.
  void wakeDisturbed(Flut5PhysicsEngine world) {
    if (_places.isEmpty) return;
    if (_worldChanged(world)) {
      wakeAll();
      return;
    }
    final disturbed = [
      for (final MapEntry(key: body, value: place) in _places.entries)
        if (!world._registered.contains(body) || place.isDisturbed(body)) place,
    ];
    while (disturbed.isNotEmpty) {
      final gone = disturbed.removeLast();
      for (final MapEntry(key: body, value: place) in _places.entries) {
        if (!place.isAsleep || !body.isSleeping) continue;
        if (identical(place, gone)) {
          body.wake(); // still asleep, but no longer where it fell asleep
        } else if (place.touches(gone)) {
          body.wake();
          disturbed.add(place);
        }
      }
    }
  }

  bool _worldChanged(Flut5PhysicsEngine world) {
    final gravity = world.gravity;
    return gravity.x != _gravityX ||
        gravity.y != _gravityY ||
        gravity.z != _gravityZ ||
        world.friction != _friction ||
        world.rotationMode != _rotationMode ||
        world._windowLimits() != _window;
  }

  /// Notes where [world]'s sleeping and static bodies are now.
  void remember(Flut5PhysicsEngine world) {
    _places.removeWhere(
      (body, _) =>
          !world._registered.contains(body) ||
          !(body.isSleeping || _isStatic(body)),
    );
    final particles = world._particles;
    for (var i = 0; i < particles.length; i++) {
      final particle = particles[i];
      if (particle.isSleeping || particle.isStatic) _rememberBody(particle);
    }
    final polygons = world._polygons;
    for (var i = 0; i < polygons.length; i++) {
      final polygon = polygons[i];
      if (polygon.isSleeping || polygon.isStatic) _rememberBody(polygon);
    }
    final gravity = world.gravity;
    _gravityX = gravity.x;
    _gravityY = gravity.y;
    _gravityZ = gravity.z;
    _friction = world.friction;
    _rotationMode = world.rotationMode;
    _window = world._windowLimits();
  }

  void _rememberBody(Flut5PhysicsRigidBody body) {
    final known = _places[body];
    if (known != null &&
        known.isAsleep == body.isSleeping &&
        known.isStillAt(body)) {
      return;
    }
    _places[body] = _RestingPlace(body);
  }
}

bool _isStatic(Flut5PhysicsRigidBody body) => switch (body) {
  Flut5PhysicsParticle() => body.isStatic,
  Flut5PhysicsPolygon() => body.isStatic,
  _ => false,
};

/// Where a sleeping or static body was, and the box around it.
final class _RestingPlace(Flut5PhysicsRigidBody body) {
  this
    : x = body.x, y = body.y, angle = body.angle, isAsleep = body.isSleeping {
    if (body is Flut5PhysicsPolygon) {
      for (final corner in body.corners) {
        left = math.min(left, corner.x);
        top = math.min(top, corner.y);
        right = math.max(right, corner.x);
        bottom = math.max(bottom, corner.y);
      }
    } else {
      final radius = body is Flut5PhysicsParticle ? body.radius : 0.0;
      left = x - radius;
      top = y - radius;
      right = x + radius;
      bottom = y + radius;
    }
  }

  final double x, y, angle;
  final bool isAsleep;
  double left = double.infinity, top = double.infinity;
  double right = double.negativeInfinity, bottom = double.negativeInfinity;

  bool isStillAt(Flut5PhysicsRigidBody body) =>
      body.position.x == x && body.position.y == y && body.angle == angle;

  /// Whether [body], which was here at the end of the last update, woke up,
  /// is no longer here or is about to move by itself.
  bool isDisturbed(Flut5PhysicsRigidBody body) =>
      isAsleep != body.isSleeping ||
      !isStillAt(body) ||
      (!isAsleep &&
          (!_isStatic(body) ||
              body.velocity.length2 != 0 ||
              body.angularVelocity != 0));

  /// Whether the boxes around this body and [other] touch, give or take a
  /// pixel: bodies at rest on each other are often a hair apart.
  bool touches(_RestingPlace other) =>
      left <= other.right + 1 &&
      right >= other.left - 1 &&
      top <= other.bottom + 1 &&
      bottom >= other.top - 1;
}

/// Puts bodies to sleep once they, and everything they touch, have been calm
/// for long enough.
///
/// Bodies that touch fall asleep together. One by one, the first to sleep
/// would be woken again by a neighbor that still moves, and a pile would
/// never come to rest.
final class _FallingAsleep() {
  /// How long each body that is awake has stayed where it is.
  final Map<Flut5PhysicsRigidBody, _Stay> _stays = HashMap.identity();

  /// The bodies that touch, as trees: each body's parent, or itself at the
  /// top. Particles come first, then polygons, in the engine's order.
  Int32List _parents = Int32List(0);

  /// The bodies in each group and how many updates all of them have been
  /// calm, kept at the top of its tree.
  Int32List _sizes = Int32List(0), _calmFrames = Int32List(0);
  int _particleCount = 0;

  void clear() => _stays.clear();

  /// Starts an update of [world]: no body touches another yet.
  void start(Flut5PhysicsEngine world) {
    _particleCount = world._particles.length;
    final count = _particleCount + world._polygons.length;
    if (_parents.length < count) {
      _parents = Int32List(count * 2);
      _sizes = Int32List(count * 2);
      _calmFrames = Int32List(count * 2);
    }
    for (var i = 0; i < count; i++) {
      _parents[i] = i;
    }
  }

  /// Notes that the bodies a force acts on aren't calm, even if something
  /// keeps them from moving.
  void noteForces(Flut5PhysicsEngine world) {
    if (_stays.isEmpty) return;
    final state = world._state;
    final pullX = state.pullX, pullY = state.pullY, pullZ = state.pullZ;
    for (var i = 0; i < state.count; i++) {
      if (pullX[i] != 0 || pullY[i] != 0 || pullZ[i] != 0) {
        _stays.remove(world._particles[i]);
      }
    }
    for (final polygon in world._polygons) {
      if (polygon.acceleration.length2 != 0) _stays.remove(polygon);
    }
  }

  /// Notes which of [particles] touch, as found in the last collision pass.
  void joinParticles(_ParticleState particles, _NearbyPairs pairs) {
    final inverseMass = particles.inverseMass;
    for (var i = 0; i < pairs.touchingCount; i++) {
      final pair = pairs.touching[i];
      final a = pairs.a[pair], b = pairs.b[pair];
      if (inverseMass[a] == 0 || inverseMass[b] == 0) continue;
      _join(a, b);
    }
  }

  /// Notes that polygon [a] touches polygon [b].
  void joinPolygons(int a, int b) =>
      _join(_particleCount + a, _particleCount + b);

  /// Notes that [polygon] touches [particle].
  void joinPolygonAndParticle(int polygon, int particle) =>
      _join(_particleCount + polygon, particle);

  void _join(int a, int b) {
    final topOfA = _topOf(a), topOfB = _topOf(b);
    if (topOfA != topOfB) _parents[topOfB] = topOfA;
  }

  int _topOf(int body) {
    var top = body;
    while (_parents[top] != top) {
      top = _parents[top] = _parents[_parents[top]];
    }
    return top;
  }

  /// Ends the update: counts how long each group has been calm, and puts the
  /// ones that were for [Flut5PhysicsEngine.sleepFrames] updates to sleep.
  void finish(Flut5PhysicsEngine world) {
    final count = _particleCount + world._polygons.length;
    if (_stays.length > count) {
      _stays.removeWhere((body, _) => !world._registered.contains(body));
    }
    _sizes.fillRange(0, count, 0);
    for (var i = 0; i < count; i++) {
      _sizes[_topOf(i)]++;
    }
    _calmFrames.fillRange(0, count, _asleepFrames);
    for (var i = 0; i < count; i++) {
      final body = _bodyAt(world, i);
      if (_isStatic(body)) continue;
      final top = _topOf(i);
      final frames = _calmFramesOf(body, world, isAlone: _sizes[top] == 1);
      if (frames < _calmFrames[top]) _calmFrames[top] = frames;
    }
    final needed = math.max(1, world.sleepFrames);
    for (var i = 0; i < count; i++) {
      final body = _bodyAt(world, i);
      if (body.isSleeping || _isStatic(body)) continue;
      if (_calmFrames[_topOf(i)] <= needed) continue;
      body.updateSleepCounter(true, 1);
      _stays.remove(body);
    }
  }

  /// Stands for "calm for as long as needed".
  static const int _asleepFrames = 0x7fffffff;

  Flut5PhysicsRigidBody _bodyAt(Flut5PhysicsEngine world, int index) =>
      index < _particleCount
      ? world._particles[index]
      : world._polygons[index - _particleCount];

  /// How many updates in a row [body] has been calm, with this one.
  int _calmFramesOf(
    Flut5PhysicsRigidBody body,
    Flut5PhysicsEngine world, {
    required bool isAlone,
  }) {
    if (body.isSleeping) return _asleepFrames;
    if (body is Flut5PhysicsParticle && body.softBody != null) return 0;
    final stay = _stays[body];
    if (stay == null) {
      _stays[body] = _Stay(body);
      return 0;
    }
    // Balls in a pile keep nudging each other around a little.
    final isGripped =
        !isAlone &&
        body is Flut5PhysicsParticle &&
        world.rotationMode == .physical &&
        world.friction > 0;
    final turnLimit =
        world.sleepAngularThreshold * (isGripped ? _slackInPile : 1);
    return stay.count(
      body,
      moveLimit: world.sleepSpeedThreshold,
      isTurning: body.angularVelocity.abs() > turnLimit,
    );
  }

  /// How many times the speed a calm body may have it may move back and forth
  /// in one place, or turn there while others grip it.
  static const double _slackInPile = 10;
}

/// How long a body has been calm, and where.
final class _Stay(Flut5PhysicsRigidBody body) {
  double _x = body.position.x, _y = body.position.y, _z = body.position.z;

  /// Where the body was when it became calm.
  double _placeX = body.position.x,
      _placeY = body.position.y,
      _placeZ = body.position.z;
  int _frames = 0;

  /// Counts one more update and returns for how many [body] has been calm:
  /// it moved by [moveLimit] at most, or twitched but is still in its place.
  ///
  /// This looks at the way it went, not at its speed: under a pile, bodies
  /// keep some speed that their neighbors stop in every update.
  int count(
    Flut5PhysicsRigidBody body, {
    required double moveLimit,
    required bool isTurning,
  }) {
    final position = body.position;
    final x = position.x, y = position.y, z = position.z;
    final moved = _squaredLength(x - _x, y - _y, z - _z);
    final away = _squaredLength(x - _placeX, y - _placeY, z - _placeZ);
    _x = x;
    _y = y;
    _z = z;
    final slack = moveLimit * _FallingAsleep._slackInPile;
    final isInPlace = away <= slack * slack;
    if (!isInPlace) {
      _placeX = x;
      _placeY = y;
      _placeZ = z;
    }
    final isCalm = !isTurning && (isInPlace || moved <= moveLimit * moveLimit);
    return _frames = isCalm ? _frames + 1 : 0;
  }

  static double _squaredLength(double x, double y, double z) =>
      x * x + y * y + z * z;
}
