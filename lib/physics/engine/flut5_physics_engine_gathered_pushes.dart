part of 'flut5_physics_engine.dart';

/// Pushes out of deep overlaps, collected during a collision pass and applied
/// together at its end.
///
/// A body that overlaps a neighbor a little is pushed clear of it on the
/// spot. At the bottom of a deep pile that goes wrong: a body overlaps many
/// neighbors, deeply, and moving it all the way for one of them shoves it
/// into the next, so the pushes add up and it jumps back and forth. There
/// they are gathered here instead. By the end of the pass opposite pushes
/// have cancelled out, and [share] keeps the ones that point the same way
/// from adding up.
///
/// Holds one kind of body; index i is the body's place in the engine's list.
final class _GatheredPushes({
  /// How many pushes may add up in full. A body with more contacts than this
  /// gets the same share of each, so that they come to this many together.
  /// A single overlap is always undone whole.
  required final double fullPushes,
}) {
  /// What each body's pushes add up to. Whoever moves the bodies by them
  /// sets them back to zero.
  Float64List x = Float64List(0), y = Float64List(0), z = Float64List(0);

  /// How many bodies each one overlaps in this pass, deeply or not.
  Int32List contacts = Int32List(0);

  /// How much of its pushes each body moves by, once [workOutShares] ran.
  Float64List share = Float64List(0);

  /// Whether anything was gathered in this pass.
  bool isNotEmpty = false;

  /// Starts a pass over [count] bodies.
  void start(int count) {
    isNotEmpty = false;
    if (contacts.length >= count) {
      contacts.fillRange(0, count, 0);
      return;
    }
    final capacity = count * 2;
    x = _NumberLists.doubles(capacity);
    y = _NumberLists.doubles(capacity);
    z = _NumberLists.doubles(capacity);
    contacts = _NumberLists.integers(capacity);
    share = _NumberLists.doubles(capacity);
  }

  /// Adds a push that would undo one of [body]'s overlaps.
  @pragma('vm:prefer-inline')
  void add(int body, double pushX, double pushY, double pushZ) {
    x[body] += pushX;
    y[body] += pushY;
    z[body] += pushZ;
    isNotEmpty = true;
  }

  /// Fills [share] for the first [count] bodies from their [contacts].
  void workOutShares(int count) {
    final contacts = this.contacts, share = this.share;
    for (var body = 0; body < count; body++) {
      share[body] = math.min(1.0, fullPushes / contacts[body]);
    }
  }
}

/// The walls beside particles — window edges and static polygons — that
/// pushes must not move them into. Wall i stands beside the particle at
/// `particle[i]`.
final class _NearbyWalls() {
  /// How close counts as beside, in radii of the particle: pushes seldom move
  /// one further than its own radius.
  static const double reachInRadii = 2;

  Int32List particle = Int32List(0);

  /// How many window edges there are.
  static const int windowEdges = 4;

  /// Which wall it is: a window edge by its place in [_WindowEdge], or a
  /// polygon by its place in the engine's list plus [windowEdges].
  Int32List wall = Int32List(0);

  /// Which way is out of the wall, as a unit vector.
  Float64List normalX = Float64List(0), normalY = Float64List(0);

  /// How far back the particle's center may go: the least it may measure
  /// along the normal, from the world's origin.
  Float64List limit = Float64List(0);

  int count = 0;

  /// Adds a wall beside the particle at [index], which is at ([x], [y]) and
  /// touches the wall when it measures [touchesAt] along the normal. One that
  /// is in the wall already may stay as deep as it is: pushing it out is for
  /// the collision with the wall, which has to find it there.
  void add(
    int index,
    double x,
    double y,
    double outX,
    double outY,
    double touchesAt,
    int number,
  ) {
    final wall = count++;
    if (wall == particle.length) _grow(wall);
    particle[wall] = index;
    this.wall[wall] = number;
    normalX[wall] = outX;
    normalY[wall] = outY;
    limit[wall] = math.min(touchesAt, outX * x + outY * y);
  }

  void _grow(int count) {
    final capacity = math.max(32, count * 2);
    particle = _NumberLists.integers(capacity)..setAll(0, particle);
    wall = _NumberLists.integers(capacity)..setAll(0, wall);
    normalX = _NumberLists.doubles(capacity)..setAll(0, normalX);
    normalY = _NumberLists.doubles(capacity)..setAll(0, normalY);
    limit = _NumberLists.doubles(capacity)..setAll(0, limit);
  }

  /// Moves the particles that are past their limit back to it.
  void holdBack(Float64List positionX, Float64List positionY) {
    for (var wall = 0; wall < count; wall++) {
      final index = particle[wall];
      final outX = normalX[wall], outY = normalY[wall];
      final tooFar =
          limit[wall] - (outX * positionX[index] + outY * positionY[index]);
      if (tooFar <= 0) continue;
      positionX[index] += outX * tooFar;
      positionY[index] += outY * tooFar;
    }
  }
}
