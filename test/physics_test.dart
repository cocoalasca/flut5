import 'dart:developer' show reachabilityBarrier;
import 'dart:math' as math;
import 'dart:ui' show Size;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:flut5/flut5.dart';

/// A stretched horizontal spring: particles 100 apart, resting at 50.
(Flut5Engine, Flut5PhysicsSpring) stretchedSpring({double k = 0.1}) {
  final e = Flut5Engine()..springConstant(k);
  final a = e.physicsEngine.createParticle(0, 0);
  final b = e.physicsEngine.createParticle(100, 0);
  final s = e.physicsEngine.createSpring(a, b)..restLength = 50;
  return (e, s);
}

/// An engine whose window is 200 × 100.
Flut5Engine windowed() =>
    Flut5Engine()
      ..environment = const SketchEnvironment().withSize(const Size(200, 100));

/// Waits until what nothing refers to any more has been freed.
Future<void> collectGarbage() async {
  final enough = reachabilityBarrier + 3;
  final waste = <List<int>>[];
  while (reachabilityBarrier < enough) {
    await Future<void>.delayed(Duration.zero);
    waste.add(List.filled(30000, 0));
    if (waste.length > 100) waste.clear();
  }
}

/// Runs [world] for [updates] updates and returns how far [bodies] moved per
/// update on the way: on average, and at most in one update. Measured from
/// where they are, not from their `velocity`: a push out of an overlap moves
/// a body without changing that.
({double average, double most}) movementOf(
  Flut5PhysicsEngine world,
  Iterable<Flut5PhysicsRigidBody> bodies, {
  int updates = 120,
}) {
  var sum = 0.0, most = 0.0;
  for (var i = 0; i < updates; i++) {
    final before = [for (final body in bodies) (body, body.x, body.y)];
    world.update();
    for (final (body, x, y) in before) {
      final moved = math.sqrt(
        (body.x - x) * (body.x - x) + (body.y - y) * (body.y - y),
      );
      sum += moved;
      most = math.max(most, moved);
    }
  }
  return (average: sum / (updates * bodies.length), most: most);
}

/// The average position of [body]'s particles.
({double x, double y}) middleOf(Flut5PhysicsSoftBody body) {
  var x = 0.0, y = 0.0;
  for (final particle in body.particles) {
    x += particle.x / body.particles.length;
    y += particle.y / body.particles.length;
  }
  return (x: x, y: y);
}

/// Creates [count] particles in a row from ([x], [y]) to the right, each one
/// linked to the next by a spring.
List<Flut5PhysicsParticle> createChain(
  Flut5PhysicsEngine world,
  double x,
  double y, {
  int count = 10,
}) {
  final nodes = <Flut5PhysicsParticle>[];
  for (var i = 0; i < count; i++) {
    final node = world.createParticle(x + 30 * i, y)
      ..radius = 15
      ..damping = 0.98;
    if (nodes.isNotEmpty) {
      world.createSpring(nodes.last, node).restLength = 30;
    }
    nodes.add(node);
  }
  return nodes;
}

/// Steps [world] by [updates] updates.
void run(Flut5PhysicsEngine world, int updates) {
  for (var i = 0; i < updates; i++) {
    world.update();
  }
}

/// A world of 800 × 600 pixels with walls and a floor, open at the top,
/// where nothing bounces.
Flut5PhysicsEngine openBox() {
  final sketch = Flut5Engine()
    ..environment = const SketchEnvironment().withSize(const Size(800, 600))
    ..windowBoundsCollision(top: false)
    ..windowBoundsRestitution(0)
    ..particleRestitution(0);
  return sketch.physicsEngine
    ..setGravity(0.3)
    ..friction = 0.8
    ..polygonRestitution = 0;
}

void main() {
  group('Flut5PhysicsParticle', () {
    test('starts at x, y at rest with unit mass', () {
      final p = Flut5PhysicsParticle(10, 20);
      expect(p.x, 10.0);
      expect(p.y, 20.0);
      expect(p.velocity.length, 0.0);
      expect(p.mass, 1.0);
    });

    test('applyForce divides by mass and leaves the force untouched', () {
      final p = Flut5PhysicsParticle(0, 0)..mass = 2;
      final f = Flut5Vector(4, -2);
      p.applyForce(f);
      expect(p.acceleration.x, 2.0);
      expect(p.acceleration.y, -1.0);
      expect(f.x, 4.0);
    });

    test('euler adds gravity, integrates and resets acceleration', () {
      final p = Flut5PhysicsParticle(0, 0);
      p.applyForce(Flut5Vector(1, 0));
      p.euler(Flut5Vector(0, 2));
      expect(p.velocity.x, 1.0);
      expect(p.velocity.y, 2.0);
      expect(p.position.x, 1.0);
      expect(p.position.y, 2.0);
      expect(p.acceleration.length, 0.0);
    });

    test('updatePhysics integrates and clears acceleration', () {
      final p = Flut5PhysicsParticle(0, 0)..damping = 0.5;
      p.applyForce(Flut5Vector(2, 0));
      p.updatePhysics(Flut5PhysicsEngine());
      expect(p.velocity.x, 1.0);
      expect(p.x, 1.0);
      expect(p.acceleration.length, 0.0);
    });
  });

  group('Flut5PhysicsEngine', () {
    test('createPhysicsParticle registers and returns a live reference', () {
      final e = Flut5Engine();
      final p = e.physicsEngine.createParticle(5, 5);
      expect(e.physicsEngine.bodies, [p]);
      p.velocity.x = 3; // local edit
      e.physicsEngine.update(); // global pass sees it
      expect(p.x, 8.0);
    });

    test('particles lists particles; both lists are read-only', () {
      final e = Flut5Engine();
      e.physicsEngine.createParticle(0, 0);
      expect(e.physicsEngine.particles, hasLength(1));
      expect(() => e.physicsEngine.bodies.clear(), throwsUnsupportedError);
      expect(() => e.physicsEngine.particles.clear(), throwsUnsupportedError);
    });

    test('removePhysicsBody stops stepping that body', () {
      final e = Flut5Engine();
      final a = e.physicsEngine.createParticle(0, 0)..velocity.x = 1;
      final b = e.physicsEngine.createParticle(0, 0)..velocity.x = 1;
      expect(e.physicsEngine.remove(a), isTrue);
      e.physicsEngine.update();
      expect(a.x, 0.0);
      expect(b.x, 1.0);
    });

    test('clear empties both lists', () {
      final e = Flut5Engine();
      e.physicsEngine
        ..createParticle(0, 0)
        ..createParticle(1, 1);
      e.physicsEngine.clear();
      expect(e.physicsEngine.bodies, isEmpty);
      expect(e.physicsEngine.particles, isEmpty);
    });

    test('remove drops a particle from particles too', () {
      final e = Flut5Engine();
      final p = e.physicsEngine.createParticle(0, 0);
      e.physicsEngine.remove(p);
      expect(e.physicsEngine.particles, isEmpty);
    });

    test('gravity pulls every particle equally regardless of mass', () {
      final e = Flut5Engine();
      e.physicsEngine.gravity = Flut5Vector(0, 0.5);
      final light = e.physicsEngine.createParticle(0, 0);
      final heavy = e.physicsEngine.createParticle(0, 0)..mass = 10;
      e.physicsEngine.update();
      e.physicsEngine.update();
      expect(light.velocity.y, 1.0);
      expect(light.y, 1.5);
      expect(heavy.y, light.y);
    });

    test('setGravity sets a straight-down vector', () {
      final physics = Flut5Engine().physicsEngine
        ..gravity = Flut5Vector(0.3, 0.1);
      physics.setGravity(0.4);
      expect(physics.gravity.x, 0.0);
      expect(physics.gravity.y, 0.4);
    });

    test('gravity defaults to zero', () {
      expect(Flut5Engine().physicsEngine.gravity.length, 0.0);
    });

    test('timing defaults to beforeDraw', () {
      expect(
        Flut5Engine().physicsEngine.updateTiming,
        PhysicsUpdateTiming.beforeDraw,
      );
    });

    test('spring + particle settle toward rest', () {
      final e = Flut5Engine()..springConstant(0.1);
      final rest = Flut5Vector(100, 100);
      final p = e.physicsEngine.createParticle(150, 100)..damping = 0.9;
      for (var i = 0; i < 300; i++) {
        p.applyForce(e.springForce(p.position, rest));
        e.physicsEngine.update();
      }
      expect(p.x, closeTo(100, 0.01));
    });
  });

  group('Flut5PhysicsSpring', () {
    test('createSpring registers it with rest = initial distance', () {
      final e = Flut5Engine();
      final a = e.physicsEngine.createParticle(0, 0);
      final b = e.physicsEngine.createParticle(30, 40);
      final s = e.physicsEngine.createSpring(a, b);
      expect(s.restLength, 50.0);
      expect(e.physicsEngine.springs, [s]);
      expect(e.physicsEngine.bodies, [a, b, s]);
    });

    test('a spring at rest length exerts no force', () {
      final e = Flut5Engine();
      final a = e.physicsEngine.createParticle(0, 0);
      final b = e.physicsEngine.createParticle(100, 0);
      e.physicsEngine.createSpring(a, b);
      e.physicsEngine.update();
      expect(a.x, 0.0);
      expect(b.x, 100.0);
    });

    test('stretched spring pulls both ends together in the same step', () {
      final (e, s) = stretchedSpring();
      e.physicsEngine.update();
      // k * stretch = 0.1 * 50 = 5, applied before integration.
      expect(s.a.velocity.x, 5.0);
      expect(s.b.velocity.x, -5.0);
      expect(s.a.x, 5.0);
      expect(s.b.x, 95.0);
    });

    test('compressed spring pushes the ends apart', () {
      final (e, s) = stretchedSpring();
      s.restLength = 150;
      e.physicsEngine.update();
      expect(s.a.velocity.x, lessThan(0));
      expect(s.b.velocity.x, greaterThan(0));
    });

    test('heavier particle moves less', () {
      final (e, s) = stretchedSpring();
      s.b.mass = 5;
      e.physicsEngine.update();
      expect(s.a.velocity.x, 5.0);
      expect(s.b.velocity.x, -1.0);
    });

    test('own k overrides the global; null follows it', () {
      final (e, s) = stretchedSpring();
      expect(s.effectiveK(e.physicsEngine), 0.1);
      e.springConstant(0.2);
      expect(s.effectiveK(e.physicsEngine), 0.2);
      s.k = 0.02;
      e.physicsEngine.update();
      expect(s.a.velocity.x, closeTo(1.0, 1e-12));
    });

    test('coincident particles are skipped, not NaN', () {
      final e = Flut5Engine();
      final a = e.physicsEngine.createParticle(10, 10);
      final b = e.physicsEngine.createParticle(10, 10);
      e.physicsEngine.createSpring(a, b).restLength = 5;
      e.physicsEngine.update();
      expect(a.x, 10.0);
      expect(b.y, 10.0);
    });

    test('removing a particle removes its springs', () {
      final (e, s) = stretchedSpring();
      final c = e.physicsEngine.createParticle(0, 50);
      final other = e.physicsEngine.createSpring(s.b, c);
      e.physicsEngine.remove(s.a);
      expect(e.physicsEngine.springs, [other]);
      expect(e.physicsEngine.bodies, isNot(contains(s)));
    });

    test('remove and clear handle springs', () {
      final (e, s) = stretchedSpring();
      expect(e.physicsEngine.remove(s), isTrue);
      expect(e.physicsEngine.springs, isEmpty);
      expect(e.physicsEngine.particles, hasLength(2));
      e.physicsEngine
        ..createSpring(s.a, s.b)
        ..clear();
      expect(e.physicsEngine.springs, isEmpty);
      expect(e.physicsEngine.bodies, isEmpty);
    });

    test('many removals keep creation order and drop springs at once', () {
      final e = Flut5Engine();
      final world = e.physicsEngine;
      final ps = [
        for (var i = 0; i < 10; i++) world.createParticle(i * 1.0, 0),
      ];
      final links = [
        for (var i = 0; i + 1 < ps.length; i++)
          world.createSpring(ps[i], ps[i + 1]),
      ];
      for (var i = 0; i < ps.length; i += 2) {
        expect(world.remove(ps[i]), isTrue);
      }
      expect(world.remove(ps[0]), isFalse); // already removed
      // Every spring touched a removed particle, so all of them are gone.
      expect(world.remove(links[3]), isFalse);
      expect(world.springs, isEmpty);
      expect(world.particles, [for (var i = 1; i < 10; i += 2) ps[i]]);
      expect(world.bodies, [for (var i = 1; i < 10; i += 2) ps[i]]);
    });

    test('a spring made after its particle was removed stays registered', () {
      final e = Flut5Engine();
      final world = e.physicsEngine;
      final a = world.createParticle(0, 0);
      final b = world.createParticle(10, 0);
      world.remove(a);
      final s = world.createSpring(a, b);
      expect(world.springs, [s]);
      expect(world.remove(s), isTrue);
    });

    test('a spring also pulls on a particle that the engine does not have', () {
      final world = Flut5Engine().physicsEngine;
      final hand = Flut5PhysicsParticle(100, 0);
      final held = world.createParticle(0, 0)..damping = 0.8;
      world.createSpring(held, hand)
        ..restLength = 50
        ..k = 0.1;
      world.update();
      expect(held.velocity.x, closeTo(4, 1e-9)); // (0 + 5) × 0.8
      expect(hand.x, 100.0); // nothing steps it

      // Moving it, as a sketch would with the mouse, drags the other along.
      hand.position.x = 1000;
      run(world, 200);
      expect(held.x, closeTo(950, 1));
    });

    test('removed bodies stop stepping before the lists are read', () {
      final e = Flut5Engine();
      final world = e.physicsEngine..setGravity(1);
      final p = world.createParticle(0, 0);
      world.remove(p);
      world.update();
      expect(p.y, 0.0);
    });

    test('damped spring settles at rest length', () {
      final (e, s) = stretchedSpring();
      s.a.damping = 0.9;
      s.b.damping = 0.9;
      for (var i = 0; i < 500; i++) {
        e.physicsEngine.update();
      }
      expect(s.a.position.distanceTo(s.b.position), closeTo(50, 0.01));
    });
  });

  group('Body lists', () {
    test('a for-in loop sees every body, minus removed ones', () {
      final world = Flut5Engine().physicsEngine;
      final kept = world.createParticle(0, 0);
      final dropped = world.createParticle(1, 0);
      world.remove(dropped);
      expect([for (final p in world.particles) p], [kept]);
    });

    test('removing a body mid-loop throws, like any list', () {
      final world = Flut5Engine().physicsEngine;
      for (var i = 0; i < 3; i++) {
        world.createParticle(0, 0);
      }
      expect(() {
        for (final p in world.particles) {
          world.remove(p);
        }
      }, throwsA(isA<ConcurrentModificationError>()));
    });

    test('creating a body mid-loop throws, like any list', () {
      final world = Flut5Engine().physicsEngine..createParticle(0, 0);
      expect(() {
        for (final _ in world.particles) {
          world.createParticle(1, 1);
        }
      }, throwsA(isA<ConcurrentModificationError>()));
    });
  });

  group('Bodies that are gone are freed', () {
    /// Two of each kind, after a few steps in which they touched.
    List<WeakReference<Flut5PhysicsBody>> addBodies(
      Flut5PhysicsEngine physics,
    ) {
      physics.particleCollision();
      for (final x in [50.0, 54.0]) {
        physics
          ..createParticle(x, 20).radius = 5
          ..createRect(x, 50, 10, 10)
          ..createSoftRect(x, 80, 20, 20);
      }
      physics.createSpring(physics.particles[0], physics.particles[1]);
      for (var i = 0; i < 3; i++) {
        physics.update();
      }
      return [for (final body in physics.bodies) WeakReference(body)];
    }

    void expectFreed(List<WeakReference<Flut5PhysicsBody>> bodies) =>
        expect([for (final body in bodies) ?body.target?.runtimeType], isEmpty);

    test('after clear()', () async {
      final physics = windowed().physicsEngine;
      final bodies = addBodies(physics);
      physics.clear();
      await collectGarbage();
      expectFreed(bodies);
      expect(physics.bodies, isEmpty);
    });

    test('after the last of them has been removed', () async {
      final physics = windowed().physicsEngine;
      final bodies = addBodies(physics);
      physics.bodies.toList().forEach(physics.remove);
      physics.update();
      await collectGarbage();
      expectFreed(bodies);
      expect(physics.bodies, isEmpty);
    });
  }, skip: kIsWeb ? 'Only the VM tells when it has freed something' : null);

  group('Window bounds', () {
    test('off by default: particles leave the window', () {
      final e = windowed();
      final p = e.physicsEngine.createParticle(195, 50)..velocity.x = 10;
      e.physicsEngine.update();
      expect(p.x, 205.0);
      expect(e.windowBoundsRestitution(), 1.0);
    });

    test('mirrors the overshoot and reverses velocity', () {
      final e = windowed()..windowBoundsCollision();
      final p = e.physicsEngine.createParticle(195, 50)..velocity.x = 10;
      e.physicsEngine.update();
      expect(p.x, 195.0);
      expect(p.velocity.x, -10.0);
    });

    test('restitution scales the rebound', () {
      final e = windowed()
        ..windowBoundsCollision()
        ..windowBoundsRestitution(0.5);
      final p = e.physicsEngine.createParticle(5, 95)
        ..velocity.setValues(-10, 10, 0);
      e.physicsEngine.update();
      expect(p.x, 2.5); // 5 past the left edge, half of it bounced back
      expect(p.velocity.x, 5.0);
      expect(p.y, 97.5);
      expect(p.velocity.y, -5.0);
    });

    test('restitution 0 stops the particle on the wall', () {
      final e = windowed()
        ..windowBoundsCollision()
        ..windowBoundsRestitution(0);
      final p = e.physicsEngine.createParticle(50, 5)..velocity.y = -10;
      e.physicsEngine.update();
      expect(p.y, 0.0);
      expect(p.velocity.y, 0.0);
    });

    test('only the selected edges collide', () {
      final e = windowed()..windowBoundsCollision(top: false, right: false);
      final up = e.physicsEngine.createParticle(50, 5)..velocity.y = -10;
      final right = e.physicsEngine.createParticle(195, 50)..velocity.x = 10;
      final left = e.physicsEngine.createParticle(5, 50)..velocity.x = -10;
      e.physicsEngine.update();
      expect(up.y, -5.0);
      expect(right.x, 205.0);
      expect(left.x, 5.0);
      expect(left.velocity.x, 10.0);
    });

    test('all switches every edge; named edges override it', () {
      final e = windowed()..windowBoundsCollision(all: false, bottom: true);
      final up = e.physicsEngine.createParticle(50, 5)..velocity.y = -10;
      final down = e.physicsEngine.createParticle(50, 95)..velocity.y = 10;
      e.physicsEngine.update();
      expect(up.y, -5.0);
      expect(down.y, 95.0);
      expect(down.velocity.y, -10.0);

      e.windowBoundsCollision(all: false);
      down.velocity.y = 10;
      e.physicsEngine.update();
      expect(down.y, 105.0); // floor gone too: falls through
    });

    test('vertical and horizontal switch an edge pair, like EdgeInsets', () {
      final e = windowed()..windowBoundsCollision(vertical: false);
      final up = e.physicsEngine.createParticle(50, 5)..velocity.y = -10;
      final down = e.physicsEngine.createParticle(50, 95)..velocity.y = 10;
      final left = e.physicsEngine.createParticle(5, 50)..velocity.x = -10;
      final right = e.physicsEngine.createParticle(195, 50)..velocity.x = 10;
      e.physicsEngine.update();
      expect(up.y, -5.0); // vertical = top + bottom: both open
      expect(down.y, 105.0);
      expect(left.x, 5.0); // left and right still walls
      expect(right.x, 195.0);

      e.windowBoundsCollision(horizontal: false);
      final floor = e.physicsEngine.createParticle(50, 95)..velocity.y = 10;
      final side = e.physicsEngine.createParticle(195, 30)..velocity.x = 10;
      e.physicsEngine.update();
      expect(floor.y, 95.0); // top + bottom back on
      expect(side.x, 205.0); // left + right open
    });

    test('a named edge overrides its axis; an axis overrides all', () {
      final e = windowed()
        ..windowBoundsCollision(all: false, vertical: true, top: false);
      final up = e.physicsEngine.createParticle(50, 5)..velocity.y = -10;
      final down = e.physicsEngine.createParticle(50, 95)..velocity.y = 10;
      final right = e.physicsEngine.createParticle(195, 50)..velocity.x = 10;
      e.physicsEngine.update();
      expect(up.y, -5.0); // top: false beats vertical: true
      expect(down.y, 95.0); // vertical: true beats all: false
      expect(right.x, 205.0); // horizontal not given: follows all
    });

    test('noWindowBoundsCollision opens every edge again', () {
      final e = windowed()
        ..windowBoundsCollision()
        ..noWindowBoundsCollision();
      final p = e.physicsEngine.createParticle(195, 50)..velocity.x = 10;
      e.physicsEngine.update();
      expect(p.x, 205.0);
    });

    test('the particle edge, not its center, touches the wall', () {
      final e = windowed()..windowBoundsCollision();
      final p = e.physicsEngine.createParticle(180, 50)
        ..radius = 15
        ..velocity.x = 10;
      e.physicsEngine.update();
      expect(p.x, 180.0); // hit at 185, bounced 5 back
      expect(p.velocity.x, -10.0);
    });

    test('a particle resting on the floor stays put without jitter', () {
      final e = windowed()
        ..windowBoundsCollision()
        ..windowBoundsRestitution(0.6);
      final world = e.physicsEngine..setGravity(0.2);
      final p = world.createParticle(100, 10)..radius = 10;
      for (var i = 0; i < 2000; i++) {
        world.update();
      }
      for (var i = 0; i < 10; i++) {
        world.update();
        expect(p.y, 90.0);
        expect(p.velocity.y, 0.0);
      }
    });

    test('a ball pressed into a corner stops turning', () {
      final world = openBox()..gravity = Flut5Vector(0.3, 0.3);
      final ball = world.createParticle(400, 300)..radius = 12;
      run(world, 1000);
      expect((ball.x, ball.y), (788.0, 588.0));
      final angle = ball.angle;
      run(world, 200);
      expect(ball.angle, closeTo(angle, 1e-6));
    });

    test('restitution 1 keeps bouncing to the same height under gravity', () {
      final e = windowed()..windowBoundsCollision();
      final world = e.physicsEngine..setGravity(0.2);
      final p = world.createParticle(100, 10);
      var highest = double.infinity;
      for (var i = 0; i < 5000; i++) {
        world.update();
        if (i > 4000) highest = p.y < highest ? p.y : highest;
      }
      expect(highest, closeTo(10, 1));
    });

    test('a particle pushed outside by a resize is put back on the edge', () {
      final e = windowed()..windowBoundsCollision();
      final p = e.physicsEngine.createParticle(300, 50)..velocity.x = -2;
      e.physicsEngine.update();
      expect(p.x, 200.0);
      expect(p.velocity.x, -2.0);
    });

    test('no window yet: bounds do nothing', () {
      final e = Flut5Engine()..windowBoundsCollision();
      final p = e.physicsEngine.createParticle(5, 5)..velocity.x = -10;
      e.physicsEngine.update();
      expect(p.x, -5.0);
    });

    test('negative restitution is rejected', () {
      expect(
        () => windowed().windowBoundsRestitution(-0.1),
        throwsArgumentError,
      );
    });

    test('a ball bounces the same with and without particle collision', () {
      final random = math.Random(3);
      for (final mode in PhysicsRotationMode.values) {
        for (final restitution in [0.0, 0.6, 1.0]) {
          final x = 20 + 160 * random.nextDouble();
          final speed = 30 * random.nextDouble() - 15;
          final [alone, colliding] = [
            for (var i = 0; i < 2; i++)
              windowed().physicsEngine
                ..rotationMode = mode
                ..setGravity(0.3)
                ..windowBoundsCollision()
                ..windowBoundsRestitution = restitution,
          ];
          alone.noParticleCollision();
          final [ball, same] = [
            for (final world in [alone, colliding])
              world.createParticle(x, 30)
                ..radius = 12
                ..velocity.setValues(speed, 4, 0)
                ..angularVelocity = 0.4,
          ];
          for (var i = 0; i < 200; i++) {
            alone.update();
            colliding.update();
            expect(ball.x, closeTo(same.x, 1e-9));
            expect(ball.y, closeTo(same.y, 1e-9));
            expect(ball.angle, closeTo(same.angle, 1e-9));
          }
        }
      }
    });

    test('a ball wider than the window stays in its middle', () {
      for (final iterations in [1, 2, 3]) {
        final world = windowed().physicsEngine
          ..collisionIterations = iterations
          ..windowBoundsCollision();
        final ball = world.createParticle(60, 20)..radius = 120;
        for (var i = 0; i < 5; i++) {
          world.update();
          expect((ball.x, ball.y), (100, 50));
        }
      }
    });
  });

  group('Particle collision', () {
    /// Two particles of radius 5 on a horizontal line, [gap] apart after
    /// this frame's step, closing in at [speed] each.
    (Flut5Engine, Flut5PhysicsParticle, Flut5PhysicsParticle) headOn({
      double massA = 1,
      double massB = 1,
      double vy = 0,
    }) {
      final e = Flut5Engine()..particleCollision();
      final a = e.physicsEngine.createParticle(100, 50)
        ..radius = 5
        ..mass = massA
        ..velocity.setValues(2, vy, 0);
      final b = e.physicsEngine.createParticle(110, 50)
        ..radius = 5
        ..mass = massB
        ..velocity.setValues(-2, vy, 0);
      return (e, a, b);
    }

    test('on by default, as soon as one of two has a radius', () {
      final world = Flut5Engine().physicsEngine;
      final a = world.createParticle(100, 50)..velocity.x = 2;
      final b = world.createParticle(110, 50)..velocity.x = -2;
      world.update();
      expect((a.x, b.x), (102.0, 108.0));
      expect(a.velocity.x, 2.0); // two points never touch
      a.radius = 5;
      world.update();
      expect(a.velocity.x, closeTo(-2, 1e-9));
      expect(b.velocity.x, closeTo(2, 1e-9));
    });

    test('noParticleCollision: particles pass through each other', () {
      final (e, a, b) = headOn();
      e.noParticleCollision();
      e.physicsEngine.update();
      expect(a.x, 102.0);
      expect(b.x, 108.0);
      expect(a.velocity.x, 2.0);
      expect(Flut5Engine().particleRestitution(), 1.0);
    });

    test('equal masses, restitution 1: separated and velocities swap', () {
      final (e, a, b) = headOn();
      e.physicsEngine.update();
      expect(a.x, 100.0); // overlapped 4 after the step, 2 back each
      expect(b.x, 110.0);
      expect(a.velocity.x, -2.0);
      expect(b.velocity.x, 2.0);
    });

    test('restitution 0 stops them along the hit', () {
      final (e, a, b) = headOn();
      e.particleRestitution(0);
      e.physicsEngine.update();
      expect(a.velocity.x, 0.0);
      expect(b.velocity.x, 0.0);
    });

    test('the lighter particle moves more; momentum and energy kept', () {
      final (e, a, b) = headOn(massA: 3);
      e.physicsEngine.update();
      expect(a.x, closeTo(101, 1e-9)); // 1 of the 4 overlap
      expect(b.x, closeTo(111, 1e-9)); // the other 3
      expect(a.velocity.x, closeTo(0, 1e-9));
      expect(b.velocity.x, closeTo(4, 1e-9));
      // Before: 3·2 + 1·(−2) = 4 momentum, ½·3·4 + ½·1·4 = 8 energy.
      expect(3 * a.velocity.x + b.velocity.x, closeTo(4, 1e-9));
      expect(
        1.5 * a.velocity.x * a.velocity.x + 0.5 * b.velocity.x * b.velocity.x,
        closeTo(8, 1e-9),
      );
    });

    test('only the velocity along the hit changes', () {
      final (e, a, b) = headOn(vy: 1);
      e.physicsEngine.update();
      expect(a.velocity.x, -2.0);
      expect(a.velocity.y, 1.0);
      expect(b.velocity.y, 1.0);
    });

    test('overlapping but separating: pushed apart, no bounce', () {
      final e = Flut5Engine()..particleCollision();
      final a = e.physicsEngine.createParticle(100, 50)
        ..radius = 5
        ..velocity.x = -1;
      final b = e.physicsEngine.createParticle(106, 50)
        ..radius = 5
        ..velocity.x = 1;
      e.physicsEngine.update();
      expect(b.x - a.x, closeTo(10, 1e-9));
      expect(a.velocity.x, -1.0);
      expect(b.velocity.x, 1.0);
    });

    test('radius 0 collides only with particles that have a radius', () {
      final e = Flut5Engine()..particleCollision();
      final p1 = e.physicsEngine.createParticle(100, 50);
      final p2 = e.physicsEngine.createParticle(100, 50);
      e.physicsEngine.update();
      expect(p1.x, 100.0);
      expect(p2.x, 100.0);

      final big = e.physicsEngine.createParticle(103, 50)..radius = 5;
      e.physicsEngine.update();
      expect(big.x - p1.x, greaterThanOrEqualTo(5 - 1e-9));
      expect(big.x - p2.x, greaterThanOrEqualTo(5 - 1e-9));
    });

    test('particles exactly on top of each other are split along x', () {
      final e = Flut5Engine()..particleCollision();
      final a = e.physicsEngine.createParticle(100, 50)..radius = 5;
      final b = e.physicsEngine.createParticle(100, 50)..radius = 5;
      e.physicsEngine.update();
      expect(a.x, 95.0);
      expect(b.x, 105.0);
      expect(a.y, 50.0);
    });

    test('a column resting on the floor settles inside the window', () {
      final e = windowed()
        ..windowBoundsCollision()
        ..particleCollision()
        ..windowBoundsRestitution(0.5)
        ..particleRestitution(0.5);
      final world = e.physicsEngine..setGravity(0.2);
      final column = [
        for (var i = 0; i < 3; i++)
          world.createParticle(100, 15 + i * 25.0)..radius = 10,
      ];
      for (var i = 0; i < 3000; i++) {
        world.update();
      }
      for (final p in column) {
        expect(p.y + p.radius, lessThanOrEqualTo(100 + 1e-9));
      }
      final ys = column.map((p) => p.y).toList()..sort();
      expect(ys.last, 90.0); // bottom one sits on the floor
      expect(ys[2] - ys[1], greaterThan(19)); // overlap under 1 px
      expect(ys[1] - ys[0], greaterThan(19));
    });

    test('a deep pile settles and stays put', () {
      final world = openBox();
      final random = math.Random(3);
      for (var i = 0; i < 500; i++) {
        world.createParticle(
            40 + random.nextDouble() * 720,
            60 + random.nextDouble() * 60,
          )
          ..radius = 15
          ..damping = 0.98;
        run(world, 2);
      }
      run(world, 1200);
      final bottom = world.particles.where((p) => p.y > 540).toList();
      final (:average, :most) = movementOf(world, bottom);
      expect(average, lessThan(0.3));
      expect(most, lessThan(4));
      // Settled, not sunk into itself.
      final top = world.particles.map((p) => p.y).reduce(math.min);
      expect(top, lessThanOrEqualTo(430));
    });

    test('balls in a pile lie still on each other, not in each other', () {
      final world = openBox();
      final random = math.Random(3);
      for (var i = 0; i < 300; i++) {
        world.createParticle(40 + random.nextDouble() * 720, 60)
          ..radius = 12
          ..damping = 0.98;
        run(world, 2);
      }
      run(world, 900);
      final (:average, :most) = movementOf(world, world.particles);
      expect(average, lessThan(0.005));
      expect(most, lessThan(0.1));
      final balls = world.particles.toList();
      for (var i = 0; i < balls.length; i++) {
        for (var j = i + 1; j < balls.length; j++) {
          final distance = balls[i].position.dist(balls[j].position);
          expect(distance, greaterThan(0.95 * 24));
        }
      }
    });

    test('balls fall at once when what they lie on is gone', () {
      final world = openBox();
      final shelf = world.createRect(400, 300, 600, 20)..isStatic = true;
      final stack = [
        for (var i = 0; i < 4; i++)
          world.createParticle(400, 278 - i * 24)
            ..radius = 12
            ..damping = 0.98,
      ];
      run(world, 200);
      expect(movementOf(world, stack).most, lessThan(0.01));
      final start = [for (final ball in stack) ball.y];

      world.remove(shelf);
      final free = world.createParticle(20, 100)..damping = 0.98;
      run(world, 20);
      expect(free.y - 100, greaterThan(50));
      for (var i = 0; i < stack.length; i++) {
        expect(stack[i].y - start[i], closeTo(free.y - 100, 4));
      }
    });

    test('a ball that hits a resting one passes its speed on', () {
      final world = openBox()
        ..friction = 0
        ..particleRestitution = 1;
      final resting = world.createParticle(400, 588)..radius = 12;
      run(world, 50);
      final rolling = world.createParticle(300, 588)
        ..radius = 12
        ..velocity.x = 5;
      run(world, 40);
      expect(resting.velocity.x, closeTo(5, 1e-6));
      expect(rolling.velocity.x, closeTo(0, 1e-6));
    });

    test('balls piled up in a funnel stay between its walls', () {
      final world = openBox();
      world.createRect(250, 400, 400, 20)
        ..isStatic = true
        ..angle = 0.9;
      world.createRect(550, 400, 400, 20)
        ..isStatic = true
        ..angle = -0.9;
      world.createRect(400, 560, 120, 20).isStatic = true;
      final random = math.Random(3);
      for (var i = 0; i < 100; i++) {
        world.createParticle(360 + random.nextDouble() * 80, 60)
          ..radius = 12
          ..damping = 0.98;
        run(world, 5);
      }
      run(world, 1200);
      // Under the bottom, or past the middle of a slanted wall.
      final outside = world.particles.where((ball) {
        final fromMiddle = (ball.x - 400).abs();
        final alongWall = (ball.y - 400) / math.tan(0.9);
        return ball.y > 560 ||
            (ball.y > 260 && fromMiddle > 150 - alongWall + 15);
      });
      expect(outside, isEmpty);
    });

    test('chains of particles on springs settle in a pile', () {
      final world = openBox()..springConstant = 0.5;
      final random = math.Random(3);
      for (var chain = 0; chain < 45; chain++) {
        var x = 100 + random.nextDouble() * 600;
        final y = 60 + random.nextDouble() * 100;
        final direction = x < 400 ? 1 : -1;
        Flut5PhysicsParticle? previous;
        for (var link = 0; link < 12; link++) {
          final node = world.createParticle(x, y + random.nextDouble() * 10)
            ..radius = 15
            ..damping = 0.98;
          if (previous != null) {
            world.createSpring(previous, node).restLength = 30;
          }
          previous = node;
          x += 29.0 * direction;
          run(world, 2);
        }
        run(world, 20);
      }
      run(world, 1200);
      final bottom = world.particles.where((p) => p.y > 540).toList();
      expect(movementOf(world, bottom).average, lessThan(0.5));
    });

    /// Drops chains on each other, crossing at different angles, and waits
    /// until they lie still.
    Flut5PhysicsEngine heapOfChains() {
      final world = openBox()..springConstant = 0.5;
      final random = math.Random(5);
      for (var chain = 0; chain < 24; chain++) {
        final x = 60 + random.nextDouble() * 380;
        final nodes = createChain(world, x, 100);
        final slope = random.nextDouble() - 0.5;
        for (final node in nodes) {
          node.y += (node.x - x) * slope;
        }
        run(world, 40);
      }
      run(world, 1500);
      return world;
    }

    test('chains that lie on each other do not tremble', () {
      final world = heapOfChains();
      final (:average, :most) = movementOf(world, world.particles);
      expect(average, lessThan(0.005));
      expect(most, lessThan(0.1));
    });

    test('a heap of chains stays still when other bodies come and go', () {
      final world = heapOfChains();
      final heap = world.particles.toList();
      final spark = world.createParticle(400, -5000);
      final wall = world.createRect(400, -9000, 50, 50)..isStatic = true;
      run(world, 5);
      world.remove(spark);
      world.remove(wall);
      expect(movementOf(world, heap, updates: 60).most, lessThan(0.1));
      // One from the heap itself, so all that follow move up in the lists.
      final (gone, stays) = (heap.first, heap.sublist(1));
      world.remove(gone);
      final far = stays.where((ball) => (ball.x - gone.x).abs() > 200);
      expect(movementOf(world, far, updates: 10).most, lessThan(0.5));
    });

    test('a chain falls at once when what it lies on is gone', () {
      final world = openBox()..springConstant = 0.5;
      final shelf = world.createRect(400, 300, 600, 20)..isStatic = true;
      final chain = createChain(world, 260, 275);
      run(world, 200);
      final start = chain[4].y;
      expect(movementOf(world, chain).most, lessThan(0.01));

      world.remove(shelf);
      final free = world.createParticle(20, 100)..damping = 0.98;
      run(world, 20);
      expect(chain[4].y - start, closeTo(free.y - 100, 0.5));
    });

    test('a chain rolls as far as a single ball', () {
      final world = openBox()..springConstant = 0.5;
      final chain = createChain(world, 100, 585);
      for (final node in chain) {
        node.velocity.x = 6;
      }
      final withoutSprings = openBox();
      final ball = withoutSprings.createParticle(100, 585)
        ..radius = 15
        ..damping = 0.98
        ..velocity.x = 6;
      run(world, 600);
      run(withoutSprings, 600);
      expect(chain.first.x, closeTo(ball.x, 4));
    });

    test('onCollision reports how far linked particles overlapped', () {
      final world = openBox()
        ..springConstant = 0.5
        ..setGravity(0);
      final a = world.createParticle(300, 300)..radius = 15;
      final b = world.createParticle(326, 300)..radius = 15;
      world.createSpring(a, b);
      final overlaps = <double>[];
      world.onCollision = (event) => overlaps.add(event.overlap);
      world.update();
      expect(overlaps.single, closeTo(4, 1e-9));
    });

    test('onCollision reports linked particles that lie still', () {
      final world = openBox()..springConstant = 0.5;
      final shelf = world.createRect(400, 500, 600, 20)..isStatic = true;
      final below = createChain(world, 260, 475);
      final above = createChain(world, 275, 449, count: 8);
      run(world, 400);
      final reported = <Object>{};
      world.onCollision = (event) {
        reported.add((event.bodyA, event.bodyB));
        expect(event.normal.length, closeTo(1, 1e-9));
        expect(event.overlap, greaterThanOrEqualTo(0));
      };
      for (var i = 0; i < 5; i++) {
        reported.clear();
        world.update();
        for (final node in below) {
          expect(reported, contains((shelf, node)));
        }
        expect(
          above.where((node) => below.any((b) => reported.contains((b, node)))),
          hasLength(8),
        );
      }
    });

    test('finds every touching pair, whatever the sizes or creation order', () {
      // 200 pairs on a 20 × 10 grid of 300 px cells, each pair overlapping
      // by 1 px and far from the others. Columns of pairs share the same
      // strip of x, and radii from 1 to 40 make big particles start left of
      // small ones that sit further left.
      final random = math.Random(7);
      final e = Flut5Engine()..particleCollision(iterations: 1);
      final pairs = <(Flut5Vector, double, Flut5Vector, double)>[];
      for (var column = 0; column < 20; column++) {
        for (var row = 0; row < 10; row++) {
          final radiusA = 1 + random.nextDouble() * 39;
          final radiusB = 1 + random.nextDouble() * 39;
          final positionA = Flut5Vector(
            column * 300 + random.nextDouble() * 20,
            row * 300 + random.nextDouble() * 20,
          );
          final direction = random.nextDouble() * 2 * math.pi;
          final distance = radiusA + radiusB - 1;
          final positionB = Flut5Vector(
            positionA.x + math.cos(direction) * distance,
            positionA.y + math.sin(direction) * distance,
          );
          pairs.add((positionA, radiusA, positionB, radiusB));
        }
      }
      final created = <(Flut5PhysicsParticle, Flut5PhysicsParticle)>[];
      final shuffled = [...pairs]..shuffle(random);
      for (final (positionA, radiusA, positionB, radiusB) in shuffled) {
        created.add((
          e.physicsEngine.createParticle(positionA.x, positionA.y)
            ..radius = radiusA,
          e.physicsEngine.createParticle(positionB.x, positionB.y)
            ..radius = radiusB,
        ));
      }
      e.physicsEngine.update();
      for (final (a, b) in created) {
        expect(a.position.dist(b.position), closeTo(a.radius + b.radius, 1e-9));
      }
    });

    test('still finds pairs after particles are created and removed', () {
      final e = Flut5Engine()..particleCollision();
      final world = e.physicsEngine;
      final row = [
        for (var i = 0; i < 5; i++)
          world.createParticle(i * 100.0, 50)..radius = 5,
      ];
      world.update();

      // Same count, every index shifted: drop the first, add one onto the
      // last.
      world.remove(row.first);
      final newcomer = world.createParticle(398, 50)..radius = 5;
      world.update();
      expect(newcomer.position.dist(row.last.position), closeTo(10, 1e-9));

      // Fewer particles: drop two and move one just below the last.
      world
        ..remove(row[1])
        ..remove(row[2]);
      row[3].position.setValues(row.last.x, row.last.y + 8, 0);
      world.update();
      expect(row[3].y - row.last.y, closeTo(10, 1e-9));
    });

    // Most particles drift and a few race about; or all of them race.
    for (final (name, shareOfFast) in [('a few', 0.05), ('all', 1.0)]) {
      test('every pair that touches is found while $name move fast', () {
        final random = math.Random(8);
        double upTo(double most) => most * random.nextDouble();
        final world = Flut5Engine().physicsEngine
          ..particleCollision(iterations: 1);
        final found = <(Flut5PhysicsBody, Flut5PhysicsBody)>{};
        world.onCollision = (event) => found
          ..add((event.bodyA, event.bodyB))
          ..add((event.bodyB, event.bodyA));
        for (var i = 0; i < 4; i++) {
          world.createRect(100 + 130.0 * i, 300, 60, 20).isStatic = true;
        }

        void place(Flut5PhysicsParticle particle) {
          final fastest = random.nextDouble() < shareOfFast ? 30.0 : 0.6;
          particle
            ..position.setValues(upTo(600), upTo(600), 0)
            ..velocity.setValues(
              fastest * (random.nextDouble() - 0.5),
              fastest * (random.nextDouble() - 0.5),
              0,
            );
        }

        Flut5PhysicsParticle create() {
          final particle = world.createParticle(0, 0)..radius = 3 + upTo(9);
          place(particle);
          return particle;
        }

        final particles = [for (var i = 0; i < 200; i++) create()];
        var touchingCount = 0;
        for (var update = 0; update < 200; update++) {
          // What a sketch may do at any time.
          particles[random.nextInt(200)].radius = 3 + upTo(9);
          place(particles[random.nextInt(200)]);
          if (update % 10 == 0) {
            final gone = random.nextInt(200);
            world.remove(particles[gone]);
            particles[gone] = create();
          }

          final touching = <(Flut5PhysicsParticle, Flut5PhysicsParticle)>[];
          for (final (i, a) in particles.indexed) {
            for (final b in particles.skip(i + 1)) {
              final dx = b.x + b.velocity.x - a.x - a.velocity.x;
              final dy = b.y + b.velocity.y - a.y - a.velocity.y;
              final reach = a.radius + b.radius - 1e-6;
              if (dx * dx + dy * dy < reach * reach) touching.add((a, b));
            }
          }
          touchingCount += touching.length;
          found.clear();
          world.update();
          for (final (a, b) in touching) {
            // Unless another one has already knocked the two apart.
            final gap = a.position.dist(b.position) - a.radius - b.radius;
            expect(found.contains((a, b)) || gap > -1e-6, isTrue);
          }
        }
        expect(touchingCount, greaterThan(400));
      });
    }

    test('a new radius or mass counts in the next update', () {
      final world = Flut5Engine().physicsEngine
        ..particleCollision(iterations: 1);
      final a = world.createParticle(0, 0)..radius = 5;
      final b = world.createParticle(12, 0)..radius = 5;
      for (var i = 0; i < 3; i++) {
        world.update();
      }
      expect(b.x - a.x, 12.0);
      a.radius = 9;
      world.update();
      expect(b.x - a.x, closeTo(14, 1e-9));

      // Against something that heavy, b bounces back as fast as it came.
      a.mass = 1e12;
      final before = a.x;
      b.velocity.x = -2;
      world.update();
      expect(a.x, closeTo(before, 1e-6));
      expect(b.x - a.x, closeTo(14, 1e-6));
      expect(b.velocity.x, closeTo(2, 1e-6));
    });

    test('particles collide again after collisions were off', () {
      final world = Flut5Engine().physicsEngine;
      final a = world.createParticle(0, 0)..radius = 5;
      final b = world.createParticle(9, 0)..radius = 5;
      world.update();
      world.noParticleCollision();
      a.position.setValues(500, 0, 0);
      b.position.setValues(500, 4, 0);
      final late = world.createParticle(504, 0)..radius = 5;
      world.update();
      expect(a.position.dist(b.position), closeTo(4, 1e-9));
      world
        ..remove(b)
        ..particleCollision(iterations: 1)
        ..update();
      expect(a.position.dist(late.position), closeTo(10, 1e-9));
    });

    test('onCollision does not change how anything moves', () {
      Flut5PhysicsEngine pile() {
        final world = openBox();
        final random = math.Random(5);
        for (var i = 0; i < 80; i++) {
          world
                  .createParticle(
                    100 + 200 * random.nextDouble(),
                    300 * random.nextDouble(),
                  )
                  .radius =
              6 + 6 * random.nextDouble();
        }
        createChain(world, 60, 40);
        world
          ..createSoftCircle(200, 120, 40)
          ..createRect(150, 60, 40, 30);
        return world;
      }

      final silent = pile(), heard = pile();
      var events = 0;
      heard.onCollision = (_) => events++;
      for (var i = 0; i < 300; i++) {
        silent.update();
        heard.update();
      }
      expect(events, greaterThan(1000));
      for (final (i, particle) in silent.particles.indexed) {
        expect(heard.particles[i].x, closeTo(particle.x, 1e-9));
        expect(heard.particles[i].y, closeTo(particle.y, 1e-9));
      }
    });

    test('particles that overtake each other still collide', () {
      // a races right past b, on a lower line, into c.
      final e = Flut5Engine()..particleCollision();
      final world = e.physicsEngine;
      final a = world.createParticle(0, 0)
        ..radius = 5
        ..velocity.x = 30;
      final b = world.createParticle(50, 100)..radius = 5;
      final c = world.createParticle(215, 0)..radius = 5;
      for (var i = 0; i < 7; i++) {
        world.update(); // a passes b on the 2nd, overlaps c by 5 on the 7th
      }
      expect(a.x, greaterThan(b.x));
      expect(c.velocity.x, 30.0);
      expect(a.velocity.x, 0.0);
    });

    test('touching pairs are found whichever way they lie, among many', () {
      // Pairs overlapping by 1 in every direction, far from each other, so
      // they straddle the borders of the search cells every which way.
      final e = Flut5Engine()..particleCollision(iterations: 1);
      final world = e.physicsEngine;
      final pairs = <(Flut5PhysicsParticle, Flut5PhysicsParticle)>[];
      final random = math.Random(4);
      for (var i = 0; i < 400; i++) {
        final x = (i % 20) * 40 + random.nextDouble() * 10;
        final y = (i ~/ 20) * 40 + random.nextDouble() * 10;
        final angle = i * math.pi / 8;
        final a = world.createParticle(x, y)..radius = 2;
        final b = world.createParticle(
          x + 3 * math.cos(angle),
          y + 3 * math.sin(angle),
        )..radius = 2;
        pairs.add((a, b));
      }
      world.update();
      for (final (a, b) in pairs) {
        expect(a.position.dist(b.position), closeTo(4, 1e-9));
      }
    });

    test('a particle much bigger than the rest collides with all of them', () {
      final e = Flut5Engine()..particleCollision(iterations: 1);
      final world = e.physicsEngine;
      // Enough small ones that the search cells are sized for them.
      for (var i = 0; i < 200; i++) {
        world.createParticle(1000 + (i % 20) * 10, (i ~/ 20) * 10).radius = 2;
      }
      final onItsEdge = [
        for (var i = 7; i < 12; i++)
          world.createParticle(
            101 * math.cos(i * math.pi / 6),
            101 * math.sin(i * math.pi / 6),
          )..radius = 2,
      ];
      final giant = world.createParticle(0, 0)
        ..radius = 100
        ..mass = 1e9;
      final lighterGiant = world.createParticle(0, 190)..radius = 100;
      world.update();
      for (final small in onItsEdge) {
        expect(small.position.dist(giant.position), closeTo(102, 1e-6));
      }
      expect(lighterGiant.y - giant.y, closeTo(200, 1e-6));
    });

    test('particles nowhere, or impossibly far apart, are left alone', () {
      final e = Flut5Engine()..particleCollision(iterations: 1);
      final world = e.physicsEngine;
      final a = world.createParticle(0, 0)..radius = 5;
      final b = world.createParticle(8, 0)..radius = 5;
      final lost = world.createParticle(double.nan, 0)..radius = 5;
      final gone = world.createParticle(double.infinity, 3)..radius = 5;
      world.update();
      expect(b.x - a.x, closeTo(10, 1e-9));
      expect(lost.x, isNaN);
      expect(gone.x, double.infinity);

      world
        ..remove(lost)
        ..remove(gone);
      a.position.setValues(0, 0, 0);
      b.position.setValues(8, 0, 0);
      final far = world.createParticle(1e300, -1e300)..radius = 5;
      final farther = world.createParticle(-1e308, 1e308)..radius = 5;
      world.update();
      expect(b.x - a.x, closeTo(10, 1e-9));
      expect(far.x, 1e300);
      expect(farther.y, 1e308);
    });

    // What a sketch gets when it divides by zero.
    final losses = <String, void Function(Flut5PhysicsRigidBody)>{
      'position is no number': (body) => body.position.x = double.nan,
      'position is infinite': (body) => body.position.x = double.infinity,
      'speed is no number': (body) => body.velocity.x = double.nan,
      'speed is infinite': (body) => body.velocity.y = double.infinity,
      'force is no number': (body) =>
          body.applyForce(Flut5Vector(double.nan, 1)),
    };
    for (final MapEntry(key: name, value: lose) in losses.entries) {
      test('a body in a pile whose $name leaves the rest alone', () {
        final world = openBox();
        final bodies = <Flut5PhysicsRigidBody>[
          for (var i = 0; i < 60; i++)
            world.createParticle(100 + 22.0 * (i % 10), 300 - 22.0 * (i ~/ 10))
              ..radius = 10,
          for (var i = 0; i < 12; i++)
            world.createRect(
              140 + 45.0 * (i % 4),
              560 - 32.0 * (i ~/ 4),
              40,
              30,
            ),
        ];
        run(world, 150);
        final lostBall = bodies[30], lostBox = bodies[65];
        lose(lostBall);
        lose(lostBox);
        run(world, 50);
        for (final body in bodies) {
          if (body == lostBall || body == lostBox) continue;
          expect(body.x, inInclusiveRange(0, 800));
          expect(body.y, inInclusiveRange(0, 600));
          expect(body.velocity.mag().isFinite, isTrue);
        }

        // Back again, the ball takes part as before.
        final other = bodies[0];
        lostBall
          ..position.setValues(other.x + 4, other.y - 4, 0)
          ..velocity.setValues(0, 0, 0)
          ..angularVelocity = 0;
        run(world, 100);
        expect(lostBall.position.dist(other.position), greaterThan(19));
      });
    }

    test('invalid settings are rejected', () {
      final e = Flut5Engine();
      expect(() => e.particleRestitution(-1), throwsArgumentError);
      expect(() => e.particleCollision(iterations: 0), throwsArgumentError);
    });

    test('onCollision may create and remove bodies', () {
      final world = openBox();
      world.createRect(400, 400, 500, 20)
        ..isStatic = true
        ..angle = 0.2;
      final random = math.Random(3);
      var reported = 0;
      world.onCollision = (event) {
        reported++;
        final hit = event.bodyB;
        if (reported % 3 != 0 || !world.bodies.contains(hit)) return;
        world.createParticle(hit.x, hit.y - 20)
          ..radius = 3
          ..velocity.setValues(random.nextDouble() * 4 - 2, -2, 0);
        if (hit is Flut5PhysicsPolygon && hit.isStatic) return;
        world.remove(hit);
        if (world.softBodies.length < 5) world.createSoftCircle(400, 100, 20);
      };
      for (var i = 0; i < 300; i++) {
        if (i % 6 == 0) {
          world.createParticle(random.nextDouble() * 800, 20).radius = 12;
          world.createRect(random.nextDouble() * 800, 20, 30, 20);
        }
        world.update();
      }
      expect(reported, greaterThan(100));
      expect(world.particles.every((ball) => ball.y.isFinite), isTrue);

      world.onCollision = (_) => world.clear();
      run(world, 30);
      expect(world.bodies, isEmpty);
    });

    test('onCollision reports every pair, also two with the same hash', () {
      final world = Flut5Engine().physicsEngine..particleCollision();
      final balls = [
        for (var i = 0; i < 600; i++)
          world.createParticle(i * 100.0, 0)..radius = 10,
      ];
      // A hash of a pair has some 29 bits, so among 180,000 pairs there are
      // some it can't tell apart.
      final pairOfHash = <int, (int, int)>{};
      (int, int, int, int)? twins;
      for (var a = 0; a < balls.length && twins == null; a++) {
        for (var b = a + 1; b < balls.length && twins == null; b++) {
          final hashA = identityHashCode(balls[a]);
          final hashB = identityHashCode(balls[b]);
          final hash = hashA < hashB
              ? Object.hash(hashA, hashB)
              : Object.hash(hashB, hashA);
          final (c, d) = pairOfHash[hash] ??= (a, b);
          if ({a, b, c, d}.length == 4) twins = (a, b, c, d);
        }
      }
      final (a, b, c, d) = twins!;
      balls[a].position.setValues(0, 1000, 0);
      balls[b].position.setValues(15, 1000, 0);
      balls[c].position.setValues(0, 2000, 0);
      balls[d].position.setValues(15, 2000, 0);

      final reported = <Set<Flut5PhysicsRigidBody>>[];
      world
        ..onCollision = ((event) => reported.add({event.bodyA, event.bodyB}))
        ..update();
      expect(
        reported,
        unorderedEquals([
          {balls[a], balls[b]},
          {balls[c], balls[d]},
        ]),
      );
    });
  });

  group('Rotation', () {
    /// A radius-10 particle resting on the floor of a 200 × 100 window,
    /// sliding right at 3 px/frame, under gravity 0.2. Only the floor
    /// collides, with restitution 0.
    (Flut5PhysicsEngine, Flut5PhysicsParticle) slidingOnFloor(
      PhysicsRotationMode mode,
    ) {
      final e = windowed()
        ..windowBoundsCollision(all: false, bottom: true)
        ..windowBoundsRestitution(0);
      final world = e.physicsEngine
        ..setGravity(0.2)
        ..rotationMode = mode;
      final p = world.createParticle(50, 90)
        ..radius = 10
        ..velocity.x = 3;
      return (world, p);
    }

    test('physical by default: a sliding ball starts to roll', () {
      final e = windowed()
        ..windowBoundsCollision(all: false, bottom: true)
        ..windowBoundsRestitution(0);
      final world = e.physicsEngine..setGravity(0.2);
      expect(world.rotationMode, PhysicsRotationMode.physical);
      final ball = world.createParticle(50, 90)
        ..radius = 10
        ..velocity.x = 3;
      for (var i = 0; i < 30; i++) {
        world.update();
      }
      expect(ball.angularVelocity, greaterThan(0));
      expect(ball.velocity.x, lessThan(3));
    });

    test('none: the engine never turns particles', () {
      final (world, p) = slidingOnFloor(.none);
      p.angularVelocity = 0.5;
      for (var i = 0; i < 30; i++) {
        world.update();
      }
      expect(p.angle, 0.0);
      expect(p.angularVelocity, 0.5); // left alone
      expect(p.velocity.x, 3.0); // no friction either
    });

    test('cosmetic eases spin toward half the rolling spin by default', () {
      final world = Flut5Engine().physicsEngine..rotationMode = .cosmetic;
      final p = world.createParticle(50, 50)
        ..radius = 10
        ..velocity.x = 2;
      world.update();
      expect(p.angularVelocity, closeTo(0.005, 1e-12)); // 5% of 0.1
      expect(p.angle, closeTo(0.005, 1e-12));
      for (var i = 0; i < 500; i++) {
        world.update();
      }
      expect(p.angularVelocity, closeTo(0.1, 1e-9)); // 0.5 × 2 / 10
    });

    test('scale 0.04 × radius reproduces angleV += vx * 0.002, *= 0.95', () {
      final world = Flut5Engine().physicsEngine
        ..rotationMode = .cosmetic
        ..cosmeticSpinScale = 0.04 * 10;
      final p = world.createParticle(50, 50)
        ..radius = 10
        ..velocity.x = 2;
      var angleV = 0.0;
      for (var i = 0; i < 100; i++) {
        world.update();
        angleV = angleV * 0.95 + 2 * 0.002;
        expect(p.angularVelocity, closeTo(angleV, 1e-12));
      }
    });

    test('cosmetic spin coasts to a stop with the particle', () {
      final world = Flut5Engine().physicsEngine..rotationMode = .cosmetic;
      final p = world.createParticle(50, 50)
        ..radius = 10
        ..angularVelocity = 0.2;
      world.update();
      expect(p.angularVelocity, closeTo(0.19, 1e-12));
      for (var i = 0; i < 500; i++) {
        world.update();
      }
      expect(p.angularVelocity, closeTo(0, 1e-9));
    });

    test('cosmeticSpinScale 1 rolls exactly', () {
      final world = Flut5Engine().physicsEngine
        ..rotationMode = .cosmetic
        ..cosmeticSpinScale = 1;
      final p = world.createParticle(50, 50)
        ..radius = 10
        ..velocity.x = 2;
      for (var i = 0; i < 500; i++) {
        world.update();
      }
      expect(p.angularVelocity, closeTo(0.2, 1e-9)); // exact rolling
    });

    test('cosmeticSpinDecay 0 snaps straight to the rolling spin', () {
      final world = Flut5Engine().physicsEngine
        ..rotationMode = .cosmetic
        ..cosmeticSpinDecay = 0;
      final p = world.createParticle(50, 50)
        ..radius = 10
        ..velocity.x = 2;
      world.update();
      expect(p.angularVelocity, closeTo(0.1, 1e-12));
    });

    test('invalid cosmetic settings are rejected', () {
      final world = Flut5Engine().physicsEngine;
      expect(() => world.cosmeticSpinScale = -1, throwsArgumentError);
      expect(() => world.cosmeticSpinDecay = 1.1, throwsArgumentError);
      expect(() => world.cosmeticSpinDecay = -0.1, throwsArgumentError);
    });

    test('cosmetic leaves particles without a radius alone', () {
      final world = Flut5Engine().physicsEngine..rotationMode = .cosmetic;
      final p = world.createParticle(50, 50)..velocity.x = 2;
      world.update();
      expect(p.angle, 0.0);
    });

    test('cosmetic never changes how particles move', () {
      final (world, p) = slidingOnFloor(.cosmetic);
      for (var i = 0; i < 30; i++) {
        world.update();
      }
      expect(p.velocity.x, 3.0);
      expect(p.angularVelocity, greaterThan(0));
    });

    test('physical: a ball sliding on the floor ends up rolling', () {
      final (world, p) = slidingOnFloor(.physical);
      for (var i = 0; i < 200; i++) {
        world.update();
      }
      // A solid disc that starts sliding rolls on at two thirds the speed.
      expect(p.velocity.x, closeTo(2, 1e-9));
      expect(p.angularVelocity * p.radius, closeTo(p.velocity.x, 1e-9));
      expect(p.angle, greaterThan(0));
    });

    test('physical with friction 0: nothing grips, nothing turns', () {
      final (world, p) = slidingOnFloor(.physical);
      world.friction = 0;
      for (var i = 0; i < 30; i++) {
        world.update();
      }
      expect(p.velocity.x, 3.0);
      expect(p.angularVelocity, 0.0);
    });

    test('physical: a spinning ball kicks sideways when it lands', () {
      final e = windowed()
        ..windowBoundsCollision()
        ..windowBoundsRestitution(0.5);
      final world = e.physicsEngine
        ..setGravity(0.2)
        ..rotationMode = .physical;
      final p = world.createParticle(100, 50)
        ..radius = 10
        ..angularVelocity = 0.3; // clockwise
      for (var i = 0; i < 40; i++) {
        world.update();
      }
      expect(p.velocity.x, greaterThan(0));
      expect(p.angularVelocity, lessThan(0.3));
    });

    test('physical: rubbing never moves or turns a pinned particle', () {
      for (final bumperIsFirst in [true, false]) {
        final world = Flut5Engine().physicsEngine
          ..particleCollision()
          ..rotationMode = .physical;
        Flut5PhysicsParticle bumper() => world.createParticle(0, 0)
          ..radius = 10
          ..isStatic = true;
        final first = bumperIsFirst ? bumper() : null;
        // Comes down on the bumper's right shoulder.
        final ball = world.createParticle(8, -25)
          ..radius = 10
          ..velocity.y = 6;
        final pinned = first ?? bumper();
        for (var i = 0; i < 60; i++) {
          world.update();
        }
        expect(ball.velocity.x, greaterThan(0)); // it did bounce off
        expect(ball.angularVelocity, isNot(0)); // and was turned
        expect(pinned.velocity.length, 0);
        expect(pinned.angularVelocity, 0);
        expect((pinned.x, pinned.y, pinned.angle), (0, 0, 0));
      }
    });

    test('physical: a ball grips a bumper as if it had endless mass', () {
      (double, double) bouncedOff(void Function(Flut5PhysicsParticle) pin) {
        final world = Flut5Engine().physicsEngine
          ..particleCollision()
          ..rotationMode = .physical;
        pin(world.createParticle(0, 0)..radius = 10);
        final ball = world.createParticle(8, -25)
          ..radius = 10
          ..velocity.y = 6;
        for (var i = 0; i < 20; i++) {
          world.update();
        }
        return (ball.velocity.x, ball.angularVelocity);
      }

      final (speed, spin) = bouncedOff((bumper) => bumper.isStatic = true);
      final (heavySpeed, heavySpin) = bouncedOff((bumper) => bumper.mass = 1e9);
      expect(speed, closeTo(heavySpeed, 1e-6));
      expect(spin, closeTo(heavySpin, 1e-6));
    });

    test('physical: damping slows spin too', () {
      final world = Flut5Engine().physicsEngine..rotationMode = .physical;
      final p = world.createParticle(50, 50)
        ..damping = 0.5
        ..angularVelocity = 1;
      world.update();
      expect(p.angularVelocity, 0.5);
      expect(p.angle, 0.5);
    });

    test('physical: a grazing hit spins both particles the same way', () {
      Flut5PhysicsParticle grazed(PhysicsRotationMode mode) {
        final e = Flut5Engine()..particleCollision();
        final world = e.physicsEngine..rotationMode = mode;
        final a = world.createParticle(100, 50)
          ..radius = 5
          ..velocity.x = 2;
        final b = world.createParticle(108, 55)..radius = 5;
        world.update();
        expect(b.angularVelocity, closeTo(a.angularVelocity, 1e-12));
        return a;
      }

      expect(grazed(.physical).angularVelocity, greaterThan(0));
      expect(grazed(.none).angularVelocity, 0.0);
    });

    test('negative friction is rejected', () {
      expect(
        () => Flut5Engine().physicsEngine.friction = -0.1,
        throwsArgumentError,
      );
    });
  });

  group('Polygons', () {
    /// A physics world with gravity [gravity], in a 400 × 300 window.
    Flut5PhysicsEngine world({double gravity = 0}) {
      final engine = Flut5Engine()
        ..environment = const SketchEnvironment().withSize(
          const Size(400, 300),
        );
      return engine.physicsEngine..setGravity(gravity);
    }

    (double, double) at(Flut5Vector v) => (v.x, v.y);

    test('createRect: centered corners, size, inertia, listed', () {
      final physics = world();
      final rect = physics.createRect(100, 50, 40, 20)..mass = 3;
      expect(physics.polygons, [rect]);
      expect(physics.bodies, [rect]);
      expect((rect.x, rect.y, rect.width, rect.height), (100, 50, 40, 20));
      expect(rect.momentOfInertia, closeTo(3 * (1600 + 400) / 12, 1e-9));
      expect(rect.corners.map(at), [
        (80.0, 40.0),
        (120.0, 40.0),
        (120.0, 60.0),
        (80.0, 60.0),
      ]);
    });

    test('corners turn with the angle, clockwise on screen', () {
      final rect = world().createRect(0, 0, 40, 20)..angle = math.pi / 2;
      final first = rect.corners.first; // (-20, -10) turned a quarter
      expect(first.x, closeTo(10, 1e-9));
      expect(first.y, closeTo(-20, 1e-9));
    });

    test('createPolygon moves the position to the center of mass', () {
      final triangle = world().createPolygon(100, 100, [
        Flut5Vector(0, 0),
        Flut5Vector(30, 0),
        Flut5Vector(0, 30),
      ]);
      expect(triangle.x, closeTo(110, 1e-9));
      expect(triangle.y, closeTo(110, 1e-9));
      final corners = triangle.corners.map(at).toList();
      expect(corners[0].$1, closeTo(100, 1e-9));
      expect(corners[1].$1, closeTo(130, 1e-9));
      expect(corners[2].$2, closeTo(130, 1e-9));
    });

    test('corners can go either way around', () {
      final corners = [
        Flut5Vector(0, 0),
        Flut5Vector(30, 0),
        Flut5Vector(0, 30),
      ];
      final forward = world().createPolygon(0, 0, corners);
      final backward = world().createPolygon(0, 0, corners.reversed.toList());
      expect(backward.localCorners.map(at), forward.localCorners.map(at));
    });

    test('shapes that are not convex polygons are rejected', () {
      final physics = world();
      expect(
        () =>
            physics.createPolygon(0, 0, [Flut5Vector(0, 0), Flut5Vector(1, 0)]),
        throwsArgumentError,
      );
      expect(
        () => physics.createPolygon(0, 0, [
          Flut5Vector(0, 0),
          Flut5Vector(0, 0),
          Flut5Vector(0, 10),
        ]),
        throwsArgumentError,
      );
      expect(
        () => physics.createPolygon(0, 0, [
          Flut5Vector(0, 0),
          Flut5Vector(10, 0),
          Flut5Vector(20, 0),
        ]),
        throwsArgumentError,
      );
      expect(
        () => physics.createPolygon(0, 0, [
          Flut5Vector(0, 0),
          Flut5Vector(40, 0),
          Flut5Vector(40, 40),
          Flut5Vector(20, 10), // the dent
          Flut5Vector(0, 40),
        ]),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('(20.0, 10.0) makes a dent'),
          ),
        ),
      );
      expect(() => physics.createRect(0, 0, 0, 10), throwsArgumentError);
    });

    test('static: no gravity, but moves by its own velocity', () {
      final physics = world(gravity: 0.2);
      final platform = physics.createRect(100, 100, 50, 10)
        ..isStatic = true
        ..velocity.x = 1;
      physics.update();
      expect((platform.x, platform.y), (101, 100));
    });

    test('a particle lands on a static platform and rests on it', () {
      final physics = world(gravity: 0.2)..polygonRestitution = 0;
      physics.createRect(200, 80, 400, 20).isStatic = true; // top at 70
      final ball = physics.createParticle(200, 20)..radius = 10;
      for (var i = 0; i < 200; i++) {
        physics.update();
      }
      expect(ball.y, closeTo(60, 1e-9));
      expect(ball.velocity.y, 0.0);
    });

    test('a particle bounces off the side of a rect', () {
      final physics = world();
      physics.createRect(100, 50, 20, 60).isStatic = true; // left side x = 90
      final ball = physics.createParticle(75, 50)
        ..radius = 10
        ..velocity.x = 7;
      physics.update(); // moves to 82: 2 into the side
      expect(ball.x, closeTo(80, 1e-9));
      expect(ball.velocity.x, closeTo(-7, 1e-9));
      expect(ball.velocity.y, closeTo(0, 1e-9));
    });

    test('a particle hitting a corner bounces back along the diagonal', () {
      final physics = world();
      physics.createRect(100, 100, 20, 20).isStatic = true; // corner (90, 90)
      final ball = physics.createParticle(77, 77)
        ..radius = 15
        ..velocity.setValues(3, 3, 0);
      physics.update();
      expect(ball.velocity.x, closeTo(-3, 1e-9));
      expect(ball.velocity.y, closeTo(-3, 1e-9));
    });

    test('a particle inside a polygon is pushed out the nearest side', () {
      final physics = world();
      physics.createRect(100, 100, 100, 20).isStatic = true; // top at 90
      final ball = physics.createParticle(100, 93)..radius = 5;
      physics.update();
      expect(ball.y, closeTo(85, 1e-9));
      expect(ball.x, 100.0);
    });

    test('a box falls onto a platform and rests flat on it', () {
      final physics = world(gravity: 0.2)
        ..rotationMode = .physical
        ..polygonRestitution = 0;
      physics.createRect(200, 200, 400, 20).isStatic = true; // top at 190
      final box = physics.createRect(200, 100, 40, 40);
      for (var i = 0; i < 300; i++) {
        physics.update();
      }
      expect(box.y, closeTo(170, 1e-6));
      expect(box.x, closeTo(200, 1e-6));
      expect(box.angle, closeTo(0, 1e-6));
    });

    test('physical: a tilted box tips over onto its face', () {
      final physics = world(gravity: 0.2)
        ..rotationMode = .physical
        ..polygonRestitution = 0;
      physics.createRect(200, 200, 400, 20).isStatic = true;
      final box = physics.createRect(200, 100, 40, 40)..angle = 0.3;
      for (var i = 0; i < 600; i++) {
        physics.update();
      }
      expect(box.angle, closeTo(0, 0.01));
      expect(box.y, closeTo(170, 0.1));
    });

    for (final mode in [
      PhysicsRotationMode.none,
      PhysicsRotationMode.cosmetic,
    ]) {
      test('${mode.name}: a tilted box lands without turning', () {
        final physics = world(gravity: 0.2)
          ..rotationMode = mode
          ..polygonRestitution = 0;
        physics.createRect(200, 200, 400, 20).isStatic = true;
        final box = physics.createRect(200, 100, 40, 40)..angle = 0.3;
        for (var i = 0; i < 300; i++) {
          physics.update();
        }
        expect(box.angle, 0.3);
        expect(box.angularVelocity, 0.0);
      });
    }

    test('equal boxes hitting head on swap velocities', () {
      final physics = world();
      final a = physics.createRect(100, 50, 20, 20)..velocity.x = 2;
      final b = physics.createRect(122, 50, 20, 20)..velocity.x = -2;
      physics.update();
      expect(a.velocity.x, closeTo(-2, 1e-9));
      expect(b.velocity.x, closeTo(2, 1e-9));
      expect(b.x - a.x, closeTo(20, 1e-9)); // pushed apart to just touching
    });

    test('physical: a head-on hit adds no spin', () {
      final physics = world()..rotationMode = .physical;
      final a = physics.createRect(100, 50, 20, 20)..velocity.x = 2;
      final b = physics.createRect(122, 50, 20, 20)..velocity.x = -2;
      physics.update();
      expect(a.angularVelocity, closeTo(0, 1e-9));
      expect(b.angularVelocity, closeTo(0, 1e-9));
      expect(a.velocity.x, closeTo(-2, 1e-6));
    });

    test('physical: an off-center hit spins both and keeps momentum', () {
      final physics = world()..rotationMode = .physical;
      final a = physics.createRect(100, 50, 20, 20)..velocity.x = 2;
      final b = physics.createRect(121, 60, 20, 20);
      physics.update();
      expect(a.angularVelocity, isNot(closeTo(0, 1e-6)));
      expect(b.angularVelocity, isNot(closeTo(0, 1e-6)));
      expect(a.velocity.x + b.velocity.x, closeTo(2, 1e-9));
      expect(a.velocity.y + b.velocity.y, closeTo(0, 1e-9));
    });

    test('boxes in a deep pile settle and stay put', () {
      final world = openBox();
      final random = math.Random(3);
      for (var i = 0; i < 200; i++) {
        world.createRect(60 + random.nextDouble() * 680, 60, 40, 28).damping =
            0.98;
        run(world, 4);
      }
      run(world, 1200);
      final bottom = world.polygons.where((p) => p.y > 540).toList();
      final (:average, :most) = movementOf(world, bottom);
      expect(average, lessThan(0.3));
      expect(most, lessThan(28 / 2)); // half a box
    });

    test('boxes in a tall stack never change places', () {
      final world = openBox()..rotationMode = PhysicsRotationMode.none;
      final stack = [
        for (var i = 0; i < 10; i++)
          world.createRect(400, 580 - i * 40.0, 60, 40)..damping = 0.99,
      ];
      run(world, 1200);
      for (var i = 0; i < 100; i++) {
        world.update();
        for (var box = 1; box < stack.length; box++) {
          expect(stack[box].y, lessThan(stack[box - 1].y));
        }
      }
      expect(movementOf(world, stack).most, lessThan(0.5));
    });

    /// Ten boxes on each other, each a little off the one below it.
    List<Flut5PhysicsRect> stackOfTen(Flut5PhysicsEngine world) => [
      for (var i = 0; i < 10; i++)
        world.createRect(400.0 + (i % 3 - 1) * 2, 585.0 - i * 30, 40, 30),
    ];

    test('a stack of boxes stands, and stands still', () {
      final world = openBox();
      final stack = stackOfTen(world);
      final startX = [for (final box in stack) box.x];
      run(world, 3000);
      for (final (i, box) in stack.indexed) {
        expect(box.x, closeTo(startX[i], 1));
        expect(box.y, closeTo(585 - i * 30, 1.5));
        expect(box.angle, closeTo(0, 0.01));
      }
      expect(movementOf(world, stack).most, lessThan(1e-3));
    });

    test('a stack does not notice other bodies come and go', () {
      final world = openBox();
      final others = [
        for (var i = 0; i < 4; i++)
          world.createRect(60.0 + 40 * i, 590, 20, 20),
      ];
      final stack = stackOfTen(world);
      run(world, 1000);
      for (final other in others) {
        world.remove(other);
        // Looking for something takes the removed body out of the lists, and
        // the next one goes before the world was updated.
        world.castRayClosest(0, 0, 1, 0);
        if (other == others.first) continue;
        world.createRect(700, 100, 10, 10);
        expect(movementOf(world, stack, updates: 30).most, lessThan(1e-3));
      }
    });

    test('a pile of boxes comes to rest and stays as high as it is', () {
      final world = openBox();
      final random = math.Random(3);
      for (var i = 0; i < 120; i++) {
        world.createRect(40 + random.nextDouble() * 720, 20, 40, 30).damping =
            0.98;
        run(world, 5);
      }
      run(world, 1000);
      expect(movementOf(world, world.polygons).most, lessThan(0.05));
      // Sunk into each other, they reach up to about 450.
      final top = world.polygons.map((box) => box.y).reduce(math.min);
      expect(top, lessThan(400));
    });

    test('a box comes to rest wherever gravity points', () {
      for (final (gravityX, gravityY) in [
        (0.0, 0.3),
        (0.0, -0.3),
        (0.3, 0.0),
        (-0.3, 0.0),
      ]) {
        final world = openBox()
          ..windowBoundsCollision()
          ..windowBoundsRestitution = 0.6
          ..gravity = Flut5Vector(gravityX, gravityY);
        final box = world.createRect(200, 200, 40, 20);
        run(world, 1500);
        expect(movementOf(world, [box]).most, lessThan(1e-6));
      }
    });

    test('a box bouncing without friction never gains energy', () {
      for (var seed = 1; seed <= 4; seed++) {
        final world = openBox()
          ..windowBoundsCollision()
          ..setGravity(0)
          ..friction = 0
          ..windowBoundsRestitution = 1;
        final box = world.createRect(200, 200, 60, 30)..angularVelocity = 0.05;
        final direction = math.Random(seed).nextDouble() * 2 * math.pi;
        box.velocity.setValues(
          10 * math.cos(direction),
          10 * math.sin(direction),
          0,
        );
        double energy() =>
            box.mass * box.velocity.length2 +
            box.momentOfInertia * box.angularVelocity * box.angularVelocity;
        final atStart = energy();
        run(world, 1500);
        expect(energy() / atStart, closeTo(1, 0.001));
      }
    });

    test('a bouncy box comes to rest', () {
      for (final (x, y) in [(0.0, 0.3), (0.3, 0.0)]) {
        final world = openBox()..gravity = Flut5Vector(x, y);
        world.windowBoundsRestitution = 0.6;
        final box = world.createRect(200, 200, 40, 20);
        run(world, 3000);
        expect(movementOf(world, [box]).most, lessThan(1e-9));
      }
    });

    test('friction holds a box where it is on a slope', () {
      for (final substeps in [1, 3]) {
        final world = openBox()..substeps = substeps;
        const slope = 0.3;
        world.createRect(400, 400, 1000, 20)
          ..isStatic = true
          ..angle = slope;
        final box = world.createRect(
          400 + 25 * math.sin(slope),
          400 - 25 * math.cos(slope),
          40,
          30,
        )..angle = slope;
        run(world, 200);
        final (x, y) = (box.x, box.y);
        run(world, 500);
        expect(box.x, closeTo(x, 1e-6));
        expect(box.y, closeTo(y, 1e-6));

        // Without enough of it, the box still slides off.
        world.friction = 0.1;
        run(world, 100);
        expect(box.x, greaterThan(x + 100));
      }
    });

    test('friction holds a box on the floor under leaning gravity', () {
      final world = openBox()..gravity = Flut5Vector(0.1, 0.3);
      final box = world.createRect(200, 585, 40, 30);
      run(world, 100);
      final x = box.x;
      run(world, 500);
      expect(box.x, closeTo(x, 1e-6));
    });

    test('a box falls to the window floor and rests on it', () {
      final physics = world(gravity: 0.2)
        ..windowBoundsCollision()
        ..windowBoundsRestitution = 0;
      final box = physics.createRect(100, 20, 20, 20);
      for (var i = 0; i < 300; i++) {
        physics.update();
      }
      expect(box.y, closeTo(290, 1e-9));
      expect(box.velocity.y, closeTo(0, 1e-9));
    });

    test('a moving box cannot push a static one', () {
      final physics = world();
      final wall = physics.createRect(100, 50, 20, 60)..isStatic = true;
      final box = physics.createRect(75, 50, 20, 20)..velocity.x = 7;
      physics.update();
      expect((wall.x, wall.y, wall.angle), (100, 50, 0));
      expect(box.velocity.x, closeTo(-7, 1e-9));
    });

    test('static polygons never collide with each other', () {
      final physics = world();
      final a = physics.createRect(100, 50, 40, 40)..isStatic = true;
      final b = physics.createRect(110, 50, 40, 40)..isStatic = true;
      physics.update();
      expect((a.x, b.x), (100, 110));
    });

    test('remove drops a polygon', () {
      final physics = world();
      final rect = physics.createRect(0, 0, 10, 10);
      expect(physics.remove(rect), isTrue);
      expect(physics.polygons, isEmpty);
      expect(physics.bodies, isEmpty);
    });

    test('collisionIterations is shared, and validated with restitution', () {
      final physics = world();
      expect(physics.collisionIterations, 2);
      physics.particleCollision(iterations: 3);
      expect(physics.collisionIterations, 3);
      physics.particleCollision(); // keeps it
      expect(physics.collisionIterations, 3);
      expect(() => physics.collisionIterations = 0, throwsArgumentError);
      expect(() => physics.polygonRestitution = -1, throwsArgumentError);
      expect(Flut5Engine().polygonRestitution(0.5), 0.5);
    });

    test('a polygon collides with the particles around it, among many', () {
      final physics = world()..noParticleCollision();
      physics.createRect(200, 150, 100, 60).isStatic = true;
      // A crowd elsewhere, so only a few of the particles are near it.
      for (var i = 0; i < 300; i++) {
        physics.createParticle((i % 30) * 4.0, (i ~/ 30) * 4.0).radius = 1;
      }
      final left = physics.createParticle(149, 150)..radius = 3;
      final right = physics.createParticle(251, 160)..radius = 3;
      final above = physics.createParticle(170, 119)..radius = 3;
      final below = physics.createParticle(230, 181)..radius = 3;
      final clear = physics.createParticle(146, 150)..radius = 3;
      final big = physics.createParticle(200, 80)..radius = 50;
      physics.update();
      expect(left.x, closeTo(147, 1e-9));
      expect(right.x, closeTo(253, 1e-9));
      expect(above.y, closeTo(117, 1e-9));
      expect(below.y, closeTo(183, 1e-9));
      expect(clear.x, 146);
      expect(big.y, closeTo(70, 1e-9));
    });

    test('points with no radius still collide with polygons', () {
      final physics = world();
      physics.createRect(200, 150, 100, 60).isStatic = true;
      for (var i = 0; i < 300; i++) {
        physics.createParticle((i % 30) * 4.0, (i ~/ 30) * 4.0);
      }
      final inside = physics.createParticle(152, 150);
      physics.update();
      expect(inside.x, closeTo(150, 1e-9));
    });
  });

  group('Sleeping', () {
    /// A ball and a box asleep on a platform, side by side.
    (Flut5PhysicsEngine, Flut5PhysicsPolygon, List<Flut5PhysicsRigidBody>)
    asleepOnPlatform() {
      final world = openBox()..sleeping = true;
      final platform = world.createRect(400, 300, 200, 20)..isStatic = true;
      final sleepers = [
        world.createParticle(370, 270)..radius = 10,
        world.createRect(430, 270, 20, 20),
      ];
      run(world, 200);
      for (final body in sleepers) {
        expect(body.isSleeping, isTrue);
        expect(body.y, closeTo(280, 0.01));
      }
      return (world, platform, sleepers);
    }

    test('bodies wake and fall when what they lie on is removed', () {
      final (world, platform, sleepers) = asleepOnPlatform();
      world.remove(platform);
      run(world, 30);
      for (final body in sleepers) {
        expect(body.y, greaterThan(350));
      }
    });

    test('bodies wake when what they lie on moves, turns or drives off', () {
      for (final move in <void Function(Flut5PhysicsPolygon)>[
        (platform) => platform.x += 400,
        (platform) => platform.position.y += 200,
        (platform) => platform.angle = 1.2,
        (platform) => platform.velocity.y = 20,
      ]) {
        final (world, platform, sleepers) = asleepOnPlatform();
        move(platform);
        run(world, 15);
        for (final body in sleepers) {
          expect(body.y, greaterThan(290));
        }
      }
    });

    test('a pile wakes from the bottom to the top', () {
      final world = openBox()..sleeping = true;
      final pinned = world.createParticle(400, 500)
        ..radius = 10
        ..isStatic = true;
      final column = [
        for (var i = 1; i <= 3; i++)
          world.createParticle(400, 500 - i * 20.0)..radius = 10,
      ];
      // Put to sleep by hand: a column balancing on a ball is about to fall.
      for (final ball in column) {
        ball.updateSleepCounter(true, 1);
      }
      world.update();
      expect(column.every((ball) => ball.isSleeping), isTrue);
      world.remove(pinned);
      run(world, 20);
      expect(column.last.y, greaterThan(460));
    });

    test('a sleeper wakes when the one under it is knocked away', () {
      final world = openBox()
        ..sleeping = true
        ..setGravity(0.3);
      final under = world.createParticle(400, 590)..radius = 10;
      // A hair above it, so the hit reaches only the one below.
      final onTop = world.createParticle(400, 569.6)..radius = 10;
      for (final ball in [under, onTop]) {
        ball.updateSleepCounter(true, 1);
      }
      world.update();
      expect(under.isSleeping && onTop.isSleeping, isTrue);
      world.createParticle(362, 590)
        ..radius = 10
        ..mass = 50
        ..velocity.x = 25;
      run(world, 20);
      expect(under.x, greaterThan(430));
      expect(onTop.y, greaterThan(580));
    });

    test('bodies wake when gravity, friction or the window edges change', () {
      for (final change in <void Function(Flut5PhysicsEngine)>[
        (world) => world.setGravity(-0.3),
        (world) => world.gravity.y = -0.3,
        (world) => world.noWindowBoundsCollision(),
        (world) => world.sleeping = false,
        (world) => world.friction = 0.1,
      ]) {
        final world = openBox()..sleeping = true;
        final ball = world.createParticle(300, 590)..radius = 10;
        final box = world.createRect(500, 590, 20, 20);
        run(world, 100);
        expect(ball.isSleeping && box.isSleeping, isTrue);
        change(world);
        world.update();
        expect(ball.isSleeping || box.isSleeping, isFalse);
      }
    });

    test('bodies that touch fall asleep together', () {
      for (final build in <void Function(Flut5PhysicsEngine)>[
        (world) {
          for (var i = 0; i < 5; i++) {
            world.createRect(400, 585.0 - i * 30, 40, 30);
          }
        },
        (world) {
          final random = math.Random(3);
          for (var i = 0; i < 100; i++) {
            world.createParticle(40 + random.nextDouble() * 720, 60)
              ..radius = 15
              ..damping = 0.98;
            run(world, 3);
          }
        },
        (world) {
          final random = math.Random(3);
          for (var i = 0; i < 60; i++) {
            world
                    .createRect(40 + random.nextDouble() * 720, 20, 40, 30)
                    .damping =
                0.98;
            run(world, 3);
          }
        },
      ]) {
        final world = openBox()..sleeping = true;
        build(world);
        run(world, 2500);
        final bodies = [...world.particles, ...world.polygons];
        expect(bodies.where((body) => !body.isSleeping), isEmpty);
        expect(movementOf(world, bodies).most, 0);
      }
    });

    test('a body stays awake as long as one it touches does', () {
      final world = openBox()..sleeping = true;
      final soft = world.createSoftRect(400, 560, 80, 80);
      final onTop = world.createRect(400, 505, 30, 30);
      final besideIt = world.createParticle(600, 590)..radius = 10;
      run(world, 600);
      expect(onTop.y, lessThan(530), reason: 'still on the soft body');
      expect(soft.particles.any((particle) => particle.isSleeping), isFalse);
      expect(onTop.isSleeping, isFalse);
      expect(besideIt.isSleeping, isTrue);
    });

    test('a body that a force acts on stays awake, even if it is held', () {
      final world = openBox()..sleeping = true;
      final pressed = world.createParticle(12, 588)..radius = 12;
      for (var i = 0; i < 200; i++) {
        pressed.applyForce(Flut5Vector(-0.5, 0));
        world.update();
      }
      expect(pressed.isSleeping, isFalse);
      run(world, 100);
      expect(pressed.isSleeping, isTrue);
    });

    test('bodies far from the change sleep on', () {
      final (world, platform, _) = asleepOnPlatform();
      final far = world.createParticle(100, 590)..radius = 10;
      run(world, 100);
      expect(far.isSleeping, isTrue);
      world.remove(platform);
      run(world, 5);
      expect(far.isSleeping, isTrue);
    });
  });

  group('Soft bodies', () {
    /// A physics world with gravity [gravity], in a 400 × 300 window.
    Flut5PhysicsEngine world({double gravity = 0}) {
      final engine = Flut5Engine()
        ..environment = const SketchEnvironment().withSize(
          const Size(400, 300),
        );
      return engine.physicsEngine..setGravity(gravity);
    }

    /// Every particle's position, to compare before and after a step.
    List<(double, double)> positions(Flut5PhysicsSoftBody body) => [
      for (final p in body.particles) (p.x, p.y),
    ];

    /// Expects [actual] positions to match [expected] within [tolerance].
    void expectPositions(
      List<(double, double)> actual,
      List<(double, double)> expected, {
      double tolerance = 1e-9,
    }) {
      expect(actual, hasLength(expected.length));
      for (var i = 0; i < actual.length; i++) {
        expect(actual[i].$1, closeTo(expected[i].$1, tolerance), reason: '#$i');
        expect(actual[i].$2, closeTo(expected[i].$2, tolerance), reason: '#$i');
      }
    }

    /// Bounding box size of [body]'s particle centers.
    (double, double) size(Flut5PhysicsSoftBody body) {
      final xs = body.particles.map((p) => p.x);
      final ys = body.particles.map((p) => p.y);
      return (
        xs.reduce(math.max) - xs.reduce(math.min),
        ys.reduce(math.max) - ys.reduce(math.min),
      );
    }

    /// How many grid cells of [rect] are turned inside out.
    int flippedCells(Flut5PhysicsSoftRect rect) {
      var flipped = 0;
      for (var row = 0; row + 1 < rect.rows; row++) {
        for (var column = 0; column + 1 < rect.columns; column++) {
          final topLeft = rect.particleAt(column, row);
          final topRight = rect.particleAt(column + 1, row);
          final bottomRight = rect.particleAt(column + 1, row + 1);
          final bottomLeft = rect.particleAt(column, row + 1);
          final crossDiagonals =
              (bottomRight.x - topLeft.x) * (bottomLeft.y - topRight.y) -
              (bottomRight.y - topLeft.y) * (bottomLeft.x - topRight.x);
          if (crossDiagonals < 0) flipped++;
        }
      }
      return flipped;
    }

    test('createSoftRect: a registered grid with corners on the rect', () {
      final physics = world();
      final rect = physics.createSoftRect(200, 100, 160, 100, resolution: 8);
      expect((rect.columns, rect.rows), (8, 5));
      expect((rect.width, rect.height), (160, 100));
      expect(rect.particles, hasLength(40));
      final topLeft = rect.particleAt(0, 0);
      final bottomRight = rect.particleAt(7, 4);
      expect((topLeft.x, topLeft.y), (120, 50));
      expect((bottomRight.x, bottomRight.y), (280, 150));

      expect(physics.softBodies, [rect]);
      expect(physics.particles, rect.particles);
      expect(physics.bodies, [rect, ...rect.particles]);
      expect(physics.springs, isEmpty); // its springs are its own
      // Across, down, both diagonals, and two steps across and down.
      expect(rect.springs, hasLength(35 + 32 + 2 * 28 + 30 + 24));
      for (final spring in rect.springs) {
        expect(
          spring.restLength,
          spring.a.position.distanceTo(spring.b.position),
        );
      }
    });

    test('resolution counts particles along the longer side', () {
      final physics = world();
      Flut5PhysicsSoftRect grid(double w, double h, int resolution) =>
          physics.createSoftRect(0, 0, w, h, resolution: resolution);
      final tall = grid(40, 200, 8);
      expect((tall.columns, tall.rows), (2, 8));
      final square = grid(100, 100, 5);
      expect((square.columns, square.rows), (5, 5));
      final strip = grid(300, 10, 6);
      expect((strip.columns, strip.rows), (6, 2)); // never fewer than 2
      final smallest = grid(50, 50, 2);
      expect(smallest.particles, hasLength(4));
    });

    test('particleRadius defaults to half the gap between neighbors', () {
      final physics = world();
      // Gaps: 160 / 7 across, 100 / 4 down — the smaller one counts.
      final touching = physics.createSoftRect(0, 0, 160, 100);
      for (final p in touching.particles) {
        expect(p.radius, closeTo(160 / 7 / 2, 1e-9));
      }
      final sized = physics.createSoftRect(0, 0, 160, 100, particleRadius: 3);
      expect(sized.particles.every((p) => p.radius == 3), isTrue);
    });

    test('outline runs clockwise around the edge from the top-left', () {
      final rect = world().createSoftRect(0, 0, 100, 100, resolution: 3);
      Flut5PhysicsParticle at(int column, int row) =>
          rect.particleAt(column, row);
      expect(rect.outline, [
        at(0, 0), at(1, 0), at(2, 0), //
        at(2, 1), at(2, 2), at(1, 2), //
        at(0, 2), at(0, 1),
      ]);
    });

    test('its particles know their soft body; loose ones have none', () {
      final physics = world();
      final rect = physics.createSoftRect(0, 0, 50, 50);
      expect(rect.particles.every((p) => p.softBody == rect), isTrue);
      expect(physics.createParticle(0, 0).softBody, isNull);
    });

    test('invalid settings are rejected', () {
      final physics = world();
      expect(() => physics.createSoftRect(0, 0, 0, 10), throwsArgumentError);
      expect(
        () => physics.createSoftRect(0, 0, 10, 10, resolution: 1),
        throwsArgumentError,
      );
      expect(
        () => physics.createSoftRect(0, 0, 10, 10, particleRadius: -1),
        throwsArgumentError,
      );
      expect(
        () => physics.createSoftRect(0, 0, 10, 10, stiffness: 1.1),
        throwsArgumentError,
      );
      final rect = physics.createSoftRect(0, 0, 10, 10, resolution: 3);
      expect(() => rect.stiffness = -0.1, throwsArgumentError);
      expect(() => rect.particleAt(3, 0), throwsRangeError);
      expect(() => rect.particleAt(0, -1), throwsRangeError);
      expect(physics.softBodies, [rect]); // the failed ones never registered
    });

    test('left alone it keeps its shape exactly', () {
      final physics = world();
      final rect = physics.createSoftRect(200, 150, 120, 80);
      final before = positions(rect);
      for (var i = 0; i < 100; i++) {
        physics.update();
      }
      expectPositions(positions(rect), before);
    });

    test('squashed, it springs back and stops without turning', () {
      final physics = world();
      final rect = physics.createSoftRect(200, 150, 120, 80, stiffness: 0.3);
      for (var column = 0; column < rect.columns; column++) {
        rect.particleAt(column, 0).y += 30; // flatten the top row inward
      }
      for (var i = 0; i < 300; i++) {
        physics.update();
      }
      // Back in shape: every spring at its rest length.
      for (final spring in rect.springs) {
        final length = spring.a.position.distanceTo(spring.b.position);
        expect(length, closeTo(spring.restLength, 1e-3));
      }
      expect(flippedCells(rect), 0);
      // At rest, not slowly spinning: the springs only push its particles
      // against each other, which can't turn the body as a whole.
      for (final p in rect.particles) {
        expect(p.velocity.mag(), lessThan(1e-6));
      }
      final resting = positions(rect);
      for (var i = 0; i < 600; i++) {
        physics.update();
      }
      expectPositions(positions(rect), resting, tolerance: 1e-6);
    });

    test('its springs keep a spinning body spinning, not faster', () {
      final physics = world();
      final rect = physics.createSoftRect(200, 150, 120, 80);
      // Spin it a little around its center, clockwise on screen.
      for (final p in rect.particles) {
        p.velocity.setValues(-(p.y - 150) * 0.01, (p.x - 200) * 0.01, 0);
      }
      double angularMomentum() {
        var sum = 0.0;
        final count = rect.particles.length;
        final (cx, cy) = (
          rect.particles.map((p) => p.x).reduce((a, b) => a + b) / count,
          rect.particles.map((p) => p.y).reduce((a, b) => a + b) / count,
        );
        for (final p in rect.particles) {
          sum += (p.x - cx) * p.velocity.y - (p.y - cy) * p.velocity.x;
        }
        return sum;
      }

      final before = angularMomentum();
      for (var i = 0; i < 300; i++) {
        physics.update();
      }
      expect(angularMomentum(), closeTo(before, before.abs() * 1e-9));
      expect(size(rect).$1, lessThan(150)); // it really turned
    });

    test('stiffness 0 leaves the particles loose', () {
      final physics = world();
      final rect = physics.createSoftRect(200, 150, 120, 80, stiffness: 0);
      rect.particleAt(0, 0).x -= 30;
      final before = positions(rect);
      physics.update();
      expectPositions(positions(rect), before);
    });

    test('it falls to the floor, keeps its shape and rests there', () {
      // Without friction, which makes a resting soft body creep.
      final physics = world(gravity: 0.3)
        ..rotationMode = .none
        ..windowBoundsCollision()
        ..windowBoundsRestitution = 0.3;
      final rect = physics.createSoftRect(200, 100, 160, 100);
      for (var i = 0; i < 600; i++) {
        physics.update();
      }
      final (width, height) = size(rect);
      expect(width, closeTo(160, 5));
      expect(height, closeTo(100, 5));
      final radius = rect.particles.first.radius;
      for (final p in rect.particles) {
        expect(p.y, lessThanOrEqualTo(300 - radius + 1e-9));
      }
      // Resting: not a pixel of drift over another second.
      final resting = positions(rect);
      for (var i = 0; i < 60; i++) {
        physics.update();
      }
      expectPositions(positions(rect), resting, tolerance: 1e-6);
    });

    test('at rest it stays where it is, on the floor and on a slope', () {
      for (final angle in [0.0, 0.1]) {
        final world = openBox();
        world.createRect(400, 500, 780, 40)
          ..isStatic = true
          ..angle = angle;
        // Next to each other, right above the slope.
        double surfaceAt(double x) => 480 + (x - 400) * math.tan(angle);
        final bodies = [
          world.createSoftRect(150, surfaceAt(150) - 50, 80, 60),
          world.createSoftPolygon(400, surfaceAt(400) - 60, [
            for (var i = 0; i < 10; i++)
              Flut5Vector.fromAngle(i * math.pi / 5, i.isEven ? 50 : 22),
          ], stiffness: 1),
          if (angle == 0) world.createSoftCircle(650, 430, 40),
        ];
        run(world, 1500);
        final startX = [for (final body in bodies) middleOf(body).x];
        run(world, 1000);
        for (final (i, body) in bodies.indexed) {
          expect(middleOf(body).x, closeTo(startX[i], 0.3));
        }
      }
    });

    test('a soft circle rolls down a slope', () {
      final world = openBox()..noWindowBoundsCollision();
      world.createRect(2000, 300, 6000, 40)
        ..isStatic = true
        ..angle = 0.2;
      final wheel = world.createSoftCircle(100, -155, 40);
      double turned() {
        final onRim = wheel.outline.first, hub = middleOf(wheel);
        return math.atan2(onRim.y - hub.y, onRim.x - hub.x);
      }

      run(world, 60);
      var angle = turned(), sum = 0.0;
      final startX = middleOf(wheel).x;
      for (var i = 0; i < 150; i++) {
        world.update();
        final change = turned() - angle;
        sum += math.atan2(math.sin(change), math.cos(change));
        angle += change;
      }
      final way = (middleOf(wheel).x - startX) / math.cos(0.2);
      expect(way, greaterThan(100));
      expect(sum * 40, closeTo(way, way * 0.2));
    });

    test('a softer body squashes deeper on landing', () {
      double deepestSquash(double stiffness) {
        final physics = world(gravity: 0.3)..windowBoundsCollision();
        final rect = physics.createSoftRect(
          200,
          100,
          160,
          100,
          stiffness: stiffness,
        );
        var lowest = double.infinity;
        for (var i = 0; i < 200; i++) {
          physics.update();
          lowest = math.min(lowest, size(rect).$2);
        }
        return lowest;
      }

      final loose = deepestSquash(0.1);
      final medium = deepestSquash(0.3);
      final firm = deepestSquash(1);
      expect(loose, lessThan(medium));
      expect(medium, lessThan(firm));
      expect(loose, lessThan(80)); // it visibly gives…
      expect(firm, greaterThan(85)); // …or barely does
    });

    test('a hard landing cannot leave a fine grid folded over', () {
      // Landing at ~9.5 px a frame on 8 px cells: rows near the floor pass
      // each other for a frame or two, and springs alone would hold them
      // there, folded.
      final physics = world(gravity: 0.3)
        ..windowBoundsCollision()
        ..windowBoundsRestitution = 0.3;
      final rect = physics.createSoftRect(200, 100, 160, 100, resolution: 20);
      for (var i = 0; i < 600; i++) {
        physics.update();
      }
      expect(flippedCells(rect), 0);
      expect(size(rect).$2, closeTo(100, 5));
    });

    test('its particles pass through each other, not other particles', () {
      final physics = world()..particleCollision();
      // Radius 30 overlaps every neighbor 25 px away.
      final rect = physics.createSoftRect(
        200,
        150,
        100,
        100,
        resolution: 5,
        particleRadius: 30,
      );
      final before = positions(rect);
      physics.update();
      expectPositions(positions(rect), before);

      final intruder = physics.createParticle(150, 160)..radius = 5;
      physics.update();
      expect(intruder.x, isNot(150)); // pushed out by the corner particle
    });

    test('it lands on a static platform and rests on it', () {
      final physics = world(gravity: 0.3);
      physics.createRect(200, 250, 300, 20).isStatic = true;
      physics.polygonRestitution = 0;
      final rect = physics.createSoftRect(200, 100, 120, 80);
      for (var i = 0; i < 400; i++) {
        physics.update();
      }
      final platformTop = 240.0;
      for (var column = 0; column < rect.columns; column++) {
        final p = rect.particleAt(column, rect.rows - 1);
        expect(p.y + p.radius, closeTo(platformTop, 1));
      }
      expect(size(rect).$2, closeTo(80, 4));
    });

    test('remove takes its particles with it', () {
      final physics = world();
      final rect = physics.createSoftRect(0, 0, 50, 50);
      final loose = physics.createParticle(0, 0);
      expect(physics.remove(rect), isTrue);
      expect(physics.softBodies, isEmpty);
      expect(physics.particles, [loose]);
      expect(physics.bodies, [loose]);
      expect(physics.remove(rect), isFalse);
      physics.update(); // nothing left to pull
    });

    test('removing one particle tears it; its springs stop pulling', () {
      final physics = world();
      final rect = physics.createSoftRect(200, 150, 120, 80);
      final corner = rect.particleAt(0, 0);
      expect(physics.remove(corner), isTrue);
      expect(physics.particles, isNot(contains(corner)));
      corner.position.setValues(1000, 1000, 0); // far away, but gone
      final before = positions(rect);
      for (var i = 0; i < 30; i++) {
        physics.update();
      }
      // Nothing dragged toward it.
      expectPositions(positions(rect).sublist(1), before.sublist(1));
      expect((corner.x, corner.y), (1000, 1000)); // and it isn't stepped
    });

    /// How far [now] is from the shape [rest] made, once the rest shape is
    /// moved and turned to fit as closely as it can: the leftover distance
    /// per particle, as a share of the shape's size. `0` = same shape.
    double shapeError(
      List<(double, double)> rest,
      List<Flut5PhysicsParticle> now,
    ) {
      final count = rest.length;
      var restCenterX = 0.0, restCenterY = 0.0, centerX = 0.0, centerY = 0.0;
      for (var i = 0; i < count; i++) {
        restCenterX += rest[i].$1 / count;
        restCenterY += rest[i].$2 / count;
        centerX += now[i].x / count;
        centerY += now[i].y / count;
      }
      var sine = 0.0, cosine = 0.0, size = 0.0;
      for (var i = 0; i < count; i++) {
        final restX = rest[i].$1 - restCenterX;
        final restY = rest[i].$2 - restCenterY;
        final nowX = now[i].x - centerX, nowY = now[i].y - centerY;
        sine += restX * nowY - restY * nowX;
        cosine += restX * nowX + restY * nowY;
        size += restX * restX + restY * restY;
      }
      final turn = math.atan2(sine, cosine);
      var error = 0.0;
      for (var i = 0; i < count; i++) {
        final restX = rest[i].$1 - restCenterX;
        final restY = rest[i].$2 - restCenterY;
        final fitX = restX * math.cos(turn) - restY * math.sin(turn);
        final fitY = restX * math.sin(turn) + restY * math.cos(turn);
        final dx = now[i].x - centerX - fitX, dy = now[i].y - centerY - fitY;
        error += dx * dx + dy * dy;
      }
      return math.sqrt(error / size);
    }

    /// A 10-pointed star outline: tips 70 from the middle, dents 30.
    List<Flut5Vector> star() => [
      for (var i = 0; i < 10; i++)
        Flut5Vector.fromAngle(
          i * math.pi / 5 - math.pi / 2,
          i.isEven ? 70 : 30,
        ),
    ];

    /// The signed area inside [outline]: positive clockwise on screen.
    double signedArea(List<Flut5PhysicsParticle> outline) {
      var doubleArea = 0.0;
      for (var i = 0; i < outline.length; i++) {
        final a = outline[i], b = outline[(i + 1) % outline.length];
        doubleArea += a.x * b.y - b.x * a.y;
      }
      return doubleArea / 2;
    }

    test('createSoftBody: your own particles, springs, areas and outline', () {
      final physics = world();
      final body = physics.createSoftBody(
        200,
        100,
        [
          Flut5Vector(0, -40),
          Flut5Vector(40, 30),
          Flut5Vector(-40, 30),
          Flut5Vector(0, 7),
        ],
        springs: [(0, 1), (1, 2), (2, 0), (0, 3), (1, 3), (2, 3)],
        areas: [
          [0, 1, 3],
          [1, 2, 3],
          [2, 0, 3],
        ],
        outline: [0, 1, 2],
      );
      expect(physics.softBodies, [body]);
      expect(physics.particles, body.particles);
      expect(
        [for (final p in body.particles) (p.x, p.y)],
        [(200, 60), (240, 130), (160, 130), (200, 107)],
      );
      expect(body.springs.map((s) => (s.a, s.b)).first, (
        body.particles[0],
        body.particles[1],
      ));
      expect(body.areas, hasLength(3));
      expect(body.areas.first.particles, [
        body.particles[0],
        body.particles[1],
        body.particles[3],
      ]);
      expect(body.outline, body.particles.sublist(0, 3));
      expect(body.keepShape, isTrue);
      // Each particle's radius is half the shortest spring.
      final shortest = body.springs.map((s) => s.restLength).reduce(math.min);
      expect(body.particles.first.radius, closeTo(shortest / 2, 1e-9));
    });

    test('createSoftBody rejects a broken structure', () {
      final physics = world();
      final points = [
        Flut5Vector(0, 0),
        Flut5Vector(10, 0),
        Flut5Vector(0, 10),
      ];
      expect(
        () => physics.createSoftBody(0, 0, points, springs: [(0, 3)]),
        throwsRangeError,
      );
      expect(
        () => physics.createSoftBody(0, 0, points, springs: [(1, 1)]),
        throwsArgumentError,
      );
      expect(
        () => physics.createSoftBody(
          0,
          0,
          points,
          areas: [
            [0, 1],
          ],
        ),
        throwsArgumentError,
      );
      expect(
        () => physics.createSoftBody(0, 0, points, outline: [5]),
        throwsRangeError,
      );
      expect(physics.softBodies, isEmpty);
    });

    test('an area remembers which way it runs', () {
      final physics = world();
      final points = [
        Flut5Vector(0, 0),
        Flut5Vector(10, 0),
        Flut5Vector(0, 10),
      ];
      final body = physics.createSoftBody(
        0,
        0,
        points,
        areas: [
          [0, 1, 2],
          [0, 2, 1],
        ],
      );
      expect(body.areas.map((a) => a.restArea), [50, -50]);
    });

    test('createSoftPolygon spreads the extra particles by edge length', () {
      final physics = world();
      // A 200 × 50 bar: 6 extra particles, 2.4 for each long side and 0.6
      // for each short one — the short sides win the rounding.
      final bar = physics.createSoftPolygon(100, 100, [
        Flut5Vector(-100, -25),
        Flut5Vector(100, -25),
        Flut5Vector(100, 25),
        Flut5Vector(-100, 25),
      ], resolution: 10);
      expectPositions(positions(bar), [
        (0, 75), (200 / 3, 75), (400 / 3, 75), (200, 75), // top: 2 extra
        (200, 100), // right side: 1 extra
        (200, 125), (400 / 3, 125), (200 / 3, 125), (0, 125), // bottom
        (0, 100), // left side
      ]);
      expect(bar.outline, bar.particles);
      expect(bar.springs, hasLength(20)); // next along, and the one after
      expect(bar.areas.single.particles, bar.particles); // the whole inside
      for (final p in bar.particles) {
        expect(p.radius, closeTo(25 / 2, 1e-9)); // half the shortest gap
      }
    });

    test('createSoftPolygon runs the outline clockwise either way', () {
      final physics = world();
      final corners = star();
      final forward = physics.createSoftPolygon(0, 0, corners);
      final backward = physics.createSoftPolygon(
        0,
        0,
        corners.reversed.toList(),
      );
      expect(signedArea(forward.outline), greaterThan(0));
      expect(signedArea(backward.outline), greaterThan(0));
      expect(
        signedArea(backward.outline),
        closeTo(signedArea(forward.outline), 1e-9),
      );
      expect(forward.particles, hasLength(10)); // one per corner by default
    });

    test('createSoftCircle puts its particles evenly around the circle', () {
      final blob = world().createSoftCircle(200, 100, 50, resolution: 12);
      expect(blob.particles, hasLength(12));
      for (final p in blob.particles) {
        expect(
          math.sqrt(math.pow(p.x - 200, 2) + math.pow(p.y - 100, 2)),
          closeTo(50, 1e-9),
        );
      }
      expect(signedArea(blob.outline), greaterThan(0));
    });

    test('invalid outlines are rejected', () {
      final physics = world();
      Flut5Vector at(double x, double y) => Flut5Vector(x, y);
      expect(
        () => physics.createSoftPolygon(0, 0, [at(0, 0), at(10, 0)]),
        throwsArgumentError,
      );
      expect(
        () => physics.createSoftPolygon(0, 0, [at(0, 0), at(0, 0), at(0, 9)]),
        throwsArgumentError,
      );
      expect(
        () => physics.createSoftPolygon(0, 0, [at(0, 0), at(5, 0), at(9, 0)]),
        throwsArgumentError, // no area
      );
      expect(
        () => physics.createSoftPolygon(0, 0, [
          at(0, 0), at(10, 10), at(10, 0), at(0, 10), // a bow tie
        ]),
        throwsArgumentError,
      );
      expect(
        () => physics.createSoftPolygon(0, 0, star(), resolution: 9),
        throwsArgumentError, // fewer than the 10 corners
      );
      expect(() => physics.createSoftCircle(0, 0, 0), throwsArgumentError);
      expect(
        () => physics.createSoftCircle(0, 0, 10, resolution: 2),
        throwsArgumentError,
      );
      expect(physics.softBodies, isEmpty);
    });

    test('a soft star lands, squashes and gets its points back', () {
      // Without friction, which makes a resting soft body creep.
      final physics = world(gravity: 0.3)
        ..rotationMode = .none
        ..windowBoundsCollision()
        ..windowBoundsRestitution = 0.3;
      final softStar = physics.createSoftPolygon(
        200,
        100,
        star(),
        resolution: 40,
      );
      final rest = positions(softStar);
      var worst = 0.0;
      for (var i = 0; i < 900; i++) {
        physics.update();
        worst = math.max(worst, shapeError(rest, softStar.particles));
      }
      expect(worst, greaterThan(0.05)); // it really squashed…
      expect(shapeError(rest, softStar.particles), lessThan(0.04)); // …and back
      expect(signedArea(softStar.outline), greaterThan(0)); // never inside out
      final resting = positions(softStar);
      for (var i = 0; i < 60; i++) {
        physics.update();
      }
      expectPositions(positions(softStar), resting, tolerance: 1e-6);
    });

    test('without keepShape an outline-only blob slumps like a balloon', () {
      double restingError({required bool keepShape}) {
        final physics = world(gravity: 0.3)
          ..windowBoundsCollision()
          ..windowBoundsRestitution = 0.3;
        final blob = physics.createSoftCircle(200, 100, 60)
          ..keepShape = keepShape;
        final rest = positions(blob);
        for (var i = 0; i < 900; i++) {
          physics.update();
        }
        return shapeError(rest, blob.particles);
      }

      expect(restingError(keepShape: true), lessThan(0.05));
      expect(restingError(keepShape: false), greaterThan(0.15));
    });

    test('keepShape holds up even a loose, tall grid', () {
      final physics = world(gravity: 0.3)
        ..windowBoundsCollision()
        ..windowBoundsRestitution = 0.3;
      final rect = physics.createSoftRect(200, 100, 120, 120, stiffness: 0.1);
      for (var i = 0; i < 900; i++) {
        physics.update();
      }
      expect(size(rect).$2, greaterThan(0.9 * 120));
      expect(flippedCells(rect), 0);
    });

    test('keepShape never moves or turns a body back', () {
      final physics = world();
      final blob = physics.createSoftPolygon(200, 150, star(), resolution: 20);
      // Carry it somewhere else, turned a quarter, without bending it.
      for (final p in blob.particles) {
        final offsetX = p.x - 200, offsetY = p.y - 150;
        p.position.setValues(300 - offsetY, 100 + offsetX, 0);
      }
      final moved = positions(blob);
      for (var i = 0; i < 30; i++) {
        physics.update();
      }
      expectPositions(positions(blob), moved, tolerance: 1e-6);
    });

    test('clear drops soft bodies too', () {
      final physics = world();
      physics.createSoftRect(0, 0, 50, 50);
      physics.clear();
      expect(physics.softBodies, isEmpty);
      expect(physics.particles, isEmpty);
    });
  });
}
