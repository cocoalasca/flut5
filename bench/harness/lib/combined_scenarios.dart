import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flut5/flut5.dart';
import 'package:material_ui/material_ui.dart';

import 'procedural_assets.dart';
import 'scenarios.dart';

/// Frames kept from these scenes, whose picture changes over time.
const List<int> _movingCaptureSteps = [0, 12, 30];

/// Sketches that draw each of their things whole before the next: a sprite,
/// its health bar and its name, then the next sprite. The other scenes draw
/// all elements of one kind before those of another.
final List<BenchScenarioSpec> combinedScenarioCatalog = [
  BenchScenarioSpec(
    id: 'game_units_800',
    title: 'Game: 800 units, each a sprite, a health bar and a name',
    category: 'combined',
    seed: 51,
    elementCount: 800,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => GameUnitsBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'graph_nodes_1000',
    title: 'Graph: 1,000 nodes, each a line, a circle and a label',
    category: 'combined',
    seed: 52,
    elementCount: 1000,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => GraphNodesBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'outlined_circles_4000',
    title: 'Outlined circles: 4,000, each its own fill, one black outline',
    category: 'combined',
    seed: 53,
    elementCount: 4000,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => OutlinedCirclesBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'turned_rects_3000',
    title: 'Turned rects: 3,000 of push, translate, rotate, rect and pop',
    category: 'combined',
    seed: 54,
    elementCount: 3000,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => TurnedRectsBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'varied_shapes_3000',
    title: 'Varied: 3,000 shapes, each its own colour, opacity and outline',
    category: 'combined',
    seed: 58,
    elementCount: 3000,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => VariedShapesBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'varied_multiply_3000',
    title: 'Overprint: the 3,000 varied shapes in MULTIPLY',
    category: 'combined',
    seed: 58,
    elementCount: 3000,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => VariedShapesBenchScenario(mode: BlendMode.multiply),
  ),
  BenchScenarioSpec(
    id: 'glow_particles_6000',
    title: 'Glow (6,000 see-through circles that add up)',
    category: 'combined',
    seed: 58,
    elementCount: 6000,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => GlowParticlesBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'trail_glow_2000',
    title: 'Glow: 2,000 particles in ADD that fade away over black',
    category: 'combined',
    seed: 61,
    elementCount: 2000,
    isTrail: true,
    captureSteps: const [30, 80, 130, 200],
    create: () => TrailGlowBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'trail_ghosts',
    title: 'What is left of a trail once nothing moves any more',
    category: 'combined',
    seed: 60,
    elementCount: 40,
    isTrail: true,
    captureSteps: const [12, 40, 90, 180],
    create: () => TrailGhostsBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'shape_kinds',
    title: 'Every kind of simple shape in many sizes, clear of each other',
    category: 'combined',
    seed: 59,
    elementCount: 700,
    isTrail: false,
    captureSteps: const [0, 1, 2, 3, 4],
    create: () => ShapeKindsBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'shape_kinds_enlarged',
    title: 'The same, enlarged in tiles: scaled down, what is exact',
    category: 'combined',
    seed: 59,
    elementCount: 700,
    isTrail: false,
    captureSteps: [
      for (var page = 0; page < ShapeKindsBenchScenario.pages; page++)
        for (var tile = 0; tile < 64; tile++) 100 + page * 64 + tile,
    ],
    create: () => ShapeKindsBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'contour_kinds',
    title: 'Arcs, custom shapes and long lines, clear of each other',
    category: 'combined',
    seed: 59,
    elementCount: 800,
    isTrail: false,
    captureSteps: const [0, 1, 2, 3],
    create: () => ContourKindsBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'contour_kinds_enlarged',
    title: 'The same, enlarged in tiles: scaled down, what is exact',
    category: 'combined',
    seed: 59,
    elementCount: 800,
    isTrail: false,
    captureSteps: [
      for (var page = 0; page < ContourKindsBenchScenario.pages; page++)
        for (var tile = 0; tile < 64; tile++) 100 + page * 64 + tile,
    ],
    create: () => ContourKindsBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'still_shapes',
    title: 'The same standing still, while other things come and go',
    category: 'combined',
    seed: 59,
    elementCount: 760,
    isTrail: false,
    captureSteps: ShapesOverTimeBenchScenario.steps,
    create: () => ShapesOverTimeBenchScenario(id: 'still_shapes'),
  ),
  BenchScenarioSpec(
    id: 'still_shapes_trail',
    title: 'The same standing still in a trail that has to change renderers',
    category: 'combined',
    seed: 59,
    elementCount: 700,
    isTrail: true,
    captureSteps: StillTrailBenchScenario.steps,
    create: () => StillTrailBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'drifting_shapes',
    title: 'The same drifting by a fraction of a pixel per frame',
    category: 'combined',
    seed: 59,
    elementCount: 700,
    isTrail: false,
    captureSteps: ShapesOverTimeBenchScenario.steps,
    create: () =>
        ShapesOverTimeBenchScenario(id: 'drifting_shapes', drift: 0.07),
  ),
  BenchScenarioSpec(
    id: 'constellation_450',
    title: 'Constellation: 450 dots, a line between any two that are close',
    category: 'combined',
    seed: 55,
    elementCount: 450,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => ConstellationBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'clipped_cards_300',
    title: 'Clipped cards: 300 round-cornered clips with six shapes in each',
    category: 'combined',
    seed: 56,
    elementCount: 300,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => ClippedCardsBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'container_cards_180',
    title: 'Containers: 180 cards with a clip that nothing reaches',
    category: 'combined',
    seed: 58,
    elementCount: 180,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => ContainerCardsBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'pixel_plasma_360',
    title: 'Pixels: a 360 x 200 image written pixel by pixel every frame',
    category: 'combined',
    seed: 57,
    elementCount: 360 * 200,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => PixelPlasmaBenchScenario(),
  ),
];

/// Units of a strategy game that walk about. Few overlap, but some do.
class GameUnitsBenchScenario({super.flut5}) extends BenchScenario {
  static const int _unitCount = 800;
  static const int _imageCount = 12;
  static const double _spriteSize = 22;
  static const double _barHeight = 3;

  late List<Flut5Image> _images;
  late Float64List _xs;
  late Float64List _ys;
  late Float64List _health;

  @override
  String get id => 'game_units_800';

  @override
  int get seed => 51;

  @override
  int get elementCount => _unitCount;

  @override
  Future<void> setupScenario() async {
    _images = BenchSprites.createSet(
      _imageCount,
      size: 64,
      transparentBorder: true,
    );
    final rng = math.Random(seed);
    _xs = Float64List(_unitCount);
    _ys = Float64List(_unitCount);
    _health = Float64List(_unitCount);
    for (var i = 0; i < _unitCount; i++) {
      _xs[i] = rng.nextDouble() * width;
      _ys[i] = 12 + rng.nextDouble() * (height - 40);
      _health[i] = 0.1 + rng.nextDouble() * 0.9;
    }
  }

  @override
  void disposeScenario() {
    for (final picture in _images) {
      picture.dispose();
    }
  }

  @override
  void drawScenario(int step) {
    background(const Color(0xFF24301F));
    textSize(9);
    textAlign(TextAlign.center);
    noStroke();
    for (var i = 0; i < _unitCount; i++) {
      final x = (_xs[i] + step * (0.2 + i % 5 * 0.1)) % width;
      final y = _ys[i] + math.sin(step * 0.05 + i) * 3;
      image(
        _images[i % _imageCount],
        x - _spriteSize / 2,
        y - _spriteSize / 2,
        _spriteSize,
        _spriteSize,
      );
      final barX = x - _spriteSize / 2;
      final barY = y - _spriteSize / 2 - _barHeight - 2;
      fill(const Color(0xFF301010));
      rect(barX, barY, _spriteSize, _barHeight);
      fill(
        _health[i] > 0.4 ? const Color(0xFF50D060) : const Color(0xFFE05040),
      );
      rect(barX, barY, _spriteSize * _health[i], _barHeight);
      fill(const Color(0xFFF0F0E0));
      text('U${i % 100}', x, y + _spriteSize / 2);
    }
  }
}

/// A network whose nodes sway: the line to the parent, the node, its label.
class GraphNodesBenchScenario({super.flut5}) extends BenchScenario {
  static const int _nodeCount = 1000;
  static const List<Color> _colourOfGroup = [
    Color(0xFF4E79A7),
    Color(0xFFF28E2B),
    Color(0xFFE15759),
    Color(0xFF76B7B2),
    Color(0xFF59A14F),
    Color(0xFFEDC948),
  ];

  late Float64List _xs;
  late Float64List _ys;

  @override
  String get id => 'graph_nodes_1000';

  @override
  int get seed => 52;

  @override
  int get elementCount => _nodeCount;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    _xs = Float64List(_nodeCount);
    _ys = Float64List(_nodeCount);
    for (var i = 0; i < _nodeCount; i++) {
      _xs[i] = 10 + rng.nextDouble() * (width - 20);
      _ys[i] = 10 + rng.nextDouble() * (height - 20);
    }
  }

  @override
  void drawScenario(int step) {
    background(const Color(0xFFFAFAF7));
    textSize(9);
    textAlign(TextAlign.left);
    for (var i = 0; i < _nodeCount; i++) {
      final x = _xs[i] + math.sin(step * 0.04 + i) * 3;
      final y = _ys[i] + math.cos(step * 0.03 + i) * 3;
      final near = i - i % 8;
      stroke(const Color(0x66808080));
      strokeWeight(1);
      line(
        x,
        y,
        x + (_xs[near] - _xs[i]) * 0.12,
        y + (_ys[near] - _ys[i]) * 0.12,
      );
      noStroke();
      fill(_colourOfGroup[i % _colourOfGroup.length]);
      circle(x, y, 6 + i % 4 * 2);
      fill(const Color(0xFF303030));
      text('n$i', x + 7, y - 5);
    }
  }
}

/// What a first sketch does: circles with the default black outline, each in
/// a colour of its own.
class OutlinedCirclesBenchScenario({super.flut5}) extends BenchScenario {
  static const int _circleCount = 4000;

  late Float64List _xs;
  late Float64List _ys;
  late Float64List _sizes;
  late List<Color> _fills;

  @override
  String get id => 'outlined_circles_4000';

  @override
  int get seed => 53;

  @override
  int get elementCount => _circleCount;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    _xs = Float64List(_circleCount);
    _ys = Float64List(_circleCount);
    _sizes = Float64List(_circleCount);
    for (var i = 0; i < _circleCount; i++) {
      _xs[i] = rng.nextDouble() * width;
      _ys[i] = rng.nextDouble() * height;
      _sizes[i] = 6 + rng.nextInt(12).toDouble();
    }
    _fills = [
      for (var i = 0; i < _circleCount; i++)
        HSVColor.fromAHSV(1, rng.nextDouble() * 360, 0.6, 0.95).toColor(),
    ];
  }

  @override
  void drawScenario(int step) {
    background(const Color(0xFFDCDCDC));
    stroke(const Color(0xFF000000));
    strokeWeight(1);
    for (var i = 0; i < _circleCount; i++) {
      fill(_fills[i]);
      circle(
        _xs[i] + math.sin(step * 0.05 + i) * 4,
        _ys[i] + math.cos(step * 0.04 + i) * 4,
        _sizes[i],
      );
    }
  }
}

/// Rects that spin in place, a transform of its own for each, in the colours
/// of a palette and with an outline.
class TurnedRectsBenchScenario({super.flut5}) extends BenchScenario {
  static const int _rectCount = 3000;
  static const List<Color> _palette = [
    Color(0xFFE63946),
    Color(0xFFF1FAEE),
    Color(0xFFA8DADC),
    Color(0xFF457B9D),
    Color(0xFF1D3557),
  ];

  late Float64List _xs;
  late Float64List _ys;
  late Float64List _speeds;

  @override
  String get id => 'turned_rects_3000';

  @override
  int get seed => 54;

  @override
  int get elementCount => _rectCount;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    _xs = Float64List(_rectCount);
    _ys = Float64List(_rectCount);
    _speeds = Float64List(_rectCount);
    for (var i = 0; i < _rectCount; i++) {
      _xs[i] = rng.nextDouble() * width;
      _ys[i] = rng.nextDouble() * height;
      _speeds[i] = 0.01 + rng.nextDouble() * 0.05;
    }
  }

  @override
  void drawScenario(int step) {
    background(const Color(0xFF14213D));
    stroke(const Color(0xFF000000));
    strokeWeight(1);
    for (var i = 0; i < _rectCount; i++) {
      final side = 8.0 + i % 4 * 3;
      push();
      translate(_xs[i], _ys[i]);
      rotate(i + step * _speeds[i]);
      fill(_palette[i % _palette.length]);
      rect(-side / 2, -side / 2, side, side);
      pop();
    }
  }
}

/// Dots that drift, joined by lines that fade with the distance.
class ConstellationBenchScenario({super.flut5}) extends BenchScenario {
  static const int _dotCount = 450;
  static const double _reach = 70;

  late Float64List _startXs;
  late Float64List _startYs;
  late Float64List _speedXs;
  late Float64List _speedYs;
  final Float64List _xs = Float64List(_dotCount);
  final Float64List _ys = Float64List(_dotCount);

  @override
  String get id => 'constellation_450';

  @override
  int get seed => 55;

  @override
  int get elementCount => _dotCount;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    double speed() => (rng.nextDouble() - 0.5) * 1.2;
    _startXs = Float64List(_dotCount);
    _startYs = Float64List(_dotCount);
    _speedXs = Float64List(_dotCount);
    _speedYs = Float64List(_dotCount);
    for (var i = 0; i < _dotCount; i++) {
      _startXs[i] = rng.nextDouble() * width;
      _startYs[i] = rng.nextDouble() * height;
      _speedXs[i] = speed();
      _speedYs[i] = speed();
    }
  }

  @override
  void drawScenario(int step) {
    background(const Color(0xFF0A0A14));
    for (var i = 0; i < _dotCount; i++) {
      _xs[i] = (_startXs[i] + step * _speedXs[i]) % width;
      _ys[i] = (_startYs[i] + step * _speedYs[i]) % height;
    }
    for (var i = 0; i < _dotCount; i++) {
      final x = _xs[i];
      final y = _ys[i];
      strokeWeight(1);
      for (var j = i + 1; j < _dotCount; j++) {
        final dx = _xs[j] - x;
        final dy = _ys[j] - y;
        final squared = dx * dx + dy * dy;
        if (squared > _reach * _reach) continue;
        final closeness = 1 - math.sqrt(squared) / _reach;
        stroke(140, 180, 255, 255 * closeness);
        line(x, y, _xs[j], _ys[j]);
      }
      noStroke();
      fill(const Color(0xFFFFFFFF));
      circle(x, y, 4);
    }
  }
}

/// Cards whose content is cut at their round corners.
class ClippedCardsBenchScenario({super.flut5}) extends BenchScenario {
  static const int _columns = 25;
  static const int _rows = 12;
  static const int _shapesPerCard = 6;

  @override
  String get id => 'clipped_cards_300';

  @override
  int get seed => 56;

  @override
  int get elementCount => _columns * _rows;

  @override
  void drawScenario(int step) {
    background(const Color(0xFF202028));
    noStroke();
    final cellWidth = width / _columns;
    final cellHeight = height / _rows;
    for (var i = 0; i < elementCount; i++) {
      final x = i % _columns * cellWidth + 3;
      final y = i ~/ _columns * cellHeight + 3;
      final cardWidth = cellWidth - 6;
      final cardHeight = cellHeight - 6;
      push();
      clipRect(x, y, cardWidth, cardHeight, radius: 8);
      fill(HSVColor.fromAHSV(1, i * 1.2 % 360, 0.5, 0.5).toColor());
      rect(x, y, cardWidth, cardHeight);
      for (var shape = 0; shape < _shapesPerCard; shape++) {
        final turn = step * 0.03 + i + shape * 1.05;
        fill(HSVColor.fromAHSV(0.7, (i + shape * 60) % 360, 0.6, 1).toColor());
        circle(
          x + cardWidth / 2 + math.cos(turn) * cardWidth * 0.45,
          y + cardHeight / 2 + math.sin(turn) * cardHeight * 0.45,
          14,
        );
      }
      pop();
    }
  }
}

/// Cards as a dashboard has them: a container with round corners each, which
/// clips what is in it, although all of it fits.
class ContainerCardsBenchScenario({super.flut5}) extends BenchScenario {
  static const double _cardWidth = 78;
  static const double _cardHeight = 44;

  @override
  String get id => 'container_cards_180';

  @override
  int get seed => 58;

  @override
  int get elementCount => 180;

  @override
  void drawScenario(int step) {
    background(const Color(0xFFF1F5F9));
    // Where they don't all find room, the last ones lie on top of the first.
    final columns = width ~/ (_cardWidth + 6);
    final rows = height ~/ (_cardHeight + 6);
    containerOverflow(Flut5ContainerOverflow.hidden);
    textSize(10);
    textAlign(TextAlign.left);
    for (var i = 0; i < elementCount; i++) {
      final hue = i * 1.2 % 360;
      fill(const Color(0xFFFFFFFF));
      stroke(const Color(0xFFCBD5E1));
      strokeWeight(1);
      beginContainer(
        i % columns * (_cardWidth + 6) + 3 + i ~/ (columns * rows) * 9,
        i ~/ columns % rows * (_cardHeight + 6) + 3,
        _cardWidth,
        _cardHeight,
        const {'borderRadius': 6},
      );
      final level = 0.5 + 0.5 * math.sin(step * 0.05 + i);
      noStroke();
      fill(HSVColor.fromAHSV(1, hue, 0.6, 0.9).toColor());
      circle(12, 13, 9);
      fill(const Color(0xFFE2E8F0));
      rect(8, _cardHeight - 13, _cardWidth - 16, 5);
      fill(HSVColor.fromAHSV(1, hue, 0.8, 0.8).toColor());
      rect(8, _cardHeight - 13, (_cardWidth - 16) * level, 5);
      stroke(const Color(0xFF94A3B8));
      line(8, _cardHeight - 18, _cardWidth - 8, _cardHeight - 18);
      noStroke();
      fill(const Color(0xFF0F172A));
      text('Nr $i', 20, 8);
      endContainer();
    }
    containerOverflow(Flut5ContainerOverflow.visible);
  }
}

/// A plasma computed for each pixel, shown over the whole canvas.
class PixelPlasmaBenchScenario({super.flut5}) extends BenchScenario {
  static const int _columns = 360;
  static const int _rows = 200;

  late Flut5Image _screen;

  @override
  String get id => 'pixel_plasma_360';

  @override
  int get seed => 57;

  @override
  int get elementCount => _columns * _rows;

  @override
  Future<void> setupScenario() async {
    _screen = createImage(_columns, _rows);
  }

  @override
  void disposeScenario() => _screen.dispose();

  @override
  void drawScenario(int step) {
    background(const Color(0xFF000000));
    final pixels = _screen.pixels;
    final time = step * 0.05;
    var offset = 0;
    for (var row = 0; row < _rows; row++) {
      final rowWave = math.sin(row * 0.05 + time);
      for (var column = 0; column < _columns; column++) {
        final wave = rowWave + math.sin(column * 0.04 - time);
        pixels[offset] = (128 + 60 * wave).toInt();
        pixels[offset + 1] = (90 + 40 * wave).toInt();
        pixels[offset + 2] = (170 - 40 * wave).toInt();
        pixels[offset + 3] = 255;
        offset += 4;
      }
    }
    _screen.updatePixels();
    image(_screen, 0, 0, width, height);
  }
}

/// Shapes with nothing in common: colour, opacity, size, turn and outline are
/// all their own.
class VariedShapesBenchScenario({
  final BlendMode mode = BlendMode.srcOver,
  super.flut5,
}) extends BenchScenario {
  @override
  String get id => mode == BlendMode.multiply
      ? 'varied_multiply_3000'
      : 'varied_shapes_3000';
  @override
  int get seed => 58;
  @override
  int get elementCount => _count;

  static const int _count = 3000;
  late final math.Random _random = math.Random(seed);
  late final List<Color> _fills = List.generate(_count, (_) => _anyColor());
  late final List<Color> _strokes = List.generate(_count, (_) => _anyColor());
  late final List<double> _numbers = List.generate(
    _count * 5,
    (_) => _random.nextDouble(),
  );

  Color _anyColor() => HSVColor.fromAHSV(
    0.15 + 0.85 * _random.nextDouble(),
    _random.nextDouble() * 360,
    0.8,
    0.9,
  ).toColor();

  @override
  void drawScenario(int step) {
    background(const Color(0xFFF4F1EA));
    blendMode(mode);
    for (var i = 0; i < _count; i++) {
      final at = i * 5;
      final x = _numbers[at] * width, y = _numbers[at + 1] * height;
      final size = 6 + _numbers[at + 2] * 34;
      fill(_fills[i]);
      stroke(_strokes[i]);
      strokeWeight(0.5 + (_numbers[at + 3] * 12).floor() / 2);
      final turn = _numbers[at + 4] * 6 + step * 0.02;
      switch (i % 4) {
        case 0:
          circle(x, y, size + 8);
        case 1:
          push();
          translate(x, y);
          rotate(turn);
          rect(-size / 2, -size / 3, size, size / 1.5);
          pop();
        case 2:
          line(x, y, x + size * math.cos(turn), y + size * math.sin(turn));
        case 3:
          rect(x, y, size + 10, size, 4);
      }
    }
  }
}

/// Particles that light up where they overlap, each fading in a colour of its
/// own.
class GlowParticlesBenchScenario({super.flut5}) extends BenchScenario {
  @override
  String get id => 'glow_particles_6000';
  @override
  int get seed => 60;
  @override
  int get elementCount => _count;

  static const int _count = 6000;
  late final math.Random _random = math.Random(seed);
  late final List<double> _numbers = List.generate(
    _count * 4,
    (_) => _random.nextDouble(),
  );

  @override
  void drawScenario(int step) {
    background(const Color(0xFF0A0A14));
    blendMode(BlendMode.plus);
    noStroke();
    for (var i = 0; i < _count; i++) {
      final at = i * 4;
      final age = (_numbers[at + 2] + step * 0.01) % 1;
      final angle = _numbers[at] * 2 * math.pi;
      final reach = age * (0.3 + 0.7 * _numbers[at + 1]) * width / 2;
      fill(
        HSVColor.fromAHSV(
          0.5 * (1 - age),
          (_numbers[at + 3] * 80 + step) % 360,
          0.7,
          0.9,
        ).toColor(),
      );
      circle(
        width / 2 + reach * math.cos(angle),
        height / 2 + reach * math.sin(angle),
        3 + age * 14,
      );
    }
    blendMode(BlendMode.srcOver);
  }
}

/// Particles that orbit and add up to light, with a line behind each fourth,
/// over a black background that lets the last frames shine through: how most
/// sketches with glowing trails are written.
class TrailGlowBenchScenario({super.flut5}) extends BenchScenario {
  static const int _particleCount = 2000;

  final List<double> _radii = [];
  final List<double> _angles = [];
  final List<double> _sizes = [];
  final List<Color> _colours = [];

  @override
  String get id => 'trail_glow_2000';
  @override
  int get seed => 61;
  @override
  int get elementCount => _particleCount;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    for (final list in [_radii, _angles, _sizes, _colours]) {
      list.clear();
    }
    for (var i = 0; i < _particleCount; i++) {
      _radii.add(30 + math.sqrt(rng.nextDouble()) * 360);
      _angles.add(rng.nextDouble() * math.pi * 2);
      _sizes.add(2 + rng.nextDouble() * 9);
      _colours.add(
        HSVColor.fromAHSV(
          0.15 + rng.nextDouble() * 0.4,
          180 + rng.nextDouble() * 140,
          0.8,
          1,
        ).toColor(),
      );
    }
  }

  @override
  void drawScenario(int step) {
    blendMode(BLEND);
    background(const Color(0x14000000));
    blendMode(ADD);
    for (var i = 0; i < _particleCount; i++) {
      final angle = _angles[i] + step * 1.2 / _radii[i];
      final x = width / 2 + math.cos(angle) * _radii[i] * 1.5;
      final y = height / 2 + math.sin(angle) * _radii[i];
      if (i % 4 == 0) {
        stroke(_colours[i]);
        strokeWeight(1.5);
        line(x, y, x - math.sin(angle) * -14, y - math.cos(angle) * 14);
      }
      noStroke();
      fill(_colours[i]);
      circle(x, y, _sizes[i]);
    }
    blendMode(BLEND);
  }
}

/// Dark and bright shapes that cross the canvas and are gone after 12 frames.
/// From then on there is only the see-through background, which should cover
/// them completely. A trail with too few bits per colour stops short of that
/// and leaves ghosts.
class TrailGhostsBenchScenario({super.flut5}) extends BenchScenario {
  static const int _lastStep = 12;
  static const List<Color> _colours = [
    Color(0xFFFFFFFF),
    Color(0xFF000000),
    Color(0xFFE63946),
    Color(0xFF2A9D8F),
  ];

  @override
  String get id => 'trail_ghosts';
  @override
  int get seed => 60;
  @override
  int get elementCount => 40;

  @override
  void drawScenario(int step) {
    background(const Color(0x1AFAACDB));
    if (step > _lastStep) return;
    noStroke();
    for (var i = 0; i < elementCount; i++) {
      fill(_colours[i % _colours.length]);
      final x = (i % 10 + 0.5) * width / 10 + step * 4;
      final y = (i ~/ 10 + 0.5) * height / 4;
      i.isEven ? circle(x, y, 70) : rect(x - 30, y - 30, 60, 60);
    }
  }
}

/// Draws so many shapes of a kind, each in a cell of its own around `x, y`.
typedef _DrawKind = void Function(
  int count,
  void Function(int i, double x, double y) drawAt,
);

/// Shapes in cells of their own, for comparing their edges with those of
/// another build. The first steps show a page of them each. From step 100 on
/// each shows a tile of a page, enlarged [_zoom] times.
class ShapeKindsBenchScenario({super.flut5}) extends BenchScenario {
  @override
  String get id => 'shape_kinds';
  @override
  int get seed => 59;
  @override
  int get elementCount => 700;

  Color _colorOf(int i, [double alpha = 1]) =>
      HSVColor.fromAHSV(alpha, i * 47 % 360, 0.8, 0.9).toColor();

  @override
  void drawScenario(int step) {
    background(const Color(0xFFFFFFFF));
    if (step < 100) {
      _drawPage(step);
      return;
    }
    final tile = (step - 100) % 64;
    push();
    scale(_zoom);
    translate(-(tile % 8) * width / _zoom, -(tile ~/ 8) * height / _zoom);
    _drawPage((step - 100) ~/ 64);
    pop();
  }

  static const int pages = 5;
  static const double _zoom = 8;

  /// Runs before each shape, of which this is the [place]th.
  void beforeShape(int place) {}

  void _drawPage(int page) {
    const cell = 36.0;
    final columns = width ~/ cell, rows = height ~/ cell;
    var place = 0;
    void kind(int count, void Function(int i, double x, double y) drawAt) {
      for (var i = 0; i < count; i++) {
        final row = place ~/ columns - page * rows;
        final column = place % columns;
        place++;
        if (row < 0 || row >= rows) continue;
        beforeShape(place);
        drawAt(
          i,
          (column + 0.5) * cell + i * 0.0137,
          (row + 0.5) * cell + i * 0.0171,
        );
      }
    }

    _drawKinds(kind, page);
  }

  void _drawKinds(_DrawKind kind, int page) {
    kind(60, (i, x, y) {
      noStroke();
      fill(_colorOf(i));
      circle(x, y, 0.6 + i * 0.55);
    });
    kind(60, (i, x, y) {
      fill(_colorOf(i));
      stroke(_colorOf(i + 5, 0.4 + i % 4 * 0.2));
      strokeWeight(const [0.5, 1.0, 1.5, 2.0][i % 4]);
      circle(x, y, 6 + i * 0.4);
    });
    kind(60, (i, x, y) {
      noFill();
      stroke(_colorOf(i));
      strokeWeight(2.5 + i * 0.1);
      circle(x, y, 12 + i * 0.22);
    });
    kind(60, (i, x, y) {
      noStroke();
      fill(_colorOf(i));
      rect(x - 14, y - 14, 1 + i * 0.45, 28.4 - i * 0.44);
    });
    kind(60, (i, x, y) {
      fill(_colorOf(i));
      stroke(_colorOf(i + 5));
      strokeWeight(0.5 + i % 7);
      rect(x - 11, y - 10, 21.3, 19.6);
    });
    kind(60, (i, x, y) {
      fill(_colorOf(i));
      i.isEven ? noStroke() : stroke(_colorOf(i + 5));
      strokeWeight(1.5);
      rect(x - 12, y - 10, 25.3, 21.7, 3.0 + i % 6);
    });
    kind(90, (i, x, y) {
      stroke(_colorOf(i));
      strokeWeight(0.5 + i % 9);
      strokeCap(StrokeCap.values[i % 3]);
      final angle = i * 0.4;
      final reachX = 11 * math.cos(angle), reachY = 11 * math.sin(angle);
      line(x - reachX, y - reachY, x + reachX, y + reachY);
    });
    kind(60, (i, x, y) {
      stroke(_colorOf(i));
      strokeWeight(1 + i * 0.4);
      point(x, y);
    });
    kind(60, (i, x, y) {
      push();
      translate(x, y);
      rotate(i * 0.31);
      scale(0.5 + i % 4 * 0.3);
      fill(_colorOf(i));
      stroke(_colorOf(i + 5));
      strokeWeight(2);
      i.isEven ? rect(-9, -6, 18, 12) : circle(0, 0, 15);
      pop();
    });
    kind(40, (i, x, y) {
      fill(_colorOf(i));
      noStroke();
      ellipse(x, y, 6 + i * 0.6, 28 - i * 0.4);
    });
    kind(40, (i, x, y) {
      push();
      translate(x, y);
      rotate(i * 0.4);
      fill(_colorOf(i));
      i.isEven ? noStroke() : stroke(_colorOf(i + 5, 0.7));
      strokeWeight(0.5 + i % 5 * 0.5);
      ellipse(0, 0, 25, 14);
      pop();
    });
    kind(40, (i, x, y) {
      fill(_colorOf(i));
      noStroke();
      triangle(x - 11 + i * 0.1, y + 10, x + 11, y + 7, x - i * 0.2, y - 12);
    });
    kind(40, (i, x, y) {
      fill(_colorOf(i));
      stroke(_colorOf(i + 5, 0.7));
      strokeWeight(0.5 + i % 5 * 0.5);
      triangle(x - 8 + i * 0.1, y + 7, x + 9, y + 6, x - i * 0.1, y - 9);
    });
    kind(40, (i, x, y) {
      fill(_colorOf(i, 0.8));
      i.isEven ? noStroke() : stroke(_colorOf(i + 5));
      strokeWeight(1 + i % 4 * 0.5);
      final corners = 4 + i % 6;
      beginShape();
      for (var corner = 0; corner < corners; corner++) {
        final angle = i * 0.3 + corner * 2 * math.pi / corners;
        vertex(x + 12 * math.cos(angle), y + 12 * math.sin(angle));
      }
      endShape(close: true);
    });
    kind(40, (i, x, y) {
      fill(_colorOf(i));
      stroke(_colorOf(i + 5, 0.8));
      strokeWeight(2.5 + i % 5);
      rect(x - 11, y - 10, 21.3, 19.7, 5.0 + i % 4);
    });
    kind(40, (i, x, y) {
      final width = 3.0 + i % 9, hole = 0.6 + i * 0.15;
      noFill();
      stroke(_colorOf(i));
      strokeWeight(width);
      circle(x, y, 2 * hole + width);
    });
    if (page != pages - 1) return;
    noStroke();
    for (var i = 0; i < 6; i++) {
      fill(_colorOf(i, 0.5));
      circle(80.3 + i * 90, 310.6, 60.0 + i * 20);
    }
  }
}

/// The same with arcs, custom shapes and lines with many corners.
class ContourKindsBenchScenario({super.flut5}) extends ShapeKindsBenchScenario {
  static const int pages = 4;

  @override
  String get id => 'contour_kinds';
  @override
  int get elementCount => 800;

  static const List<StrokeJoin> _joins = StrokeJoin.values;
  static const List<StrokeCap> _caps = StrokeCap.values;

  @override
  void _drawKinds(_DrawKind kind, int page) {
    strokeCap(StrokeCap.round);
    strokeJoin(StrokeJoin.miter);
    kind(60, (i, x, y) {
      noStroke();
      fill(_colorOf(i));
      arc(x, y, 4 + i * 0.4, 4 + i * 0.4, i * 0.3, i * 0.4 + 0.3, ArcMode.pie);
    });
    kind(60, (i, x, y) {
      fill(_colorOf(i, 0.8));
      stroke(_colorOf(i + 5, 0.6));
      strokeWeight(0.5 + i % 4 * 0.5);
      arc(x, y, 24, 15 + i * 0.15, i * 0.3, i * 0.38 + 1, ArcMode.pie);
    });
    kind(60, (i, x, y) {
      noFill();
      stroke(_colorOf(i, i.isEven ? 1 : 0.6));
      strokeCap(_caps[i % 3]);
      strokeWeight(0.5 + i % 9);
      arc(x, y, 22, 22 - i % 5, i * 0.2, i * 0.29 + 0.8);
      strokeCap(StrokeCap.round);
    });
    kind(40, (i, x, y) {
      i % 3 == 0 ? noStroke() : stroke(_colorOf(i + 5, 0.7));
      strokeWeight(1 + i % 3);
      fill(_colorOf(i));
      arc(x, y, 24, 24, i * 0.2, i * 0.3 + 1, ArcMode.chord);
    });
    kind(60, (i, x, y) {
      fill(_colorOf(i, 0.8));
      noStroke();
      _drawPetals(x, y, 3 + i * 0.16, 6, 0.3 + i % 7 * 0.1, i * 0.21);
    });
    kind(60, (i, x, y) {
      fill(_colorOf(i));
      stroke(_colorOf(i + 5, i % 4 == 0 ? 0.7 : 1));
      strokeJoin(_joins[i % 3]);
      strokeWeight(1 + i % 5 * 0.5);
      _drawPetals(x, y, 12, 10, 0.5, i * 0.17);
      strokeJoin(StrokeJoin.miter);
    });
    kind(60, (i, x, y) {
      noFill();
      stroke(_colorOf(i, i.isEven ? 1 : 0.7));
      strokeCap(_caps[i % 3]);
      strokeWeight(1 + i % 4);
      final bend = 4 + i * 0.12;
      beginShape();
      curveVertex(x - 13, y);
      curveVertex(x - 13, y);
      curveVertex(x - 4, y - bend);
      curveVertex(x + 5, y + bend);
      curveVertex(x + 13, y - 3);
      curveVertex(x + 13, y - 3);
      endShape();
      strokeCap(StrokeCap.round);
    });
    kind(60, (i, x, y) {
      noStroke();
      fill(_colorOf(i));
      final size = 4 + i * 0.16, bend = math.sin(i * 0.7) * size * 0.4;
      beginShape();
      vertex(x - size, y);
      quadraticVertex(x + bend, y - size, x + size, y);
      quadraticVertex(x + bend, y + size, x - size, y);
      endShape(close: true);
    });
    kind(40, (i, x, y) {
      fill(_colorOf(i));
      stroke(_colorOf(i + 5));
      strokeWeight(1 + i % 3);
      final pull = 5 + i * 0.3;
      beginShape();
      vertex(x, y + 11);
      bezierVertex(x - 24, y - 3, x - pull, y - 16, x, y - 5);
      bezierVertex(x + pull, y - 16, x + 24, y - 3, x, y + 11);
      endShape(close: true);
    });
    kind(60, (i, x, y) {
      noFill();
      stroke(_colorOf(i, i.isEven ? 1 : 0.7));
      strokeJoin(_joins[i % 3]);
      strokeWeight(1 + i % 5 * 0.5);
      beginShape();
      for (var corner = 0; corner < 6; corner++) {
        vertex(x - 12 + corner * 5, y + math.sin(i + corner * 1.8) * 11);
      }
      endShape();
      strokeJoin(StrokeJoin.miter);
    });
    kind(40, (i, x, y) {
      fill(_colorOf(i));
      noStroke();
      beginShape(ShapeMode.triangles);
      for (var blade = 0; blade < 4; blade++) {
        final angle = i * 0.3 + blade * math.pi / 2;
        vertex(x, y);
        vertex(x + math.cos(angle) * 13, y + math.sin(angle) * 13);
        vertex(x + math.cos(angle + 0.6) * 13, y + math.sin(angle + 0.6) * 13);
      }
      endShape();
    });
    kind(60, (i, x, y) {
      push();
      translate(x, y);
      rotate(i * 0.37);
      fill(_colorOf(i, 0.9));
      i.isEven ? noStroke() : stroke(_colorOf(i + 5));
      strokeWeight(1.5);
      switch (i % 3) {
        case 0:
          arc(0, 0, 25, 16, 0.4, 4.6, ArcMode.pie);
        case 1:
          _drawPetals(0, 0, 12, 8, 0.6, 0);
        default:
          beginShape();
          vertex(-12, 0);
          quadraticVertex(0, -14, 12, 0);
          quadraticVertex(0, 6, -12, 0);
          endShape(close: true);
      }
      pop();
    });
    kind(40, (i, x, y) {
      fill(_colorOf(i));
      noStroke();
      beginShape();
      vertex(x - 12, y - 12);
      vertex(x + 12, y - 12);
      vertex(x + 12, y + 12);
      vertex(x - 12, y + 12);
      beginContour();
      vertex(x - 3, y - 3 - i * 0.1);
      vertex(x - 4, y + 5);
      vertex(x + 6, y + 4);
      endContour();
      endShape(close: true);
    });
    // Bends tighter than the line is wide.
    kind(40, (i, x, y) {
      noFill();
      stroke(_colorOf(i, 0.6));
      strokeCap(_caps[i % 3]);
      strokeWeight(1.5 + i % 7 * 0.7);
      final size = 6 + i * 0.15;
      beginShape();
      curveVertex(x - size, y);
      curveVertex(x - size, y);
      curveVertex(x - size * 0.3, y - size * 0.8);
      curveVertex(x + size * 0.4, y + size * 0.7);
      curveVertex(x + size, y - size * 0.2);
      curveVertex(x + size, y - size * 0.2);
      endShape();
      strokeCap(StrokeCap.round);
    });
  }

  void _drawPetals(
    double x,
    double y,
    double size,
    int corners,
    double depth,
    double turn,
  ) {
    beginShape();
    for (var corner = 0; corner < corners; corner++) {
      final angle = turn + corner * 2 * math.pi / corners;
      final reach = corner.isEven ? size : size * depth;
      vertex(x + math.cos(angle) * reach, y + math.sin(angle) * reach);
    }
    endShape(close: true);
  }
}

/// Every kind of simple shape for a few frames per page, to look for flicker:
/// what stands still has to look the same in all of them.
///
/// Without a [drift], blurred circles in the lower right corner come and go
/// between the shapes. They change which of them share a canvas call.
class ShapesOverTimeBenchScenario({
  super.flut5,
  @override required final String id,

  /// Units per frame.
  final double drift = 0,
}) extends ShapeKindsBenchScenario {
  static const int framesPerPage = 12;
  static final List<int> steps = [
    for (var i = 0; i < ShapeKindsBenchScenario.pages * framesPerPage; i++) i,
  ];

  int _step = 0;

  @override
  void drawScenario(int step) {
    _step = step;
    background(const Color(0xFFFFFFFF));
    push();
    translate(step % framesPerPage * drift, step % framesPerPage * drift * 0.6);
    _drawPage(step ~/ framesPerPage % ShapeKindsBenchScenario.pages);
    pop();
  }

  @override
  void beforeShape(int place) {
    if (drift > 0 || (place * 37 + _step * 53) % 11 > 0) return;
    noStroke();
    fill(_colorOf(place));
    blur(1);
    circle(width - 9, height - 9, 10 + _step % 3);
    noBlur();
  }
}

/// Every kind of simple shape standing still over a see-through background, to
/// look for flicker. For three frames out of 40 a blurred circle is drawn as
/// well, which WebGL can't take, so the trail goes back and forth between its
/// renderers.
class StillTrailBenchScenario({super.flut5}) extends ShapeKindsBenchScenario {
  static const int _framesPerPage = 160;
  static final List<int> steps = [
    for (var page = 0; page < ShapeKindsBenchScenario.pages; page++)
      for (var frame = 76; frame < _framesPerPage; frame += 4)
        page * _framesPerPage + frame,
  ];

  @override
  String get id => 'still_shapes_trail';

  @override
  void drawScenario(int step) {
    background(const Color(0x40FFFFFF));
    _drawPage(step ~/ _framesPerPage % ShapeKindsBenchScenario.pages);
    if (step % 40 >= 3) return;
    noStroke();
    fill(_colorOf(step));
    blur(1);
    circle(width - 9, height - 9, 12);
    noBlur();
  }
}
