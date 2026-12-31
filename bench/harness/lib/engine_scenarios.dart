import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flut5/flut5.dart';
import 'package:material_ui/material_ui.dart';

import 'scenarios.dart';

/// Frames kept from these scenes, whose picture changes over time.
const List<int> _movingCaptureSteps = [0, 12, 30];

/// What sketches do with the state of the engine: change the blend mode for a
/// part of each thing, mirror and stretch what they draw, or draw next to
/// nothing.
final List<BenchScenarioSpec> engineScenarioCatalog = [
  BenchScenarioSpec(
    id: 'glow_cores_2000',
    title: 'Embers: 2,000 of a halo in ADD and a core in BLEND',
    category: 'engine',
    seed: 71,
    elementCount: 2000,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => GlowCoresBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'mirrored_walkers_800',
    title: 'Walkers: 800 figures of six shapes, half of them mirrored',
    category: 'engine',
    seed: 72,
    elementCount: 800,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => MirroredWalkersBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'squash_balls_1500',
    title: 'Balls: 1,500, each stretched the way it moves',
    category: 'engine',
    seed: 73,
    elementCount: 1500,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => SquashBallsBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'falling_leaves_2000',
    title: 'Leaves and cards: 2,000 that turn, each of a colour of its own',
    category: 'engine',
    seed: 75,
    elementCount: 2000,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => FallingLeavesBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'one_circle',
    title: 'Nearly nothing: a background and a circle',
    category: 'engine',
    seed: 74,
    elementCount: 1,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => OneCircleBenchScenario(),
  ),
];

/// Embers that rise. Each has a wide halo that adds light and a small core on
/// top, so the blend mode changes twice for each.
class GlowCoresBenchScenario({super.flut5}) extends BenchScenario {
  static const int _count = 2000;

  late Float64List _xs;
  late Float64List _ys;
  late Float64List _speeds;
  late Uint8List _hues;

  @override
  String get id => 'glow_cores_2000';

  @override
  int get seed => 71;

  @override
  int get elementCount => _count;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    _xs = Float64List(_count);
    _ys = Float64List(_count);
    _speeds = Float64List(_count);
    _hues = Uint8List(_count);
    for (var i = 0; i < _count; i++) {
      _xs[i] = rng.nextDouble() * width;
      _ys[i] = rng.nextDouble() * height;
      _speeds[i] = 0.4 + rng.nextDouble() * 1.4;
      _hues[i] = rng.nextInt(120);
    }
  }

  @override
  void drawScenario(int step) {
    background(12, 10, 24);
    noStroke();
    for (var i = 0; i < _count; i++) {
      final x = _xs[i] + math.sin(step * 0.03 + i) * 8;
      final y = (_ys[i] - step * _speeds[i]) % height;
      final size = 3.0 + i % 5;
      blendMode(ADD);
      fill(200, 60 + _hues[i], 30, 40);
      circle(x, y, size * 4);
      blendMode(BLEND);
      fill(255, 170 + _hues[i] ~/ 2, 90);
      circle(x, y, size);
    }
  }
}

/// Figures that walk to the left or to the right. Those that go left are drawn
/// with `scale(-1, 1)`, as sketches turn a figure around.
class MirroredWalkersBenchScenario({super.flut5}) extends BenchScenario {
  static const int _count = 800;

  late Float64List _xs;
  late Float64List _ys;
  late List<Color> _coats;

  @override
  String get id => 'mirrored_walkers_800';

  @override
  int get seed => 72;

  @override
  int get elementCount => _count;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    _xs = Float64List(_count);
    _ys = Float64List(_count);
    for (var i = 0; i < _count; i++) {
      _xs[i] = rng.nextDouble() * width;
      _ys[i] = 20 + rng.nextDouble() * (height - 40);
    }
    _coats = List.generate(
      _count,
      (_) => Color.fromARGB(
        255,
        60 + rng.nextInt(190),
        60 + rng.nextInt(190),
        60 + rng.nextInt(190),
      ),
    );
  }

  @override
  void drawScenario(int step) {
    background(const Color(0xFFDCE5D0));
    for (var i = 0; i < _count; i++) {
      final facing = i.isEven ? 1.0 : -1.0;
      final stride = math.sin(step * 0.15 + i) * 5;
      push();
      translate((_xs[i] + facing * step * 0.7) % width, _ys[i]);
      scale(facing, 1);
      stroke(const Color(0xFF30303A));
      strokeWeight(2);
      line(0, 6, stride, 15);
      line(0, 6, -stride, 15);
      strokeWeight(1);
      fill(_coats[i]);
      ellipse(0, 0, 12, 16);
      fill(const Color(0xFFF2C9A0));
      circle(2, -11, 9);
      noStroke();
      fill(const Color(0xFFE07030));
      triangle(6, -13, 12, -10, 6, -8.5);
      fill(const Color(0xFF202028));
      circle(4, -12, 2);
      pop();
    }
  }
}

/// Balls that are longer the way they fly.
class SquashBallsBenchScenario({super.flut5}) extends BenchScenario {
  static const int _count = 1500;

  late Float64List _xs;
  late Float64List _ys;
  late Float64List _headings;
  late List<Color> _colours;

  @override
  String get id => 'squash_balls_1500';

  @override
  int get seed => 73;

  @override
  int get elementCount => _count;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    _xs = Float64List(_count);
    _ys = Float64List(_count);
    _headings = Float64List(_count);
    for (var i = 0; i < _count; i++) {
      _xs[i] = rng.nextDouble() * width;
      _ys[i] = rng.nextDouble() * height;
      _headings[i] = rng.nextDouble() * math.pi * 2;
    }
    _colours = List.generate(
      _count,
      (_) => Color.fromARGB(
        255,
        80 + rng.nextInt(170),
        80 + rng.nextInt(170),
        80 + rng.nextInt(170),
      ),
    );
  }

  @override
  void drawScenario(int step) {
    background(const Color(0xFF20242C));
    noStroke();
    for (var i = 0; i < _count; i++) {
      final speed = 0.5 + 0.5 * math.sin(step * 0.05 + i);
      push();
      translate(
        (_xs[i] + math.cos(_headings[i]) * step) % width,
        (_ys[i] + math.sin(_headings[i]) * step) % height,
      );
      rotate(_headings[i]);
      scale(1 + speed * 0.5, 1 - speed * 0.3);
      fill(_colours[i]);
      circle(0, 0, 14);
      pop();
    }
  }
}

/// What every sketch pays for a frame.
class OneCircleBenchScenario({super.flut5}) extends BenchScenario {
  @override
  String get id => 'one_circle';

  @override
  int get seed => 74;

  @override
  int get elementCount => 1;

  @override
  void drawScenario(int step) {
    background(220);
    fill(255, 90, 60);
    circle(width / 2 + math.sin(step * 0.05) * 80, height / 2, 60);
  }
}

/// Leaves and confetti cards that turn as they fall. Every other one has an
/// outline.
class FallingLeavesBenchScenario({super.flut5}) extends BenchScenario {
  static const int _count = 2000;

  late Float64List _xs;
  late Float64List _ys;
  late List<Color> _colours;

  @override
  String get id => 'falling_leaves_2000';

  @override
  int get seed => 75;

  @override
  int get elementCount => _count;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    _xs = Float64List(_count);
    _ys = Float64List(_count);
    for (var i = 0; i < _count; i++) {
      _xs[i] = rng.nextDouble() * width;
      _ys[i] = rng.nextDouble() * height;
    }
    _colours = List.generate(
      _count,
      (_) => Color.fromARGB(
        255,
        150 + rng.nextInt(100),
        60 + rng.nextInt(130),
        20 + rng.nextInt(60),
      ),
    );
  }

  @override
  void drawScenario(int step) {
    background(238, 240, 232);
    strokeWeight(1.5);
    for (var i = 0; i < _count; i++) {
      push();
      translate(_xs[i], (_ys[i] + step * (0.5 + i % 4 * 0.3)) % height);
      rotate(i + step * 0.02 * (1 + i % 3));
      fill(_colours[i]);
      i.isEven ? noStroke() : stroke(90, 50, 20);
      i % 4 < 2 ? ellipse(0, 0, 16, 8) : rect(-7, -4, 14, 8, 2.5);
      pop();
    }
  }
}
