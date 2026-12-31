import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flut5/flut5.dart';
import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:material_ui/material_ui.dart';

import 'calculation_scenarios.dart';
import 'combined_scenarios.dart';
import 'engine_scenarios.dart';
import 'feature_scenarios.dart';
import 'fidelity_scenarios.dart';
import 'figure_scenarios.dart';
import 'filter_scenarios.dart';
import 'physics_scenarios.dart';
import 'procedural_assets.dart';
import 'surface_scenarios.dart';
import 'text_scenarios.dart';
import 'trail_scenarios.dart';
import 'workload_scenarios.dart';

/// Descriptor for one deterministic benchmark scenario.
class BenchScenarioSpec({
  required final String id,
  required final String title,
  required final String category,
  required final int seed,
  required final int elementCount,
  required final bool isTrail,
  required final BenchScenario Function() create,

  /// Frames (0-based) to keep as reference images, or `null` for only the
  /// last one of the run.
  final List<int>? captureSteps,

  /// Logical size of the canvas in reference images.
  final Size referenceSize = const Size(640, 400),
});

/// Frames kept from each trail scene. They land on different places in the
/// run of frames the library replays between two captures.
const List<int> _trailCaptureSteps = [9, 16, 23, 30];

/// Base contract for all deterministic benchmark scenarios.
///
/// Subclasses extend [Flut5] and adopt the host sketch's [Flut5Engine] so
/// drawing code uses the exact same shorthand API that real sketches write.
abstract class BenchScenario({super.flut5}) extends Flut5 {
  String get id;
  int get seed;
  int get elementCount;
  bool get isTrail => false;

  /// Optional per-frame sub-phase timings (e.g. Demo 11 update vs draw vs grid).
  Map<String, double>? lastSubTimingsMs;

  Future<void> setupScenario() async {}

  /// Draws deterministic frame [step] (0-based). Never reads wall-clock time
  /// or unseeded randomness so frame `k` is bit-for-bit reproducible.
  void drawScenario(int step);

  void disposeScenario() {}

  /// The mixed scenes draw one element in this many. An odd number keeps the
  /// mix of kinds.
  static int oneIn = 1;

  /// How many unused glyphs [shiftGlyphs] puts on the glyph atlas.
  static int glyphShift = 0;

  /// Fills the start of the glyph atlas, so that every glyph drawn from here on
  /// lands somewhere else on it.
  ///
  /// Text drawn off the pixel grid is sampled at other coordinates then, which
  /// rounds some pixels the other way. Comparing a version of the library with
  /// itself like this tells how much of a text difference is only that.
  static void shiftGlyphs() {
    final cache = Flut5TextCache.instance;
    for (var i = 0; i < glyphShift; i++) {
      cache.atlasSlotFor(
        cache.getOrCreate(
          text: String.fromCharCode(0x41 + i),
          fontFamily: 'sans-serif',
          fontSize: 21.0 + i * 5,
          fontWeight: FontWeight.w300,
          fontStyle: FontStyle.normal,
          textLeading: null,
          align: TextAlign.left,
          paintingStyle: 0,
          strokeWidth: 0,
        ),
      );
    }
  }
}

/// Complete ordered catalog of primary and secondary benchmark scenarios.
final List<BenchScenarioSpec> benchScenarioCatalog = [
  BenchScenarioSpec(
    id: 'demo7_chars_10000',
    title: 'Demo 7 (10,000 shadowed rotated chars + trail)',
    category: 'primary',
    seed: 7,
    elementCount: 10000,
    isTrail: true,
    captureSteps: _trailCaptureSteps,
    create: () => Demo7BenchScenario(charCount: 10000),
  ),
  BenchScenarioSpec(
    id: 'demo7_chars_1000',
    title: 'Demo 7 (1,000 shadowed rotated chars + trail)',
    category: 'primary',
    seed: 7,
    elementCount: 1000,
    isTrail: true,
    captureSteps: _trailCaptureSteps,
    create: () => Demo7BenchScenario(charCount: 1000),
  ),
  BenchScenarioSpec(
    id: 'demo11_slime_40000',
    title: 'Demo 11 (40,000 slime molds + 1px trail grid)',
    category: 'primary',
    seed: 11,
    elementCount: 40000,
    isTrail: false,
    create: () => Demo11BenchScenario(moldCount: 40000),
  ),
  BenchScenarioSpec(
    id: 'demo11_slime_80000',
    title: 'Demo 11 as shipped on desktop (80,000 slime molds + 1px trail grid)',
    category: 'primary',
    seed: 11,
    elementCount: 80000,
    isTrail: false,
    create: () => Demo11BenchScenario(moldCount: 80000),
  ),
  BenchScenarioSpec(
    id: 'mixed_elements_3000',
    title: 'Mixed 3,000 elements (shapes, custom, points, images, text, blends)',
    category: 'secondary',
    seed: 42,
    elementCount: 3000,
    isTrail: false,
    create: () => MixedElementsBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'mixed_trail_3000',
    title: 'Mixed 3,000 elements over a translucent trail',
    category: 'secondary',
    seed: 42,
    elementCount: 3000,
    isTrail: true,
    captureSteps: _trailCaptureSteps,
    create: () => MixedElementsBenchScenario(trail: true),
  ),
  BenchScenarioSpec(
    id: 'particles_varied_5000',
    title: '5,000 particles, each with its own fill, stroke, weight and opacity',
    category: 'secondary',
    seed: 51,
    elementCount: 5000,
    isTrail: false,
    create: () => VariedParticlesBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'custom_shapes_2000',
    title: 'Custom shapes & gradient curves (2,000 elements)',
    category: 'secondary',
    seed: 2,
    elementCount: 2000,
    isTrail: false,
    create: () => CustomShapesBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'images_sprites_2000',
    title: 'Images & sprites (2,000 draws across 4 textures)',
    category: 'secondary',
    seed: 19,
    elementCount: 2000,
    isTrail: false,
    create: () => ImagesSpritesBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'text_stress_600',
    title: 'Text stress (600 dynamic, spacing, static labels)',
    category: 'secondary',
    seed: 6,
    elementCount: 600,
    isTrail: false,
    create: () => TextStressBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'transparent_bg_2000',
    title: 'Fully transparent background (2,000 mixed elements)',
    category: 'secondary',
    seed: 77,
    elementCount: 2000,
    // It clears nothing, so every frame adds to the last.
    isTrail: true,
    captureSteps: _trailCaptureSteps,
    create: () => TransparentBgBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'demo8_trail_arcs',
    title: 'Demo 8 (8 rotating thin white arcs + trail)',
    category: 'secondary',
    seed: 8,
    elementCount: 8,
    isTrail: true,
    captureSteps: _trailCaptureSteps,
    create: () => Demo8TrailBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'scroll_container_2000',
    title: 'Scroll + overflow hidden containers (2,000 elements)',
    category: 'secondary',
    seed: 5,
    elementCount: 2000,
    isTrail: false,
    create: () => ScrollContainerBenchScenario(),
  ),
];

BenchScenarioSpec? findBenchScenario(String id) {
  final catalog = benchScenarioCatalog
      .followedBy(featureScenarioCatalog)
      .followedBy(filterScenarioCatalog)
      .followedBy(workloadScenarioCatalog)
      .followedBy(textScenarioCatalog)
      .followedBy(combinedScenarioCatalog)
      .followedBy(calculationScenarioCatalog)
      .followedBy(engineScenarioCatalog)
      .followedBy(figureScenarioCatalog)
      .followedBy(surfaceScenarioCatalog)
      .followedBy(physicsScenarioCatalog)
      .followedBy(trailScenarioCatalog)
      .followedBy(fidelityScenarioCatalog);
  for (final spec in catalog) {
    if (spec.id == id) return spec;
  }
  return _demoOfAnySize(id);
}

/// Demos 7 and 11 with as many elements as [id] says, to see how their cost
/// grows: `demo7_chars_4000`, `demo11_slime_160000`.
BenchScenarioSpec? _demoOfAnySize(String id) {
  final match = RegExp(r'^(demo7_chars|demo11_slime)_(\d+)$').firstMatch(id);
  if (match == null) return null;
  final count = int.parse(match.group(2)!);
  final isDemo7 = match.group(1) == 'demo7_chars';
  return BenchScenarioSpec(
    id: id,
    title: '${isDemo7 ? 'Demo 7' : 'Demo 11'} with $count elements',
    category: 'primary',
    seed: isDemo7 ? 7 : 11,
    elementCount: count,
    isTrail: isDemo7,
    create: () => isDemo7
        ? Demo7BenchScenario(charCount: count)
        : Demo11BenchScenario(moldCount: count),
  );
}

// ════════════════════════════════════════════════════════════════════════════
// 1. Demo 7 — Shadowed rotating ColorChars over translucent trail background
//    Mirrors Demos/Demo 7/demo_7/lib/my_sketch.dart + color_char.dart
// ════════════════════════════════════════════════════════════════════════════

class _BenchColorChar(
  double x,
  double y, {
  required final Color colorC,
  required final double charSize,
  required final String char,
  required math.Random rng,
  required super.flut5,
}) extends Flut5 {
  static const double maxVelocity = 4.0;
  static const double damping = 0.98;

  final Flut5Vector position;
  final Flut5Vector velocity = Flut5Vector.zero();
  double rotationSpeed;
  double rotation = 0;

  this
    : position = Flut5Vector(x, y),
      rotationSpeed = 2 + rng.nextDouble() * (6 - 2) {
    final angle = rng.nextDouble() * math.pi * 2;
    velocity.setValues(math.cos(angle), math.sin(angle), 0);
    velocity.setMag(1 + rng.nextDouble() * (1750 - 105));
  }

  void drawChar() {
    textWeight(900);
    noStroke();
    fill(const Color.fromARGB(255, 252, 227, 252));
    textSize(charSize);
    textAlign(TextAlign.center);

    rotationSpeed = rotationSpeed * 0.95;
    rotation += velocity.x < 0 ? -rotationSpeed : rotationSpeed;

    push();
    translate(position.x, position.y);
    rotate(radians(rotation));
    text(char, 0, -charSize / 2);
    pop();

    _integrate();
  }

  void _integrate() {
    velocity
      ..mult(damping)
      ..limit(maxVelocity);
    position.add(velocity);
  }
}

class Demo7BenchScenario({required final int charCount, super.flut5})
    extends BenchScenario {
  static const List<Color> _colors = [
    Color(0xFFff8000),
    Color(0xFFfa4234),
    Color.fromARGB(255, 148, 247, 145),
    Color.fromARGB(255, 50, 53, 255),
    Color(0xFFffdf40),
    Color(0xFFffbff6),
    Color(0xFFffcc85),
    Color(0xFFb8f8ff),
  ];

  static const List<double> _sizeSteps = [24, 40, 56, 72, 88];

  final List<_BenchColorChar> _chars = [];

  @override
  String get id => 'demo7_chars_$charCount';

  @override
  int get seed => 7;

  @override
  int get elementCount => charCount;

  @override
  bool get isTrail => true;

  @override
  Future<void> setupScenario() async {
    _chars.clear();
    final rng = math.Random(seed);
    final w = width > 0 ? width : 1280.0;
    final h = height > 0 ? height : 800.0;
    // Simulate deterministic click bursts distributed over the canvas.
    while (_chars.length < charCount) {
      final bx = w * (0.1 + 0.8 * rng.nextDouble());
      final by = h * (0.1 + 0.8 * rng.nextDouble());
      final burst = math.min(3 + rng.nextInt(4), charCount - _chars.length);
      for (var i = 0; i < burst; i++) {
        final color = _colors[rng.nextInt(_colors.length)];
        final size = _sizeSteps[rng.nextInt(_sizeSteps.length)];
        final char = String.fromCharCode(65 + rng.nextInt(26));
        _chars.add(
          _BenchColorChar(
            bx,
            by,
            colorC: color,
            charSize: size,
            char: char,
            rng: rng,
            flut5: flut5,
          ),
        );
      }
    }
  }

  @override
  void drawScenario(int step) {
    background(const Color.fromARGB(26, 250, 172, 219));
    shadow(0, 0, 5, 5, const Color.fromARGB(17, 167, 77, 116));
    for (var i = 0; i < _chars.length; i++) {
      _chars[i].drawChar();
    }
  }
}

// ════════════════════════════════════════════════════════════════════════════
// 2. Demo 11 — 40,000 Slime Molds + 1px Grid
//    Mirrors Demos/Demo 11/demo_11_slime/lib/sketches/{main,mold,grid}.dart
// ════════════════════════════════════════════════════════════════════════════

class _BenchSlimeGrid(final double cellSize, {super.flut5}) extends Flut5 {
  double decay = 0.95;
  int cols = 0;
  int rows = 0;
  Float32List scores = Float32List(0);

  this {
    build();
  }

  void build() {
    cols = (width / cellSize).ceil().clamp(1, 16384);
    rows = (height / cellSize).ceil().clamp(1, 16384);
    scores = Float32List(cols * rows);
  }

  int regionAt(double x, double y) {
    final col = ((x % width) / cellSize).floor().clamp(0, cols - 1);
    final row = ((y % height) / cellSize).floor().clamp(0, rows - 1);
    return row * cols + col;
  }

  void deposit(int region, double amount) {
    final score = scores[region] + amount;
    scores[region] = score > 1.0 ? 1.0 : score;
  }

  void update() {
    if ((width / cellSize).ceil() != cols ||
        (height / cellSize).ceil() != rows) {
      build();
    }
    for (var i = 0; i < scores.length; i++) {
      scores[i] *= decay;
    }
  }
}

class _BenchMold(
  final _BenchSlimeGrid grid,
  final math.Random rng, {
  super.flut5,
}) extends Flut5 {
  late Flut5Vector position;
  late Flut5Vector velocity;

  double sightDistance = 10.0;
  double turnAngle = 45.0;
  double depositAmount = 0.001;
  double speed = 2.0;
  bool inside = false;
  double opacity = 0.0;
  double fadeOutStep = 1 / 30;
  double fleeRadius = 100.0;
  double fleeSpeed = 8.0;
  double fleeForce = 2.5;
  double fleeRecovery = 0.95;

  final Flut5Vector left = Flut5Vector.zero();
  final Flut5Vector center = Flut5Vector.zero();
  final Flut5Vector right = Flut5Vector.zero();
  final Flut5Vector leftPosition = Flut5Vector.zero();
  final Flut5Vector centerPosition = Flut5Vector.zero();
  final Flut5Vector rightPosition = Flut5Vector.zero();

  int leftRegion = 0;
  int centerRegion = 0;
  int rightRegion = 0;
  double leftScore = 0.0;
  double centerScore = 0.0;
  double rightScore = 0.0;

  this {
    position = createVector(rng.nextDouble() * width, rng.nextDouble() * height);
    final a = rng.nextDouble() * math.pi * 2;
    velocity = Flut5Vector(math.cos(a), math.sin(a)).setMag(speed);
    updateSight();
  }

  void _setRandomVelocity() {
    final a = rng.nextDouble() * math.pi * 2;
    velocity.setValues(math.cos(a), math.sin(a), 0);
    velocity.setMag(speed);
  }

  void update(
    double circleX,
    double circleY,
    double circleRadius,
    Flut5Vector mouse,
  ) {
    if (!fleeFrom(mouse)) {
      recoverSpeed();
      sense();
      steer();
    }
    position.add(velocity);
    edgeCheck();

    final wasInside = inside;
    final dx = position.x - circleX;
    final dy = position.y - circleY;
    inside = dx * dx + dy * dy <= circleRadius * circleRadius;

    if (inside) {
      opacity = 1.0;
      grid.deposit(grid.regionAt(position.x, position.y), depositAmount);
    } else {
      if (wasInside) _setRandomVelocity();
      opacity = opacity > fadeOutStep ? opacity - fadeOutStep : 0.0;
    }
  }

  void sense() {
    updateSight();

    leftPosition
      ..setFrom(position)
      ..add(left);
    centerPosition
      ..setFrom(position)
      ..add(center);
    rightPosition
      ..setFrom(position)
      ..add(right);

    leftRegion = grid.regionAt(leftPosition.x, leftPosition.y);
    centerRegion = grid.regionAt(centerPosition.x, centerPosition.y);
    rightRegion = grid.regionAt(rightPosition.x, rightPosition.y);

    leftScore = grid.scores[leftRegion];
    centerScore = grid.scores[centerRegion];
    rightScore = grid.scores[rightRegion];
  }

  void steer() {
    if (centerScore > leftScore && centerScore > rightScore) return;
    final turn = radians(turnAngle);
    if (centerScore < leftScore && centerScore < rightScore) {
      velocity.rotate2D(rng.nextDouble() < 0.5 ? -turn : turn);
    } else if (leftScore > rightScore) {
      velocity.rotate2D(-turn);
    } else if (rightScore > leftScore) {
      velocity.rotate2D(turn);
    }
  }

  bool fleeFrom(Flut5Vector target) {
    if (position.distanceToSquared(target) > fleeRadius * fleeRadius) {
      return false;
    }
    velocity.add(
      flee(
        position,
        velocity,
        target,
        maxVelocity: fleeSpeed,
        maxForce: fleeForce,
        returnCopy: false,
      ),
    );
    if (velocity.length2 < 1e-9) {
      final a = rng.nextDouble() * math.pi * 2;
      velocity.setValues(math.cos(a), math.sin(a), 0);
    }
    velocity.setMag(fleeSpeed);
    return true;
  }

  void recoverSpeed() {
    final current = velocity.mag();
    if (current <= speed) return;
    final eased = current * fleeRecovery;
    velocity.setMag(eased > speed ? eased : speed);
  }

  void updateSight() {
    center
      ..setFrom(velocity)
      ..setMag(sightDistance);
    left
      ..setFrom(center)
      ..rotate2D(radians(-45));
    right
      ..setFrom(center)
      ..rotate2D(radians(45));
  }

  void edgeCheck() {
    if (position.x < 0) {
      position.x = width;
    } else if (position.x > width) {
      position.x = 0;
    }
    if (position.y < 0) {
      position.y = height;
    } else if (position.y > height) {
      position.y = 0;
    }
  }

  void drawMold() {
    if (opacity <= 0) return;
    stroke(255, opacity * 155);
    point(position.x, position.y);
  }
}

class Demo11BenchScenario({required final int moldCount, super.flut5})
    extends BenchScenario {
  static const double gridCellSize = 1.0;
  static const double perimeterVal = 0.5;

  late _BenchSlimeGrid _grid;
  List<_BenchMold> _molds = [];
  final Flut5Vector _mouse = Flut5Vector.zero();
  final Stopwatch _sw = Stopwatch();

  @override
  String get id => 'demo11_slime_$moldCount';

  @override
  int get seed => 11;

  @override
  int get elementCount => moldCount;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    _grid = _BenchSlimeGrid(gridCellSize, flut5: flut5);
    _molds = List.generate(
      moldCount,
      (_) => _BenchMold(_grid, rng, flut5: flut5),
      growable: false,
    );
  }

  @override
  void drawScenario(int step) {
    background(const Color.fromARGB(255, 14, 28, 43));

    final circleX = width / 2;
    final circleY = height / 2 - 30;
    final circleRadius = map(perimeterVal, 0, 1, 0, height * 0.75) / 2;
    // Deterministic orbiting pointer near the perimeter so flee/fade paths fire.
    final angle = step * 0.04;
    _mouse.setValues(
      circleX + math.cos(angle) * circleRadius * 0.65,
      circleY + math.sin(angle) * circleRadius * 0.65,
      0,
    );

    strokeWeight(2);
    _sw
      ..reset()
      ..start();
    for (var i = 0; i < _molds.length; i++) {
      _molds[i].update(circleX, circleY, circleRadius, _mouse);
      _molds[i].drawMold();
    }
    final tMolds = _sw.elapsedMicroseconds;
    _grid.update();
    final tGrid = _sw.elapsedMicroseconds;
    _sw.stop();

    lastSubTimingsMs = {
      'molds_update_and_draw_ms': tMolds / 1000.0,
      'grid_update_ms': (tGrid - tMolds) / 1000.0,
    };

    noFill();
    strokeWeight(2);
    stroke(213, 247, 254, 255);
    circle(circleX, circleY, circleRadius * 2);
  }
}

// ════════════════════════════════════════════════════════════════════════════
// 3. Mixed 3,000 elements — basic shapes, custom shapes, points, lines,
//    images, text with varied fill, stroke, weight, opacity, blend modes
// ════════════════════════════════════════════════════════════════════════════

class MixedElementsBenchScenario({
  /// Draws over a translucent background, so every frame adds to the last.
  final bool trail = false,
  super.flut5,
}) extends BenchScenario {
  static const List<BlendMode> _blendModes = [
    BLEND,
    BLEND,
    BLEND,
    SCREEN,
    MULTIPLY,
    ADD,
  ];

  late BenchSprites _sprites;
  late Float64List _xs;
  late Float64List _ys;
  late Float64List _sizes;
  late Float64List _angles;
  late List<Color> _fills;
  late List<Color> _strokes;
  late Float64List _weights;
  late Uint8List _blendIdx;
  late Uint8List _kinds;
  late List<String> _labels;

  @override
  String get id => trail ? 'mixed_trail_3000' : 'mixed_elements_3000';

  @override
  bool get isTrail => trail;

  @override
  int get seed => 42;

  @override
  int get elementCount => 3000;

  @override
  Future<void> setupScenario() async {
    _sprites = await BenchSprites.create();
    final rng = math.Random(seed);
    final w = width > 0 ? width : 1280.0;
    final h = height > 0 ? height : 800.0;
    const n = 3000;
    _xs = Float64List(n);
    _ys = Float64List(n);
    _sizes = Float64List(n);
    _angles = Float64List(n);
    _weights = Float64List(n);
    _blendIdx = Uint8List(n);
    _kinds = Uint8List(n);
    _fills = List<Color>.generate(
      n,
      (_) => Color.fromARGB(
        90 + rng.nextInt(166),
        40 + rng.nextInt(215),
        40 + rng.nextInt(215),
        40 + rng.nextInt(215),
      ),
      growable: false,
    );
    _strokes = List<Color>.generate(
      n,
      (_) => Color.fromARGB(
        110 + rng.nextInt(146),
        50 + rng.nextInt(205),
        50 + rng.nextInt(205),
        50 + rng.nextInt(205),
      ),
      growable: false,
    );
    _labels = List<String>.generate(
      500,
      (i) => i.isEven ? 'N${i % 64}' : 'V${(i * 7) % 100}',
      growable: false,
    );
    for (var i = 0; i < n; i++) {
      _xs[i] = 20 + rng.nextDouble() * (w - 40);
      _ys[i] = 20 + rng.nextDouble() * (h - 40);
      _sizes[i] = 8 + rng.nextDouble() * 32;
      _angles[i] = rng.nextDouble() * math.pi * 2;
      _weights[i] = 1.0 + rng.nextInt(4);
      _blendIdx[i] = rng.nextInt(_blendModes.length);
      _kinds[i] = rng.nextInt(7);
    }
  }

  @override
  void drawScenario(int step) {
    background(
      trail ? const Color(0x2610151C) : const Color(0xFF10151C),
    );
    final phase = step * 0.04;

    // 0..599: Basic shapes (rect, rrect, circle, ellipse, arc, triangle, quad)
    for (var i = 0; i < 600; i += BenchScenario.oneIn) {
      final dx = math.sin(phase + i * 0.13) * 3.0;
      final dy = math.cos(phase + i * 0.11) * 3.0;
      final x = _xs[i] + dx;
      final y = _ys[i] + dy;
      final s = _sizes[i];
      blendMode(_blendModes[_blendIdx[i]]);
      fill(_fills[i]);
      if (i % 3 == 0) {
        noStroke();
      } else {
        stroke(_strokes[i]);
        strokeWeight(_weights[i]);
      }
      switch (_kinds[i]) {
        case 0:
          rect(x, y, s, s * 0.7);
        case 1:
          rect(x, y, s, s * 0.7, 5);
        case 2:
          circle(x, y, s);
        case 3:
          ellipse(x, y, s * 1.2, s * 0.65);
        case 4:
          arc(x, y, s, s, 0.2, 4.1, ArcMode.pie);
        case 5:
          triangle(x, y, x + s, y + s * 0.3, x + s * 0.4, y - s * 0.8);
        default:
          quad(x, y, x + s, y + 2, x + s * 0.9, y + s * 0.8, x - 3, y + s * 0.7);
      }
    }

    // 600..999: Custom shapes (beginShape / vertex / curveVertex / endShape)
    blendMode(BLEND);
    for (var i = 600; i < 1000; i += BenchScenario.oneIn) {
      final x = _xs[i] + math.sin(phase + i * 0.07) * 2.5;
      final y = _ys[i] + math.cos(phase + i * 0.09) * 2.5;
      final s = _sizes[i] * 0.6;
      blendMode(_blendModes[_blendIdx[i]]);
      if (i.isEven) {
        fill(_fills[i]);
        stroke(_strokes[i]);
        strokeWeight(_weights[i]);
        beginShape();
        vertex(x, y - s);
        vertex(x + s * 0.9, y - s * 0.2);
        vertex(x + s * 0.5, y + s);
        vertex(x - s * 0.6, y + s * 0.7);
        vertex(x - s, y - s * 0.3);
        endShape(close: true);
      } else {
        noFill();
        stroke(_strokes[i]);
        strokeWeight(_weights[i]);
        beginShape();
        curveVertex(x - s, y);
        curveVertex(x - s, y);
        curveVertex(x - s * 0.3, y - s * 0.8);
        curveVertex(x + s * 0.4, y + s * 0.7);
        curveVertex(x + s, y - s * 0.2);
        curveVertex(x + s, y - s * 0.2);
        endShape();
      }
    }

    // 1000..1499: Points
    noFill();
    for (var i = 1000; i < 1500; i += BenchScenario.oneIn) {
      blendMode(_blendModes[_blendIdx[i]]);
      stroke(_strokes[i]);
      strokeWeight(_weights[i] + 1.5);
      point(_xs[i] + math.sin(phase + i) * 2, _ys[i]);
    }

    // 1500..1999: Lines
    for (var i = 1500; i < 2000; i += BenchScenario.oneIn) {
      blendMode(_blendModes[_blendIdx[i]]);
      stroke(_strokes[i]);
      strokeWeight(_weights[i]);
      final x = _xs[i] + math.cos(phase + i) * 2;
      final y = _ys[i];
      line(x, y, x + _sizes[i], y + _sizes[i] * 0.4);
    }

    // 2000..2499: Images
    final imgs = _sprites.all;
    for (var i = 2000; i < 2500; i += BenchScenario.oneIn) {
      final img = imgs[i & 3];
      final x = _xs[i] + math.sin(phase + i * 0.1) * 2;
      final y = _ys[i];
      final s = _sizes[i];
      blendMode(_blendModes[_blendIdx[i]]);
      if (i % 3 == 0) {
        tint(_fills[i]);
      } else {
        noTint();
      }
      if (i % 2 == 0) {
        image(img, x, y, s, s);
      } else {
        push();
        translate(x, y);
        rotate(_angles[i] + phase * 0.5);
        image(img, -s * 0.5, -s * 0.5, s, s);
        pop();
      }
    }
    noTint();

    // 2500..2999: Text (dynamic + static)
    blendMode(BLEND);
    noStroke();
    textAlign(TextAlign.left);
    textWeight(600);
    for (var i = 2500; i < 3000; i += BenchScenario.oneIn) {
      final idx = i - 2500;
      fill(_fills[i]);
      textSize(10.0 + (i % 5) * 3.0);
      final x = _xs[i] + math.sin(phase + idx * 0.05) * 2;
      final y = _ys[i];
      if (idx % 4 == 0) {
        push();
        translate(x, y);
        rotate((_angles[i] - math.pi) * 0.15);
        text(_labels[idx], 0, 0);
        pop();
      } else if (idx.isEven) {
        textStatic(_labels[idx], x, y);
      } else {
        text('${_labels[idx]}:${(step + idx) % 100}', x, y);
      }
    }
    blendMode(BLEND);
  }

  @override
  void disposeScenario() {
    _sprites.dispose();
  }
}

// ════════════════════════════════════════════════════════════════════════════
// 3b. Varied particles — the everyday p5 particle sketch: a class per particle,
//     each moving and drawing itself in a colour, weight and opacity of its own
// ════════════════════════════════════════════════════════════════════════════

class _BenchParticle(
  final int index,
  math.Random rng,
  double w,
  double h, {
  super.flut5,
}) extends Flut5 {
  final Flut5Vector position;
  final Flut5Vector velocity;
  final double extent;
  final double weight;
  final Color fillColour;
  final Color strokeColour;

  this
    : position = Flut5Vector(rng.nextDouble() * w, rng.nextDouble() * h),
      velocity = Flut5Vector(
        rng.nextDouble() * 4 - 2,
        rng.nextDouble() * 4 - 2,
      ),
      extent = 4 + rng.nextDouble() * 14,
      weight = 0.5 + rng.nextDouble() * 2.5,
      fillColour = Color.fromARGB(
        index % 4 == 0 ? 90 + rng.nextInt(150) : 255,
        40 + rng.nextInt(215),
        40 + rng.nextInt(215),
        40 + rng.nextInt(215),
      ),
      strokeColour = Color.fromARGB(
        index % 5 == 0 ? 90 + rng.nextInt(150) : 255,
        40 + rng.nextInt(215),
        40 + rng.nextInt(215),
        40 + rng.nextInt(215),
      );

  void update() {
    position.add(velocity);
    if (position.x < 0 || position.x > width) velocity.x = -velocity.x;
    if (position.y < 0 || position.y > height) velocity.y = -velocity.y;
  }

  void display() {
    fill(fillColour);
    if (index.isEven) {
      stroke(strokeColour);
      strokeWeight(weight);
    } else {
      noStroke();
    }
    switch (index % 5) {
      case 0 || 1:
        circle(position.x, position.y, extent);
      case 2:
        rect(position.x, position.y, extent, extent * 0.8);
      case 3:
        ellipse(position.x, position.y, extent * 1.3, extent * 0.7);
      default:
        triangle(
          position.x,
          position.y - extent * 0.6,
          position.x + extent * 0.6,
          position.y + extent * 0.5,
          position.x - extent * 0.6,
          position.y + extent * 0.5,
        );
    }
  }
}

class VariedParticlesBenchScenario({super.flut5}) extends BenchScenario {
  List<_BenchParticle> _particles = const [];

  @override
  String get id => 'particles_varied_5000';

  @override
  int get seed => 51;

  @override
  int get elementCount => 5000;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    final w = width > 0 ? width : 1280.0;
    final h = height > 0 ? height : 800.0;
    _particles = List.generate(
      elementCount,
      (i) => _BenchParticle(i, rng, w, h, flut5: flut5),
      growable: false,
    );
  }

  @override
  void drawScenario(int step) {
    background(const Color(0xFF15171C));
    for (final particle in _particles) {
      particle.update();
      particle.display();
    }
  }
}

// ════════════════════════════════════════════════════════════════════════════
// 4. Custom Shapes & Gradient Curves (modeled on Demo 2)
// ════════════════════════════════════════════════════════════════════════════

class CustomShapesBenchScenario({super.flut5}) extends BenchScenario {
  late Float64List _polyX;
  late Float64List _polyY;
  late Float64List _polyR;
  late List<Color> _polyColors;
  late Float64List _curveX;
  late Float64List _curveY;
  late Float64List _ptX;
  late Float64List _ptY;

  @override
  String get id => 'custom_shapes_2000';

  @override
  int get seed => 2;

  @override
  int get elementCount => 2000;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    final w = width > 0 ? width : 1280.0;
    final h = height > 0 ? height : 800.0;
    _polyX = Float64List.fromList(List.generate(1000, (_) => 20 + rng.nextDouble() * (w - 40)));
    _polyY = Float64List.fromList(List.generate(1000, (_) => 20 + rng.nextDouble() * (h - 40)));
    _polyR = Float64List.fromList(List.generate(1000, (_) => 6 + rng.nextDouble() * 14));
    _polyColors = List<Color>.generate(
      1000,
      (_) => Color.fromARGB(
        180 + rng.nextInt(76),
        30 + rng.nextInt(200),
        30 + rng.nextInt(200),
        40 + rng.nextInt(200),
      ),
      growable: false,
    );
    _curveX = Float64List.fromList(List.generate(200, (_) => 40 + rng.nextDouble() * (w - 80)));
    _curveY = Float64List.fromList(List.generate(200, (_) => 40 + rng.nextDouble() * (h - 80)));
    _ptX = Float64List.fromList(List.generate(800, (_) => 10 + rng.nextDouble() * (w - 20)));
    _ptY = Float64List.fromList(List.generate(800, (_) => 10 + rng.nextDouble() * (h - 20)));
  }

  @override
  void drawScenario(int step) {
    background(const Color.fromARGB(255, 255, 251, 0));
    final phase = step * 0.05;

    // 1,000 custom 6-vertex polygons with per-shape color + stroke.
    stroke(Colors.black);
    strokeWeight(1.5);
    for (var i = 0; i < 1000; i++) {
      fill(_polyColors[i]);
      final cx = _polyX[i] + math.sin(phase + i * 0.1) * 3;
      final cy = _polyY[i] + math.cos(phase + i * 0.1) * 3;
      final r = _polyR[i];
      beginShape();
      for (var v = 0; v < 6; v++) {
        final a = phase * 0.3 + v * (math.pi / 3);
        final rr = v.isEven ? r : r * 0.6;
        vertex(cx + math.cos(a) * rr, cy + math.sin(a) * rr);
      }
      endShape(close: true);
    }

    // 200 gradient curveVertex strokes (Demo 2 pattern).
    final mix = (math.sin(phase) + 1) * 0.5;
    final grad = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        lerpColor(Colors.black, const Color(0xFFFFB3C7), mix),
        lerpColor(Colors.black, const Color(0xFFD5B3FF), mix),
        lerpColor(Colors.black, const Color(0xFFB8F2E6), mix),
      ],
    );
    noFill();
    stroke(grad);
    strokeWeight(8);
    for (var i = 0; i < 200; i++) {
      final x = _curveX[i];
      final y = _curveY[i];
      beginShape();
      curveVertex(x - 30, y);
      curveVertex(x - 30, y);
      curveVertex(x - 10, y - 20 + math.sin(phase + i) * 8);
      curveVertex(x + 12, y + 18 + math.cos(phase + i) * 8);
      curveVertex(x + 32, y - 5);
      curveVertex(x + 32, y - 5);
      endShape();
    }

    // 800 points.
    stroke(Colors.black);
    strokeWeight(2);
    for (var i = 0; i < 800; i++) {
      point((_ptX[i] + step * 0.5) % width, _ptY[i]);
    }
  }
}

// ════════════════════════════════════════════════════════════════════════════
// 5. Images & Sprites (2,000 draws across 4 procedural textures)
// ════════════════════════════════════════════════════════════════════════════

class ImagesSpritesBenchScenario({super.flut5}) extends BenchScenario {
  late BenchSprites _sprites;
  late Float64List _xs;
  late Float64List _ys;
  late Float64List _sizes;
  late Float64List _angles;
  late List<Color> _tints;
  late Uint8List _tileIdx;

  @override
  String get id => 'images_sprites_2000';

  @override
  int get seed => 19;

  @override
  int get elementCount => 2000;

  @override
  Future<void> setupScenario() async {
    _sprites = await BenchSprites.create();
    final rng = math.Random(seed);
    final w = width > 0 ? width : 1280.0;
    final h = height > 0 ? height : 800.0;
    const n = 2000;
    _xs = Float64List.fromList(List.generate(n, (_) => 16 + rng.nextDouble() * (w - 48)));
    _ys = Float64List.fromList(List.generate(n, (_) => 16 + rng.nextDouble() * (h - 48)));
    _sizes = Float64List.fromList(List.generate(n, (_) => 16 + rng.nextDouble() * 36));
    _angles = Float64List.fromList(List.generate(n, (_) => rng.nextDouble() * math.pi * 2));
    _tints = List<Color>.generate(
      n,
      (_) => Color.fromARGB(
        140 + rng.nextInt(116),
        120 + rng.nextInt(136),
        120 + rng.nextInt(136),
        120 + rng.nextInt(136),
      ),
      growable: false,
    );
    _tileIdx = Uint8List.fromList(List.generate(n, (_) => rng.nextInt(16)));
  }

  @override
  void drawScenario(int step) {
    background(const Color(0xFF121820));
    final phase = step * 0.04;
    final imgs = _sprites.all;

    // 600 same-image axis-aligned sprites (atlas-eligible run).
    noTint();
    blendMode(BLEND);
    for (var i = 0; i < 600; i++) {
      final s = _sizes[i];
      image(_sprites.alpha128, _xs[i] + math.sin(phase + i) * 2, _ys[i], s, s);
    }

    // 500 rotated sprites (250 transparent-border, 250 opaque-border).
    for (var i = 600; i < 1100; i++) {
      final img = i < 850 ? _sprites.grad96 : _sprites.opaque64;
      final s = _sizes[i];
      push();
      translate(_xs[i], _ys[i]);
      rotate(_angles[i] + phase);
      image(img, -s * 0.5, -s * 0.5, s, s);
      pop();
    }

    // 400 cropped sprite-sheet tiles.
    for (var i = 1100; i < 1500; i++) {
      final tile = _tileIdx[i];
      final sx = (tile % 4) * 32.0;
      final sy = (tile ~/ 4) * 32.0;
      final s = _sizes[i];
      image(_sprites.sheet128, _xs[i], _ys[i], s, s, sx, sy, 32, 32);
    }

    // 500 interleaved multi-image tinted/blended + non-uniform scaled sprites.
    for (var i = 1500; i < 2000; i++) {
      final img = imgs[i & 3];
      final s = _sizes[i];
      tint(_tints[i]);
      blendMode(i % 5 == 0 ? SCREEN : BLEND);
      final wScale = i % 4 == 0 ? s * 1.4 : s;
      image(img, _xs[i], _ys[i], wScale, s);
    }
    noTint();
    blendMode(BLEND);
  }

  @override
  void disposeScenario() {
    _sprites.dispose();
  }
}

// ════════════════════════════════════════════════════════════════════════════
// 6. Text Stress (600 dynamic + animated spacing + static labels)
// ════════════════════════════════════════════════════════════════════════════

class TextStressBenchScenario({super.flut5}) extends BenchScenario {
  late Float64List _xs;
  late Float64List _ys;
  late List<Color> _colors;

  @override
  String get id => 'text_stress_600';

  @override
  int get seed => 6;

  @override
  int get elementCount => 600;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    final w = width > 0 ? width : 1280.0;
    final h = height > 0 ? height : 800.0;
    _xs = Float64List.fromList(List.generate(600, (_) => 20 + rng.nextDouble() * (w - 140)));
    _ys = Float64List.fromList(List.generate(600, (_) => 20 + rng.nextDouble() * (h - 40)));
    _colors = List<Color>.generate(
      600,
      (_) => Color.fromARGB(
        180 + rng.nextInt(76),
        120 + rng.nextInt(135),
        120 + rng.nextInt(135),
        120 + rng.nextInt(135),
      ),
      growable: false,
    );
  }

  @override
  void drawScenario(int step) {
    background(const Color.fromARGB(255, 16, 26, 68));
    noStroke();
    textWeight(600);

    // 200 animated-letterSpacing strings (Demo 6 pattern).
    textAlign(TextAlign.center);
    textSize(18);
    for (var i = 0; i < 200; i++) {
      fill(_colors[i]);
      final s = math.sin(step * 0.03 + i * 0.2);
      letterSpacing(6.0 + s * 6.0);
      text('Hello World', _xs[i] + 60, _ys[i]);
    }
    letterSpacing(null);

    // 200 changing numeric counters (dynamic text).
    textAlign(TextAlign.left);
    textSize(13);
    for (var i = 200; i < 400; i++) {
      fill(_colors[i]);
      textDynamic('${(step * 7 + i * 13) % 10000}', _xs[i], _ys[i]);
    }

    // 200 static labels with varied colors, strokes, and rotations.
    for (var i = 400; i < 600; i++) {
      fill(_colors[i]);
      if (i % 4 == 0) {
        stroke(Colors.black);
        strokeWeight(1.5);
      } else {
        noStroke();
      }
      textSize(12.0 + (i % 4) * 3.0);
      if (i % 3 == 0) {
        push();
        translate(_xs[i], _ys[i]);
        rotate(math.sin(step * 0.02 + i) * 0.25);
        textStatic('Label ${i - 400}', 0, 0);
        pop();
      } else {
        textStatic('Label ${i - 400}', _xs[i], _ys[i]);
      }
    }
    noStroke();
  }
}

// ════════════════════════════════════════════════════════════════════════════
// 7. Fully Transparent Background (2,000 mixed elements)
// ════════════════════════════════════════════════════════════════════════════

class TransparentBgBenchScenario({super.flut5}) extends BenchScenario {
  late BenchSprites _sprites;
  late Float64List _xs;
  late Float64List _ys;
  late Float64List _sizes;
  late List<Color> _colors;

  @override
  String get id => 'transparent_bg_2000';

  @override
  int get seed => 77;

  @override
  int get elementCount => 2000;

  @override
  Future<void> setupScenario() async {
    _sprites = await BenchSprites.create();
    final rng = math.Random(seed);
    final w = width > 0 ? width : 1280.0;
    final h = height > 0 ? height : 800.0;
    const n = 2000;
    _xs = Float64List.fromList(List.generate(n, (_) => 16 + rng.nextDouble() * (w - 32)));
    _ys = Float64List.fromList(List.generate(n, (_) => 16 + rng.nextDouble() * (h - 32)));
    _sizes = Float64List.fromList(List.generate(n, (_) => 8 + rng.nextDouble() * 22));
    _colors = List<Color>.generate(
      n,
      (_) => Color.fromARGB(
        110 + rng.nextInt(146),
        50 + rng.nextInt(205),
        50 + rng.nextInt(205),
        50 + rng.nextInt(205),
      ),
      growable: false,
    );
  }

  @override
  void drawScenario(int step) {
    // Fully transparent background — exercises transparent canvas path!
    background(const Color(0x00000000));
    final phase = step * 0.05;
    noStroke();

    for (var i = 0; i < 800; i++) {
      fill(_colors[i]);
      rect(_xs[i] + math.sin(phase + i * 0.1) * 3, _ys[i], _sizes[i], _sizes[i]);
    }
    for (var i = 800; i < 1400; i++) {
      fill(_colors[i]);
      circle(_xs[i], _ys[i] + math.cos(phase + i * 0.1) * 3, _sizes[i]);
    }
    for (var i = 1400; i < 1800; i++) {
      final s = _sizes[i];
      image(_sprites.alpha128, _xs[i], _ys[i], s, s);
    }
    textSize(12);
    for (var i = 1800; i < 2000; i++) {
      fill(_colors[i]);
      text('T${i - 1800}', _xs[i], _ys[i]);
    }
  }

  @override
  void disposeScenario() {
    _sprites.dispose();
  }
}

// ════════════════════════════════════════════════════════════════════════════
// 8. Demo 8 — Trail Quality Benchmark (8 rotating thin white arcs over low-alpha blue)
//    Mirrors Demos/Demo 8/demo_8/lib/{my_sketch,creature,creature_segment}.dart
// ════════════════════════════════════════════════════════════════════════════

class _BenchCreatureSegment({
  required final Flut5Vector position,
  required final double radius,
  required final double lerpAmount,
  required final double followThreshold,
  super.flut5,
}) extends Flut5 {
  double rotation = 0;

  void follow(Flut5Vector target) {
    rotation = atan2(target.y - position.y, target.x - position.x);
    if (position.dist(target) > followThreshold) {
      position.lerp(target, lerpAmount);
    }
  }

  void display() {
    push();
    translate(position.x, position.y);
    rotate(rotation);
    noFill();
    stroke(const Color.fromARGB(255, 255, 255, 255));
    strokeWeight(2);
    arc(0, 0, radius * 2, radius * 2, -math.pi / 2, math.pi / 2, ArcMode.chord);
    pop();
  }
}

class Demo8TrailBenchScenario({super.flut5}) extends BenchScenario {
  final List<_BenchCreatureSegment> _segments = [];
  final Flut5Vector _target = Flut5Vector.zero();

  @override
  String get id => 'demo8_trail_arcs';

  @override
  int get seed => 8;

  @override
  int get elementCount => 8;

  @override
  bool get isTrail => true;

  @override
  Future<void> setupScenario() async {
    _segments.clear();
    final startX = width * 0.5;
    final startY = height * 0.5;
    for (var i = 0; i < 8; i++) {
      _segments.add(
        _BenchCreatureSegment(
          position: Flut5Vector(startX, startY),
          radius: 50.0 - i * 5.0,
          lerpAmount: 0.2,
          followThreshold: 30.0,
          flut5: flut5,
        ),
      );
    }
  }

  @override
  void drawScenario(int step) {
    background(const Color.fromARGB(12, 5, 53, 247));
    final t = step * 0.08;
    _target.setValues(
      width * 0.5 + math.sin(t) * width * 0.32,
      height * 0.5 + math.sin(t * 2.0) * height * 0.28,
      0,
    );
    _segments.first.follow(_target);
    for (var i = 1; i < _segments.length; i++) {
      _segments[i].follow(_segments[i - 1].position);
    }
    for (final seg in _segments) {
      seg.display();
    }
  }
}

// ════════════════════════════════════════════════════════════════════════════
// 9. In-canvas Scroll Container + Overflow Hidden Cards (2,000 elements)
// ════════════════════════════════════════════════════════════════════════════

class ScrollContainerBenchScenario({super.flut5}) extends BenchScenario {
  late List<Color> _palette;
  late Float64List _itemJitter;

  @override
  String get id => 'scroll_container_2000';

  @override
  int get seed => 5;

  @override
  int get elementCount => 2000;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    _palette = List<Color>.generate(
      24,
      (_) => Color.fromARGB(
        220,
        40 + rng.nextInt(190),
        40 + rng.nextInt(190),
        40 + rng.nextInt(190),
      ),
      growable: false,
    );
    _itemJitter = Float64List.fromList(
      List.generate(1200, (_) => rng.nextDouble() * 12.0),
    );
  }

  @override
  void drawScenario(int step) {
    background(const Color.fromARGB(255, 245, 242, 230));
    final pad = 16.0;
    final halfW = (width - pad * 3) / 2;
    final boxH = height - pad * 2;

    // Deterministically scroll the left scroll container using wheel events.
    if (step > 0) {
      final dy = math.sin(step * 0.07) * 18.0;
      flut5.events.addPointerScroll(
        PointerScrollEvent(
          position: Offset(pad + halfW * 0.5, pad + boxH * 0.5),
          scrollDelta: Offset(0, dy),
        ),
      );
    }

    // Left: scrollable container with borderRadius + 1,200 mixed items spanning 3x height.
    containerOverflow(Flut5ContainerOverflow.scroll);
    containerScrollInertia(0.85);
    fill(const Color.fromRGBO(255, 255, 255, 0.7));
    stroke(const Color(0xFF2563EB));
    strokeWeight(1.5);
    beginContainer(
      pad,
      pad,
      halfW,
      boxH,
      id: 'bench-scroll',
      borderRadius: 16,
    );
    final totalH = boxH * 3.0;
    final rowH = totalH / 200.0;
    textSize(11);
    textAlign(TextAlign.left);
    for (var row = 0; row < 200; row++) {
      final y = 10.0 + row * rowH;
      final c = _palette[row % _palette.length];
      // 6 elements per row -> 1,200 elements total.
      noStroke();
      fill(c);
      rect(12 + _itemJitter[row], y, halfW * 0.24, rowH * 0.65, 4);
      circle(halfW * 0.34, y + rowH * 0.35, 10);
      circle(halfW * 0.42, y + rowH * 0.35, 10);
      stroke(c);
      strokeWeight(3);
      point(halfW * 0.50, y + rowH * 0.35);
      point(halfW * 0.54, y + rowH * 0.35);
      noStroke();
      fill(const Color(0xFF1E293B));
      text('Row #$row', halfW * 0.60, y + 1);
    }
    endContainer();

    // Right: wrapped layout of 160 overflow-hidden clipped cards (5 elements each = 800).
    final rightX = pad * 2 + halfW;
    containerOverflow(Flut5ContainerOverflow.hidden);
    fill(const Color(0xFFE2E8F0));
    stroke(const Color(0xFF94A3B8));
    strokeWeight(1);
    beginContainer(rightX, pad, halfW, boxH);
    layoutDirection(Flut5LayoutDirection.horizontal);
    layoutWrap(Flut5LayoutWrap.wrap);
    layoutGap(6);
    layoutPadding(const EdgeInsets.all(6));
    beginLayout();
    final cols = math.max(1, ((halfW - 12) / 56).floor());
    final cardW = ((halfW - 12 - (cols - 1) * 6) / cols).clamp(24.0, 80.0);
    const cardH = 38.0;
    textSize(10);
    for (var i = 0; i < 160; i++) {
      fill(const Color(0xFFFFFFFF));
      stroke(const Color(0xFFCBD5E1));
      strokeWeight(1);
      beginLayoutContainer(cardW, cardH, borderRadius: 6);
      final c = _palette[i % _palette.length];
      final shift = (i.isEven ? 0.0 : cardW * 0.72) + math.sin(step * 0.05 + i) * 3;
      noStroke();
      fill(c);
      // Every odd card intentionally overflows right/bottom to verify clipping!
      rect(4 + shift, 4, 24, 14);
      circle(16 + shift, 26, 16);
      stroke(const Color(0xFF334155));
      strokeWeight(1.5);
      line(4, 30, cardW + (i.isOdd ? 16 : -4), 30);
      point(cardW - 8, 10);
      noStroke();
      fill(const Color(0xFF0F172A));
      text('C$i', 6, 18);
      endContainer();
    }
    endLayout();
    endContainer();
    containerOverflow(Flut5ContainerOverflow.hidden);
  }
}
