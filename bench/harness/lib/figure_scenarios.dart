import 'dart:math' as math;

import 'package:flut5/flut5.dart';
import 'package:material_ui/material_ui.dart';

import 'scenarios.dart';

/// Frames kept from the scenes whose picture changes over time.
const List<int> _movingCaptureSteps = [0, 12, 30];

BenchScenarioSpec _spec(
  String id,
  String title,
  int seed,
  int elementCount,
  BenchScenario Function() create,
) => BenchScenarioSpec(
  id: id,
  title: title,
  category: 'figures',
  seed: seed,
  elementCount: elementCount,
  isTrail: false,
  captureSteps: _movingCaptureSteps,
  create: create,
);

/// Sketches of custom shapes with many corners: ridges, turning figures, the
/// way that things have gone, terrain, gauges and shapes with holes.
final List<BenchScenarioSpec> figureScenarioCatalog = [
  _spec(
    'ridge_lines_60',
    'Ridges: 60 filled and outlined shapes with 162 corners, one over the other',
    61,
    60,
    () => RidgeLinesBenchScenario(),
  ),
  _spec(
    'turning_figures_1200',
    '1,200 stars, hearts and leaves that turn, each in its own colour',
    62,
    1200,
    () => TurningFiguresBenchScenario(),
  ),
  _spec(
    'motion_paths_300',
    '300 lines through the last 40 places of something that moves',
    63,
    300,
    () => MotionPathsBenchScenario(),
  ),
  _spec(
    'terrain_strips_5000',
    'Terrain: 50 triangle strips of 100 triangles, filled and outlined',
    64,
    5000,
    () => TerrainStripsBenchScenario(),
  ),
  _spec(
    'terrain_quads_3000',
    'Terrain: 3,000 quads, each in its own colour',
    65,
    3000,
    () => TerrainQuadsBenchScenario(),
  ),
  _spec(
    'arc_gauges_600',
    '600 gauges: a ring, an arc on it that grows, and a slice of a pie',
    66,
    1800,
    () => ArcGaugesBenchScenario(),
  ),
  _spec(
    'gears_400',
    '400 gears with a hole that turn, each in its own colour',
    67,
    400,
    () => GearsBenchScenario(),
  ),
];

class RidgeLinesBenchScenario({super.flut5}) extends BenchScenario {
  static const int _ridges = 60;
  static const int _points = 160;

  @override
  String get id => 'ridge_lines_60';

  @override
  int get seed => 61;

  @override
  int get elementCount => _ridges;

  @override
  void drawScenario(int step) {
    final time = step * 0.04;
    background(const Color(0xFF000000));
    fill(const Color(0xFF000000));
    stroke(const Color(0xFFFFFFFF));
    strokeWeight(1.5);
    for (var ridge = 0; ridge < _ridges; ridge++) {
      final base = height * 0.15 + ridge * height * 0.8 / _ridges;
      beginShape();
      vertex(width * 0.1, base + 10);
      for (var i = 0; i < _points; i++) {
        final across = i / (_points - 1);
        final middle = math.exp(-40 * (across - 0.5) * (across - 0.5));
        final wave =
            math.sin(across * 50 + ridge * 1.7 + time) +
            math.sin(across * 23 - ridge * 0.9 + time * 1.4) +
            math.sin(across * 91 + ridge * 2.3);
        vertex(width * (0.1 + 0.8 * across), base - middle * wave.abs() * 22);
      }
      vertex(width * 0.9, base + 10);
      endShape();
    }
  }
}

class TurningFiguresBenchScenario({super.flut5}) extends BenchScenario {
  late List<Offset> _spots;
  late List<double> _sizes;
  late List<Color> _colours;

  @override
  String get id => 'turning_figures_1200';

  @override
  int get seed => 62;

  @override
  int get elementCount => 1200;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    _spots = List.generate(
      elementCount,
      (_) => Offset(rng.nextDouble() * width, rng.nextDouble() * height),
    );
    _sizes = List.generate(elementCount, (_) => 6 + rng.nextDouble() * 12);
    _colours = List.generate(
      elementCount,
      (_) => Color.fromARGB(
        160 + rng.nextInt(96),
        rng.nextInt(256),
        rng.nextInt(256),
        rng.nextInt(256),
      ),
    );
  }

  @override
  void drawScenario(int step) {
    final phase = step * 0.03;
    background(const Color(0xFF1B1B2F));
    noStroke();
    for (var i = 0; i < elementCount; i++) {
      push();
      translate(_spots[i].dx, _spots[i].dy + math.sin(phase + i) * 8);
      rotate(phase + i);
      fill(_colours[i]);
      switch (i % 3) {
        case 0:
          _drawStar(_sizes[i]);
        case 1:
          _drawHeart(_sizes[i]);
        default:
          _drawLeaf(_sizes[i]);
      }
      pop();
    }
  }

  void _drawStar(double size) {
    beginShape();
    for (var corner = 0; corner < 10; corner++) {
      final angle = corner * math.pi / 5;
      final reach = corner.isEven ? size : size * 0.45;
      vertex(math.cos(angle) * reach, math.sin(angle) * reach);
    }
    endShape(close: true);
  }

  void _drawHeart(double size) {
    beginShape();
    vertex(0, -size * 0.4);
    bezierVertex(
      size * 0.6,
      -size * 1.2,
      size * 1.4,
      -size * 0.2,
      0,
      size * 0.9,
    );
    bezierVertex(
      -size * 1.4,
      -size * 0.2,
      -size * 0.6,
      -size * 1.2,
      0,
      -size * 0.4,
    );
    endShape(close: true);
  }

  void _drawLeaf(double size) {
    beginShape();
    vertex(-size, 0);
    quadraticVertex(0, -size, size, 0);
    quadraticVertex(0, size, -size, 0);
    endShape(close: true);
  }
}

class MotionPathsBenchScenario({super.flut5}) extends BenchScenario {
  static const int _places = 40;

  late List<Offset> _spots;
  late List<Color> _colours;

  @override
  String get id => 'motion_paths_300';

  @override
  int get seed => 63;

  @override
  int get elementCount => 300;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    _spots = List.generate(
      elementCount,
      (_) => Offset(rng.nextDouble() * width, rng.nextDouble() * height),
    );
    _colours = List.generate(
      elementCount,
      (_) => Color.fromARGB(
        110 + rng.nextInt(100),
        100 + rng.nextInt(156),
        100 + rng.nextInt(156),
        100 + rng.nextInt(156),
      ),
    );
  }

  @override
  void drawScenario(int step) {
    background(const Color(0xFF101018));
    noFill();
    strokeWeight(2);
    for (var i = 0; i < elementCount; i++) {
      stroke(_colours[i]);
      beginShape();
      for (var place = 0; place < _places; place++) {
        final at = (step + place) * 0.05 + i;
        vertex(
          _spots[i].dx + math.sin(at * 0.9) * 40 + at.remainder(50) * 2,
          _spots[i].dy + math.cos(at * 1.3 + i) * 30,
        );
      }
      endShape();
    }
  }
}

double _heightOf(double x, double y, double time) =>
    math.sin(x * 0.31 + time) * 14 +
    math.sin(y * 0.47 - time * 0.7) * 10 +
    math.sin((x + y) * 0.19 + time * 1.3) * 12;

class TerrainStripsBenchScenario({super.flut5}) extends BenchScenario {
  static const int _rows = 50;
  static const int _columns = 50;

  @override
  String get id => 'terrain_strips_5000';

  @override
  int get seed => 64;

  @override
  int get elementCount => _rows * _columns * 2;

  @override
  void drawScenario(int step) {
    final time = step * 0.04;
    background(const Color(0xFF0B132B));
    stroke(const Color(0xFF5BC0BE));
    strokeWeight(1);
    final wide = width / _columns, high = height * 0.85 / _rows;
    for (var row = 0; row < _rows; row++) {
      fill(20 + row * 2, 40 + row * 3, 90 + row * 2);
      beginShape(ShapeMode.triangleStrip);
      for (var column = 0; column <= _columns; column++) {
        for (var side = 0; side < 2; side++) {
          vertex(
            column * wide,
            height * 0.1 +
                (row + side) * high +
                _heightOf(column.toDouble(), (row + side).toDouble(), time),
          );
        }
      }
      endShape();
    }
  }
}

class TerrainQuadsBenchScenario({super.flut5}) extends BenchScenario {
  static const int _rows = 50;
  static const int _columns = 60;

  @override
  String get id => 'terrain_quads_3000';

  @override
  int get seed => 65;

  @override
  int get elementCount => _rows * _columns;

  @override
  void drawScenario(int step) {
    final time = step * 0.04;
    background(const Color(0xFF0B132B));
    noStroke();
    final wide = width / _columns, high = height * 0.85 / _rows;
    double yOf(int column, int row) =>
        height * 0.1 +
        row * high +
        _heightOf(column.toDouble(), row.toDouble(), time);
    for (var row = 0; row < _rows; row++) {
      for (var column = 0; column < _columns; column++) {
        final light = _heightOf(column.toDouble(), row.toDouble(), time);
        fill(70 + light * 2, 120 + light * 3, 90 + row * 2);
        quad(
          column * wide,
          yOf(column, row),
          (column + 1) * wide,
          yOf(column + 1, row),
          (column + 1) * wide,
          yOf(column + 1, row + 1),
          column * wide,
          yOf(column, row + 1),
        );
      }
    }
  }
}

class ArcGaugesBenchScenario({super.flut5}) extends BenchScenario {
  static const int _gauges = 600;

  @override
  String get id => 'arc_gauges_600';

  @override
  int get seed => 66;

  @override
  int get elementCount => _gauges * 3;

  @override
  void drawScenario(int step) {
    final time = step * 0.03;
    background(const Color(0xFFF7F7FF));
    const columns = 30;
    final wide = width / columns, high = height / (_gauges / columns);
    final size = math.min(wide, high) * 0.8;
    for (var i = 0; i < _gauges; i++) {
      final x = (i % columns + 0.5) * wide, y = (i ~/ columns + 0.5) * high;
      final share = 0.5 + 0.45 * math.sin(time + i * 0.7);
      noFill();
      strokeWeight(4);
      stroke(const Color(0xFFD9D9E3));
      arc(x, y, size, size, 0.75 * math.pi, 2.25 * math.pi);
      stroke(80 + i % 170, 120, 255 - i % 200);
      arc(x, y, size, size, 0.75 * math.pi, (0.75 + 1.5 * share) * math.pi);
      noStroke();
      fill(255 - i % 200, 140, 80 + i % 170);
      arc(
        x,
        y,
        size * 0.5,
        size * 0.5,
        -math.pi / 2,
        -math.pi / 2 + share * 2 * math.pi,
        ArcMode.pie,
      );
    }
  }
}

class GearsBenchScenario({super.flut5}) extends BenchScenario {
  static const int _teeth = 8;

  late List<Offset> _spots;
  late List<double> _sizes;
  late List<Color> _colours;

  @override
  String get id => 'gears_400';

  @override
  int get seed => 67;

  @override
  int get elementCount => 400;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    _spots = List.generate(
      elementCount,
      (_) => Offset(rng.nextDouble() * width, rng.nextDouble() * height),
    );
    _sizes = List.generate(elementCount, (_) => 10 + rng.nextDouble() * 14);
    _colours = List.generate(
      elementCount,
      (_) => Color.fromARGB(
        255,
        rng.nextInt(256),
        rng.nextInt(256),
        rng.nextInt(256),
      ),
    );
  }

  @override
  void drawScenario(int step) {
    final phase = step * 0.03;
    background(const Color(0xFFEDEDED));
    noStroke();
    for (var i = 0; i < elementCount; i++) {
      final size = _sizes[i];
      push();
      translate(_spots[i].dx, _spots[i].dy);
      rotate(i.isEven ? phase + i : i - phase);
      fill(_colours[i]);
      beginShape();
      for (var corner = 0; corner < 4 * _teeth; corner++) {
        final angle = corner * math.pi / (2 * _teeth);
        final reach = corner % 4 < 2 ? size : size * 0.75;
        vertex(math.cos(angle) * reach, math.sin(angle) * reach);
      }
      beginContour();
      for (var corner = 11; corner >= 0; corner--) {
        final angle = corner * math.pi / 6;
        vertex(math.cos(angle) * size * 0.35, math.sin(angle) * size * 0.35);
      }
      endContour();
      endShape(close: true);
      pop();
    }
  }
}
