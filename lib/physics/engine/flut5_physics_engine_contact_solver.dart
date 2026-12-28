part of 'flut5_physics_engine.dart';

/// Pushes polygons and what they touch apart, all contacts of a step
/// together.
///
/// Solved one by one, the contacts of a stack work against each other: each
/// push moves a box into the next contact, and the stack creeps and topples.
/// Three things keep it standing:
///
/// 1. **Small parts.** The step that brought the bodies here is taken back
///    and repeated in a few parts with the contacts in place, so a push is
///    felt through the stack while the bodies still move.
/// 2. **Memory.** Each contact starts with the push it had in the last step.
///    At rest that is already the right one: the weight on top of it.
/// 3. **Two sweeps per part.** The first also undoes overlaps, which takes
///    some speed. The second takes that speed back, so that none is left once
///    the bodies are apart.
///
/// Hits bounce at the end, once every contact knows how hard it was hit.
final class _ContactSolver() {
  /// The contacts of this step and of the last. The lists only grow, and
  /// their contacts are used again and again.
  List<_Contact> _contacts = [], _lastContacts = [];
  int _count = 0;

  /// The first contact of each polygon in both; the others follow by
  /// [_Contact.next].
  List<_Contact?> _firstOfPolygon = [], _lastFirstOfPolygon = [];

  final List<_SolvedBody> _bodies = [];
  int _bodyCount = 0;

  /// The bodies that touch something in this step, by their place among the
  /// engine's polygons and particles.
  List<_SolvedBody?> _ofPolygon = [], _ofParticle = [];

  final _SolvedBody _window = _SolvedBody();
  PhysicsRotationMode _rotationMode = .none;

  /// How long a part of this step and one of the last take, in frames.
  double _time = 1, _lastTime = 1;
  _Softness _softness = _Softness(1);

  /// How deep bodies may overlap, as a share of their size, before they are
  /// no longer pushed apart but moved apart. Undoing a deep overlap by
  /// pushing takes so much speed that some of it stays.
  static const double _deepOverlap = 0.05;

  /// How much of a deep overlap is undone per step.
  static const double _deepShare = 0.3;

  /// How similar the normals of a contact must be in two steps for it to
  /// start with its last push: the cosine of the angle between them.
  static const double _sameDirection = 0.95;

  static const int _bounceRounds = 4, _leaveRounds = 4;

  /// The particles that touch a polygon, by their place in the engine's list.
  Iterable<int> get particles => _bodies
      .take(_bodyCount)
      .where((solved) => solved.isParticle)
      .map((solved) => solved.index);

  int get contactCount => _count;
  _Contact contactAt(int index) => _contacts[index];

  /// Starts a step that takes [step] frames, with [polygonCount] polygons and
  /// [particleCount] particles.
  void start(
    int polygonCount,
    int particleCount, {
    required double step,
    required int parts,
    required PhysicsRotationMode rotationMode,
  }) {
    final contacts = _lastContacts;
    _lastContacts = _contacts;
    _contacts = contacts;
    _count = 0;
    final firstOfPolygon = _lastFirstOfPolygon;
    _lastFirstOfPolygon = _firstOfPolygon;
    _firstOfPolygon = firstOfPolygon..length = polygonCount;
    firstOfPolygon.fillRange(0, polygonCount, null);
    if (_ofPolygon.length < polygonCount) {
      _ofPolygon = List.filled(polygonCount * 2, null);
    }
    if (_ofParticle.length < particleCount) {
      _ofParticle = List.filled(particleCount * 2, null);
    }

    _rotationMode = rotationMode;
    _window.take(null, rotationMode);
    _lastTime = _time;
    _time = step / parts;
    if (_softness.partsPerFrame != 1 / _time) _softness = _Softness(1 / _time);
  }

  _SolvedBody _polygonBody(int index, Flut5PhysicsPolygon polygon) =>
      _ofPolygon[index] ??= _newBody(index, polygon)..isParticle = false;

  _SolvedBody _particleBody(int index, Flut5PhysicsParticle particle) =>
      _ofParticle[index] ??= _newBody(index, particle)..isParticle = true;

  _SolvedBody _newBody(int index, Flut5PhysicsRigidBody body) {
    if (_bodyCount == _bodies.length) _bodies.add(_SolvedBody());
    return _bodies[_bodyCount++]
      ..index = index
      ..take(body, _rotationMode);
  }

  /// Adds the contact in [manifold] between two polygons.
  void addPolygons(
    _ContactManifold manifold,
    _PolygonShape a,
    _PolygonShape b, {
    required double restingSpeed,
    required double restitution,
    required double step,
  }) => _add(
    manifold,
    a,
    _polygonBody(b.index, b.polygon),
    .polygon,
    b.index,
    size: math.min(a.innerRadius, b.innerRadius),
    restingSpeed: restingSpeed,
    restitution: restitution,
    step: step,
  );

  /// Adds the contact in [manifold] between a polygon and [particle], number
  /// [index] of the engine's.
  void addParticle(
    _ContactManifold manifold,
    _PolygonShape a,
    Flut5PhysicsParticle particle,
    int index, {
    required double restingSpeed,
    required double restitution,
    required double step,
  }) => _add(
    manifold,
    a,
    _particleBody(index, particle),
    .particle,
    index,
    size: particle.radius,
    restingSpeed: restingSpeed,
    restitution: restitution,
    step: step,
  );

  /// Adds the contact in [manifold] between a polygon and a window [edge].
  void addWindowEdge(
    _ContactManifold manifold,
    _PolygonShape a,
    _WindowEdge edge, {
    required double restingSpeed,
    required double restitution,
    required double step,
  }) => _add(
    manifold,
    a,
    _window,
    .windowEdge,
    edge.index,
    size: a.innerRadius,
    restingSpeed: restingSpeed,
    restitution: restitution,
    step: step,
  );

  void _add(
    _ContactManifold manifold,
    _PolygonShape shape,
    _SolvedBody b,
    _Partner partnerKind,
    int partner, {
    required double size,
    required double restingSpeed,
    required double restitution,
    required double step,
  }) {
    if (_count == _contacts.length) _contacts.add(_Contact());
    final polygon = shape.index;
    final contact = _contacts[_count++]
      ..a = _polygonBody(polygon, shape.polygon)
      ..b = b
      ..polygon = polygon
      ..partnerKind = partnerKind
      ..partner = partner
      ..next = _firstOfPolygon[polygon]
      ..fill(
        manifold,
        step: step,
        restingSpeed: restingSpeed,
        restitution: restitution,
        deepOverlap: restingSpeed + _deepOverlap * size,
      );
    _firstOfPolygon[polygon] = contact;
    _continueFromLastStep(contact);
  }

  void _continueFromLastStep(_Contact contact) {
    if (contact.polygon >= _lastFirstOfPolygon.length) return;
    var last = _lastFirstOfPolygon[contact.polygon];
    while (last != null &&
        (last.partner != contact.partner ||
            last.partnerKind != contact.partnerKind)) {
      last = last.next;
    }
    if (last == null) return;
    final alike =
        last.normalX * contact.normalX + last.normalY * contact.normalY;
    if (alike < _sameDirection) return;
    contact.continueFrom(last, _time / _lastTime);
  }

  /// Solves the contacts and moves their bodies.
  void solve({
    required double friction,
    required double step,
    required int parts,
    required Flut5Vector gravity,
  }) {
    if (_count == 0) return;
    for (var i = 0; i < _bodyCount; i++) {
      _bodies[i].rewind(step, parts, gravity.x, gravity.y);
    }
    if (friction == 0) {
      for (var i = 0; i < _count; i++) {
        _contacts[i].grip = 0;
      }
    }
    for (var part = 0; part < parts; part++) {
      for (var i = 0; i < _bodyCount; i++) {
        _bodies[i].speedUp();
      }
      for (var i = 0; i < _count; i++) {
        _contacts[i].repeatPushes();
      }
      // Every other sweep goes backward, so that no side of a pile is always
      // first.
      _sweep(friction, _softness, isBackward: part.isOdd);
      for (var i = 0; i < _bodyCount; i++) {
        _bodies[i].move(_time);
      }
      _sweep(friction, null, isBackward: part.isEven);
    }
    _bounce(friction);
    _separateDeepOverlaps();
    _leaveFixedBodies();
    for (var i = 0; i < _bodyCount; i++) {
      _bodies[i].finish();
    }
  }

  void _sweep(
    double friction,
    _Softness? softness, {
    required bool isBackward,
  }) {
    final contacts = _contacts, count = _count;
    final partsPerFrame = 1 / _time;
    if (isBackward) {
      for (var i = count - 1; i >= 0; i--) {
        contacts[i].sweep(friction, partsPerFrame, softness);
      }
    } else {
      for (var i = 0; i < count; i++) {
        contacts[i].sweep(friction, partsPerFrame, softness);
      }
    }
  }

  void _bounce(double friction) {
    var bounces = false;
    for (var i = 0; i < _count && !bounces; i++) {
      bounces = _contacts[i].bounces;
    }
    if (!bounces) return;
    for (var i = 0; i < _count; i++) {
      _contacts[i].startBounce();
    }
    for (var round = 0; round < _bounceRounds; round++) {
      for (var i = 0; i < _count; i++) {
        _contacts[i].bounce(friction);
      }
    }
  }

  /// Moves bodies that are deep in each other apart by a share of the way,
  /// without giving them speed.
  void _separateDeepOverlaps() {
    for (var i = 0; i < _count; i++) {
      final contact = _contacts[i];
      if (!contact.isDeep || contact.isOnFixed) continue;
      final gap = contact.smallestGapNow;
      if (gap < 0) _moveApart(contact, -gap * _deepShare);
    }
  }

  /// Moves bodies all the way out of what can't be moved, without turning
  /// them. A few rounds, as leaving one can lead into the next.
  void _leaveFixedBodies() {
    for (var round = 0; round < _leaveRounds; round++) {
      var moved = false;
      for (var i = 0; i < _count; i++) {
        final contact = _contacts[i];
        if (!contact.isOnFixed) continue;
        final gap = contact.smallestGapNow;
        if (gap >= 0) continue;
        _moveApart(contact, -gap);
        moved = true;
      }
      if (!moved) return;
    }
  }

  /// Moves the bodies of [contact] apart by [distance], the lighter one more.
  void _moveApart(_Contact contact, double distance) {
    final a = contact.a, b = contact.b;
    final perMass = distance / (a.inverseMass + b.inverseMass);
    final moveA = perMass * a.inverseMass, moveB = perMass * b.inverseMass;
    a.moveX -= contact.normalX * moveA;
    a.moveY -= contact.normalY * moveA;
    b.moveX += contact.normalX * moveB;
    b.moveY += contact.normalY * moveB;
  }

  /// Ends the step, and lets go of the bodies: they may be removed before the
  /// next one.
  void finish() {
    for (var i = 0; i < _bodyCount; i++) {
      final solved = _bodies[i]..body = null;
      (solved.isParticle ? _ofParticle : _ofPolygon)[solved.index] = null;
    }
    _bodyCount = 0;
  }

  /// Keeps the contacts of the last step usable when bodies are about to
  /// leave the engine's lists: the lists tell where each body will be, or `-1`
  /// for a body that goes.
  void renumber(Int32List newPolygons, Int32List newParticles) {
    _firstOfPolygon.fillRange(0, _firstOfPolygon.length, null);
    var kept = 0;
    for (var i = 0; i < _count; i++) {
      final contact = _contacts[i];
      final polygon = newPolygons[contact.polygon];
      final partner = switch (contact.partnerKind) {
        .polygon => newPolygons[contact.partner],
        .particle => newParticles[contact.partner],
        .windowEdge => contact.partner,
      };
      if (polygon < 0 || partner < 0) continue;
      contact
        ..polygon = polygon
        ..partner = partner
        ..next = _firstOfPolygon[polygon];
      _firstOfPolygon[polygon] = contact;
      // The dropped ones go to the end, to be used again.
      _contacts[i] = _contacts[kept];
      _contacts[kept++] = contact;
    }
    _count = kept;
  }

  /// Forgets the contacts of the last step.
  void clear() {
    _count = 0;
    _firstOfPolygon.fillRange(0, _firstOfPolygon.length, null);
  }
}
