import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flut5/flut5.dart';
import 'package:material_ui/material_ui.dart';

import 'procedural_assets.dart';
import 'scenarios.dart';

const List<int> _movingCaptureSteps = [0, 12, 30];

BenchScenarioSpec _spec(
  String id,
  String title,
  int seed,
  int count,
  BenchScenario Function() create, {
  bool isTrail = false,
}) => BenchScenarioSpec(
  id: id,
  title: title,
  category: 'surface',
  seed: seed,
  elementCount: count,
  isTrail: isTrail,
  captureSteps: _movingCaptureSteps,
  create: create,
);

/// Sprite sheets, flipped and turned frames, round portraits, long lists and
/// gradients that change: what sketches do with images, clips and containers.
final List<BenchScenarioSpec> surfaceScenarioCatalog = [
  _spec(
    'sheet_heroes_800',
    'Game: 800 figures from a sprite sheet, half of them flipped',
    61,
    800,
    () => SheetHeroesBenchScenario(id: 'sheet_heroes_800'),
  ),
  _spec(
    'sheet_heroes_trail',
    'The same with a trail behind them',
    61,
    800,
    () => SheetHeroesBenchScenario(id: 'sheet_heroes_trail', hasTrail: true),
    isTrail: true,
  ),
  _spec(
    'slow_sprites_180',
    'Sprites of a sheet that move, turn and grow by a fraction of a pixel',
    66,
    180,
    () => SlowSpritesBenchScenario(),
  ),
  _spec(
    'sheet_heroes_unflipped',
    'The same without flipping any',
    61,
    800,
    () => SheetHeroesBenchScenario(id: 'sheet_heroes_unflipped', flips: false),
  ),
  _spec(
    'file_heroes_unflipped',
    'The same with each frame an image of its own, none flipped',
    61,
    800,
    () => SheetHeroesBenchScenario(
      id: 'file_heroes_unflipped',
      flips: false,
      isSheet: false,
    ),
  ),
  _spec(
    'sheet_spins_1500',
    'Particles: 1,500 turned frames of a sprite sheet that fade',
    62,
    1500,
    () => SheetSpinsBenchScenario(id: 'sheet_spins_1500'),
  ),
  _spec(
    'file_spins_1500',
    'The same with one image that has an opaque edge',
    62,
    1500,
    () => SheetSpinsBenchScenario(id: 'file_spins_1500', isSheet: false),
  ),
  _spec(
    'round_portraits_240',
    'People: 240 pictures cut round by a clip, each with a ring and a name',
    63,
    240,
    () => RoundPortraitsBenchScenario(),
  ),
  _spec(
    'long_list_800',
    'A scroll container with 800 rows, of which some 20 show',
    64,
    4000,
    () => LongListBenchScenario(),
  ),
  _spec(
    'fresh_gradients_400',
    '400 shapes with a gradient that is a new object in every frame',
    65,
    400,
    () => FreshGradientsBenchScenario(),
  ),
];

/// Figures as a game has them: a shadow, the frame of an animation cut from a
/// sheet, facing the way they walk, and a bar above.
class SheetHeroesBenchScenario({
  @override required final String id,
  final bool flips = true,
  final bool isSheet = true,
  final bool hasTrail = false,
  super.flut5,
}) extends BenchScenario {
  static const double _size = 28;

  @override
  bool get isTrail => hasTrail;

  late BenchSprites _sprites;
  late List<Flut5Image> _files;
  late Float64List _xs;
  late Float64List _ys;

  @override
  int get seed => 61;

  @override
  int get elementCount => 800;

  @override
  Future<void> setupScenario() async {
    _sprites = await BenchSprites.create();
    _files = BenchSprites.createSet(8, size: 32, transparentBorder: false);
    final rng = math.Random(seed);
    _xs = Float64List(elementCount);
    _ys = Float64List(elementCount);
    for (var i = 0; i < elementCount; i++) {
      _xs[i] = rng.nextDouble() * width;
      _ys[i] = 20 + rng.nextDouble() * (height - 40);
    }
  }

  @override
  void disposeScenario() {
    _sprites.dispose();
    for (final file in _files) {
      file.dispose();
    }
  }

  @override
  void drawScenario(int step) {
    background(Color(hasTrail ? 0x302B3A2A : 0xFF2B3A2A));
    noStroke();
    for (var i = 0; i < elementCount; i++) {
      final isLeft = i.isOdd;
      final walked = step * (0.3 + i % 5 * 0.15);
      final x = (_xs[i] + (isLeft ? -walked : walked)) % width, y = _ys[i];
      final frame = (step ~/ 6 + i) % 8;
      fill(const Color(0x60000000));
      ellipse(x, y + _size / 2, _size * 0.8, 6);
      push();
      translate(x, y);
      if (flips && isLeft) scale(-1, 1);
      if (isSheet) {
        image(
          _sprites.sheet128,
          -_size / 2,
          -_size / 2,
          _size,
          _size,
          frame % 4 * 32,
          frame ~/ 4 * 32,
          32,
          32,
        );
      } else {
        image(_files[frame], -_size / 2, -_size / 2, _size, _size);
      }
      pop();
      fill(const Color(0xFF50D060));
      rect(x - 12, y - _size / 2 - 5, 4.0 + i % 20, 3);
    }
  }
}

/// Particles with a picture: they turn, drift and fade.
class SheetSpinsBenchScenario({
  @override required final String id,
  final bool isSheet = true,
  super.flut5,
}) extends BenchScenario {
  late BenchSprites _sprites;
  late Float64List _xs;
  late Float64List _ys;

  @override
  int get seed => 62;

  @override
  int get elementCount => 1500;

  @override
  Future<void> setupScenario() async {
    _sprites = await BenchSprites.create();
    final rng = math.Random(seed);
    _xs = Float64List(elementCount);
    _ys = Float64List(elementCount);
    for (var i = 0; i < elementCount; i++) {
      _xs[i] = rng.nextDouble() * width;
      _ys[i] = rng.nextDouble() * height;
    }
  }

  @override
  void disposeScenario() => _sprites.dispose();

  @override
  void drawScenario(int step) {
    background(const Color(0xFF15151F));
    for (var i = 0; i < elementCount; i++) {
      final age = (step + i * 7) % 200 / 200;
      final size = 14.0 + i % 24;
      final frame = i % 16;
      tint(Color.fromARGB((255 * (1 - age)).round(), 255, 255, 255));
      push();
      translate(_xs[i], (_ys[i] + age * 120) % height);
      rotate(step * 0.03 + i);
      if (isSheet) {
        image(
          _sprites.sheet128,
          -size / 2,
          -size / 2,
          size,
          size,
          frame % 4 * 32,
          frame ~/ 4 * 32,
          32,
          32,
        );
      } else {
        image(_sprites.opaque64, -size / 2, -size / 2, size, size);
      }
      pop();
    }
    noTint();
  }
}

/// Pictures of people, cut round.
class RoundPortraitsBenchScenario({super.flut5}) extends BenchScenario {
  late List<Flut5Image> _photos;

  @override
  String get id => 'round_portraits_240';

  @override
  int get seed => 63;

  @override
  int get elementCount => 240;

  @override
  Future<void> setupScenario() async {
    _photos = BenchSprites.createSet(24, size: 96, transparentBorder: false);
  }

  @override
  void disposeScenario() {
    for (final photo in _photos) {
      photo.dispose();
    }
  }

  @override
  void drawScenario(int step) {
    background(const Color(0xFFF4F4F5));
    textSize(9);
    textAlign(TextAlign.center);
    const columns = 20;
    final cellWidth = width / columns;
    final cellHeight = height / (elementCount / columns);
    for (var i = 0; i < elementCount; i++) {
      final x = (i % columns + 0.5) * cellWidth;
      final y = (i ~/ columns + 0.4) * cellHeight;
      final size = 34 + 2 * math.sin(step * 0.05 + i);
      push();
      clip(() => circle(x, y, size));
      image(_photos[i % 24], x - size / 2, y - size / 2, size, size);
      pop();
      noFill();
      stroke(i % 3 == 0 ? const Color(0xFF22C55E) : const Color(0xFFA1A1AA));
      strokeWeight(2);
      circle(x, y, size);
      noStroke();
      fill(const Color(0xFF27272A));
      text('P$i', x, y + 20);
    }
  }
}

/// A list much longer than the box it scrolls in.
class LongListBenchScenario({super.flut5}) extends BenchScenario {
  static const int _rows = 800;
  static const double _rowHeight = 32;

  late List<Flut5Image> _icons;

  @override
  String get id => 'long_list_800';

  @override
  int get seed => 64;

  @override
  int get elementCount => _rows * 5;

  @override
  Future<void> setupScenario() async {
    _icons = BenchSprites.createSet(12, size: 64, transparentBorder: true);
  }

  @override
  void disposeScenario() {
    for (final icon in _icons) {
      icon.dispose();
    }
  }

  @override
  void drawScenario(int step) {
    background(const Color(0xFFE4E4E7));
    containerOverflow(Flut5ContainerOverflow.scroll);
    fill(const Color(0xFFFFFFFF));
    noStroke();
    beginContainer(
      20,
      20,
      width - 40,
      height - 40,
      id: 'list',
      borderRadius: 8,
    );
    textSize(12);
    textAlign(TextAlign.left);
    for (var row = 0; row < _rows; row++) {
      final y = row * _rowHeight;
      noStroke();
      fill(row.isEven ? const Color(0xFFF4F4F5) : const Color(0xFFFAFAFA));
      rect(0, y, width - 40, _rowHeight);
      image(_icons[row % 12], 8, y + 4, 24, 24);
      fill(const Color(0xFF18181B));
      text('Entry number $row', 44, y + 8);
      fill(HSVColor.fromAHSV(1, row * 7 % 360, 0.6, 0.9).toColor());
      circle(width - 70, y + _rowHeight / 2, 10);
      stroke(const Color(0xFFD4D4D8));
      strokeWeight(1);
      line(0, y + _rowHeight, width - 40, y + _rowHeight);
    }
    endContainer();
    containerOverflow(Flut5ContainerOverflow.visible);
  }
}

/// Shapes whose gradient is written into `draw()`, some with colours that
/// change all the time.
class FreshGradientsBenchScenario({super.flut5}) extends BenchScenario {
  @override
  String get id => 'fresh_gradients_400';

  @override
  int get seed => 65;

  @override
  int get elementCount => 400;

  @override
  void drawScenario(int step) {
    background(const Color(0xFF101018));
    noStroke();
    const columns = 25;
    final cellWidth = width / columns;
    final cellHeight = height / (elementCount / columns);
    for (var i = 0; i < elementCount; i++) {
      final hue = i.isEven ? i * 3.0 % 360 : (i * 3.0 + step) % 360;
      fill(
        LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            HSVColor.fromAHSV(1, hue, 0.7, 1).toColor(),
            HSVColor.fromAHSV(1, (hue + 60) % 360, 0.8, 0.5).toColor(),
          ],
        ),
      );
      final x = i % columns * cellWidth + 2, y = i ~/ columns * cellHeight + 2;
      final wave = 2 * math.sin(step * 0.05 + i);
      if (i % 3 == 0) {
        circle(x + cellWidth / 2, y + cellHeight / 2 + wave, cellHeight * 0.8);
      } else {
        rect(x, y + wave, cellWidth - 4, cellHeight - 4, i % 3 == 1 ? 0 : 6);
      }
    }
  }
}

/// Sprites that hardly move, so that any that jumps from pixel to pixel stands
/// out. The shapes between them keep them apart.
class SlowSpritesBenchScenario({super.flut5}) extends BenchScenario {
  late BenchSprites _sprites;

  @override
  String get id => 'slow_sprites_180';

  @override
  int get seed => 66;

  @override
  int get elementCount => 180;

  @override
  Future<void> setupScenario() async {
    _sprites = await BenchSprites.create();
  }

  @override
  void disposeScenario() => _sprites.dispose();

  @override
  void drawScenario(int step) {
    background(const Color(0xFFFFFFFF));
    noStroke();
    for (var i = 0; i < elementCount; i++) {
      final x = 20 + i % 18 * (width - 40) / 17 + step * .03;
      final y = 20 + i ~/ 18 * (height - 40) / 9 + step * .02;
      final size = 22 + (i % 3 == 2 ? step * .02 : 0.0);
      push();
      translate(x, y);
      if (i % 3 == 1) rotate(i + step * .002);
      image(
        _sprites.sheet128,
        -size / 2,
        -size / 2,
        size,
        size,
        i % 4 * 32,
        i ~/ 4 % 4 * 32,
        32,
        32,
      );
      pop();
      fill(const Color(0xFF406080));
      circle(x, y + 16, 5);
    }
  }
}
