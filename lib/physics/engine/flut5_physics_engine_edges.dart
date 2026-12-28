part of 'flut5_physics_engine.dart';

/// The window-edge side of [Flut5PhysicsEngine]: the window's edges as walls
/// particles bounce off. (Polygons hitting them are in the polygons part.)
mixin _PhysicsEdges {
  // Provided by Flut5PhysicsEngine and its other parts.
  List<Flut5PhysicsParticle> get _particles;
  _ParticleState get _state;
  Size Function()? get _windowSize;
  Flut5Vector get gravity;
  PhysicsRotationMode get rotationMode;
  double get friction;
  Float64List get _stepStartX;
  Float64List get _stepStartY;

  /// Where the enabled window edges are now, or `null` before the window
  /// has a size. A disabled edge sits at infinity, so nothing ever crosses
  /// it.
  _WindowLimits? _windowLimits() {
    final size = _windowSize?.call();
    if (size == null || size.isEmpty) return null;
    return (
      left: _boundsLeft ? 0.0 : double.negativeInfinity,
      top: _boundsTop ? 0.0 : double.negativeInfinity,
      right: _boundsRight ? size.width : double.infinity,
      bottom: _boundsBottom ? size.height : double.infinity,
    );
  }

  bool _boundsLeft = false;
  bool _boundsTop = false;
  bool _boundsRight = false;
  bool _boundsBottom = false;

  /// Makes particles bounce off the edges of the window. Off by default.
  ///
  /// Called with no arguments it enables all four edges; pass `false` for an
  /// edge to leave it open, so particles fly out through it. The switches
  /// follow Flutter's `EdgeInsets`:
  ///
  /// * [all] switches every edge at once, like `EdgeInsets.all`.
  /// * [vertical] switches the top and bottom edges together and
  ///   [horizontal] the left and right ones, like `EdgeInsets.symmetric`.
  ///   As there, the name is the axis the edges sit on, not the direction
  ///   the wall runs: `vertical` is the floor and ceiling.
  /// * [left], [top], [right] and [bottom] switch one edge, like
  ///   `EdgeInsets.only`.
  ///
  /// The most specific switch wins: a named edge overrides its axis, and an
  /// axis overrides [all].
  ///
  /// ```dart
  /// physicsEngine.windowBoundsCollision();              // closed box
  /// physicsEngine.windowBoundsCollision(all: false);    // no walls
  /// physicsEngine.windowBoundsCollision(top: false);    // open-top box
  /// physicsEngine.windowBoundsCollision(all: false, bottom: true); // floor only
  /// physicsEngine.windowBoundsCollision(horizontal: false); // floor + ceiling
  /// physicsEngine.windowBoundsCollision(vertical: false);   // side walls
  /// physicsEngine.windowBoundsCollision(vertical: false, bottom: true);
  ///                                         // side walls + floor, open top
  /// ```
  ///
  /// Each call replaces the previous selection. A particle's edge — its
  /// `radius` away from its center — is what touches the wall, and how much
  /// speed survives the bounce is [windowBoundsRestitution]. Turn the walls
  /// off again with [noWindowBoundsCollision].
  void windowBoundsCollision({
    bool all = true,
    bool? vertical,
    bool? horizontal,
    bool? left,
    bool? top,
    bool? right,
    bool? bottom,
  }) {
    _boundsLeft = left ?? horizontal ?? all;
    _boundsTop = top ?? vertical ?? all;
    _boundsRight = right ?? horizontal ?? all;
    _boundsBottom = bottom ?? vertical ?? all;
  }

  /// Turns off every window edge, same as `windowBoundsCollision(all: false)`.
  void noWindowBoundsCollision() => windowBoundsCollision(all: false);

  double _windowBoundsRestitution = 1.0;

  /// How bouncy the window edges are: the share of a particle's speed into
  /// a wall that it keeps, reversed, after hitting it. `1` (default) bounces
  /// back at full speed, `0.5` at half, `0` stops dead against the wall;
  /// above `1` every bounce adds energy. Must be >= 0. Sketches usually set
  /// it with `windowBoundsRestitution(e)`.
  double get windowBoundsRestitution => _windowBoundsRestitution;
  set windowBoundsRestitution(double restitution) {
    if (restitution < 0) {
      throw ArgumentError.value(
        restitution,
        'restitution',
        'Restitution must be >= 0',
      );
    }
    _windowBoundsRestitution = restitution;
  }

  /// Bounces every particle that crossed an enabled window edge this frame.
  ///
  /// The overshoot is mirrored back inside (scaled by the restitution), not
  /// clamped onto the wall: clamping drops the part of the step spent past
  /// the wall, so under gravity a ball with restitution `1` would sink lower
  /// every bounce. A particle reaching a wall with no more speed than one
  /// frame of gravity toward it is resting on it — it stops there instead of
  /// hopping in place forever.
  ///
  /// In a corner both edges stop the particle before either rubs on it. The
  /// first one would otherwise grip a surface the second is about to stop
  /// anyway, and a ball pressed into a corner would never stop turning.
  ///
  /// A particle wider than the window stays in the middle. It can't leave one
  /// wall without hitting the other, and would jump between them.
  @pragma('vm:unsafe:no-bounds-checks')
  @_standsAlone
  void _collideWindowBounds() {
    final limits = _enabledLimits();
    if (limits == null) return;
    final (:left, :top, :right, :bottom) = limits;
    final state = _state, count = _state.count;
    final x = state.x, y = state.y, radius = state.radius;
    for (var i = 0; i < count; i++) {
      final itsRadius = radius[i];
      // Most particles are nowhere near an edge.
      if (x[i] >= left + itsRadius &&
          x[i] <= right - itsRadius &&
          y[i] >= top + itsRadius &&
          y[i] <= bottom - itsRadius) {
        continue;
      }
      if (state.inverseMass[i] == 0) continue;
      if (state.rest[i] == _ParticleState.isAsleep) continue;
      final isLoose = state.softBody[i] == _ParticleState.isLoose;
      final particle = _atEdge
        ..x = x[i]
        ..y = y[i]
        ..speedX = state.speedX[i]
        ..speedY = state.speedY[i]
        ..spin = state.spin[i]
        ..radius = itsRadius;
      _bounceInside(particle, limits, isLoose: isLoose);
      x[i] = particle.x;
      y[i] = particle.y;
      state.speedX[i] = particle.speedX;
      state.speedY[i] = particle.speedY;
      state.spin[i] = particle.spin;
      if (isLoose || rotationMode != .physical) continue;
      if (particle.sideHit > 0) {
        _holdSoftParticle(i, .left, friction * particle.sideHit);
      }
      if (particle.flatHit > 0) {
        _holdSoftParticle(i, .top, friction * particle.flatHit);
      }
    }
  }

  /// [_collideWindowBounds] for particles whose numbers aren't in the engine's
  /// lists.
  void _keepLoneParticlesInside() {
    final limits = _enabledLimits();
    if (limits == null) return;
    final (:left, :top, :right, :bottom) = limits;
    for (var i = 0; i < _particles.length; i++) {
      final lone = _particles[i];
      final position = lone.position, radius = lone.radius;
      final x = position.x, y = position.y;
      if (x >= left + radius &&
          x <= right - radius &&
          y >= top + radius &&
          y <= bottom - radius) {
        continue;
      }
      if (lone.isStatic || lone.isSleeping) continue;
      final velocity = lone.velocity;
      final particle = _atEdge
        ..x = x
        ..y = y
        ..speedX = velocity.x
        ..speedY = velocity.y
        ..spin = lone.angularVelocity
        ..radius = radius;
      _bounceInside(particle, limits, isLoose: true);
      position
        ..x = particle.x
        ..y = particle.y;
      velocity
        ..x = particle.speedX
        ..y = particle.speedY;
      lone.angularVelocity = particle.spin;
    }
  }

  /// [_windowLimits], or `null` if every edge is off.
  _WindowLimits? _enabledLimits() =>
      _boundsLeft || _boundsTop || _boundsRight || _boundsBottom
      ? _windowLimits()
      : null;

  /// The particle that is being bounced off the window's edges.
  final _ParticleAtEdge _atEdge = _ParticleAtEdge();

  /// Bounces [particle] off each window edge it is past. A loose one, not part
  /// of a soft body, then rubs on them.
  void _bounceInside(
    _ParticleAtEdge particle,
    _WindowLimits limits, {
    required bool isLoose,
  }) {
    final (:left, :top, :right, :bottom) = limits;
    // A particle touches an edge when its center is one radius away.
    final radius = particle.radius;
    var sideEdge = _WindowEdge.left, flatEdge = _WindowEdge.top;
    var sideHit = 0.0, flatHit = 0.0;
    if (left + radius > right - radius) {
      particle
        ..x = (left + right) / 2
        ..speedX = 0;
    } else if (particle.x < left + radius) {
      sideHit = _bounceOffEdge(particle, .left, left + radius);
    } else if (particle.x > right - radius) {
      sideEdge = .right;
      sideHit = _bounceOffEdge(particle, .right, right - radius);
    }
    if (top + radius > bottom - radius) {
      particle
        ..y = (top + bottom) / 2
        ..speedY = 0;
    } else if (particle.y < top + radius) {
      flatHit = _bounceOffEdge(particle, .top, top + radius);
    } else if (particle.y > bottom - radius) {
      flatEdge = .bottom;
      flatHit = _bounceOffEdge(particle, .bottom, bottom - radius);
    }
    particle
      ..sideHit = sideHit
      ..flatHit = flatHit;
    if (!isLoose || rotationMode != .physical) return;
    if (sideHit > 0) _rubAgainstEdge(particle, sideEdge, sideHit);
    if (flatHit > 0) _rubAgainstEdge(particle, flatEdge, flatHit);
  }

  /// Bounces [particle], which is past [edge], back inside. It touches the
  /// edge when its center is at [touching]. Returns how much its speed toward
  /// the edge changed, for friction.
  double _bounceOffEdge(
    _ParticleAtEdge particle,
    _WindowEdge edge,
    double touching,
  ) {
    final isSide = edge.axis == 0, outward = edge.outward;
    final position = isSide ? particle.x : particle.y;
    final speed = isSide ? particle.speedX : particle.speedY;
    final outwardSpeed = speed * outward;
    final outwardGravity = (isSide ? gravity.x : gravity.y) * outward;

    // Already heading back inside, e.g. the window shrank past it.
    var newPosition = touching, newSpeed = speed, change = 0.0;
    if (outwardSpeed > outwardGravity && outwardSpeed > 0) {
      // Mirror the overshoot back inside, but never by more than this
      // frame's movement, so a particle a resize left far outside isn't
      // flung deep into the window.
      final restitution = _windowBoundsRestitution;
      final overshoot = (position - touching) * outward;
      final bounceBack = math.min(overshoot, outwardSpeed) * restitution;
      newPosition = touching - bounceBack * outward;
      newSpeed = -speed * restitution;
      change = outwardSpeed * (1 + restitution);
    } else if (outwardSpeed > 0) {
      // No faster than one frame of gravity: it is resting on the edge.
      newSpeed = 0;
      change = outwardSpeed;
    }
    if (isSide) {
      particle
        ..x = newPosition
        ..speedX = newSpeed;
    } else {
      particle
        ..y = newPosition
        ..speedY = newSpeed;
    }
    return change;
  }

  /// Friction between [particle] and [edge], after a hit that changed its
  /// speed toward the edge by [normalSpeedChange].
  void _rubAgainstEdge(
    _ParticleAtEdge particle,
    _WindowEdge edge,
    double normalSpeedChange,
  ) {
    final radius = particle.radius;
    if (radius <= 0) return; // a point has no surface to turn
    final isSide = edge.axis == 0, spinDirection = edge.spinDirection;
    final speed = isSide ? particle.speedY : particle.speedX;

    // How fast the particle's surface slides along the edge where it
    // touches: its speed along the edge plus what its spin carries the
    // surface along.
    final slip = speed + particle.spin * radius * spinDirection;
    // A solid disc against an immovable wall: a third of the slip comes off
    // its speed, two thirds off its spin.
    final maxChange = friction * normalSpeedChange;
    final speedChange = _within(maxChange, -slip / 3);
    if (isSide) {
      particle.speedY = speed + speedChange;
    } else {
      particle.speedX = speed + speedChange;
    }
    particle.spin += 2 * spinDirection * speedChange / radius;
  }

  /// Friction between a soft body's particle [i] and [edge], which can change
  /// its speed along the edge by up to [maxChange]. If that is enough to stop
  /// it, the particle goes back to where the step began: otherwise the body's
  /// pulls would move it a bit in every step, and the body would creep.
  void _holdSoftParticle(int i, _WindowEdge edge, double maxChange) {
    final isSide = edge.axis == 0;
    final speed = isSide ? _state.speedY : _state.speedX;
    if (speed[i].abs() > maxChange) {
      speed[i] -= _within(maxChange, speed[i]);
      return;
    }
    speed[i] = 0;
    if (isSide) {
      _state.y[i] = _stepStartY[i];
    } else {
      _state.x[i] = _stepStartX[i];
    }
  }
}

/// A particle past a window edge, for as long as it takes to bounce it back.
final class _ParticleAtEdge() {
  double x = 0, y = 0, speedX = 0, speedY = 0, spin = 0, radius = 0;

  /// How much an edge at its side, and one above or below it, changed its
  /// speed toward that edge.
  double sideHit = 0, flatHit = 0;
}

/// Where the window's edges are, in canvas coordinates.
typedef _WindowLimits = ({
  double left,
  double top,
  double right,
  double bottom,
});

/// A window edge: the coordinate it blocks and which way is out through it.
enum _WindowEdge({
  /// The coordinate the edge blocks, as a vector index: `0` for x, `1` for y.
  required final int axis,

  /// `1` if leaving through this edge increases that coordinate (right,
  /// bottom), `-1` if it decreases it (left, top).
  required final double outward,
}) {
  left(axis: 0, outward: -1),
  top(axis: 1, outward: -1),
  right(axis: 0, outward: 1),
  bottom(axis: 1, outward: 1);

  /// Which way a clockwise spin moves a particle's surface along the edge
  /// where it touches: `1` toward increasing coordinates, `-1` toward
  /// decreasing. On the floor the touching surface is the bottom of the
  /// ball, which a clockwise spin moves left.
  double get spinDirection => axis == 0 ? outward : -outward;
}
