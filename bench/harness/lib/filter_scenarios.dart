import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'scenarios.dart';

const List<int> _filterCaptureSteps = [0, 12, 30];

/// How sketches mostly use the filters: a scope around each thing, one over the
/// whole canvas, long lines, and glows that never look the same twice.
final List<BenchScenarioSpec> filterScenarioCatalog = [
  BenchScenarioSpec(
    id: 'dither_planets_24',
    title: 'Dithering: 24 shaded planets, each in a scope of its own colour',
    category: 'feature',
    seed: 41,
    elementCount: 24,
    isTrail: false,
    captureSteps: _filterCaptureSteps,
    create: () => DitherPlanetsBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'pixel_noodles_24',
    title: 'Pixelate on a palette in a blur: 24 long noodles over the canvas',
    category: 'feature',
    seed: 42,
    elementCount: 24,
    isTrail: false,
    captureSteps: _filterCaptureSteps,
    create: () => PixelNoodlesBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'neon_curves_30',
    title: 'Neon: 30 long waves, stars and curves in one group',
    category: 'feature',
    seed: 43,
    elementCount: 30,
    isTrail: false,
    captureSteps: _filterCaptureSteps,
    create: () => NeonCurvesBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'glow_pulse_400',
    title: 'Glows: 400 shapes whose shadow or blur grows and shrinks',
    category: 'feature',
    seed: 44,
    elementCount: 400,
    isTrail: false,
    captureSteps: _filterCaptureSteps,
    create: () => GlowPulseBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'glow_lines_48',
    title: 'Glows by shadow(): 8 long waves and 40 outlines, all moving',
    category: 'feature',
    seed: 45,
    elementCount: 48,
    isTrail: false,
    captureSteps: _filterCaptureSteps,
    create: () => GlowLinesBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'glow_outlines_60',
    title: 'Glows by shadow(): 60 large outlines, each of its own colour',
    category: 'feature',
    seed: 46,
    elementCount: 60,
    isTrail: false,
    captureSteps: _filterCaptureSteps,
    create: () => GlowOutlinesBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'slow_glows_12',
    title: 'Glows that grow so slowly that any step in it would show',
    category: 'feature',
    seed: 47,
    elementCount: 12,
    isTrail: false,
    captureSteps: _filterCaptureSteps,
    create: () => SlowGlowsBenchScenario(),
  ),
];

/// Balls with a shadow side. Shades go by the fill of a scope, so whoever wants
/// each in a colour of its own needs a scope for each.
class DitherPlanetsBenchScenario({super.flut5}) extends BenchScenario {
  static const int _planets = 24;

  late List<Offset> _spots;
  late List<Color> _colors;

  @override
  String get id => 'dither_planets_24';

  @override
  int get seed => 41;

  @override
  int get elementCount => _planets;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    _spots = List.generate(
      _planets,
      (_) => Offset(.05 + rng.nextDouble() * .9, .08 + rng.nextDouble() * .84),
    );
    _colors = List.generate(
      _planets,
      (i) => HSVColor.fromAHSV(1, i * 15, .7, .9).toColor(),
    );
  }

  @override
  void drawScenario(int step) {
    background(const Color(0xFF14101F));
    noStroke();
    for (var i = 0; i < _planets; i++) {
      final x = _spots[i].dx * width + math.sin(step * .04 + i) * 14;
      final y = _spots[i].dy * height + math.cos(step * .03 + i) * 8;
      final size = 60.0 + i % 4 * 14;
      beginDithering(resolution: 3);
      fill(_colors[i]);
      circle(x, y, size);
      for (var ring = 0; ring < 6; ring++) {
        fill(Colors.white.withAlpha(28));
        circle(x - size * .12, y - size * .12, size * (.7 - ring * .1));
      }
      endDithering();
    }
  }
}

/// Long thick lines with round joins, pixelated on a palette, then blurred.
class PixelNoodlesBenchScenario({super.flut5}) extends BenchScenario {
  static const int _noodles = 24;
  static const int _points = 60;
  static const List<Color> _noodleColors = [
    Color.fromARGB(255, 248, 96, 96),
    Color.fromARGB(255, 60, 195, 228),
    Color.fromARGB(255, 151, 217, 110),
    Color.fromARGB(255, 255, 203, 91),
  ];
  static const Color _paper = Color.fromARGB(255, 255, 239, 235);

  late List<Offset> _starts;
  late List<double> _turns;

  @override
  String get id => 'pixel_noodles_24';

  @override
  int get seed => 42;

  @override
  int get elementCount => _noodles;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    _starts = List.generate(
      _noodles,
      (_) => Offset(rng.nextDouble(), rng.nextDouble()),
    );
    _turns = List.generate(_noodles, (_) => rng.nextDouble() * math.pi * 2);
  }

  @override
  void drawScenario(int step) {
    background(_paper);
    noFill();
    strokeWeight(22);
    strokeCap(StrokeCap.round);
    strokeJoin(StrokeJoin.round);
    beginBlur(3);
    beginPixelate(5, const [..._noodleColors, _paper]);
    for (var i = 0; i < _noodles; i++) {
      stroke(_noodleColors[i % _noodleColors.length]);
      var x = _starts[i].dx * width, y = _starts[i].dy * height;
      beginShape();
      for (var at = 0; at < _points; at++) {
        vertex(x, y);
        final way = _turns[i] + math.sin(at * .17 + step * .03 + i) * 1.6;
        x += math.cos(way) * 9;
        y += math.sin(way) * 9;
      }
      endShape();
    }
    endPixelate();
    endBlur();
  }
}

/// A handful of long lines instead of many small shapes.
class NeonCurvesBenchScenario({super.flut5}) extends BenchScenario {
  static const int _waves = 10;
  static const int _stars = 10;
  static const int _curves = 10;
  static const int _wavePoints = 160;

  late List<Offset> _spots;

  @override
  String get id => 'neon_curves_30';

  @override
  int get seed => 43;

  @override
  int get elementCount => _waves + _stars + _curves;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    _spots = List.generate(
      elementCount,
      (_) => Offset(rng.nextDouble(), rng.nextDouble()),
    );
  }

  @override
  void drawScenario(int step) {
    background(const Color(0xFF0A0A12));
    noFill();
    strokeJoin(StrokeJoin.round);
    beginNeon();
    for (var i = 0; i < elementCount; i++) {
      stroke(HSVColor.fromAHSV(1, i * 12, .85, 1).toColor());
      strokeWeight(3 + i % 3 * 2);
      final x = _spots[i].dx * width, y = _spots[i].dy * height;
      if (i < _waves) {
        beginShape();
        for (var at = 0; at < _wavePoints; at++) {
          final along = at / (_wavePoints - 1);
          vertex(
            along * width,
            y + math.sin(along * 14 + step * .05 + i) * (20 + i * 4),
          );
        }
        endShape();
      } else if (i < _waves + _stars) {
        push();
        translate(x, y);
        rotate(step * .02 + i);
        star(0, 0, 40, 90, 5);
        pop();
      } else {
        final swing = math.sin(step * .04 + i) * 60;
        beginShape();
        vertex(x - 90, y);
        bezierVertex(x - 30, y - 80 - swing, x + 30, y + 80 + swing, x + 90, y);
        endShape();
      }
    }
    endNeon();
  }
}

/// Glows that breathe: no two frames have the same radius, so nothing that is
/// kept from one frame helps the next.
class GlowPulseBenchScenario({super.flut5}) extends BenchScenario {
  static const int _glowing = 200;
  static const int _blurred = 200;

  late List<Offset> _spots;
  late List<Color> _colors;

  @override
  String get id => 'glow_pulse_400';

  @override
  int get seed => 44;

  @override
  int get elementCount => _glowing + _blurred;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    _spots = List.generate(
      elementCount,
      (_) => Offset(rng.nextDouble(), rng.nextDouble()),
    );
    _colors = List.generate(
      24,
      (i) => HSVColor.fromAHSV(1, i * 15, .8, 1).toColor(),
    );
  }

  @override
  void drawScenario(int step) {
    background(const Color(0xFF0B0E1A));
    noStroke();
    for (var i = 0; i < elementCount; i++) {
      final x = _spots[i].dx * width + math.sin(step * .03 + i) * 10;
      final y = _spots[i].dy * height;
      final pulse = 10 + 6 * math.sin(step * .07 + i * .31);
      final color = _colors[i % _colors.length];
      fill(color);
      if (i < _glowing) {
        shadow(0, 0, pulse * 1.5, color);
      } else {
        if (i == _glowing) noShadow();
        blur(pulse * .5);
      }
      switch (i % 3) {
        case 0:
          circle(x, y, 26);
        case 1:
          rect(x, y, 30, 22, 6);
        default:
          triangle(x - 14, y + 12, x + 14, y + 12, x, y - 14);
      }
    }
    noBlur();
  }
}

/// Outlines that glow by their shadow, the way p5 sketches do it: long lines that
/// change in every frame, and many shapes of one colour.
class GlowLinesBenchScenario({super.flut5}) extends BenchScenario {
  static const int _waves = 8;
  static const int _outlines = 40;
  static const int _wavePoints = 120;

  late List<Offset> _spots;

  @override
  String get id => 'glow_lines_48';

  @override
  int get seed => 45;

  @override
  int get elementCount => _waves + _outlines;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    _spots = List.generate(
      elementCount,
      (_) => Offset(rng.nextDouble(), rng.nextDouble()),
    );
  }

  @override
  void drawScenario(int step) {
    background(const Color(0xFF0A0A12));
    noFill();
    strokeWeight(3);
    strokeJoin(StrokeJoin.round);
    for (var i = 0; i < _waves; i++) {
      final color = HSVColor.fromAHSV(1, i * 45, .8, 1).toColor();
      stroke(color);
      shadow(0, 0, 16, color);
      beginShape();
      for (var at = 0; at < _wavePoints; at++) {
        final along = at / (_wavePoints - 1);
        vertex(
          along * width,
          (i + .5) / _waves * height +
              math.sin(along * 12 + step * .05 + i) * 40,
        );
      }
      endShape();
    }
    stroke(const Color(0xFF80E0FF));
    shadow(0, 0, 12, const Color(0xCC00B8FF));
    for (var i = _waves; i < elementCount; i++) {
      final x = _spots[i].dx * width + math.sin(step * .04 + i) * 9;
      final y = _spots[i].dy * height;
      i.isEven ? circle(x, y, 40) : rect(x, y, 44, 30, 6);
    }
    noShadow();
  }
}

/// Large outlines that lie over each other. No two share a colour, so each has a
/// shadow of its own to blur.
class GlowOutlinesBenchScenario({super.flut5}) extends BenchScenario {
  late List<Offset> _spots;

  @override
  String get id => 'glow_outlines_60';

  @override
  int get seed => 46;

  @override
  int get elementCount => 60;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    _spots = List.generate(
      elementCount,
      (_) => Offset(rng.nextDouble(), rng.nextDouble()),
    );
  }

  @override
  void drawScenario(int step) {
    background(const Color(0xFF0A0A12));
    noFill();
    strokeWeight(3);
    strokeJoin(StrokeJoin.round);
    for (var i = 0; i < elementCount; i++) {
      final color = HSVColor.fromAHSV(1, i * 6, .8, 1).toColor();
      stroke(color);
      shadow(0, 0, 14, color);
      push();
      translate(_spots[i].dx * width, _spots[i].dy * height);
      rotate(step * .01 + i);
      star(0, 0, 200, 320 + 10 * math.sin(step * .05 + i), 5 + i % 4);
      pop();
    }
    noShadow();
  }
}

/// A shadow and a blur on each kind of shape that grow by a pixel in 25 frames.
class SlowGlowsBenchScenario({super.flut5}) extends BenchScenario {
  @override
  String get id => 'slow_glows_12';

  @override
  int get seed => 47;

  @override
  int get elementCount => 12;

  @override
  void drawScenario(int step) {
    background(const Color(0xFF000000));
    noStroke();
    for (var i = 0; i < elementCount; i++) {
      final isShadow = i.isEven;
      final radius = 6 + i % 4 * 5 + step * .04;
      final color = i % 3 == 0 ? Colors.white : const Color(0xFFFFB040);
      fill(color);
      if (isShadow) {
        noBlur();
        shadow(0, 0, radius, color);
      } else {
        noShadow();
        blur(radius * .6);
      }
      final x = (i % 4 + .5) * width / 4, y = (i ~/ 4 + .5) * height / 3;
      switch (i % 3) {
        case 0:
          star(x, y, 14, 32, 5);
        case 1:
          triangle(x - 26, y + 22, x + 26, y + 22, x, y - 26);
        default:
          ellipse(x, y, 70, 36);
      }
    }
    noBlur();
    noShadow();
  }
}
