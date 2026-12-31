import 'dart:math' as math;

import 'package:flut5/flut5.dart';
import 'package:material_ui/material_ui.dart';

import 'scenarios.dart';

/// Frames kept from these scenes, whose picture changes over time.
const List<int> _movingCaptureSteps = [0, 12, 30];

/// Sketches that have the library calculate a lot for what they draw: vectors,
/// rays, and the outlines of letters.
final List<BenchScenarioSpec> calculationScenarioCatalog = [
  BenchScenarioSpec(
    id: 'flock_300',
    title: 'Flock: 300 birds that steer by all others, in vectors',
    category: 'calculation',
    seed: 71,
    elementCount: 300,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => FlockBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'ray_lights_5',
    title: 'Light: 5 moving lamps, 1,800 rays and 5 lit areas among 160 walls',
    category: 'calculation',
    seed: 72,
    elementCount: 1800,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => RayLightsBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'letter_contours_120',
    title: 'Letters: 120 outlines as shapes, bent anew in every frame',
    category: 'calculation',
    seed: 73,
    elementCount: 120,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => LetterContoursBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'metaballs_24',
    title: 'Lava lamp: 24 metaballs in a field over the whole canvas',
    category: 'calculation',
    seed: 74,
    elementCount: 24,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => MetaballsBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'text_pulse',
    title: 'Text to points and to a grid, in another size in every frame',
    category: 'calculation',
    seed: 75,
    elementCount: 24,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => TextPulseBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'flock_steering_300',
    title: 'Flock: 300 birds with separation, cohesion and alignment',
    category: 'calculation',
    seed: 76,
    elementCount: 300,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => SteeringFlockBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'quadtree_net_1500',
    title: 'Net: 1,500 dots linked to their neighbours from a quadtree',
    category: 'calculation',
    seed: 77,
    elementCount: 1500,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => QuadtreeNetBenchScenario(),
  ),
];

/// Boids as most tutorials write them: each bird looks at every other one and
/// makes a few vectors on the way. Drawn as turned triangles.
class FlockBenchScenario({super.flut5}) extends BenchScenario {
  static const int _birdCount = 300;
  static const double _sight = 60;

  final List<Flut5Vector> _places = [];
  final List<Flut5Vector> _speeds = [];

  @override
  String get id => 'flock_300';

  @override
  int get seed => 71;

  @override
  int get elementCount => _birdCount;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    _places.clear();
    _speeds.clear();
    for (var i = 0; i < _birdCount; i++) {
      _places.add(
        createVector(rng.nextDouble() * width, rng.nextDouble() * height),
      );
      final angle = rng.nextDouble() * math.pi * 2;
      _speeds.add(createVector(math.cos(angle) * 2, math.sin(angle) * 2));
    }
  }

  @override
  void drawScenario(int step) {
    background(const Color(0xFF14213D));
    noStroke();
    for (var i = 0; i < _birdCount; i++) {
      final place = _places[i], speed = _speeds[i];
      final together = createVector(), apart = createVector();
      final middle = createVector();
      var seen = 0;
      for (var j = 0; j < _birdCount; j++) {
        if (i == j) continue;
        final distance = place.dist(_places[j]);
        if (distance >= _sight) continue;
        seen++;
        together.add(_speeds[j]);
        middle.add(_places[j]);
        if (distance > 0 && distance < _sight / 3) {
          apart.add(
            place.copy()
              ..sub(_places[j])
              ..div(distance * distance),
          );
        }
      }
      if (seen > 0) {
        together
          ..div(seen.toDouble())
          ..setMag(3)
          ..sub(speed)
          ..limit(0.05);
        middle
          ..div(seen.toDouble())
          ..sub(place)
          ..setMag(3)
          ..sub(speed)
          ..limit(0.03);
        speed
          ..add(together)
          ..add(middle)
          ..add(apart..limit(0.3))
          ..limit(3);
      }
      place.add(speed);
      place.x = place.x % width;
      place.y = place.y % height;

      push();
      translate(place.x, place.y);
      rotate(speed.heading());
      fill(Color.fromARGB(255, 252, 100 + seen * 9 % 156, 17));
      triangle(9, 0, -6, 4, -6, -4);
      pop();
    }
  }
}

/// Lamps that wander among walls. Each sends out a fan of rays, drawn as
/// see-through lines with a dot where they end, and lights up what it sees.
class RayLightsBenchScenario({super.flut5}) extends BenchScenario {
  static const int _lampCount = 5;
  static const int _raysPerLamp = 360;
  static const int _wallCount = 160;
  static const double _reach = 320;

  final List<Flut5LineSegment> _walls = [];
  late Flut5RayScene _scene;

  @override
  String get id => 'ray_lights_5';

  @override
  int get seed => 72;

  @override
  int get elementCount => _lampCount * _raysPerLamp;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    _walls.clear();
    for (var i = 0; i < _wallCount; i++) {
      final x = rng.nextDouble() * width, y = rng.nextDouble() * height;
      final angle = rng.nextDouble() * math.pi * 2;
      final length = 20 + rng.nextDouble() * 60;
      _walls.add(
        Flut5LineSegment(
          x,
          y,
          x + math.cos(angle) * length,
          y + math.sin(angle) * length,
        ),
      );
    }
    _scene = createRayScene(_walls);
  }

  @override
  void drawScenario(int step) {
    background(const Color(0xFF0B0C10));
    for (var lamp = 0; lamp < _lampCount; lamp++) {
      final turn = step * 0.02 + lamp * 1.3;
      final x = width * (0.5 + 0.42 * math.sin(turn));
      final y = height * (0.5 + 0.4 * math.cos(turn * 1.7 + lamp));

      noStroke();
      fill(Color.fromARGB(50, 255, 200 - lamp * 20, 90 + lamp * 30));
      beginShape();
      for (final corner in _scene.visibilityPolygon(x, y, maxRadius: _reach)) {
        vertex(corner.x, corner.y);
      }
      endShape(close: true);

      final hits = _scene.castRayFan(x, y, _raysPerLamp, maxDistance: _reach);
      strokeWeight(1);
      for (final hit in hits) {
        if (hit == null) continue;
        stroke(
          Color.fromARGB(
            (120 * (1 - hit.distance / _reach)).toInt(),
            255,
            230,
            180,
          ),
        );
        line(x, y, hit.point.x, hit.point.y);
      }
      noStroke();
      fill(const Color(0xFFFFFFFF));
      for (final hit in hits) {
        if (hit != null) circle(hit.point.x, hit.point.y, 3);
      }
    }
    stroke(const Color(0xFF66FCF1));
    strokeWeight(2);
    for (final wall in _walls) {
      line(wall.start.x, wall.start.y, wall.end.x, wall.end.y);
    }
  }
}

/// Letters taken apart into their contours and drawn as shapes whose corners
/// sway, so that no frame has the shapes of another.
class LetterContoursBenchScenario({super.flut5}) extends BenchScenario {
  static const int _letterCount = 120;
  static const int _columns = 15;
  static const List<IconData> _icons = [
    Icons.favorite,
    Icons.star,
    Icons.settings,
    Icons.pets,
    Icons.palette,
    Icons.brush,
    Icons.extension,
    Icons.anchor,
  ];

  @override
  String get id => 'letter_contours_120';

  @override
  int get seed => 73;

  @override
  int get elementCount => _letterCount;

  @override
  void drawScenario(int step) {
    background(const Color(0xFFFDF6EC));
    textFont('MaterialIcons');
    for (var i = 0; i < _letterCount; i++) {
      final column = i % _columns, row = i ~/ _columns;
      final contours = textToContours(
        String.fromCharCode(_icons[i % _icons.length].codePoint),
        20 + column * (width - 40) / _columns,
        80 + row * (height - 60) / (_letterCount / _columns),
        fontSize: 64.0,
        sampleFactor: 0.3,
      );
      fill(Color.fromARGB(200, i * 37 % 200, 90, 160));
      stroke(const Color(0xFF22223B));
      strokeWeight(1 + i % 3 * 0.5);
      for (final contour in contours) {
        beginShape();
        for (var c = 0; c < contour.length; c++) {
          final sway = math.sin(step * 0.1 + c * 0.4 + i) * 1.5;
          vertex(contour[c].x + sway, contour[c].y + sway);
        }
        endShape(close: true);
      }
    }
  }
}

/// Blobs that wander through a field in the size of the canvas and melt into
/// each other, filled and outlined.
class MetaballsBenchScenario({super.flut5}) extends BenchScenario {
  static const int _ballCount = 24;

  late Flut5MetaballsField _field;
  final List<double> _turns = [];

  @override
  String get id => 'metaballs_24';

  @override
  int get seed => 74;

  @override
  int get elementCount => _ballCount;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    _turns.clear();
    _field = Flut5MetaballsField((height / 5).ceil(), (width / 5).ceil());
    for (var i = 0; i < _ballCount; i++) {
      _field.addBall(
        Flut5Metaball(Flut5Vector.zero(), 15 + rng.nextDouble() * 35),
      );
      _turns.add(rng.nextDouble() * math.pi * 2);
    }
  }

  @override
  void drawScenario(int step) {
    background(const Color(0xFF2B061E));
    for (var i = 0; i < _ballCount; i++) {
      final turn = _turns[i] + step * (0.01 + i % 5 * 0.004);
      _field.balls[i].position.setValues(
        width * (0.5 + 0.48 * math.sin(turn + i)),
        height * (0.5 + 0.48 * math.cos(turn * 1.3 + i * i)),
        0,
      );
    }
    fill(const Color(0xFFEE4266));
    stroke(const Color(0xFFFFD23F));
    strokeWeight(3);
    _field.draw(0, 0);
  }
}

/// Texts that breathe: outlines taken apart into dots, and a grid of squares,
/// both asked for in a slightly other size in every frame.
class TextPulseBenchScenario({super.flut5}) extends BenchScenario {
  static const List<IconData> _icons = [
    Icons.favorite,
    Icons.star,
    Icons.settings,
    Icons.pets,
    Icons.palette,
    Icons.brush,
    Icons.extension,
    Icons.anchor,
  ];

  static final String _text = String.fromCharCodes([
    for (final icon in _icons) icon.codePoint,
  ]);

  @override
  String get id => 'text_pulse';

  @override
  int get seed => 75;

  @override
  int get elementCount => 24;

  @override
  void drawScenario(int step) {
    background(const Color(0xFF0D1B2A));
    textFont('MaterialIcons');
    noStroke();
    fill(const Color(0xFFE0E1DD));
    for (var line = 0; line < 2; line++) {
      final points = textToPoints(
        _text,
        20,
        height * (0.3 + 0.3 * line),
        fontSize: 120 + 20 * math.sin(step * 0.07 + line),
        sampleFactor: 0.4,
      );
      for (final point in points) {
        circle(point.x, point.y, 3);
      }
    }
    final grid = textToGrid(
      _text,
      20,
      height * 0.95,
      fontSize: 120 + 20 * math.cos(step * 0.07),
      cellSize: 6,
    );
    fill(const Color(0xFF778DA9));
    for (final cell in grid.filledCells) {
      square(cell.anchorX, cell.anchorY, cell.size - 1);
    }
  }
}

/// Boids made of the engine's own steering calls: every bird hands all others
/// to each of them.
class SteeringFlockBenchScenario({super.flut5}) extends BenchScenario {
  static const int _birdCount = 300;

  final List<Flut5Vector> _places = [];
  final List<Flut5Vector> _speeds = [];

  @override
  String get id => 'flock_steering_300';

  @override
  int get seed => 76;

  @override
  int get elementCount => _birdCount;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    _places.clear();
    _speeds.clear();
    for (var i = 0; i < _birdCount; i++) {
      _places.add(
        createVector(rng.nextDouble() * width, rng.nextDouble() * height),
      );
      final angle = rng.nextDouble() * math.pi * 2;
      _speeds.add(createVector(math.cos(angle) * 2, math.sin(angle) * 2));
    }
  }

  @override
  void drawScenario(int step) {
    background(const Color(0xFF14213D));
    noStroke();
    fill(const Color(0xFFFCA311));
    for (var i = 0; i < _birdCount; i++) {
      final place = _places[i], speed = _speeds[i];
      final force = separation(place, speed, _places, separationRadius: 25)
        ..mult(1.5);
      force
        ..add(alignment(place, speed, _places, _speeds, alignmentRadius: 50))
        ..add(cohesion(place, speed, _places, cohesionRadius: 50));
      speed
        ..add(force)
        ..limit(3);
      place.add(speed);
      place.x = place.x % width;
      place.y = place.y % height;

      push();
      translate(place.x, place.y);
      rotate(speed.heading());
      triangle(9, 0, -6, 4, -6, -4);
      pop();
    }
  }
}

/// Drifting dots, each linked to those near it. The tree is filled anew in
/// every frame, as sketches do.
class QuadtreeNetBenchScenario({super.flut5}) extends BenchScenario {
  static const int _dotCount = 1500;
  static const double _reach = 32;

  final List<double> _x = [], _y = [], _driftX = [], _driftY = [];

  @override
  String get id => 'quadtree_net_1500';

  @override
  int get seed => 77;

  @override
  int get elementCount => _dotCount;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    for (final list in [_x, _y, _driftX, _driftY]) {
      list.clear();
    }
    for (var i = 0; i < _dotCount; i++) {
      _x.add(rng.nextDouble() * width);
      _y.add(rng.nextDouble() * height);
      _driftX.add(rng.nextDouble() - 0.5);
      _driftY.add(rng.nextDouble() - 0.5);
    }
  }

  @override
  void drawScenario(int step) {
    background(const Color(0xFF10002B));
    final tree = Flut5Quadtree<int>(width, height, 8);
    for (var i = 0; i < _dotCount; i++) {
      _x[i] = (_x[i] + _driftX[i]) % width;
      _y[i] = (_y[i] + _driftY[i]) % height;
      tree.add(Flut5QuadtreePoint(_x[i], _y[i], i));
    }
    stroke(const Color(0x669D4EDD));
    strokeWeight(1);
    for (var i = 0; i < _dotCount; i++) {
      for (final near in tree.queryCircle(_x[i], _y[i], _reach)) {
        if (near.payload > i) line(_x[i], _y[i], near.x, near.y);
      }
    }
    noStroke();
    fill(const Color(0xFFE0AAFF));
    for (var i = 0; i < _dotCount; i++) {
      circle(_x[i], _y[i], 4);
    }
  }
}
