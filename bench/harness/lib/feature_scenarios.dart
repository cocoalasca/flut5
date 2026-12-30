import 'dart:math' as math;

import 'package:flut5/flut5.dart';
import 'package:material_ui/material_ui.dart';

import 'scenarios.dart';

/// Frames kept from the scenes whose picture builds up over time.
const List<int> _movingCaptureSteps = [0, 12, 30];

/// Scenes for the parts of the library the main ones barely touch: the blur,
/// pixelate and dithering filters, the physics engine, and text turned into
/// points and grids.
final List<BenchScenarioSpec> featureScenarioCatalog = [
  BenchScenarioSpec(
    id: 'blur_filters_900',
    title: 'Blur: 300 plain shapes, 60 layered draws, a group of 540',
    category: 'feature',
    seed: 21,
    elementCount: 900,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => BlurBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'pixelate_filters_1500',
    title: 'Pixelate: 1,000 averaged shapes and text, 500 on a palette',
    category: 'feature',
    seed: 22,
    elementCount: 1500,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => PixelateBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'dither_filters_1500',
    title: 'Dithering: 1,000 shapes and text in shades, 500 on a palette',
    category: 'feature',
    seed: 22,
    elementCount: 1500,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => DitherBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'physics_particles_2000',
    title: 'Physics: 2,000 colliding particles and 400 springs',
    category: 'feature',
    seed: 23,
    elementCount: 2000,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => PhysicsParticlesBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'physics_bodies_200',
    title: 'Physics: 160 polygons, 12 soft bodies, 200 loose particles',
    category: 'feature',
    seed: 24,
    elementCount: 372,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => PhysicsBodiesBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'text_outlines',
    title: 'Text to points every frame, steered grid dots, re-sampled grids',
    category: 'feature',
    seed: 25,
    elementCount: 14,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => TextOutlinesBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'shape_runs_2600',
    title: 'Custom shapes in runs of one colour: plain, turned, outlined',
    category: 'feature',
    seed: 26,
    elementCount: 2600,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => ShapeRunsBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'plain_fills_7000',
    title: 'Circles and rects in runs of one colour: loose, stacked, touching',
    category: 'feature',
    seed: 27,
    elementCount: 7000,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => PlainFillsBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'small_figures_800',
    title: 'Fish and flowers of a few shapes, each in colours of its own',
    category: 'feature',
    seed: 28,
    elementCount: 800,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => SmallFiguresBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'soft_shapes_500',
    title: 'Shapes of all kinds with shadows, a glow or a blur, all moving',
    category: 'feature',
    seed: 29,
    elementCount: 500,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => SoftShapesBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'neon_tubes_640',
    title: 'Neon: a group of 600 tubes in all colours, 40 groups of one each',
    category: 'feature',
    seed: 30,
    elementCount: 640,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => NeonBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'neon_signs_240',
    title: 'Neon: 24 signs and 216 see-through tubes in one group',
    category: 'feature',
    seed: 31,
    elementCount: 240,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => NeonSignsBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'neon_turned_300',
    title: 'Neon: 300 turning, stretched and mirrored shapes in one group',
    category: 'feature',
    seed: 32,
    elementCount: 300,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => NeonTurnedBenchScenario(),
  ),
];

/// Blur by each of its routes: a mask filter for shapes with only a plain
/// fill, a layer per draw for everything else, and one layer for a group.
class BlurBenchScenario({super.flut5}) extends BenchScenario {
  static const int _plainShapes = 300;
  static const int _layeredDraws = 60;
  static const int _groupedShapes = 540;
  static const List<double> _radii = [2, 4, 6, 10];

  late List<Offset> _spots;
  late List<Color> _colors;

  @override
  String get id => 'blur_filters_900';

  @override
  int get seed => 21;

  @override
  int get elementCount => _plainShapes + _layeredDraws + _groupedShapes;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    _spots = List.generate(
      elementCount,
      (_) => Offset(rng.nextDouble(), rng.nextDouble()),
    );
    _colors = List.generate(
      12,
      (_) => Color.fromARGB(
        120 + rng.nextInt(136),
        rng.nextInt(256),
        rng.nextInt(256),
        rng.nextInt(256),
      ),
    );
  }

  double _xOf(int i, int step) =>
      _spots[i].dx * width + math.sin(step * 0.05 + i) * 6;
  double _yOf(int i) => _spots[i].dy * height;

  @override
  void drawScenario(int step) {
    background(const Color(0xFF101820));

    noStroke();
    for (var i = 0; i < _plainShapes; i++) {
      blur(_radii[i % _radii.length]);
      fill(_colors[i % _colors.length]);
      final x = _xOf(i, step), y = _yOf(i);
      if (i.isEven) {
        circle(x, y, 18 + (i % 5) * 8);
      } else {
        rect(x, y, 30, 18 + (i % 4) * 6, 4);
      }
    }

    for (var i = _plainShapes; i < _plainShapes + _layeredDraws; i++) {
      blur(_radii[i % _radii.length]);
      final x = _xOf(i, step), y = _yOf(i);
      switch (i % 3) {
        case 0:
          fill(_colors[i % _colors.length]);
          stroke(const Color(0xFFFFFFFF));
          strokeWeight(3);
          rect(x, y, 48, 32);
        case 1:
          stroke(_colors[i % _colors.length]);
          strokeWeight(5);
          line(x, y, x + 60, y + 24);
        default:
          noStroke();
          fill(const Color(0xFFFFE08A));
          textSize(22);
          text('Blur $i', x, y);
      }
    }
    noBlur();

    beginBlur(5);
    noStroke();
    for (var i = _plainShapes + _layeredDraws; i < elementCount; i++) {
      fill(_colors[i % 4]);
      circle(_xOf(i, step), _yOf(i), 12);
    }
    endBlur();
  }
}

/// Pixelate scopes with and without a palette, over the whole canvas.
class PixelateBenchScenario({super.flut5}) extends BenchScenario {
  static const int _averagedShapes = 1000;
  static const int _palettedShapes = 500;

  late List<Offset> _spots;
  late List<Color> _colors;
  late List<Color> _blockPalette;

  @override
  String get id => 'pixelate_filters_1500';

  @override
  int get seed => 22;

  @override
  int get elementCount => _averagedShapes + _palettedShapes;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    Color randomColor(int alpha) => Color.fromARGB(
      alpha,
      rng.nextInt(256),
      rng.nextInt(256),
      rng.nextInt(256),
    );
    _spots = List.generate(
      elementCount,
      (_) => Offset(rng.nextDouble(), rng.nextDouble()),
    );
    _colors = List.generate(16, (i) => randomColor(i.isEven ? 255 : 160));
    _blockPalette = List.generate(16, (_) => randomColor(255));
  }

  double _xOf(int i, int step) =>
      _spots[i].dx * width + math.cos(step * 0.04 + i) * 10;
  double _yOf(int i, int step) =>
      _spots[i].dy * height + math.sin(step * 0.04 + i) * 10;

  @override
  void drawScenario(int step) {
    background(const Color(0xFFF3EEE3));

    beginFirst();
    noStroke();
    for (var i = 0; i < _averagedShapes; i++) {
      fill(_colors[i % _colors.length]);
      final x = _xOf(i, step), y = _yOf(i, step);
      if (i % 3 == 0) {
        rect(x, y, 26, 18);
      } else {
        circle(x, y, 14 + (i % 4) * 6);
      }
    }
    fill(const Color(0xFF1B1B1B));
    textSize(64);
    text('pixels ${step % 10}', width * 0.1, height * 0.4);
    endFirst();

    beginSecond(_blockPalette);
    for (var i = _averagedShapes; i < elementCount; i++) {
      fill(_colors[i % _colors.length]);
      circle(_xOf(i, step), _yOf(i, step), 30);
    }
    endSecond();
  }

  void beginFirst() => beginPixelate(8);
  void endFirst() => endPixelate();
  void beginSecond(List<Color> palette) => beginPixelate(5, palette);
  void endSecond() => endPixelate();
}

/// The same shapes in dithering scopes.
class DitherBenchScenario({super.flut5}) extends PixelateBenchScenario {
  @override
  String get id => 'dither_filters_1500';

  @override
  void beginFirst() => beginDithering(resolution: 8);
  @override
  void endFirst() => endDithering();
  @override
  void beginSecond(List<Color> palette) =>
      beginDithering(resolution: 5, palette: palette);
  @override
  void endSecond() => endDithering();
}

/// A closed box of particles that bounce off each other, some on springs.
///
/// Steps the engine itself, so a frame is one step whatever the frame rate.
class PhysicsParticlesBenchScenario({super.flut5}) extends BenchScenario {
  static const int _particles = 2000;
  static const int _springs = 400;
  static const List<Color> _colors = [
    Color(0xFFEF476F),
    Color(0xFFFFD166),
    Color(0xFF06D6A0),
    Color(0xFF118AB2),
  ];

  final Stopwatch _physicsTime = Stopwatch();

  @override
  String get id => 'physics_particles_2000';

  @override
  int get seed => 23;

  @override
  int get elementCount => _particles;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    physicsEngine
      ..clear()
      ..updateTiming = PhysicsUpdateTiming.manual
      ..setGravity(0.12)
      // As in the results so far, which are from before `physical` was the
      // default.
      ..rotationMode = PhysicsRotationMode.none
      ..particleCollision()
      ..particleRestitution = 0.6
      ..windowBoundsRestitution = 0.7
      ..windowBoundsCollision();
    for (var i = 0; i < _particles; i++) {
      final particle =
          physicsEngine.createParticle(
              20 + rng.nextDouble() * (width - 40),
              20 + rng.nextDouble() * (height - 40),
            )
            ..radius = 3.0 + rng.nextInt(4)
            ..damping = 0.998;
      particle.mass = particle.radius * particle.radius;
      particle.velocity.setValues(
        rng.nextDouble() * 4 - 2,
        rng.nextDouble() * 4 - 2,
        0,
      );
    }
    for (var i = 0; i < _springs; i++) {
      physicsEngine.createSpring(
        physicsEngine.particles[i * 2],
        physicsEngine.particles[i * 2 + 1],
      );
    }
  }

  @override
  void drawScenario(int step) {
    _physicsTime
      ..reset()
      ..start();
    physicsEngine.update();
    _physicsTime.stop();
    lastSubTimingsMs = {
      'physics_update_ms': _physicsTime.elapsedMicroseconds / 1000.0,
    };

    background(const Color(0xFF0B132B));
    noStroke();
    final particles = physicsEngine.particles;
    for (var i = 0; i < particles.length; i++) {
      final particle = particles[i];
      fill(_colors[i & 3]);
      circle(particle.x, particle.y, particle.radius * 2);
    }
  }

  @override
  void disposeScenario() => physicsEngine.clear();
}

/// Polygons, soft bodies and loose particles piling up on the floor.
class PhysicsBodiesBenchScenario({super.flut5}) extends BenchScenario {
  static const int _polygons = 160;
  static const int _softBodies = 12;
  static const int _looseParticles = 200;

  final Stopwatch _physicsTime = Stopwatch();

  @override
  String get id => 'physics_bodies_200';

  @override
  int get seed => 24;

  @override
  int get elementCount => _polygons + _softBodies + _looseParticles;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    physicsEngine
      ..clear()
      ..updateTiming = PhysicsUpdateTiming.manual
      ..rotationMode = PhysicsRotationMode.physical
      ..setGravity(0.15)
      ..particleCollision()
      ..particleRestitution = 0.3
      ..polygonRestitution = 0.2
      ..windowBoundsRestitution = 0.3
      ..windowBoundsCollision();
    double randomX() => 60 + rng.nextDouble() * (width - 120);
    double randomY() => 60 + rng.nextDouble() * (height - 120);
    for (var i = 0; i < _polygons; i++) {
      if (i % 3 == 0) {
        physicsEngine.createRect(
          randomX(),
          randomY(),
          20.0 + rng.nextInt(30),
          14.0 + rng.nextInt(20),
        );
        continue;
      }
      final corners = 3 + rng.nextInt(5);
      final radius = 12.0 + rng.nextInt(14);
      physicsEngine.createPolygon(randomX(), randomY(), [
        for (var corner = 0; corner < corners; corner++)
          Flut5Vector.fromAngle(corner * 2 * math.pi / corners, radius),
      ]);
    }
    for (var i = 0; i < _softBodies; i++) {
      if (i.isEven) {
        physicsEngine.createSoftRect(randomX(), randomY(), 80, 56);
      } else {
        physicsEngine.createSoftCircle(randomX(), randomY(), 36);
      }
    }
    for (var i = 0; i < _looseParticles; i++) {
      physicsEngine.createParticle(randomX(), randomY()).radius =
          4.0 + rng.nextInt(5);
    }
  }

  @override
  void drawScenario(int step) {
    _physicsTime
      ..reset()
      ..start();
    physicsEngine.update();
    _physicsTime.stop();
    lastSubTimingsMs = {
      'physics_update_ms': _physicsTime.elapsedMicroseconds / 1000.0,
    };

    background(const Color(0xFFFDF6E3));
    stroke(const Color(0xFF073642));
    strokeWeight(1.5);
    for (final polygon in physicsEngine.polygons) {
      fill(const Color(0xFF2AA198));
      beginShape();
      for (final corner in polygon.corners) {
        vertex(corner.x, corner.y);
      }
      endShape(close: true);
    }
    noStroke();
    for (final particle in physicsEngine.particles) {
      fill(
        particle.softBody == null
            ? const Color(0xFFCB4B16)
            : const Color(0xFF6C71C4),
      );
      circle(particle.x, particle.y, particle.radius * 2);
    }
  }

  @override
  void disposeScenario() => physicsEngine.clear();
}

/// One dot of a sampled character, steering home and away from a point.
class _GridDot(final Flut5Vector home) {
  final Flut5Vector position = home.copy();
  final Flut5Vector velocity = Flut5Vector.zero();
  final Flut5Vector _away = Flut5Vector.zero();

  void update(Flut5Vector pointer) {
    _away
      ..setFrom(home)
      ..sub(position)
      ..mult(0.02);
    velocity.add(_away);
    final distance = position.dist(pointer);
    if (distance < 70 && distance > 0) {
      _away
        ..setFrom(position)
        ..sub(pointer)
        ..setMag((70 - distance) * 0.05);
      velocity.add(_away);
    }
    velocity
      ..mult(0.92)
      ..limit(6);
    position.add(velocity);
  }
}

/// Text as geometry, the three ways sketches use it: outline points sampled
/// every frame, dots steered around the cells of a sampled grid, and grids
/// sampled again as the text changes.
///
/// The "text" is a row of Material icons: their font ships with every
/// harness build, and naming the icons here keeps them in it.
class TextOutlinesBenchScenario({super.flut5}) extends BenchScenario {
  static const int _sampledLines = 14;
  static const int _framesPerText = 10;
  static const String _family = 'MaterialIcons';
  static const List<IconData> _icons = [
    Icons.favorite,
    Icons.star,
    Icons.settings,
    Icons.pets,
    Icons.palette,
    Icons.brush,
    Icons.extension,
    Icons.ac_unit,
    Icons.anchor,
    Icons.cloud,
    Icons.bolt,
    Icons.cake,
  ];

  static String _iconText(int start, int count) => String.fromCharCodes([
    for (var i = 0; i < count; i++)
      _icons[(start + i) % _icons.length].codePoint,
  ]);

  final List<_GridDot> _dots = [];
  final Flut5Vector _pointer = Flut5Vector.zero();

  @override
  String get id => 'text_outlines';

  @override
  int get seed => 25;

  @override
  int get elementCount => _sampledLines;

  @override
  Future<void> setupScenario() async {
    textFont(_family);
    _dots.clear();
    final grids = textToCharGrids(
      _iconText(0, 5),
      width * 0.08,
      height * 0.55,
      fontSize: 220.0,
      cellSize: 5.0,
    );
    for (final grid in grids) {
      for (final cell in grid.filledCells) {
        _dots.add(_GridDot(cell.position));
      }
    }
  }

  @override
  void drawScenario(int step) {
    background(const Color(0xFFFFF5C9));
    textFont(_family);

    noFill();
    stroke(const Color(0xFF1D3557));
    strokeWeight(1);
    for (var i = 0; i < _sampledLines; i++) {
      final points = textToPoints(
        _iconText(i, 10),
        20 + (i.isOdd ? width / 2 : 0),
        height * 0.6 + (i ~/ 2) * 42 + math.sin(step * 0.05 + i) * 4,
        fontSize: 38.0,
        sampleFactor: 0.7,
      );
      for (final p in points) {
        point(p.x, p.y);
      }
    }

    _pointer.setValues(
      width * (0.5 + 0.4 * math.sin(step * 0.03)),
      height * 0.4,
      0,
    );
    stroke(const Color(0xFF940C2E));
    strokeWeight(3);
    for (final dot in _dots) {
      dot.update(_pointer);
      point(dot.position.x, dot.position.y);
    }

    // A text that changes now and then, so sampling is paid again.
    final grid = textToGrid(
      _iconText(step ~/ _framesPerText, 4),
      width * 0.6,
      height * 0.2,
      fontSize: 120.0,
      cellSize: 4.0,
    );
    noStroke();
    for (final cell in grid.filledCells) {
      fill(
        cell.state == Flut5CellState.edge
            ? const Color(0xFFE63946)
            : const Color(0xFF457B9D),
      );
      square(cell.anchorX, cell.anchorY, cell.size - 1);
    }
  }
}

/// Many custom shapes after one `fill()` or `stroke()`, the way sketches
/// usually draw them: petals, open outlines, shapes turned in place, fans of
/// triangles and leaves with curved sides.
class ShapeRunsBenchScenario({super.flut5}) extends BenchScenario {
  static const int _petals = 1200;
  static const int _outlines = 500;
  static const int _turned = 500;
  static const int _triangleShapes = 200;
  static const int _leaves = 200;

  late List<Offset> _spots;
  late List<double> _sizes;

  @override
  String get id => 'shape_runs_2600';

  @override
  int get seed => 26;

  @override
  int get elementCount =>
      _petals + _outlines + _turned + _triangleShapes + _leaves;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    _spots = List.generate(
      elementCount,
      (_) => Offset(rng.nextDouble() * width, rng.nextDouble() * height),
    );
    _sizes = List.generate(elementCount, (_) => 5 + rng.nextDouble() * 13);
  }

  @override
  void drawScenario(int step) {
    final phase = step * 0.04;
    background(const Color(0xFFF1FAEE));

    var next = 0;
    noStroke();
    fill(const Color(0xFFE63946));
    for (var i = 0; i < _petals; i++, next++) {
      final at = _spots[next], size = _sizes[next];
      beginShape();
      for (var corner = 0; corner < 6; corner++) {
        final angle = phase + i + corner * math.pi / 3;
        final reach = corner.isEven ? size : size * 0.55;
        vertex(
          at.dx + math.cos(angle) * reach,
          at.dy + math.sin(angle) * reach,
        );
      }
      endShape(close: true);
    }

    noFill();
    stroke(const Color(0xFF1D3557));
    strokeWeight(1.5);
    for (var i = 0; i < _outlines; i++, next++) {
      final at = _spots[next], size = _sizes[next];
      beginShape();
      for (var corner = 0; corner < 8; corner++) {
        vertex(
          at.dx + corner * size * 0.4,
          at.dy + math.sin(phase * 2 + i + corner) * size,
        );
      }
      endShape();
    }

    noStroke();
    fill(const Color(0xFF457B9D));
    for (var i = 0; i < _turned; i++, next++) {
      final at = _spots[next], size = _sizes[next];
      push();
      translate(at.dx, at.dy);
      rotate(phase + i);
      beginShape();
      vertex(0, -size);
      vertex(size * 0.6, 0);
      vertex(size * 0.3, size);
      vertex(-size * 0.3, size);
      vertex(-size * 0.6, 0);
      endShape(close: true);
      pop();
    }

    fill(const Color(0xFF2A9D8F));
    for (var i = 0; i < _triangleShapes; i++, next++) {
      final at = _spots[next], size = _sizes[next];
      beginShape(ShapeMode.triangles);
      for (var blade = 0; blade < 4; blade++) {
        final angle = phase + i + blade * math.pi / 2;
        vertex(at.dx, at.dy);
        vertex(at.dx + math.cos(angle) * size, at.dy + math.sin(angle) * size);
        vertex(
          at.dx + math.cos(angle + 0.6) * size,
          at.dy + math.sin(angle + 0.6) * size,
        );
      }
      endShape();
    }

    fill(const Color(0xFFE9C46A));
    for (var i = 0; i < _leaves; i++, next++) {
      final at = _spots[next], size = _sizes[next];
      final bend = math.sin(phase + i) * size * 0.4;
      beginShape();
      vertex(at.dx - size, at.dy);
      quadraticVertex(at.dx + bend, at.dy - size, at.dx + size, at.dy);
      quadraticVertex(at.dx + bend, at.dy + size, at.dx - size, at.dy);
      endShape(close: true);
    }
  }
}

/// Many plain shapes after one `fill()`, without an outline: dots of any
/// size, squares, bars, turned and see-through ones, ellipses and cards. Two
/// parts only look right when their shapes are treated as one area: a grid of
/// touching cells and a brush stroke of overlapping circles.
class PlainFillsBenchScenario({super.flut5}) extends BenchScenario {
  static const int _dots = 2000;
  static const int _squares = 1500;
  static const int _bars = 1000;
  static const int _turned = 600;
  static const int _seeThrough = 600;
  static const int _ellipses = 400;
  static const int _cards = 300;
  static const int _cells = 300;
  static const int _strokeDots = 300;

  late List<Offset> _spots;
  late List<double> _sizes;

  @override
  String get id => 'plain_fills_7000';

  @override
  int get seed => 27;

  @override
  int get elementCount =>
      _dots +
      _squares +
      _bars +
      _turned +
      _seeThrough +
      _ellipses +
      _cards +
      _cells +
      _strokeDots;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    _spots = List.generate(
      elementCount,
      (_) => Offset(rng.nextDouble() * width, rng.nextDouble() * height),
    );
    _sizes = List.generate(elementCount, (_) => 4 + rng.nextDouble() * 20);
  }

  @override
  void drawScenario(int step) {
    final phase = step * 0.04;
    background(const Color(0xFFF8F4E3));
    noStroke();
    var next = 0;

    fill(const Color(0xFF264653));
    for (var i = 0; i < _dots; i++, next++) {
      final at = _spots[next];
      circle(at.dx + math.sin(phase + i) * 6, at.dy, _sizes[next]);
    }

    fill(const Color(0xFFE76F51));
    for (var i = 0; i < _squares; i++, next++) {
      final at = _spots[next];
      square(at.dx, at.dy + math.cos(phase + i) * 6, 9);
    }

    // An equalizer: rows of bars with a gap between them.
    fill(const Color(0xFF2A9D8F));
    const perRow = 250;
    final pitch = width / perRow;
    for (var i = 0; i < _bars; i++, next++) {
      final length = 6 + (1 + math.sin(phase * 2 + i * 0.37)) * 28;
      final baseline = height * (1 + i ~/ perRow) / (_bars ~/ perRow + 1);
      rect(i % perRow * pitch, baseline - length, pitch * 0.4, length);
    }

    fill(const Color(0xFFE9C46A));
    for (var i = 0; i < _turned; i++, next++) {
      final at = _spots[next];
      push();
      translate(at.dx, at.dy);
      rotate(phase + i);
      rect(-_sizes[next], -2, _sizes[next] * 2, 4);
      pop();
    }

    fill(const Color(0x55D62828));
    for (var i = 0; i < _seeThrough; i++, next++) {
      final at = _spots[next];
      push();
      translate(at.dx, at.dy);
      rotate(phase - i);
      rect(-8, -8, 16, 16);
      pop();
    }

    fill(const Color(0xFF6D597A));
    for (var i = 0; i < _ellipses; i++, next++) {
      final at = _spots[next];
      ellipse(at.dx, at.dy, _sizes[next] * 1.6, _sizes[next]);
    }

    fill(const Color(0xFFB56576));
    for (var i = 0; i < _cards; i++, next++) {
      final at = _spots[next];
      rect(at.dx, at.dy, 22, 14, 4);
    }

    // Cells of a width that puts their edges between pixels.
    fill(const Color(0xFF355070));
    const columns = 25;
    for (var i = 0; i < _cells; i++, next++) {
      rect(
        width * 0.1 + (i % columns) * 7.3,
        height * 0.15 + (i ~/ columns) * 7.3,
        7.3,
        7.3,
      );
    }

    fill(const Color(0xFF003049));
    for (var i = 0; i < _strokeDots; i++, next++) {
      final along = i / _strokeDots;
      circle(
        width * (0.45 + along * 0.45),
        height * (0.3 + 0.12 * math.sin(along * 9 + phase)),
        3 + along * 22,
      );
    }
  }
}

/// Small figures made of a few plain shapes, the way sketches draw creatures,
/// plants or icons: what is in one colour lies close together, and the colour
/// changes after a few shapes.
class SmallFiguresBenchScenario({super.flut5}) extends BenchScenario {
  static const int _fish = 500;
  static const int _flowers = 300;
  static const int _petals = 6;

  late List<Offset> _spots;
  late List<double> _turns;
  late List<Color> _colours;

  @override
  String get id => 'small_figures_800';

  @override
  int get seed => 28;

  @override
  int get elementCount => _fish + _flowers;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    _spots = List.generate(
      elementCount,
      (_) => Offset(rng.nextDouble() * width, rng.nextDouble() * height),
    );
    _turns = List.generate(elementCount, (_) => rng.nextDouble() * 2 * math.pi);
    _colours = List.generate(
      elementCount,
      (_) => Color.fromARGB(
        255,
        120 + rng.nextInt(136),
        60 + rng.nextInt(196),
        80 + rng.nextInt(176),
      ),
    );
  }

  @override
  void drawScenario(int step) {
    final phase = step * 0.04;
    background(const Color(0xFF12313F));
    noStroke();
    for (var i = 0; i < _fish; i++) {
      _drawFish(i, phase);
    }
    for (var i = _fish; i < elementCount; i++) {
      _drawFlower(i, phase);
    }
  }

  void _drawFish(int i, double phase) {
    push();
    translate(_spots[i].dx + math.sin(phase + i) * 12, _spots[i].dy);
    rotate(_turns[i] + math.sin(phase * 2 + i) * 0.1);
    fill(_colours[i]);
    ellipse(0, 0, 26, 13);
    triangle(-10, 0, -21, -8, -21, 8);
    triangle(-2, -5, 7, -5, -3, -12);
    fill(const Color(0xFFFFFFFF));
    circle(8, -2, 5);
    fill(const Color(0xFF101820));
    circle(9, -2, 2.5);
    pop();
  }

  void _drawFlower(int i, double phase) {
    push();
    translate(_spots[i].dx, _spots[i].dy);
    rotate(_turns[i] + phase * 0.3);
    fill(_colours[i]);
    for (var petal = 0; petal < _petals; petal++) {
      push();
      rotate(petal * 2 * math.pi / _petals);
      ellipse(9, 0, 14, 8);
      pop();
    }
    fill(const Color(0xFFFFD166));
    circle(0, 0, 9);
    pop();
  }
}

/// What soft edges are used for: cards with a shadow, glowing outlines and
/// lines, blurred shapes that drift and turn, and some that pulse.
class SoftShapesBenchScenario({super.flut5}) extends BenchScenario {
  static const int _cards = 100;
  static const int _drifting = 150;
  static const int _badges = 100;
  static const int _outlines = 50;
  static const int _lines = 50;
  static const int _pulsing = 50;

  late List<Offset> _spots;
  late List<double> _turns;
  late List<Color> _colours;

  @override
  String get id => 'soft_shapes_500';

  @override
  int get seed => 29;

  @override
  int get elementCount =>
      _cards + _drifting + _badges + _outlines + _lines + _pulsing;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    _spots = List.generate(
      elementCount,
      (_) => Offset(rng.nextDouble() * width, rng.nextDouble() * height),
    );
    _turns = List.generate(elementCount, (_) => rng.nextDouble() * math.pi * 2);
    _colours = List.generate(
      24,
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
    background(const Color(0xFFE8ECF2));
    final phase = step * 0.05;
    var next = 0;
    void each(int count, void Function(int i, double x, double y) draw) {
      for (final end = next + count; next < end; next++) {
        final spot = _spots[next];
        draw(next, spot.dx + math.sin(phase + next) * 9, spot.dy);
      }
    }

    noStroke();
    shadow(0, 4, 14, const Color(0x59000000));
    each(_cards, (i, x, y) {
      fill(const Color(0xFFFFFFFF));
      i.isEven ? rect(x, y, 90, 56, 10) : rect(x, y, 34, 34, 8);
    });
    noShadow();

    each(_drifting, (i, x, y) {
      blur(2.0 + i % 3);
      fill(_colours[i % _colours.length]);
      push();
      translate(x, y);
      rotate(_turns[i] + phase * 0.4);
      switch (i % 4) {
        case 0:
          ellipse(0, 0, 54, 26);
        case 1:
          triangle(-20, 16, 22, 10, 2, -22);
        case 2:
          star(0, 0, 10, 24, 5);
        default:
          beginShape();
          vertex(-24, 0);
          quadraticVertex(0, -22, 24, 0);
          quadraticVertex(0, 22, -24, 0);
          endShape(close: true);
      }
      pop();
    });
    noBlur();

    each(_badges, (i, x, y) {
      shadow(2, 3, i % 3 * 5, const Color(0x73102040));
      fill(_colours[i % _colours.length].withAlpha(255));
      switch (i % 3) {
        case 0:
          circle(x, y, 26);
        case 1:
          ellipse(x, y, 40, 24);
        default:
          triangle(x - 14, y + 12, x + 14, y + 12, x, y - 14);
      }
    });

    noFill();
    strokeWeight(3);
    shadow(0, 0, 12, const Color(0xCC00B8FF));
    stroke(const Color(0xFF80E0FF));
    each(_outlines, (i, x, y) {
      i.isEven ? circle(x, y, 40) : rect(x, y, 44, 30, 6);
    });
    shadow(0, 0, 12, const Color(0xCCFF2D95));
    stroke(const Color(0xFFFF9CCB));
    each(_lines, (i, x, y) {
      final reach = 30.0 + i % 5 * 6;
      line(
        x,
        y,
        x + math.cos(_turns[i]) * reach,
        y + math.sin(_turns[i]) * reach,
      );
    });
    noStroke();
    shadow(0, 2, 10, const Color(0x66000000));
    each(_pulsing, (i, x, y) {
      final size = 26 + math.sin(phase * 2 + i) * 5;
      fill(_colours[i % _colours.length].withAlpha(255));
      ellipse(x, y, size, size * 0.7);
    });
    noShadow();
  }
}

/// Tubes of light: lines, rings, frames, arcs and points, each in a colour and
/// weight of its own. Most share one group, the others have one each.
class NeonBenchScenario({super.flut5}) extends BenchScenario {
  static const int _shared = 600;
  static const int _own = 40;

  late List<Offset> _spots;
  late List<Color> _colors;

  @override
  String get id => 'neon_tubes_640';

  @override
  int get seed => 30;

  @override
  int get elementCount => _shared + _own;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    _spots = List.generate(
      elementCount,
      (_) => Offset(rng.nextDouble(), rng.nextDouble()),
    );
    _colors = List.generate(
      24,
      (i) => HSVColor.fromAHSV(1, i * 15, .85, 1).toColor(),
    );
  }

  void _drawTube(int i, int step) {
    final x = _spots[i].dx * width + math.sin(step * 0.05 + i) * 6;
    final y = _spots[i].dy * height;
    stroke(_colors[i % _colors.length]);
    strokeWeight(2 + i % 4);
    switch (i % 5) {
      case 0:
        line(x, y, x + 40, y + 16);
      case 1:
        circle(x, y, 24 + i % 3 * 8);
      case 2:
        rect(x, y, 36, 24, 6);
      case 3:
        arc(x, y, 30, 30, 0, 4);
      default:
        point(x, y);
    }
  }

  @override
  void drawScenario(int step) {
    background(const Color(0xFF0A0A12));
    noFill();
    beginNeon();
    for (var i = 0; i < _shared; i++) {
      _drawTube(i, step);
    }
    endNeon();
    for (var i = _shared; i < elementCount; i++) {
      beginNeon(blur: 6);
      _drawTube(i, step);
      endNeon();
    }
  }
}

/// Signs and see-through tubes in one `beginNeon()` group: letters are kept as
/// images, and what is see-through can't be covered but only lit up.
class NeonSignsBenchScenario({super.flut5}) extends BenchScenario {
  static const int _signs = 24;
  static const int _tubes = 216;
  static const double _signSize = 56;

  late List<Offset> _spots;

  @override
  String get id => 'neon_signs_240';

  @override
  int get seed => 31;

  @override
  int get elementCount => _signs + _tubes;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    _spots = List.generate(
      elementCount,
      (_) => Offset(rng.nextDouble(), rng.nextDouble()),
    );
  }

  Color _colorOf(int i, double alpha) =>
      HSVColor.fromAHSV(alpha, i * 15 % 360, .85, 1).toColor();

  @override
  void drawScenario(int step) {
    background(const Color(0xFF0A0A12));
    noFill();
    textSize(_signSize);
    beginNeon();
    for (var i = 0; i < _tubes; i++) {
      final x = _spots[i].dx * width + math.sin(step * 0.05 + i) * 6;
      final y = _spots[i].dy * height;
      stroke(_colorOf(i, .5));
      strokeWeight(5 + i % 4);
      i.isEven ? circle(x, y, 40) : line(x, y, x + 50, y + 20);
    }
    for (var i = _tubes; i < elementCount; i++) {
      final x = _spots[i].dx * (width - 200);
      final y = _spots[i].dy * (height - _signSize);
      stroke(_colorOf(i, 1));
      strokeWeight(6);
      text('Open ${i % 10}', x + math.sin(step * 0.05 + i) * 6, y);
    }
    endNeon();
  }
}

/// Shapes in one group that each turn and have a size of their own: larger,
/// smaller, stretched, mirrored or slanted.
class NeonTurnedBenchScenario({super.flut5}) extends BenchScenario {
  static const int _columns = 25;
  static const int _rows = 12;

  @override
  String get id => 'neon_turned_300';

  @override
  int get seed => 32;

  @override
  int get elementCount => _columns * _rows;

  @override
  Future<void> setupScenario() async {}

  @override
  void drawScenario(int step) {
    background(const Color(0xFF0A0A12));
    noFill();
    textSize(24);
    final columnWidth = width / _columns, rowHeight = height / _rows;
    beginNeon(blur: 5, spread: 1);
    for (var i = 0; i < elementCount; i++) {
      push();
      translate(
        (i % _columns + .5) * columnWidth,
        (i ~/ _columns + .5) * rowHeight,
      );
      rotate(step * .03 + i * .37);
      switch (i % 5) {
        case 0:
          scale(1.3);
        case 1:
          scale(.6);
        case 2:
          scale(1.4, .6);
        case 3:
          scale(-1, 1);
        case 4:
          shearX(.4);
      }
      stroke(HSVColor.fromAHSV(1, i * 15 % 360, .85, 1).toColor());
      strokeWeight(2 + i % 3);
      switch (i % 6) {
        case 0:
          rect(-12, -8, 24, 16);
        case 1:
          triangle(-12, 9, 12, 9, 0, -11);
        case 2:
          ellipse(0, 0, 28, 16);
        case 3:
          line(-13, 0, 13, 0);
        case 4:
          circle(0, 0, 20);
        case 5:
          text('R', -8, -14);
      }
      pop();
    }
    endNeon();
  }
}
