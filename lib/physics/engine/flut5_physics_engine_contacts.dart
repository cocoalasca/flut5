part of 'flut5_physics_engine.dart';

/// Where two bodies touch, and how to push them apart.
///
/// Detection (in the polygons part) fills it with a [normal] pointing from
/// the first body to the second and one or two contact points, each with
/// how deep the bodies overlap there. [resolve] then does what
/// `_correctOverlap` and `_bounceApart` do for two particles, generalised:
/// the contact points sit off the bodies' centers, so a push there also
/// turns them.
///
/// One instance is reused for every contact, so finding one allocates
/// nothing.
final class _ContactManifold() {
  /// Unit vector from the first body toward the second.
  double normalX = 0, normalY = 0;

  /// How many of the contact slots below are filled: 1 or 2 (0 = none).
  int pointCount = 0;
  final Float64List pointX = Float64List(2);
  final Float64List pointY = Float64List(2);
  final Float64List depth = Float64List(2);

  // Working values for [resolve]. The arms from each body's center have a
  // third slot, [_frictionSlot], for the point friction acts at.
  final Float64List _armAX = Float64List(3);
  final Float64List _armAY = Float64List(3);
  final Float64List _armBX = Float64List(3);
  final Float64List _armBY = Float64List(3);
  final Float64List _normalMass = Float64List(2);
  final Float64List _bounceSpeed = Float64List(2);
  final Float64List _normalImpulse = Float64List(2);
  double _frictionMass = 0;
  double _frictionImpulse = 0;

  /// Friction acts once, at the middle of the contact points. Two points on
  /// one flat face would each grip in exactly the same direction with the
  /// same arm, and solving the same grip twice makes the sweeps settle so
  /// slowly that a resting box creeps.
  static const int _frictionSlot = 2;

  // The two bodies while [resolve] works on them: how easily they move and
  // turn, and their speed and spin. The impulses change those here, dozens of
  // times over; the bodies get the result at the end.
  double _inverseMassA = 0, _inverseMassB = 0;
  double _inverseInertiaA = 0, _inverseInertiaB = 0;
  double _velocityAX = 0, _velocityAY = 0, _spinA = 0;
  double _velocityBX = 0, _velocityBY = 0, _spinB = 0;

  // The contact's impulses as one small system of equations: a row per
  // contact point (the push along the normal) plus one for friction.
  final Float64List _matrix = Float64List(9);
  final Float64List _rightSide = Float64List(3);
  final Float64List _solution = Float64List(3);

  /// How many times [resolve] sweeps over the impulses when they can't be
  /// solved exactly (see [_solveExactly]), and over two points when
  /// separating them. Each impulse changes what the others need, so they
  /// are solved in turns until they agree.
  static const int _sweeps = 8;

  /// Empties the manifold and sets its normal.
  void start(double normalX, double normalY) {
    this.normalX = normalX;
    this.normalY = normalY;
    pointCount = 0;
  }

  /// Adds a contact point [overlap] deep. With both slots taken, it replaces
  /// the shallower point if it is deeper, so the two deepest are kept.
  void addPoint(double x, double y, double overlap) {
    var slot = pointCount;
    if (pointCount == 2) {
      slot = depth[0] < depth[1] ? 0 : 1;
      if (overlap <= depth[slot]) return;
    } else {
      pointCount++;
    }
    pointX[slot] = x;
    pointY[slot] = y;
    depth[slot] = overlap;
  }

  /// Turns the normal around, for when detection found it from the second
  /// body's side.
  void flipNormal() {
    normalX = -normalX;
    normalY = -normalY;
  }

  /// Pushes [a] and [b] apart and bounces them, in two steps:
  ///
  /// 1. **Separate:** move them apart until they just touch, the lighter
  ///    body moving more. Against a static body this also levels a body
  ///    sunk deeper at one end; see [_separateAndLevel].
  /// 2. **Impulses:** at each contact point that is closing in, an equal and
  ///    opposite impulse along the normal, sized so they leave at
  ///    [restitution] times the speed they hit with. In
  ///    [PhysicsRotationMode.physical] each point also turns the bodies, and
  ///    friction (up to [friction] times the push) grips them.
  ///
  /// A contact closing in no faster than one frame of [gravity] along the
  /// normal is resting, so it doesn't bounce — boxes stay still on the
  /// ground instead of hopping in place.
  void resolve(
    Flut5PhysicsRigidBody a,
    Flut5PhysicsRigidBody b, {
    required double restitution,
    required double friction,
    required PhysicsRotationMode rotationMode,
    required Flut5Vector gravity,
  }) {
    _inverseMassA = a.inverseMass;
    _inverseMassB = b.inverseMass;
    if (_inverseMassA + _inverseMassB == 0) return; // nothing can move
    _inverseInertiaA = _inverseInertia(a, rotationMode);
    _inverseInertiaB = _inverseInertia(b, rotationMode);
    _takeSpeeds(a, b);

    final restingSpeed = (gravity.x * normalX + gravity.y * normalY).abs();
    for (var k = 0; k < pointCount; k++) {
      _preparePoint(k, a, b, restitution, restingSpeed);
    }
    _prepareFriction(a, b);

    if (_inverseMassA == 0 || _inverseMassB == 0) {
      _separateAndLevel(a, b, pointCount == 1 ? 1 : _sweeps);
    } else {
      _liftApart(a, b);
    }

    final withFriction = rotationMode == .physical && friction > 0;
    if (!_solveExactly(withFriction ? friction : null)) {
      for (var sweep = 0; sweep < _sweeps; sweep++) {
        for (var k = 0; k < pointCount; k++) {
          _pushAlongNormal(k);
        }
        if (withFriction) _gripAlongTangent(friction);
      }
    }
    _returnSpeeds(a, b);
  }

  void _takeSpeeds(Flut5PhysicsRigidBody a, Flut5PhysicsRigidBody b) {
    final velocityA = a.velocity, velocityB = b.velocity;
    _velocityAX = velocityA.x;
    _velocityAY = velocityA.y;
    _spinA = a.angularVelocity;
    _velocityBX = velocityB.x;
    _velocityBY = velocityB.y;
    _spinB = b.angularVelocity;
  }

  void _returnSpeeds(Flut5PhysicsRigidBody a, Flut5PhysicsRigidBody b) {
    a.velocity
      ..x = _velocityAX
      ..y = _velocityAY;
    a.angularVelocity = _spinA;
    b.velocity
      ..x = _velocityBX
      ..y = _velocityBY;
    b.angularVelocity = _spinB;
  }

  /// Solves every impulse of the contact at once — the push at each point
  /// and, with [friction], the grip — so that each point leaves at its
  /// bounce speed and the surfaces stop sliding. Applies them and returns
  /// `true` if that answer is physical: no point pulls, and the grip is
  /// within [friction] times the total push.
  ///
  /// Solving them in turns instead leaves a tiny error each frame; for a
  /// resting box, gravity brings that error back every frame and the box
  /// creeps sideways. When the exact answer isn't physical — a corner
  /// lifting off, or a box sliding — [resolve] falls back to sweeps, which
  /// handle those limits.
  bool _solveExactly(double? friction) {
    final rows = pointCount + (friction != null ? 1 : 0);
    final inverseInertiaA = _inverseInertiaA;
    final inverseInertiaB = _inverseInertiaB;
    final invMassSum = _inverseMassA + _inverseMassB;
    for (var i = 0; i < rows; i++) {
      final slotI = _slotOf(i);
      final dirIX = _directionX(i), dirIY = _directionY(i);
      final turnAI = _armAX[slotI] * dirIY - _armAY[slotI] * dirIX;
      final turnBI = _armBX[slotI] * dirIY - _armBY[slotI] * dirIX;
      // Symmetric system: compute upper triangle and mirror across diagonal.
      _matrix[i * 3 + i] =
          invMassSum +
          inverseInertiaA * turnAI * turnAI +
          inverseInertiaB * turnBI * turnBI;
      for (var j = i + 1; j < rows; j++) {
        final slotJ = _slotOf(j);
        final dirJX = _directionX(j), dirJY = _directionY(j);
        final turnAJ = _armAX[slotJ] * dirJY - _armAY[slotJ] * dirJX;
        final turnBJ = _armBX[slotJ] * dirJY - _armBY[slotJ] * dirJX;
        final val =
            invMassSum * (dirIX * dirJX + dirIY * dirJY) +
            inverseInertiaA * turnAI * turnAJ +
            inverseInertiaB * turnBI * turnBJ;
        _matrix[i * 3 + j] = val;
        _matrix[j * 3 + i] = val;
      }
      final speed = _relativeSpeed(slotI, dirIX, dirIY);
      _rightSide[i] = i < pointCount ? _bounceSpeed[i] - speed : -speed;
    }
    if (!_solveSystem(rows)) return false;

    var totalPush = 0.0;
    for (var k = 0; k < pointCount; k++) {
      if (_solution[k] < 0) return false; // that point would have to pull
      totalPush += _solution[k];
    }
    if (friction != null &&
        _solution[pointCount].abs() > friction * totalPush) {
      return false; // sliding: more grip than friction allows
    }

    for (var i = 0; i < rows; i++) {
      _applyImpulse(
        _slotOf(i),
        _directionX(i) * _solution[i],
        _directionY(i) * _solution[i],
      );
    }
    return true;
  }

  // Row r of the system is either contact point r along the normal, or —
  // after the points — friction along the tangent at the middle of the
  // contact.
  int _slotOf(int row) => row < pointCount ? row : _frictionSlot;
  double _directionX(int row) => row < pointCount ? normalX : -normalY;
  double _directionY(int row) => row < pointCount ? normalY : normalX;

  /// Solves symmetric `_matrix · _solution = _rightSide` for [size] in {1, 2, 3}
  /// using closed-form unrolled formulas. Returns `false` if singular or
  /// nearly singular so the caller falls back to iterative sweeps.
  bool _solveSystem(int size) {
    final m = _matrix, r = _rightSide;
    if (size == 1) {
      final m00 = m[0];
      if (m00.abs() < 1e-9) return false;
      _solution[0] = r[0] / m00;
      return true;
    }
    if (size == 2) {
      final m00 = m[0], m01 = m[1], m11 = m[4];
      final det = m00 * m11 - m01 * m01;
      if (det.abs() < 1e-12) return false;
      final invDet = 1.0 / det;
      final r0 = r[0], r1 = r[1];
      _solution[0] = (m11 * r0 - m01 * r1) * invDet;
      _solution[1] = (m00 * r1 - m01 * r0) * invDet;
      return true;
    }
    // Symmetric 3×3 closed-form cofactor solve.
    final m00 = m[0], m01 = m[1], m02 = m[2];
    final m11 = m[4], m12 = m[5], m22 = m[8];
    final c00 = m11 * m22 - m12 * m12;
    final c01 = m02 * m12 - m01 * m22;
    final c02 = m01 * m12 - m02 * m11;
    final det = m00 * c00 + m01 * c01 + m02 * c02;
    if (det.abs() < 1e-15) return false;
    final c11 = m00 * m22 - m02 * m02;
    final c12 = m02 * m01 - m00 * m12;
    final c22 = m00 * m11 - m01 * m01;
    final invDet = 1.0 / det;
    final r0 = r[0], r1 = r[1], r2 = r[2];
    _solution[0] = (c00 * r0 + c01 * r1 + c02 * r2) * invDet;
    _solution[1] = (c01 * r0 + c11 * r1 + c12 * r2) * invDet;
    _solution[2] = (c02 * r0 + c12 * r1 + c22 * r2) * invDet;
    return true;
  }

  /// Works out, once per contact, what the impulses at point [k] need: the
  /// arms from each center to the point, how much the point's speed along
  /// the normal changes per unit of impulse, and the speed they should
  /// leave with.
  void _preparePoint(
    int k,
    Flut5PhysicsRigidBody a,
    Flut5PhysicsRigidBody b,
    double restitution,
    double restingSpeed,
  ) {
    _armAX[k] = pointX[k] - a.position.x;
    _armAY[k] = pointY[k] - a.position.y;
    _armBX[k] = pointX[k] - b.position.x;
    _armBY[k] = pointY[k] - b.position.y;
    _normalMass[k] = _massAlong(k, normalX, normalY);

    final approachSpeed = -_relativeSpeed(k, normalX, normalY);
    _bounceSpeed[k] = approachSpeed > restingSpeed
        ? restitution * approachSpeed
        : 0;
    _normalImpulse[k] = 0;
  }

  /// Sets up friction at the middle of the contact points (the point itself
  /// when there is one).
  void _prepareFriction(Flut5PhysicsRigidBody a, Flut5PhysicsRigidBody b) {
    var middleX = pointX[0], middleY = pointY[0];
    if (pointCount == 2) {
      middleX = (middleX + pointX[1]) / 2;
      middleY = (middleY + pointY[1]) / 2;
    }
    _armAX[_frictionSlot] = middleX - a.position.x;
    _armAY[_frictionSlot] = middleY - a.position.y;
    _armBX[_frictionSlot] = middleX - b.position.x;
    _armBY[_frictionSlot] = middleY - b.position.y;
    _frictionMass = _massAlong(_frictionSlot, -normalY, normalX);
    _frictionImpulse = 0;
  }

  /// How much impulse it takes to change the speed at slot [k] along
  /// ([directionX], [directionY]) by 1: through both bodies' mass and, as
  /// the arm turns a push by `arm × direction`, through their spin.
  double _massAlong(int k, double directionX, double directionY) {
    final turnA = _armAX[k] * directionY - _armAY[k] * directionX;
    final turnB = _armBX[k] * directionY - _armBY[k] * directionX;
    return 1 /
        (_inverseMassA +
            _inverseMassB +
            _inverseInertiaA * turnA * turnA +
            _inverseInertiaB * turnB * turnB);
  }

  /// Moves a body off a static one (the ground, a wall, a platform) until
  /// every contact point just touches.
  ///
  /// Each point pushes like an impulse does, but on position, and in
  /// [PhysicsRotationMode.physical] a push off center also turns the body.
  /// A box that lands tilted is levelled out flat on the ground instead of
  /// being lifted by its deepest corner and left resting tilted on it.
  void _separateAndLevel(
    Flut5PhysicsRigidBody a,
    Flut5PhysicsRigidBody b,
    int sweeps,
  ) {
    final inverseMassA = _inverseMassA, inverseMassB = _inverseMassB;
    final inverseInertiaA = _inverseInertiaA;
    final inverseInertiaB = _inverseInertiaB;
    // How far each body has been moved and turned so far.
    var moveAX = 0.0, moveAY = 0.0, turnA = 0.0;
    var moveBX = 0.0, moveBY = 0.0, turnB = 0.0;
    for (var sweep = 0; sweep < sweeps; sweep++) {
      for (var k = 0; k < pointCount; k++) {
        // How much of point k's overlap those moves have already undone: how
        // far b's surface there has moved away from a's along the normal.
        final undone =
            (moveBX - turnB * _armBY[k] - moveAX + turnA * _armAY[k]) *
                normalX +
            (moveBY + turnB * _armBX[k] - moveAY - turnA * _armAX[k]) * normalY;
        final remaining = depth[k] - undone;
        if (remaining <= 0) continue;
        final push = remaining * _normalMass[k];
        moveAX -= normalX * push * inverseMassA;
        moveAY -= normalY * push * inverseMassA;
        turnA -=
            inverseInertiaA *
            (_armAX[k] * normalY - _armAY[k] * normalX) *
            push;
        moveBX += normalX * push * inverseMassB;
        moveBY += normalY * push * inverseMassB;
        turnB +=
            inverseInertiaB *
            (_armBX[k] * normalY - _armBY[k] * normalX) *
            push;
      }
    }
    a.position
      ..x += moveAX
      ..y += moveAY;
    a.angle += turnA;
    b.position
      ..x += moveBX
      ..y += moveBY;
    b.angle += turnB;
  }

  /// Moves two moving bodies apart along the normal by the deepest overlap,
  /// split by mass, without turning them. Levelling between two moving
  /// bodies feeds back through a stack and makes it rock harder.
  void _liftApart(Flut5PhysicsRigidBody a, Flut5PhysicsRigidBody b) {
    final inverseMassA = _inverseMassA, inverseMassB = _inverseMassB;
    var deepest = depth[0];
    if (pointCount == 2 && depth[1] > deepest) deepest = depth[1];
    final move = deepest / (inverseMassA + inverseMassB);
    a.position
      ..x -= normalX * move * inverseMassA
      ..y -= normalY * move * inverseMassA;
    b.position
      ..x += normalX * move * inverseMassB
      ..y += normalY * move * inverseMassB;
  }

  /// One sweep's impulse along the normal at point [k], so they leave at
  /// their bounce speed. The total over the sweeps never pulls them
  /// together: contacts only push.
  void _pushAlongNormal(int k) {
    final separatingSpeed = _relativeSpeed(k, normalX, normalY);
    final before = _normalImpulse[k];
    final wanted = (_bounceSpeed[k] - separatingSpeed) * _normalMass[k];
    final total = math.max(before + wanted, 0.0);
    final impulse = total - before;
    _normalImpulse[k] = total;
    _applyImpulse(k, normalX * impulse, normalY * impulse);
  }

  /// One sweep's friction: an impulse across the normal, at the middle of
  /// the contact, that stops the surfaces sliding past each other — no
  /// stronger in total than [friction] times the push along the normal.
  void _gripAlongTangent(double friction) {
    final tangentX = -normalY, tangentY = normalX;
    final slip = _relativeSpeed(_frictionSlot, tangentX, tangentY);
    final wanted = -slip * _frictionMass;
    var totalPush = _normalImpulse[0];
    if (pointCount == 2) totalPush += _normalImpulse[1];
    final limit = friction * totalPush;
    final total = _within(limit, _frictionImpulse + wanted);
    final impulse = total - _frictionImpulse;
    _frictionImpulse = total;
    _applyImpulse(_frictionSlot, tangentX * impulse, tangentY * impulse);
  }

  /// How fast the second body's surface moves away from the first's at slot
  /// [k], along ([directionX], [directionY]). A surface point moves with its
  /// body and with its spin: `velocity + angularVelocity × arm`.
  double _relativeSpeed(int k, double directionX, double directionY) {
    final spinA = _spinA, spinB = _spinB;
    final relativeX =
        (_velocityBX - spinB * _armBY[k]) - (_velocityAX - spinA * _armAY[k]);
    final relativeY =
        (_velocityBY + spinB * _armBX[k]) - (_velocityAY + spinA * _armAX[k]);
    return relativeX * directionX + relativeY * directionY;
  }

  /// Applies the impulse ([impulseX], [impulseY]) at slot [k]: to the second
  /// body as given, to the first reversed. Each body's velocity changes by
  /// impulse / mass and its spin by `arm × impulse` / moment of inertia.
  void _applyImpulse(int k, double impulseX, double impulseY) {
    _velocityAX -= impulseX * _inverseMassA;
    _velocityAY -= impulseY * _inverseMassA;
    _spinA -= _inverseInertiaA * (_armAX[k] * impulseY - _armAY[k] * impulseX);
    _velocityBX += impulseX * _inverseMassB;
    _velocityBY += impulseY * _inverseMassB;
    _spinB += _inverseInertiaB * (_armBX[k] * impulseY - _armBY[k] * impulseX);
  }
}

/// [value], no further than [limit] from zero.
double _within(double limit, double value) =>
    value > limit ? limit : (value < -limit ? -limit : value);

/// How much a push off-center changes [body]'s spin: `1 / moment of
/// inertia`, or `0` when it must not turn — outside
/// [PhysicsRotationMode.physical], for static bodies, and for particles
/// without a radius. Particles count as solid discs (`½·m·r²`).
double _inverseInertia(Flut5PhysicsRigidBody body, PhysicsRotationMode mode) {
  if (mode != .physical) return 0;
  if (body is Flut5PhysicsParticle) {
    if (body.isStatic) return 0;
    final radius = body.radius;
    return radius > 0 ? 2 * body.inverseMass / (radius * radius) : 0;
  }
  if (body is Flut5PhysicsPolygon) {
    return body.isStatic ? 0 : 1 / body.momentOfInertia;
  }
  return 0;
}
