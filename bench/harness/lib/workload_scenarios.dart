import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flut5/flut5.dart';
import 'package:material_ui/material_ui.dart';

import 'procedural_assets.dart';
import 'scenarios.dart';

/// Frames kept from the scenes whose picture changes over time.
const List<int> _movingCaptureSteps = [0, 12, 30];

/// Sketches as they are commonly written, which the other scenes don't cover:
/// a flow field of lines, a cloud of points, a tree drawn by recursion, long
/// polylines, gradients, numbers that change every frame, a grid coloured by
/// noise, tinted images and images from many files.
final List<BenchScenarioSpec> workloadScenarioCatalog = [
  BenchScenarioSpec(
    id: 'flow_lines_6000',
    title: 'Flow field: 6,000 lines steered by noise, each in its own colour',
    category: 'workload',
    seed: 31,
    elementCount: 6000,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => FlowLinesBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'point_cloud_20000',
    title: 'Point cloud: 20,000 points in 32 colours and 3 weights',
    category: 'workload',
    seed: 32,
    elementCount: 20000,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => PointCloudBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'hue_wheel_12000',
    title: 'Hue wheel: 12,000 points, each the next of 360 hues',
    category: 'workload',
    seed: 39,
    elementCount: 12000,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => HueWheelBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'tree_branches_4000',
    title: 'Recursive tree: 4,095 branches by push, rotate, line and pop',
    category: 'workload',
    seed: 33,
    elementCount: 4095,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => TreeBranchesBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'polylines_8000',
    title: 'Polylines: 24 waves of 300 vertices and 12 curved ribbons',
    category: 'workload',
    seed: 34,
    elementCount: 8000,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => PolylinesBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'gradient_shapes_600',
    title: 'Gradients: 500 moving shapes with a gradient fill, 100 outlines',
    category: 'workload',
    seed: 35,
    elementCount: 600,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => GradientShapesBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'trail_texts_400',
    title: 'Trail of 400 texts whose words and sizes change every frame',
    category: 'workload',
    seed: 37,
    elementCount: 400,
    isTrail: true,
    captureSteps: _movingCaptureSteps,
    create: () => TrailTextsBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'counter_texts_500',
    title: 'Counters: 500 numbers that change every frame, in 3 sizes',
    category: 'workload',
    seed: 36,
    elementCount: 500,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => CounterTextsBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'noise_grid_9000',
    title: 'Noise grid: 9,000 cells, each filled with a grey from noise()',
    category: 'workload',
    seed: 37,
    elementCount: 9000,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => NoiseGridBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'tinted_sprites_1500',
    title: 'Tinted images: 1,500 turned sprites, each with its own tint',
    category: 'workload',
    seed: 38,
    elementCount: 1500,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => TintedSpritesBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'tile_map_2560',
    title: 'Tile map: 2,560 touching tiles from 80 different images',
    category: 'workload',
    seed: 40,
    elementCount: 2560,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => TileMapBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'many_images_2000',
    title: 'Many images: 2,000 moving sprites from 100 different images',
    category: 'workload',
    seed: 41,
    elementCount: 2000,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => ManyImagesBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'photo_wall_120',
    title:
        'Photo wall: 120 different pictures of 640 pixels, half of them turned',
    category: 'workload',
    seed: 42,
    elementCount: 120,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => PhotoWallBenchScenario(),
  ),
];

/// Particles that follow a field of noise and leave a short line each, the
/// way flow fields are usually drawn: one `stroke()` and one `line()` per
/// particle.
class FlowLinesBenchScenario({super.flut5}) extends BenchScenario {
  static const int _lineCount = 6000;
  static const double _fieldScale = 0.004;
  static const double _lineLength = 14;

  late Float64List _xs;
  late Float64List _ys;

  @override
  String get id => 'flow_lines_6000';

  @override
  int get seed => 31;

  @override
  int get elementCount => _lineCount;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    noiseSeed(seed);
    _xs = Float64List(_lineCount);
    _ys = Float64List(_lineCount);
    for (var i = 0; i < _lineCount; i++) {
      _xs[i] = rng.nextDouble() * width;
      _ys[i] = rng.nextDouble() * height;
    }
  }

  @override
  void drawScenario(int step) {
    background(const Color(0xFF10131A));
    final time = step * 0.01;
    for (var i = 0; i < _lineCount; i++) {
      final x = _xs[i];
      final y = _ys[i];
      final angle =
          noise(x * _fieldScale, y * _fieldScale, time) * math.pi * 2;
      final endX = x + math.cos(angle) * _lineLength;
      final endY = y + math.sin(angle) * _lineLength;
      stroke(
        128 + 127 * math.cos(angle),
        128 + 127 * math.sin(angle),
        200,
        90 + (i % 5) * 30,
      );
      strokeWeight(i.isEven ? 1 : 2);
      line(x, y, endX, endY);
      _xs[i] = (endX + width) % width;
      _ys[i] = (endY + height) % height;
    }
  }
}

/// Points scattered on rings that turn, coloured from a palette in no order.
class PointCloudBenchScenario({super.flut5}) extends BenchScenario {
  static const int _pointCount = 20000;
  static const int _paletteSize = 32;

  late Float64List _radii;
  late Float64List _angles;
  late Float64List _speeds;
  late Uint8List _colourOf;
  late List<Color> _palette;

  @override
  String get id => 'point_cloud_20000';

  @override
  int get seed => 32;

  @override
  int get elementCount => _pointCount;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    _radii = Float64List(_pointCount);
    _angles = Float64List(_pointCount);
    _speeds = Float64List(_pointCount);
    _colourOf = Uint8List(_pointCount);
    for (var i = 0; i < _pointCount; i++) {
      _radii[i] = 20 + rng.nextDouble() * 330;
      _angles[i] = rng.nextDouble() * math.pi * 2;
      _speeds[i] = 0.002 + rng.nextDouble() * 0.01;
      _colourOf[i] = rng.nextInt(_paletteSize);
    }
    _palette = [
      for (var i = 0; i < _paletteSize; i++)
        HSVColor.fromAHSV(1, i * 360 / _paletteSize, 0.7, 1).toColor(),
    ];
  }

  @override
  void drawScenario(int step) {
    background(const Color(0xFF0B0B12));
    final centreX = width / 2;
    final centreY = height / 2;
    for (var i = 0; i < _pointCount; i++) {
      final angle = _angles[i] + step * _speeds[i];
      stroke(_palette[_colourOf[i]]);
      strokeWeight(1 + i % 3);
      point(
        centreX + math.cos(angle) * _radii[i] * 1.6,
        centreY + math.sin(angle) * _radii[i],
      );
    }
  }
}

/// Points drifting on waves, coloured by their index: one hue of the wheel
/// after the other, so a colour comes back only every 360 points.
class HueWheelBenchScenario({super.flut5}) extends BenchScenario {
  static const int _pointCount = 12000;
  static const int _hueCount = 360;

  late Float64List _startXs;
  late Float64List _startYs;
  late Float64List _phases;
  late List<Color> _wheel;

  @override
  String get id => 'hue_wheel_12000';

  @override
  int get seed => 39;

  @override
  int get elementCount => _pointCount;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    _startXs = Float64List(_pointCount);
    _startYs = Float64List(_pointCount);
    _phases = Float64List(_pointCount);
    for (var i = 0; i < _pointCount; i++) {
      _startXs[i] = rng.nextDouble();
      _startYs[i] = rng.nextDouble();
      _phases[i] = rng.nextDouble() * math.pi * 2;
    }
    _wheel = [
      for (var hue = 0; hue < _hueCount; hue++)
        HSVColor.fromAHSV(1, hue.toDouble(), 0.75, 1).toColor(),
    ];
  }

  @override
  void drawScenario(int step) {
    background(const Color(0xFF101014));
    strokeWeight(3);
    final time = step * 0.02;
    for (var i = 0; i < _pointCount; i++) {
      stroke(_wheel[i % _hueCount]);
      point(
        _startXs[i] * width + math.sin(time + _phases[i]) * 14,
        _startYs[i] * height + math.cos(time * 0.8 + _phases[i]) * 14,
      );
    }
  }
}

/// A tree whose every branch is a `push()`, a `rotate()`, a `line()` and a
/// `pop()`, swaying a little from frame to frame.
class TreeBranchesBenchScenario({super.flut5}) extends BenchScenario {
  static const int _depth = 12;
  static const List<Color> _colourOfDepth = [
    Color(0xFF3B2F2F),
    Color(0xFF4A3728),
    Color(0xFF5C4033),
    Color(0xFF6B4F3A),
    Color(0xFF6E6B3A),
    Color(0xFF6F7F3A),
    Color(0xFF6B8E3A),
    Color(0xFF5FA03A),
    Color(0xFF4FB03F),
    Color(0xFF46C04A),
    Color(0xFF58D060),
    Color(0xFF8AE08A),
  ];

  double _sway = 0;

  @override
  String get id => 'tree_branches_4000';

  @override
  int get seed => 33;

  @override
  int get elementCount => (1 << _depth) - 1;

  @override
  void drawScenario(int step) {
    background(const Color(0xFFF4F1E8));
    _sway = math.sin(step * 0.04) * 0.08;
    push();
    translate(width / 2, height);
    _branch(height * 0.26, 0);
    pop();
  }

  void _branch(double length, int depth) {
    stroke(_colourOfDepth[depth]);
    strokeWeight(math.max(1, 9 - depth * 0.8));
    line(0, 0, 0, -length);
    if (depth == _depth - 1) return;
    translate(0, -length);
    push();
    rotate(0.42 + _sway);
    _branch(length * 0.72, depth + 1);
    pop();
    push();
    rotate(-0.38 + _sway);
    _branch(length * 0.72, depth + 1);
    pop();
  }
}

/// Long outlines made of many vertices: waves as open polylines and ribbons
/// with curved sides.
class PolylinesBenchScenario({super.flut5}) extends BenchScenario {
  static const int _waveCount = 24;
  static const int _waveVertices = 300;
  static const int _ribbonCount = 12;
  static const int _ribbonPoints = 30;

  @override
  String get id => 'polylines_8000';

  @override
  int get seed => 34;

  @override
  int get elementCount =>
      _waveCount * _waveVertices + _ribbonCount * _ribbonPoints * 2;

  @override
  void drawScenario(int step) {
    background(const Color(0xFF0E1420));
    final time = step * 0.03;

    noFill();
    for (var wave = 0; wave < _waveCount; wave++) {
      stroke(60 + wave * 8, 180 - wave * 4, 255 - wave * 6, 220);
      strokeWeight(1 + wave % 3);
      final baseline = height * 0.08 + wave * height * 0.022;
      beginShape();
      for (var i = 0; i < _waveVertices; i++) {
        final x = i * width / (_waveVertices - 1);
        vertex(
          x,
          baseline + math.sin(x * 0.02 + time + wave * 0.4) * 14,
        );
      }
      endShape();
    }

    noStroke();
    for (var ribbon = 0; ribbon < _ribbonCount; ribbon++) {
      fill(255 - ribbon * 12, 120 + ribbon * 9, 90 + ribbon * 6, 150);
      final middle = height * 0.66 + ribbon * height * 0.024;
      beginShape();
      for (var i = 0; i < _ribbonPoints; i++) {
        final x = i * width / (_ribbonPoints - 1);
        curveVertex(
          x,
          middle + math.sin(x * 0.012 + time * 1.3 + ribbon) * 26 - 9,
        );
      }
      for (var i = _ribbonPoints - 1; i >= 0; i--) {
        final x = i * width / (_ribbonPoints - 1);
        curveVertex(
          x,
          middle + math.sin(x * 0.012 + time * 1.3 + ribbon) * 26 + 9,
        );
      }
      endShape(close: true);
    }
  }
}

/// Shapes filled or outlined with a gradient that is fitted to each of them,
/// all moving, so no shape has the same place twice.
class GradientShapesBenchScenario({super.flut5}) extends BenchScenario {
  static const int _filledShapes = 500;
  static const int _outlinedShapes = 100;

  static const List<Gradient> _gradients = [
    LinearGradient(colors: [Color(0xFFFF6B6B), Color(0xFFFFD93D)]),
    LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0xFF4D96FF), Color(0xFF6BCB77)],
    ),
    RadialGradient(colors: [Color(0xFFFFFFFF), Color(0xFF9B5DE5)]),
    LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF00BBF9), Color(0xFFF15BB5), Color(0xFFFEE440)],
    ),
    SweepGradient(colors: [Color(0xFF00F5D4), Color(0xFF9B5DE5), Color(0xFF00F5D4)]),
    RadialGradient(colors: [Color(0xFFFFD166), Color(0xFFEF476F)]),
  ];

  late Float64List _xs;
  late Float64List _ys;
  late Float64List _sizes;

  @override
  String get id => 'gradient_shapes_600';

  @override
  int get seed => 35;

  @override
  int get elementCount => _filledShapes + _outlinedShapes;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    final count = elementCount;
    _xs = Float64List(count);
    _ys = Float64List(count);
    _sizes = Float64List(count);
    for (var i = 0; i < count; i++) {
      _xs[i] = rng.nextDouble() * width;
      _ys[i] = rng.nextDouble() * height;
      _sizes[i] = 18 + rng.nextDouble() * 46;
    }
  }

  @override
  void drawScenario(int step) {
    background(const Color(0xFF1B1B2F));
    noStroke();
    for (var i = 0; i < _filledShapes; i++) {
      final x = _xs[i] + math.sin(step * 0.03 + i) * 12;
      final y = _ys[i] + math.cos(step * 0.02 + i * 0.7) * 12;
      final size = _sizes[i];
      fill(_gradients[i % _gradients.length]);
      switch (i % 3) {
        case 0:
          rect(x, y, size, size * 0.7);
        case 1:
          circle(x, y, size);
        default:
          rect(x, y, size, size * 0.8, 8);
      }
    }
    noFill();
    strokeWeight(4);
    for (var i = _filledShapes; i < elementCount; i++) {
      final x = _xs[i] + math.sin(step * 0.03 + i) * 12;
      final y = _ys[i];
      stroke(_gradients[i % _gradients.length]);
      ellipse(x, y, _sizes[i] * 1.4, _sizes[i]);
    }
  }
}

/// Numbers that are different in every frame, as scores, timers and labels of
/// values are.
class CounterTextsBenchScenario({super.flut5}) extends BenchScenario {
  static const int _textCount = 500;
  static const List<double> _sizes = [12, 16, 22];
  static const List<Color> _colours = [
    Color(0xFF1D3557),
    Color(0xFFE63946),
    Color(0xFF2A9D8F),
    Color(0xFF6A4C93),
  ];

  @override
  String get id => 'counter_texts_500';

  @override
  int get seed => 36;

  @override
  int get elementCount => _textCount;

  @override
  void drawScenario(int step) {
    background(const Color(0xFFF7F7F2));
    noStroke();
    textAlign(TextAlign.left);
    const columns = 20;
    final columnWidth = width / columns;
    for (var i = 0; i < _textCount; i++) {
      fill(_colours[i % _colours.length]);
      textSize(_sizes[i % _sizes.length]);
      text(
        '${(step * 7 + i * 131) % 100000}',
        (i % columns) * columnWidth + 4,
        24 + (i ~/ columns) * 26.0,
      );
    }
  }
}

/// Text that never comes back: new words in new sizes and colours each frame,
/// over a background that leaves a trail. Whatever is kept for a text is of no
/// use a frame later, so this scene shows whether caches let go of it.
class TrailTextsBenchScenario({super.flut5}) extends BenchScenario {
  static const int _textCount = 400;

  @override
  String get id => 'trail_texts_400';

  @override
  int get seed => 37;

  @override
  int get elementCount => _textCount;

  @override
  void drawScenario(int step) {
    background(const Color(0x30101820));
    noStroke();
    textAlign(TextAlign.left);
    const columns = 16;
    final columnWidth = width / columns;
    for (var i = 0; i < _textCount; i++) {
      final turn = step * 0.61 + i * 2.7;
      fill(
        Color.fromARGB(
          120 + (turn * 5).toInt() % 136,
          90 + (turn * 3).toInt() % 166,
          90 + (turn * 11).toInt() % 166,
          90 + (turn * 7).toInt() % 166,
        ),
      );
      textSize(10 + turn % 14);
      text(
        '${(step * 7919 + i * 131) % 1000000}',
        (i % columns) * columnWidth + 4,
        24 + (i ~/ columns) * 26.0,
      );
    }
  }
}

/// A grid of cells, each in a grey read from `noise()`: 256 colours that come
/// back all over the grid, in no order.
class NoiseGridBenchScenario({super.flut5}) extends BenchScenario {
  static const int _columns = 120;
  static const int _rows = 75;

  @override
  String get id => 'noise_grid_9000';

  @override
  int get seed => 37;

  @override
  int get elementCount => _columns * _rows;

  @override
  Future<void> setupScenario() async {
    noiseSeed(seed);
  }

  @override
  void drawScenario(int step) {
    background(0);
    noStroke();
    final cellWidth = width / _columns;
    final cellHeight = height / _rows;
    final time = step * 0.02;
    for (var row = 0; row < _rows; row++) {
      for (var column = 0; column < _columns; column++) {
        final value = noise(column * 0.06, row * 0.06, time);
        fill(((value + 1) * 127.5).floorToDouble());
        rect(
          column * cellWidth,
          row * cellHeight,
          cellWidth - 1,
          cellHeight - 1,
        );
      }
    }
  }
}

/// Sprites that turn, each drawn with `tint()` in a colour of its own.
class TintedSpritesBenchScenario({super.flut5}) extends BenchScenario {
  static const int _spriteCount = 1500;

  late BenchSprites _sprites;
  late Float64List _xs;
  late Float64List _ys;
  late Float64List _sizes;
  late List<Color> _tints;

  @override
  String get id => 'tinted_sprites_1500';

  @override
  int get seed => 38;

  @override
  int get elementCount => _spriteCount;

  @override
  Future<void> setupScenario() async {
    _sprites = await BenchSprites.create();
    final rng = math.Random(seed);
    _xs = Float64List(_spriteCount);
    _ys = Float64List(_spriteCount);
    _sizes = Float64List(_spriteCount);
    for (var i = 0; i < _spriteCount; i++) {
      _xs[i] = rng.nextDouble() * width;
      _ys[i] = rng.nextDouble() * height;
      _sizes[i] = 16 + rng.nextDouble() * 40;
    }
    _tints = List<Color>.generate(
      _spriteCount,
      (_) => Color.fromARGB(
        140 + rng.nextInt(116),
        rng.nextInt(256),
        rng.nextInt(256),
        rng.nextInt(256),
      ),
      growable: false,
    );
  }

  @override
  void disposeScenario() => _sprites.dispose();

  @override
  void drawScenario(int step) {
    background(const Color(0xFF202028));
    final images = _sprites.all;
    for (var i = 0; i < _spriteCount; i++) {
      final size = _sizes[i];
      tint(_tints[i]);
      push();
      translate(_xs[i], _ys[i]);
      rotate(step * 0.02 + i);
      image(images[i % images.length], -size / 2, -size / 2, size, size);
      pop();
    }
    noTint();
  }
}

/// A map of touching square tiles, each kind of tile an image of its own, the
/// way a map is drawn when its tiles come as separate files.
class TileMapBenchScenario({super.flut5}) extends BenchScenario {
  static const int _columns = 64;
  static const int _rows = 40;
  static const int _imageCount = 80;

  late List<Flut5Image> _tiles;

  @override
  String get id => 'tile_map_2560';

  @override
  int get seed => 40;

  @override
  int get elementCount => _columns * _rows;

  @override
  Future<void> setupScenario() async {
    noiseSeed(seed);
    _tiles = BenchSprites.createSet(
      _imageCount,
      size: 32,
      transparentBorder: false,
    );
  }

  @override
  void disposeScenario() {
    for (final tile in _tiles) {
      tile.dispose();
    }
  }

  @override
  void drawScenario(int step) {
    background(const Color(0xFF101418));
    final side = (width / _columns).floorToDouble();
    for (var row = 0; row < _rows; row++) {
      for (var column = 0; column < _columns; column++) {
        // The kind of land comes from noise, the variant of it from the place.
        final land = (noise(column * 0.05, row * 0.05, step * 0.01) + 1) / 2;
        final kind = (land * (_imageCount ~/ 8)).floor() * 8;
        final variant = (column * 7 + row * 13) % 8;
        image(
          _tiles[(kind + variant) % _imageCount],
          column * side,
          row * side,
          side,
          side,
        );
      }
    }
  }
}

/// Sprites that drift about, each the next of 100 different images.
class ManyImagesBenchScenario({super.flut5}) extends BenchScenario {
  static const int _spriteCount = 2000;
  static const int _imageCount = 100;

  late List<Flut5Image> _images;
  late Float64List _xs;
  late Float64List _ys;
  late Float64List _sizes;

  @override
  String get id => 'many_images_2000';

  @override
  int get seed => 41;

  @override
  int get elementCount => _spriteCount;

  @override
  Future<void> setupScenario() async {
    _images = BenchSprites.createSet(
      _imageCount,
      size: 64,
      transparentBorder: true,
    );
    final rng = math.Random(seed);
    _xs = Float64List(_spriteCount);
    _ys = Float64List(_spriteCount);
    _sizes = Float64List(_spriteCount);
    for (var i = 0; i < _spriteCount; i++) {
      _xs[i] = rng.nextDouble() * width;
      _ys[i] = rng.nextDouble() * height;
      _sizes[i] = 12 + rng.nextDouble() * 20;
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
    background(const Color(0xFF181C26));
    for (var i = 0; i < _spriteCount; i++) {
      final size = _sizes[i];
      image(
        _images[i % _imageCount],
        (_xs[i] + step * (0.4 + i % 7 * 0.1)) % width,
        _ys[i] + math.sin(step * 0.05 + i) * 4,
        size,
        size,
      );
    }
  }
}

/// Large pictures, each a file of its own and drawn once, much smaller than
/// they are: a gallery or a collage. No two of them can share a call.
class PhotoWallBenchScenario({super.flut5}) extends BenchScenario {
  static const int _columns = 15;
  static const int _rows = 8;

  late List<Flut5Image> _photos;

  @override
  String get id => 'photo_wall_120';

  @override
  int get seed => 42;

  @override
  int get elementCount => _columns * _rows;

  @override
  Future<void> setupScenario() async {
    _photos = BenchSprites.createSet(
      _columns * _rows,
      size: 640,
      transparentBorder: false,
    );
  }

  @override
  void disposeScenario() {
    for (final photo in _photos) {
      photo.dispose();
    }
  }

  @override
  void drawScenario(int step) {
    background(const Color(0xFF202020));
    final cellWidth = width / _columns;
    final cellHeight = height / _rows;
    final side = math.min(cellWidth, cellHeight) * 0.9;
    for (var i = 0; i < _photos.length; i++) {
      push();
      translate(
        (i % _columns + 0.5) * cellWidth,
        (i ~/ _columns + 0.5) * cellHeight,
      );
      if (i.isOdd) rotate(math.sin(step * 0.03 + i) * 0.3);
      image(_photos[i], -side / 2, -side / 2, side, side);
      pop();
    }
  }
}
