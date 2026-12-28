part of 'flut5_physics_engine.dart';

/// Where two bodies touch, as detection (in the polygons part) finds it: a
/// normal pointing from the first body to the second and one or two contact
/// points, each with how deep the bodies overlap there. [_ContactSolver]
/// takes over from here.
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

  /// How deep the bodies overlap at each point; negative for a gap.
  final Float64List depth = Float64List(2);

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

  /// Drops the shallower of two points. Bodies that can't turn move the same
  /// everywhere, so there the second point has nothing to add.
  void keepDeepestPoint() {
    if (pointCount == 2 && depth[1] > depth[0]) {
      pointX[0] = pointX[1];
      pointY[0] = pointY[1];
      depth[0] = depth[1];
    }
    pointCount = 1;
  }
}

/// A body while [_ContactSolver] solves its contacts.
final class _SolvedBody() {
  /// The body itself, or `null` for the window, which nothing moves.
  Flut5PhysicsRigidBody? body;

  /// Its place among the engine's particles or polygons.
  int index = 0;
  bool isParticle = false;

  double inverseMass = 0, inverseInertia = 0;
  double velocityX = 0, velocityY = 0, spin = 0;

  /// How far it is now from where its contacts were found.
  double moveX = 0, moveY = 0, turn = 0;

  /// What gravity, less damping, adds to its velocity in one part of the step.
  double _gainX = 0, _gainY = 0;

  bool get isFixed => inverseMass == 0;

  /// Takes over [body] as it is, or the window for `null`.
  void take(Flut5PhysicsRigidBody? body, PhysicsRotationMode mode) {
    this.body = body;
    moveX = moveY = turn = 0;
    if (body == null) {
      inverseMass = inverseInertia = 0;
      velocityX = velocityY = spin = 0;
      return;
    }
    inverseMass = body.inverseMass;
    inverseInertia = _inverseInertia(body, mode);
    velocityX = body.velocity.x;
    velocityY = body.velocity.y;
    spin = body.angularVelocity;
  }

  /// Goes back to where this [step] began, and to the velocity from then. The
  /// step is about to be repeated in [parts], with contacts.
  void rewind(double step, int parts, double gravityX, double gravityY) {
    moveX = -velocityX * step;
    moveY = -velocityY * step;
    turn = -spin * step;
    if (isFixed) return;
    final damping = body!.damping;
    final kept = damping == 1 || step == 1
        ? damping
        : math.pow(damping, step).toDouble();
    if (kept == 0) {
      _gainX = _gainY = 0;
      return;
    }
    final gainX = velocityX - velocityX / kept + gravityX * step;
    final gainY = velocityY - velocityY / kept + gravityY * step;
    velocityX -= gainX;
    velocityY -= gainY;
    _gainX = gainX / parts;
    _gainY = gainY / parts;
  }

  void speedUp() {
    if (isFixed) return;
    velocityX += _gainX;
    velocityY += _gainY;
  }

  void move(double time) {
    moveX += velocityX * time;
    moveY += velocityY * time;
    turn += spin * time;
  }

  /// Hands the result back to the body.
  void finish() {
    if (isFixed) return;
    final body = this.body!;
    body.velocity
      ..x = velocityX
      ..y = velocityY;
    body.angularVelocity = spin;
    body.position
      ..x += moveX
      ..y += moveY;
    body.angle += turn;
  }
}

/// One of the points two bodies touch at.
///
/// A push here moves both bodies apart along the contact's normal. It also
/// turns them, because the point is off their centers.
final class _ContactPoint() {
  double x = 0, y = 0;

  /// How far apart the bodies were here when the contact was found; negative
  /// for an overlap.
  double gap = 0;

  /// How much a push here turns each body: the arm from its center × normal.
  double armA = 0, armB = 0;

  /// How much a push of 1 changes the speed the bodies part with here, and
  /// how hard a push changes it by 1.
  double give = 1, mass = 1;

  /// How hard the bodies push each other here in one part of the step, and
  /// the hardest they did in this step.
  double push = 0, hardestPush = 0;

  /// The speed they should bounce apart with, or `0` if they rest here.
  double bounceSpeed = 0;
}

/// What the first body of a contact, always a polygon, touches.
enum _Partner() {
  polygon,
  particle,
  windowEdge,
}

/// Two bodies that touch, [a] and [b], and what they do to each other.
///
/// Wherever a contact has two points, friction acts once, in the middle
/// between them. On a flat face both would grip in the same direction with
/// the same arm, and solving the same grip twice takes many more sweeps.
final class _Contact() {
  static final _SolvedBody _nobody = _SolvedBody();

  _SolvedBody a = _nobody, b = _nobody;

  /// Which polygon [a] is, and which body or edge it touches: what this
  /// contact is recognized by in the next step.
  int polygon = 0, partner = 0;
  _Partner partnerKind = .polygon;

  /// The next contact of the same polygon.
  _Contact? next;

  /// Unit vector from [a] toward [b].
  double normalX = 0, normalY = 0;
  final _ContactPoint first = _ContactPoint(), second = _ContactPoint();
  bool hasTwoPoints = false;

  /// Friction: how hard the surfaces hold each other along the normal turned
  /// a quarter clockwise, and what [_ContactPoint] has for pushes.
  double grip = 0;
  double _gripArmA = 0, _gripArmB = 0;
  double _gripGive = 1, _gripMass = 1;

  /// How much a push at one point changes the speed at the other, and how
  /// much one at each point changes the slip.
  double _pointCoupling = 0, _firstGripCoupling = 0, _secondGripCoupling = 0;

  /// Whether one of the bodies can't be moved.
  bool isOnFixed = false;

  /// Whether they came together faster than bodies at rest do.
  bool isHit = false;

  /// Whether they were deep inside each other already before this step.
  bool isDeep = false;

  /// For a hit: how much of its speed comes back, and how much energy its
  /// pushes and its grip have taken from the bodies so far.
  double _restitution = 0, _energyTaken = 0, _energyRubbedOff = 0;

  /// Whether the bodies overlap or pushed each other in this step, rather
  /// than just being close.
  bool get isTouching =>
      overlap >= 0 || first.hardestPush > 0 || second.hardestPush > 0;

  /// How deep the bodies overlapped when the contact was found.
  double get overlap =>
      hasTwoPoints ? -math.min(first.gap, second.gap) : -first.gap;

  /// Sets the contact up from [manifold]. [step] is how long the step was
  /// that brought the bodies here. Faster than [restingSpeed] is a hit, and
  /// [restitution] of a hit's speed comes back. [deepOverlap] is how deep
  /// they may overlap before it counts as deep.
  void fill(
    _ContactManifold manifold, {
    required double step,
    required double restingSpeed,
    required double restitution,
    required double deepOverlap,
  }) {
    if (a.inverseInertia == 0 && b.inverseInertia == 0) {
      manifold.keepDeepestPoint();
    }
    normalX = manifold.normalX;
    normalY = manifold.normalY;
    isOnFixed = a.isFixed || b.isFixed;
    isHit = isDeep = false;
    _restitution = restitution;
    _energyTaken = _energyRubbedOff = 0;
    grip = 0;

    hasTwoPoints = manifold.pointCount == 2;
    _placePoint(first, manifold, 0);
    if (hasTwoPoints) {
      _placePoint(second, manifold, 1);
    } else {
      second.push = second.hardestPush = 0;
    }
    _placeGrip();

    _judgePoint(first, step, restingSpeed, deepOverlap);
    if (hasTwoPoints) _judgePoint(second, step, restingSpeed, deepOverlap);
  }

  void _placePoint(_ContactPoint point, _ContactManifold manifold, int slot) {
    final x = manifold.pointX[slot], y = manifold.pointY[slot];
    final centerA = a.body!.position, centerB = b.body?.position;
    point
      ..x = x
      ..y = y
      ..gap = -manifold.depth[slot]
      ..armA = (x - centerA.x) * normalY - (y - centerA.y) * normalX
      ..armB = centerB == null
          ? 0
          : (x - centerB.x) * normalY - (y - centerB.y) * normalX
      ..push = 0
      ..hardestPush = 0;
    point.give = _coupling(point.armA, point.armB, point.armA, point.armB);
    point.mass = 1 / point.give;
  }

  void _placeGrip() {
    final x = hasTwoPoints ? (first.x + second.x) / 2 : first.x;
    final y = hasTwoPoints ? (first.y + second.y) / 2 : first.y;
    final centerA = a.body!.position, centerB = b.body?.position;
    _gripArmA = (x - centerA.x) * normalX + (y - centerA.y) * normalY;
    _gripArmB = centerB == null
        ? 0
        : (x - centerB.x) * normalX + (y - centerB.y) * normalY;
    _gripGive = _coupling(_gripArmA, _gripArmB, _gripArmA, _gripArmB);
    _gripMass = 1 / _gripGive;
    if (!hasTwoPoints) return;
    _pointCoupling = _coupling(
      first.armA,
      first.armB,
      second.armA,
      second.armB,
    );
    _firstGripCoupling = _turnCoupling(first);
    _secondGripCoupling = _turnCoupling(second);
  }

  /// How much a push of 1 with one pair of arms changes the speed that
  /// another pair of arms sees in the same direction.
  double _coupling(double armA, double armB, double otherA, double otherB) =>
      a.inverseMass +
      b.inverseMass +
      a.inverseInertia * armA * otherA +
      b.inverseInertia * armB * otherB;

  /// How much a push of 1 at [point] changes the slip: only by turning the
  /// bodies, as the two are at right angles.
  double _turnCoupling(_ContactPoint point) =>
      a.inverseInertia * point.armA * _gripArmA +
      b.inverseInertia * point.armB * _gripArmB;

  /// Works out from how the bodies came together at [point] whether it is a
  /// hit or a deep overlap.
  void _judgePoint(
    _ContactPoint point,
    double step,
    double restingSpeed,
    double deepOverlap,
  ) {
    final partingSpeed = _partingSpeed(point);
    final gapBefore = point.gap - partingSpeed * step;
    if (gapBefore < -deepOverlap) isDeep = true;
    if (-partingSpeed > restingSpeed) {
      isHit = true;
      point.bounceSpeed = -partingSpeed * _restitution;
    } else {
      point.bounceSpeed = 0;
    }
  }

  /// Starts with the pushes and the grip that [before], the same contact in
  /// the last step, ended with, times [scale].
  void continueFrom(_Contact before, double scale) {
    grip = before.grip * scale;
    if (!hasTwoPoints) {
      first.push = (before.first.push + before.second.push) * scale;
      return;
    }
    final isSwapped = _isNearerToSecond(before.first);
    final (nearFirst, nearSecond) = isSwapped
        ? (second, first)
        : (first, second);
    nearFirst.push = before.first.push * scale;
    nearSecond.push = before.second.push * scale;
  }

  bool _isNearerToSecond(_ContactPoint point) {
    double squaredDistance(_ContactPoint other) {
      final x = other.x - point.x, y = other.y - point.y;
      return x * x + y * y;
    }

    return squaredDistance(second) < squaredDistance(first);
  }

  /// How far apart the bodies are at [point] now.
  double gapNow(_ContactPoint point) =>
      point.gap +
      (b.moveX - a.moveX) * normalX +
      (b.moveY - a.moveY) * normalY +
      b.turn * point.armB -
      a.turn * point.armA;

  /// The smaller gap of the contact's points now.
  double get smallestGapNow {
    final gap = gapNow(first);
    return hasTwoPoints ? math.min(gap, gapNow(second)) : gap;
  }

  /// How fast the bodies move apart at [point]; negative when they close in.
  double _partingSpeed(_ContactPoint point) =>
      (b.velocityX - a.velocityX) * normalX +
      (b.velocityY - a.velocityY) * normalY +
      b.spin * point.armB -
      a.spin * point.armA;

  /// How fast [b]'s surface slides past [a]'s.
  double get _slip =>
      (b.velocityY - a.velocityY) * normalX -
      (b.velocityX - a.velocityX) * normalY +
      b.spin * _gripArmB -
      a.spin * _gripArmA;

  void _applyPush(_ContactPoint point, double push) {
    final a = this.a, b = this.b;
    final pushA = push * a.inverseMass, pushB = push * b.inverseMass;
    a.velocityX -= normalX * pushA;
    a.velocityY -= normalY * pushA;
    a.spin -= a.inverseInertia * point.armA * push;
    b.velocityX += normalX * pushB;
    b.velocityY += normalY * pushB;
    b.spin += b.inverseInertia * point.armB * push;
  }

  void _applyGrip(double grip) {
    final a = this.a, b = this.b;
    final gripA = grip * a.inverseMass, gripB = grip * b.inverseMass;
    a.velocityX += normalY * gripA;
    a.velocityY -= normalX * gripA;
    a.spin -= a.inverseInertia * _gripArmA * grip;
    b.velocityX -= normalY * gripB;
    b.velocityY += normalX * gripB;
    b.spin += b.inverseInertia * _gripArmB * grip;
  }

  /// Applies the pushes and the grip that held the bodies in the last part of
  /// the step once more. At rest nothing is left to solve after that.
  void repeatPushes() {
    _repeatPush(first);
    if (hasTwoPoints) _repeatPush(second);
    if (grip == 0) return;
    if (isHit) _energyRubbedOff -= grip * (_slip + 0.5 * grip * _gripGive);
    _applyGrip(grip);
  }

  void _repeatPush(_ContactPoint point) {
    final push = point.push;
    if (push == 0) return;
    if (isHit) {
      _energyTaken -= push * (_partingSpeed(point) + 0.5 * push * point.give);
    }
    _applyPush(point, push);
    if (push > point.hardestPush) point.hardestPush = push;
  }

  /// Changes the pushes and the grip so that the bodies don't sink into each
  /// other or slide. [partsPerFrame] is how many parts of this length a frame
  /// has. With [softness] the pushes also undo a share of the overlap.
  void sweep(double friction, double partsPerFrame, _Softness? softness) {
    if (isDeep) softness = null;
    var frictionLeft = friction;
    if (hasTwoPoints && (isOnFixed || isHit)) {
      final gapFirst = gapNow(first), gapSecond = gapNow(second);
      final speedFirst = _wantedSpeed(gapFirst, partsPerFrame, softness);
      final speedSecond = _wantedSpeed(gapSecond, partsPerFrame, softness);
      final isSoft = softness != null && !isOnFixed;
      if (friction > 0 &&
          !isSoft &&
          _pushAndGripAtOnce(speedFirst, speedSecond, friction)) {
        return;
      }
      if (friction > 0) _changeGrip(friction);
      frictionLeft = 0;
      if (_pushBothAtOnce(
        speedFirst,
        speedSecond,
        isSoft && gapFirst <= 0 ? softness.give : 0,
        isSoft && gapSecond <= 0 ? softness.give : 0,
      )) {
        return;
      }
    }
    _sweepInTurns(frictionLeft, partsPerFrame, softness);
  }

  /// The speed the bodies should part with at a point with this [gap]. If one
  /// is left, they may close it in this part of the step, but not more.
  @pragma('vm:prefer-inline')
  double _wantedSpeed(double gap, double partsPerFrame, _Softness? softness) {
    final undoingRate = softness == null
        ? 0.0
        : (isOnFixed ? softness.rateOnFixed : softness.rate);
    // Not a branch: at rest, gaps and overlaps take turns.
    return -math.max(0.0, gap) * partsPerFrame -
        math.min(0.0, gap) * undoingRate;
  }

  /// Solves the grip and then each point, one after the other. The formulas
  /// are those of [_changeGrip], [_partingSpeed] and [_applyPush]. Most of the
  /// solver's time goes into this, and speeds in local variables make it a
  /// good deal faster.
  void _sweepInTurns(
    double friction,
    double partsPerFrame,
    _Softness? softness,
  ) {
    final a = this.a, b = this.b;
    final normalX = this.normalX, normalY = this.normalY;
    final inverseMassA = a.inverseMass, inverseMassB = b.inverseMass;
    final inverseInertiaA = a.inverseInertia;
    final inverseInertiaB = b.inverseInertia;
    var velocityAX = a.velocityX, velocityAY = a.velocityY, spinA = a.spin;
    var velocityBX = b.velocityX, velocityBY = b.velocityY, spinB = b.spin;

    if (friction > 0) {
      final slip =
          (velocityBY - velocityAY) * normalX -
          (velocityBX - velocityAX) * normalY +
          spinB * _gripArmB -
          spinA * _gripArmA;
      final before = grip;
      final after = _within(
        friction * (first.push + second.push),
        before - slip * _gripMass,
      );
      final change = after - before;
      grip = after;
      if (isHit) _energyRubbedOff -= change * (slip + 0.5 * change * _gripGive);
      velocityAX += normalY * change * inverseMassA;
      velocityAY -= normalX * change * inverseMassA;
      spinA -= inverseInertiaA * _gripArmA * change;
      velocityBX -= normalY * change * inverseMassB;
      velocityBY += normalX * change * inverseMassB;
      spinB += inverseInertiaB * _gripArmB * change;
    }

    final movedApart =
        (b.moveX - a.moveX) * normalX + (b.moveY - a.moveY) * normalY;
    final turnA = a.turn, turnB = b.turn;
    var point = first;
    while (true) {
      final armA = point.armA, armB = point.armB;
      final gap = point.gap + movedApart + turnB * armB - turnA * armA;
      final speed =
          (velocityBX - velocityAX) * normalX +
          (velocityBY - velocityAY) * normalY +
          spinB * armB -
          spinA * armA;
      final before = point.push;
      var wanted =
          (_wantedSpeed(gap, partsPerFrame, softness) - speed) * point.mass;
      if (softness != null && gap <= 0 && !isOnFixed) {
        wanted = wanted * softness.massShare - before * softness.pushShareLost;
      }
      final after = math.max(0.0, before + wanted);
      final change = after - before;
      point.push = after;
      point.hardestPush = math.max(point.hardestPush, after);
      if (isHit) _energyTaken -= change * (speed + 0.5 * change * point.give);
      velocityAX -= normalX * change * inverseMassA;
      velocityAY -= normalY * change * inverseMassA;
      spinA -= inverseInertiaA * armA * change;
      velocityBX += normalX * change * inverseMassB;
      velocityBY += normalY * change * inverseMassB;
      spinB += inverseInertiaB * armB * change;
      if (!hasTwoPoints || identical(point, second)) break;
      point = second;
    }

    a.velocityX = velocityAX;
    a.velocityY = velocityAY;
    a.spin = spinA;
    b.velocityX = velocityBX;
    b.velocityY = velocityBY;
    b.spin = spinB;
  }

  /// Lets friction stop the surfaces sliding past each other, as far as the
  /// pushes allow.
  void _changeGrip(double friction) {
    final slip = _slip;
    final after = _within(
      friction * (first.push + second.push),
      grip - slip * _gripMass,
    );
    final change = after - grip;
    grip = after;
    if (isHit) _energyRubbedOff -= change * (slip + 0.5 * change * _gripGive);
    _applyGrip(change);
  }

  /// Solves both points and the grip together, so that the bodies part at
  /// [speedFirst] and [speedSecond] and don't slide. Returns `false`, having
  /// changed nothing, if a point would have to pull for that or the grip is
  /// more than [friction] allows.
  ///
  /// In turns, each of the three disturbs the others a little. A box landing
  /// flat would be left with a slow spin.
  bool _pushAndGripAtOnce(
    double speedFirst,
    double speedSecond,
    double friction,
  ) {
    final first = this.first, second = this.second;
    final partingFirst = _partingSpeed(first);
    final partingSecond = _partingSpeed(second);
    final slip = _slip;
    final gripFirst = _firstGripCoupling * _gripMass;
    final gripSecond = _secondGripCoupling * _gripMass;
    // The grip always ends the slip, so it can be left out of the equations
    // for the two pushes.
    final giveFirst = first.give - _firstGripCoupling * gripFirst;
    final giveSecond = second.give - _secondGripCoupling * gripSecond;
    final coupling = _pointCoupling - _firstGripCoupling * gripSecond;
    final determinant = giveFirst * giveSecond - coupling * coupling;
    if (!_isSolvable(determinant)) return false;

    final lackFirst = speedFirst - partingFirst + gripFirst * slip;
    final lackSecond = speedSecond - partingSecond + gripSecond * slip;
    final changeFirst =
        (giveSecond * lackFirst - coupling * lackSecond) / determinant;
    final changeSecond =
        (giveFirst * lackSecond - coupling * lackFirst) / determinant;
    final gripChange =
        -slip * _gripMass - gripFirst * changeFirst - gripSecond * changeSecond;

    final pushFirst = first.push + changeFirst;
    final pushSecond = second.push + changeSecond;
    final gripAfter = grip + gripChange;
    if (pushFirst < 0 || pushSecond < 0) return false;
    if (gripAfter.abs() > friction * (pushFirst + pushSecond)) return false;
    if (isHit) {
      _energyRubbedOff -= gripChange * 0.5 * slip; // and it ends at 0
    }
    _changeBothPushes(
      changeFirst,
      changeSecond,
      partingFirst,
      partingSecond,
      speedFirst,
      speedSecond,
    );
    grip = gripAfter;
    _applyGrip(gripChange);
    return true;
  }

  /// Solves both points together, so that the bodies part at [speedFirst] and
  /// [speedSecond]. The [softnessFirst] and [softnessSecond] let them give way
  /// to the push there. Returns `false`, having changed nothing, if a point
  /// would have to pull for that.
  bool _pushBothAtOnce(
    double speedFirst,
    double speedSecond,
    double softnessFirst,
    double softnessSecond,
  ) {
    final first = this.first, second = this.second;
    final extraFirst = softnessFirst * first.give;
    final extraSecond = softnessSecond * second.give;
    final giveFirst = first.give + extraFirst;
    final giveSecond = second.give + extraSecond;
    final coupling = _pointCoupling;
    final determinant = giveFirst * giveSecond - coupling * coupling;
    if (!_isSolvable(determinant)) return false;

    final partingFirst = _partingSpeed(first);
    final partingSecond = _partingSpeed(second);
    final lackFirst = speedFirst - extraFirst * first.push - partingFirst;
    final lackSecond = speedSecond - extraSecond * second.push - partingSecond;
    final changeFirst =
        (giveSecond * lackFirst - coupling * lackSecond) / determinant;
    final changeSecond =
        (giveFirst * lackSecond - coupling * lackFirst) / determinant;
    if (first.push + changeFirst < 0) return false;
    if (second.push + changeSecond < 0) return false;
    _changeBothPushes(
      changeFirst,
      changeSecond,
      partingFirst,
      partingSecond,
      partingFirst + changeFirst * first.give + changeSecond * coupling,
      partingSecond + changeSecond * second.give + changeFirst * coupling,
    );
    return true;
  }

  bool _isSolvable(double determinant) =>
      determinant > 1e-9 * first.give * second.give;

  /// Applies changes to both pushes that take the parting speeds from what
  /// they were `Before` to what they are `After`.
  void _changeBothPushes(
    double changeFirst,
    double changeSecond,
    double firstBefore,
    double secondBefore,
    double firstAfter,
    double secondAfter,
  ) {
    if (isHit) {
      _energyTaken -=
          0.5 *
          (changeFirst * (firstBefore + firstAfter) +
              changeSecond * (secondBefore + secondAfter));
    }
    _changePush(first, changeFirst);
    _changePush(second, changeSecond);
  }

  void _changePush(_ContactPoint point, double change) {
    point.push += change;
    if (point.push > point.hardestPush) point.hardestPush = point.push;
    _applyPush(point, change);
  }

  /// Whether the bodies are to bounce apart in this step.
  bool get bounces =>
      first.bounceSpeed > 0 && first.hardestPush > 0 ||
      hasTwoPoints && second.bounceSpeed > 0 && second.hardestPush > 0;

  /// Works out how much energy the bounce may return: of what the pushes took
  /// the share that restitution leaves, and what friction took.
  void startBounce() {
    _energyTaken =
        math.max(0, _energyTaken) * _restitution * _restitution +
        math.max(0, _energyRubbedOff);
  }

  /// Lets the bodies part at their bounce speed at the points that were
  /// pushed. One that was only close is left alone.
  void bounce(double friction) {
    if (hasTwoPoints && first.hardestPush > 0 && second.hardestPush > 0) {
      final speedFirst = first.bounceSpeed, speedSecond = second.bounceSpeed;
      if (friction > 0 &&
          _pushAndGripAtOnce(speedFirst, speedSecond, friction)) {
        return;
      }
      if (_pushBothAtOnce(speedFirst, speedSecond, 0, 0)) {
        if (friction > 0) _changeGrip(friction);
        return;
      }
    }
    _bounceAt(first);
    if (hasTwoPoints) _bounceAt(second);
    if (friction > 0) _changeGrip(friction);
  }

  void _bounceAt(_ContactPoint point) {
    if (point.hardestPush == 0) return;
    final speed = _partingSpeed(point);
    var wanted = point.bounceSpeed;
    if (isHit && hasTwoPoints && wanted > speed) {
      // Two corners that hit one after the other don't both get back all the
      // speed they came with: that would be more energy than there was.
      final affordable =
          speed * speed + 2 * math.max(0, _energyTaken) * point.give;
      wanted = math.min(wanted, math.sqrt(affordable));
    }
    final push = math.max(0.0, point.push + (wanted - speed) * point.mass);
    final change = push - point.push;
    if (isHit) _energyTaken -= change * (speed + 0.5 * change * point.give);
    _changePush(point, change);
  }
}

/// How contacts undo an overlap over several parts of a step: like a spring
/// with a strong damper, so that a stack comes to rest instead of trembling.
final class _Softness(final double partsPerFrame) {
  /// How often the spring would swing in a frame, and how much stronger its
  /// damper is than it takes to keep it from swinging at all.
  static const double _turnsPerFrame = 1, _damping = 10;

  /// The speed an overlap is undone with, per pixel of it: between bodies
  /// that both move, and against one that can't be moved.
  final double rate = _rateOf(_turnsPerFrame, partsPerFrame);
  final double rateOnFixed = _rateOf(2 * _turnsPerFrame, partsPerFrame);

  /// How much a contact gives way to its push, relative to
  /// [_ContactPoint.give].
  final double give = 1 / _firmness(partsPerFrame);

  /// The same for one point alone: how much of the push needed it gets, and
  /// how much of the push it had it loses.
  final double massShare = 1 - 1 / (1 + _firmness(partsPerFrame));
  final double pushShareLost = 1 / (1 + _firmness(partsPerFrame));

  static double _rateOf(double turnsPerFrame, double partsPerFrame) {
    final stiffness = 2 * math.pi * turnsPerFrame;
    return stiffness / (2 * _damping + stiffness / partsPerFrame);
  }

  static double _firmness(double partsPerFrame) {
    final stiffness = 2 * math.pi * _turnsPerFrame / partsPerFrame;
    return stiffness * (2 * _damping + stiffness);
  }
}

/// [value], no further than [limit] from zero.
@pragma('vm:prefer-inline')
double _within(double limit, double value) =>
    math.max(-limit, math.min(limit, value));

/// The radius at which friction turns [particle], or `0` if it can't.
///
/// The particles of a soft body don't turn one by one. If they did they would
/// roll like little wheels, and nothing could hold the body in its place.
double _turningRadius(Flut5PhysicsParticle particle) =>
    particle.softBody == null ? particle.radius : 0;

/// How much a push off-center changes [body]'s spin: `1 / moment of
/// inertia`, or `0` when it must not turn — outside
/// [PhysicsRotationMode.physical], for static bodies, and for particles
/// without a [_turningRadius]. Particles count as solid discs (`½·m·r²`).
double _inverseInertia(Flut5PhysicsRigidBody body, PhysicsRotationMode mode) {
  if (mode != .physical) return 0;
  if (body is Flut5PhysicsParticle) {
    if (body.isStatic) return 0;
    final radius = _turningRadius(body);
    return radius > 0 ? 2 * body.inverseMass / (radius * radius) : 0;
  }
  if (body is Flut5PhysicsPolygon) {
    return body.isStatic ? 0 : 1 / body.momentOfInertia;
  }
  return 0;
}
