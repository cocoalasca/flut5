import 'dart:math' as math;

import 'package:flut5/flut5.dart';
import 'package:material_ui/material_ui.dart';

import 'scenarios.dart';

const List<int> _movingCaptureSteps = [0, 12, 30];

/// Common physics sketches that the other scenes don't cover: a pile at rest,
/// particles that come and go, soft bodies, and stacked boxes.
final List<BenchScenarioSpec> physicsScenarioCatalog = [
  BenchScenarioSpec(
    id: 'physics_pile_1500',
    title: 'Physics: a pile of 1,500 balls that has come to rest',
    category: 'feature',
    seed: 41,
    elementCount: 1500,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => PhysicsPileBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'physics_fountain_1500',
    title: 'Physics: a fountain of 1,500 balls, 10 new and 10 gone per frame',
    category: 'feature',
    seed: 42,
    elementCount: 1500,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => PhysicsFountainBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'physics_soft_40',
    title: 'Physics: 40 soft bodies in a heap',
    category: 'feature',
    seed: 43,
    elementCount: 40,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => PhysicsSoftBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'physics_boxes_240',
    title: 'Physics: 240 boxes in stacks of eight, a ball rolling into them',
    category: 'feature',
    seed: 44,
    elementCount: 240,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => PhysicsBoxesBenchScenario(),
  ),
];

/// Updates the engine by hand, with a stopwatch around it.
abstract class PhysicsBenchScenario({super.flut5}) extends BenchScenario {
  final Stopwatch _physicsTime = Stopwatch();

  /// Updates that pass before the first frame.
  int get updatesBefore => 0;

  void createBodies(math.Random rng);

  void beforeUpdate() {}

  void drawBodies();

  @override
  Future<void> setupScenario() async {
    physicsEngine
      ..clear()
      ..updateTiming = PhysicsUpdateTiming.manual
      ..setGravity(0.2)
      ..particleRestitution = 0.3
      ..polygonRestitution = 0.1
      ..windowBoundsRestitution = 0.3
      ..windowBoundsCollision();
    createBodies(math.Random(seed));
    for (var i = 0; i < updatesBefore; i++) {
      beforeUpdate();
      physicsEngine.update();
    }
  }

  @override
  void drawScenario(int step) {
    _physicsTime
      ..reset()
      ..start();
    beforeUpdate();
    physicsEngine.update();
    _physicsTime.stop();
    lastSubTimingsMs = {
      'physics_update_ms': _physicsTime.elapsedMicroseconds / 1000.0,
    };
    background(const Color(0xFF0B132B));
    noStroke();
    drawBodies();
  }

  void drawParticles() {
    fill(const Color(0xFF06D6A0));
    for (final particle in physicsEngine.particles) {
      circle(particle.x, particle.y, particle.radius * 2);
    }
  }

  @override
  void disposeScenario() => physicsEngine.clear();
}

class PhysicsPileBenchScenario({super.flut5}) extends PhysicsBenchScenario {
  @override
  String get id => 'physics_pile_1500';
  @override
  int get seed => 41;
  @override
  int get elementCount => 1500;
  @override
  int get updatesBefore => 500;

  @override
  void createBodies(math.Random rng) {
    for (var i = 0; i < elementCount; i++) {
      physicsEngine
              .createParticle(
                20 + rng.nextDouble() * (width - 40),
                20 + rng.nextDouble() * (height - 40),
              )
              .radius =
          5.0 + rng.nextInt(4);
    }
  }

  @override
  void drawBodies() => drawParticles();
}

class PhysicsFountainBenchScenario({super.flut5}) extends PhysicsBenchScenario {
  late math.Random _rng;

  @override
  String get id => 'physics_fountain_1500';
  @override
  int get seed => 42;
  @override
  int get elementCount => 1500;
  @override
  int get updatesBefore => 150;

  @override
  void createBodies(math.Random rng) => _rng = rng;

  @override
  void beforeUpdate() {
    final old = physicsEngine.particles.length + 10 - elementCount;
    final leaving = [for (var i = 0; i < old; i++) physicsEngine.particles[i]];
    leaving.forEach(physicsEngine.remove);
    for (var i = 0; i < 10; i++) {
      physicsEngine.createParticle(
          width / 2 + _rng.nextDouble() * 80 - 40,
          height - 40 - _rng.nextDouble() * 60,
        )
        ..radius = 3.0 + _rng.nextInt(3)
        ..velocity.setValues(
          _rng.nextDouble() * 10 - 5,
          -10 - _rng.nextDouble() * 5,
          0,
        );
    }
  }

  @override
  void drawBodies() => drawParticles();
}

class PhysicsSoftBenchScenario({super.flut5}) extends PhysicsBenchScenario {
  @override
  String get id => 'physics_soft_40';
  @override
  int get seed => 43;
  @override
  int get elementCount => 40;

  @override
  void createBodies(math.Random rng) {
    for (var i = 0; i < elementCount; i++) {
      final x = 80 + (i % 8) * (width - 160) / 7 + rng.nextDouble() * 10;
      final y = 60 + (i ~/ 8) * 90.0;
      if (i.isEven) {
        physicsEngine.createSoftRect(x, y, 70, 50);
      } else {
        physicsEngine.createSoftCircle(x, y, 32);
      }
    }
  }

  @override
  void drawBodies() {
    fill(const Color(0xFF6C71C4));
    for (final body in physicsEngine.softBodies) {
      beginShape();
      for (final particle in body.outline) {
        vertex(particle.x, particle.y);
      }
      endShape(close: true);
    }
  }
}

class PhysicsBoxesBenchScenario({super.flut5}) extends PhysicsBenchScenario {
  @override
  String get id => 'physics_boxes_240';
  @override
  int get seed => 44;
  @override
  int get elementCount => 240;

  @override
  void createBodies(math.Random rng) {
    const stacks = 30;
    final between = (width - 60) / stacks;
    for (var i = 0; i < elementCount; i++) {
      final level = i ~/ stacks;
      physicsEngine.createRect(
        40 + (i % stacks) * between + rng.nextDouble(),
        height - 11 - level * 22.0,
        between * 0.75,
        22,
      );
    }
    physicsEngine.createParticle(30, 60)
      ..radius = 24
      ..mass = 20
      ..velocity.x = 5;
  }

  @override
  void drawBodies() {
    fill(const Color(0xFFFFD166));
    for (final box in physicsEngine.polygons) {
      beginShape();
      for (final corner in box.corners) {
        vertex(corner.x, corner.y);
      }
      endShape(close: true);
    }
    drawParticles();
  }
}
