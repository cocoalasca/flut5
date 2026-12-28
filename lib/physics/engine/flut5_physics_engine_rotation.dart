part of 'flut5_physics_engine.dart';

/// How particles turn. Set it with [Flut5PhysicsEngine.rotationMode]; draw a
/// particle turned with `rotate(p.angle)`.
enum PhysicsRotationMode() {
  /// Particles never turn: the engine leaves `angle` and `angularVelocity`
  /// alone, and nothing has friction. The cheapest.
  none,

  /// Particles spin as if rolling along a floor below them, smoothed like the
  /// classic sketch trick (`angleV += vel.x * 0.002; angleV *= 0.95`): each
  /// frame their angular velocity keeps [Flut5PhysicsEngine.cosmeticSpinDecay]
  /// of itself (95% by default) and takes the rest from the rolling spin for
  /// their horizontal speed (`velocity.x / radius`) times
  /// [Flut5PhysicsEngine.cosmeticSpinScale]. Spin lags speed a little, eases
  /// through bounces and coasts to a stop when they do. A few operations per
  /// particle — but it's only a look: spin never changes how they move, and
  /// they spin in mid-air too.
  cosmetic,

  /// Real rotation, the default. Friction where a particle touches another particle or a
  /// window edge turns it, and its spin pushes back: sliding balls start
  /// rolling, grazing hits set both spinning, and a spinning ball kicks
  /// sideways when it lands. Particles are solid discs; how hard surfaces
  /// grip is [Flut5PhysicsEngine.friction]. Costs a little extra per contact.
  ///
  /// The particles of a soft body don't turn one by one. Friction only slows
  /// them, and so holds the body in its place or makes it roll as a whole.
  physical,
}

/// The rotation side of [Flut5PhysicsEngine]: the rotation mode and, for
/// [PhysicsRotationMode.physical], the friction at contacts that turns
/// particles (applied by `_rubParticles` and `_rubAgainstEdge`).
///
/// Every contact works the same way. Friction acts on the *slip*: how fast
/// the two surfaces slide past each other where they touch, from both the
/// particles' speed and their spin. It pushes against the slip, at most
/// [friction] times as hard as the hit pushed the particles apart, and the
/// push both slows the particle and turns it. A solid disc rubbing on a wall
/// gives up a third of the slip from its speed and two thirds from its spin
/// — once the slip is gone it rolls.
mixin _PhysicsRotation {
  /// How particles turn: real rotation from friction
  /// ([PhysicsRotationMode.physical], default), a rolling look
  /// ([PhysicsRotationMode.cosmetic]), or not at all
  /// ([PhysicsRotationMode.none]).
  PhysicsRotationMode rotationMode = .physical;

  double _cosmeticSpinScale = 0.5;

  /// How fast particles spin in [PhysicsRotationMode.cosmetic], as a share of
  /// the rolling spin for their speed (`velocity.x / radius`). `0.5`
  /// (default) spins at half the rolling rate — the calmer look of the
  /// classic sketch trick at typical ball sizes; `1` rolls exactly, with no
  /// visible slip. For the classic trick's exact look at one size, use
  /// `0.04 * radius`. Must be >= 0.
  double get cosmeticSpinScale => _cosmeticSpinScale;
  set cosmeticSpinScale(double scale) {
    if (scale < 0) {
      throw ArgumentError.value(scale, 'scale', 'Must be >= 0');
    }
    _cosmeticSpinScale = scale;
  }

  double _cosmeticSpinDecay = 0.95;

  /// How much of its spin a particle keeps each frame in
  /// [PhysicsRotationMode.cosmetic]; the rest comes from its speed (see
  /// [cosmeticSpinScale]). `0.95` (default) lags speed a little and coasts to
  /// a stop over about a second; `0` snaps straight to the rolling spin;
  /// closer to `1` lags and coasts longer, and `1` never changes the spin.
  /// Must be between 0 and 1.
  double get cosmeticSpinDecay => _cosmeticSpinDecay;
  set cosmeticSpinDecay(double decay) {
    if (decay < 0 || decay > 1) {
      throw ArgumentError.value(decay, 'decay', 'Must be between 0 and 1');
    }
    _cosmeticSpinDecay = decay;
  }

  double _friction = 0.5;

  /// How hard surfaces grip each other in [PhysicsRotationMode.physical]:
  /// the friction at a contact is at most this many times as strong as the
  /// hit. `0` is ice — nothing turns — and higher values grip harder.
  /// Defaults to `0.5`; must be >= 0. Unused in the other modes, so
  /// collisions there stay frictionless.
  double get friction => _friction;
  set friction(double friction) {
    if (friction < 0) {
      throw ArgumentError.value(friction, 'friction', 'Must be >= 0');
    }
    _friction = friction;
  }
}
