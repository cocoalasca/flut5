import 'dart:math' as math;

import 'package:flut5/flut5.dart';
import 'package:material_ui/material_ui.dart';

import 'procedural_assets.dart';
import 'scenarios.dart';

/// Which drawing features a [RandomSketchScenario] mixes.
enum RandomSketchMix(
  /// How many different sketches one scene goes through.
  final int programs,

  /// Runs of draws in each. Programs with text are short, so that all the
  /// glyph styles of one fit in memory.
  final int runsPerProgram,
) {
  /// Every 2D primitive and custom shape, under every style.
  shapes(4, 150),

  /// Text in every cache mode, size, alignment, outline and shadow.
  text(10, 16),

  /// Images: cropped, tinted, rotated, scaled, blended.
  images(4, 150),

  /// Shapes, text and images interleaved, so no run lasts long.
  everything(6, 50),

  /// The same inside clips, containers and layouts.
  containers(8, 9),
}

/// Steps a program is held for, so caches that wait a few frames before they
/// kick in are exercised too.
const int _stepsPerProgram = 14;

/// Scenes that exist to be compared pixel by pixel, not to be timed.
///
/// The benchmark scenes use a few features each. These draw seeded random
/// sketches in which styles repeat often enough for runs to form and then break
/// halfway, which is where a batching rule that changes the picture shows up.
final List<BenchScenarioSpec> fidelityScenarioCatalog = [
  for (final mix in RandomSketchMix.values)
    for (final seed in const [1, 2, 3])
      BenchScenarioSpec(
        id: 'random_${mix.name}_$seed',
        title: 'Random sketch: ${mix.name}, seed $seed',
        category: 'fidelity',
        seed: seed,
        elementCount: 0,
        isTrail: false,
        // The first and the last step of each program: caches cold, then warm.
        captureSteps: [
          for (var program = 0; program < mix.programs; program++) ...[
            program * _stepsPerProgram,
            program * _stepsPerProgram + _stepsPerProgram - 1,
          ],
        ],
        referenceSize: const Size(900, 640),
        create: () => RandomSketchScenario(mix: mix, seed: seed),
      ),
  BenchScenarioSpec(
    id: 'thin_clips_trail',
    title: 'Clips thinner than a pixel, and empty ones, with a trail',
    category: 'fidelity',
    seed: 0,
    elementCount: 0,
    isTrail: true,
    captureSteps: const [30, 130],
    create: () => ThinClipsScenario(),
  ),
];

/// White seen through clips of 0 to 1.5 pixels, upright and lying, with sharp
/// and with round corners. Each of them lies in the middle of a pixel, across
/// the border of two, and in between. The trail adds up what they let through,
/// so that a small error shows. Nothing may be seen of the empty ones, the first
/// three in each row. Below are wide clips with corners that are hardly round.
class ThinClipsScenario({super.flut5}) extends BenchScenario {
  /// In pixels of the screen, like all the numbers below.
  static const List<double> _widths = [0, 0.1, 0.5, 0.9, 1.5];
  static const List<double> _places = [0.5, 0, 0.3];
  static const double _length = 60.4;
  static const double _cell = 80;

  @override
  String get id => 'thin_clips_trail';

  @override
  int get seed => 0;

  @override
  int get elementCount => 0;

  @override
  bool get isTrail => true;

  @override
  void drawScenario(int step) {
    background(const Color(0x1A0B1020));
    noStroke();
    fill(const Color(0xFFFFFFFF));
    var column = 0;
    for (final width in _widths) {
      for (final place in _places) {
        final x = 40 + column * _cell, y = 20.3;
        final middle = x + place - width / 2;
        _fillClip(middle, y, width, _length);
        _fillClip(middle, y + _cell, width, _length, radius: 12);
        final top = y.floor() + 2.5 * _cell + place - width / 2;
        _fillClip(x + 0.3, top, _length, width);
        _fillClip(x + 0.3, top + _cell / 2, _length, width, radius: 12);
        _fillClip(x + place, y + 4 * _cell, 40, 40, radius: 0.1 + column * 0.1);
        column++;
      }
    }
    fill(const Color(0xFF17BEBB));
    circle(20 + step * 3, height - 60, 30);
  }

  void _fillClip(double x, double y, double w, double h, {double? radius}) {
    final pixel = 1 / flut5.devicePixelRatio;
    push();
    clipRect(
      x * pixel,
      y * pixel,
      w * pixel,
      h * pixel,
      radius: radius == null ? null : radius * pixel,
    );
    rect(0, 0, width, height);
    pop();
  }
}

class RandomSketchScenario({
  required final RandomSketchMix mix,
  @override required final int seed,
  super.flut5,
}) extends BenchScenario {
  static const List<Color> _palette = [
    Color(0xFFE4572E),
    Color(0xFF17BEBB),
    Color(0xFFFFC914),
    Color(0x9976B041),
    Color(0x662E282A),
    Color(0xFFFFFFFF),
    Color(0xFF000000),
  ];

  static const List<double> _weights = [0.5, 1, 1, 1.5, 2, 3, 5, 8, 13];

  /// Scales to draw at. Few, because text is rasterized anew for each.
  static const List<double> _scales = [0.5, 0.8, 1.25, 2];

  static const List<BlendMode> _blendModes = [
    BlendMode.srcOver,
    BlendMode.srcOver,
    BlendMode.srcOver,
    BlendMode.srcOver,
    BlendMode.multiply,
    BlendMode.screen,
    BlendMode.plus,
    BlendMode.darken,
    BlendMode.lighten,
    BlendMode.difference,
    BlendMode.exclusion,
    BlendMode.overlay,
    BlendMode.hardLight,
    BlendMode.dstOver,
  ];

  static const List<String> _words = [
    'A',
    'b',
    'Q',
    '7',
    'g',
    'fi',
    'Hello',
    'Hello World',
    'flut5',
    'AVATAR',
    'two\nlines',
    'Ünïcode é',
    '0123456789',
    'a longer line of text that wraps',
  ];

  late final BenchSprites _sprites;
  late math.Random _rng;
  int _step = 0;
  int _operation = 0;

  @override
  String get id => 'random_${mix.name}_$seed';

  @override
  int get elementCount => 0;

  @override
  Future<void> setupScenario() async {
    _sprites = await BenchSprites.create();
  }

  @override
  void drawScenario(int step) {
    final program = step ~/ _stepsPerProgram;
    _rng = math.Random(seed * 1000003 + program * 97 + mix.index * 7);
    _step = step;
    _operation = 0;
    if (step % _stepsPerProgram == 0) {
      clearTextCache();
      BenchScenario.shiftGlyphs();
    }

    _resetStyle();
    background(_opaqueColor());
    push();
    if (mix == RandomSketchMix.containers) {
      _drawNested(runs: mix.runsPerProgram, depth: 0);
    } else {
      for (var run = 0; run < mix.runsPerProgram; run++) {
        _drawRun();
      }
    }
    pop();
  }

  void _resetStyle() {
    blendMode(BlendMode.srcOver);
    noShadow();
    noBlur();
    noTint();
    noLineDash();
    strokeCap(StrokeCap.round);
    strokeJoin(StrokeJoin.miter);
    strokeWeight(1);
    stroke(const Color(0xFF000000));
    fill(const Color(0xFFFFFFFF));
    textStyle(FontStyle.normal);
    textWeight(400);
    textAlign(TextAlign.left);
    textSize(16);
    letterSpacing(null);
    textCacheMode(TextCacheMode.dynamic);
  }

  // ── Runs of the same kind of draw ─────────────────────────────────────────

  /// One to twelve draws of one kind, with the style changing now and then.
  void _drawRun() {
    final draws = 1 + _rng.nextInt(12);
    final kind = _rng.nextInt(100);
    final transformed = _rng.nextInt(4) == 0;
    if (transformed) {
      push();
      _applyTransform();
    }
    _changeStyle();
    for (var i = 0; i < draws; i++) {
      if (_rng.nextInt(3) == 0) _changeStyle();
      _operation++;
      switch (mix) {
        case RandomSketchMix.shapes:
          _drawShape(kind);
        case RandomSketchMix.text:
          _drawText();
        case RandomSketchMix.images:
          _drawImage();
        case RandomSketchMix.everything || RandomSketchMix.containers:
          if (kind < 60) {
            _drawShape(kind * 100 ~/ 60);
          } else if (kind < 85) {
            _drawText();
          } else {
            _drawImage();
          }
      }
    }
    if (transformed) pop();
  }

  void _drawNested({required int runs, required int depth}) {
    for (var i = 0; i < runs; i++) {
      final choice = _rng.nextInt(10);
      if (depth >= 2 || choice > 4) {
        _drawRun();
        continue;
      }
      final x = _x() * 0.8;
      final y = _y() * 0.8;
      final w = 60 + _rng.nextDouble() * 280;
      final h = 50 + _rng.nextDouble() * 220;
      final rounded = _rng.nextBool();
      switch (choice) {
        case 0:
          push();
          clipRect(x, y, w, h, radius: rounded ? 18 : null);
          _drawNested(runs: 5, depth: depth + 1);
          pop();
        case 1:
          push();
          clip(() => circle(x + w / 2, y + h / 2, w * 0.8));
          _drawNested(runs: 4, depth: depth + 1);
          pop();
        default:
          containerOverflow(
            _rng.nextInt(3) == 0
                ? Flut5ContainerOverflow.visible
                : Flut5ContainerOverflow.hidden,
          );
          beginContainer(x, y, w, h, borderRadius: rounded ? 14 : 0);
          _drawNested(runs: 5, depth: depth + 1);
          endContainer();
      }
    }
  }

  // ── Style ─────────────────────────────────────────────────────────────────

  void _changeStyle() {
    switch (_rng.nextInt(26)) {
      case 0 || 1:
        fill(_paletteColor());
      case 2:
        fill(_anyColor());
      case 3:
        noFill();
      case 4:
        fill(_gradient());
      case 5 || 6:
        stroke(_paletteColor());
      case 7:
        stroke(_anyColor());
      case 8 || 9:
        noStroke();
      case 10:
        stroke(_gradient());
      case 11 || 12 || 13:
        // A text outline is rasterized anew for every weight.
        strokeWeight(
          mix == RandomSketchMix.text
              ? 1.0 + _rng.nextInt(2)
              : _oneOf(_weights),
        );
      case 14:
        strokeCap(_oneOf(StrokeCap.values));
      case 15:
        strokeJoin(_oneOf(StrokeJoin.values));
      case 16 || 17:
        blendMode(_oneOf(_blendModes));
      case 18:
        if (_rng.nextInt(3) == 0) {
          setLineDash([4 + _rng.nextDouble() * 8, 3 + _rng.nextDouble() * 5]);
        } else {
          noLineDash();
        }
      case 19:
        if (_rng.nextInt(3) == 0) {
          shadow(
            _rng.nextDouble() * 8 - 4,
            _rng.nextDouble() * 8 - 4,
            _rng.nextBool() ? _rng.nextDouble() * 8 : 0,
            _rng.nextInt(3) == 0 ? 2 : 0,
            _anyColor(),
          );
        } else {
          noShadow();
        }
      case 20:
        if (_rng.nextInt(5) == 0) {
          blur(1 + _rng.nextDouble() * 3);
        } else {
          noBlur();
        }
      case 21 || 22:
        _changeTextStyle();
      case 23:
        if (_rng.nextBool()) {
          tint(_anyColor());
        } else {
          noTint();
        }
      default:
        noShadow();
        noBlur();
        noLineDash();
        blendMode(BlendMode.srcOver);
    }
  }

  void _changeTextStyle() {
    textSize(_oneOf(const [9.0, 12.0, 14.5, 18.0, 24.0, 40.0, 72.0]));
    textAlign(_oneOf(const [TextAlign.left, TextAlign.center, TextAlign.right]));
    if (_rng.nextInt(3) == 0) textWeight(_oneOf(const [400, 900]));
    if (_rng.nextInt(4) == 0) {
      textStyle(_rng.nextBool() ? FontStyle.italic : FontStyle.normal);
    }
    if (_rng.nextInt(4) == 0) {
      letterSpacing(_rng.nextBool() ? _rng.nextDouble() * 5 : null);
    }
    if (_rng.nextInt(4) == 0) {
      textCacheMode(_oneOf(TextCacheMode.values));
    }
  }

  void _applyTransform() {
    translate(_x() * 0.5, _y() * 0.5);
    switch (_rng.nextInt(6)) {
      case 0 || 1:
        rotate(_rng.nextDouble() * math.pi * 2 + _step * 0.01);
      case 2:
        scale(_oneOf(_scales));
      case 3:
        scale(_oneOf(_scales), _oneOf(_scales));
      case 4:
        shearX(_oneOf(_scales) * 0.2);
      default:
        rotate(_rng.nextDouble());
        scale(_oneOf(_scales), 1);
    }
  }

  // ── Draws ─────────────────────────────────────────────────────────────────

  void _drawShape(int kind) {
    final x = _x();
    final y = _y();
    final w = 2 + _rng.nextDouble() * 70;
    final h = 2 + _rng.nextDouble() * 70;
    switch (kind) {
      case < 12:
        rect(x, y, w, h);
      case < 18:
        rect(x, y, w, h, _rng.nextDouble() * 14);
      case < 21:
        rect(x, y, w, h, 2, 6, 12, 0);
      case < 33:
        circle(x, y, w);
      case < 40:
        ellipse(x, y, w, h);
      case < 48:
        arc(
          x,
          y,
          w,
          h,
          _rng.nextDouble() * 3,
          3 + _rng.nextDouble() * 4,
          _oneOf(ArcMode.values),
        );
      case < 54:
        triangle(x, y, x + w, y + h * 0.3, x + w * 0.2, y + h);
      case < 59:
        quad(x, y, x + w, y + 3, x + w * 0.8, y + h, x - 4, y + h * 0.8);
      case < 63:
        polygon(x, y, 3 + _rng.nextInt(6), w);
      case < 66:
        star(x, y, w * 0.5, w, 5);
      case < 78:
        line(x, y, x + w - 35, y + h - 35);
      case < 86:
        point(x, y);
      default:
        _drawCustomShape(x, y, w, h);
    }
  }

  void _drawCustomShape(double x, double y, double w, double h) {
    final close = _rng.nextBool();
    switch (_rng.nextInt(6)) {
      case 0:
        beginShape(_oneOf(ShapeMode.values));
        for (var i = 0; i < 8; i++) {
          vertex(x + _rng.nextDouble() * w, y + _rng.nextDouble() * h);
        }
        endShape();
      case 1:
        beginShape();
        curveVertex(x, y);
        for (var i = 0; i < 6; i++) {
          curveVertex(x + i * w / 5, y + (i.isEven ? 0 : h));
        }
        curveVertex(x + w, y + h);
        endShape(close: close);
      case 2:
        beginShape();
        vertex(x, y);
        bezierVertex(x + w, y, x + w, y + h, x, y + h);
        quadraticVertex(x - w * 0.5, y + h * 0.5, x, y);
        endShape(close: close);
      case 3:
        beginShape();
        vertex(x, y);
        vertex(x + w, y);
        vertex(x + w, y + h);
        vertex(x, y + h);
        beginContour();
        vertex(x + w * 0.3, y + h * 0.3);
        vertex(x + w * 0.3, y + h * 0.7);
        vertex(x + w * 0.7, y + h * 0.7);
        vertex(x + w * 0.7, y + h * 0.3);
        endContour();
        endShape(close: true);
      default:
        beginShape();
        for (var i = 0; i < 6; i++) {
          final angle = i * math.pi / 3 + _step * 0.02;
          final reach = i.isEven ? w * 0.5 : w * 0.25;
          vertex(x + math.cos(angle) * reach, y + math.sin(angle) * reach);
        }
        endShape(close: close);
    }
  }

  void _drawText() {
    final words = _oneOf(_words);
    final x = _x();
    final y = _y();
    final wraps = _rng.nextInt(8) == 0 ? 90.0 : null;
    switch (_rng.nextInt(5)) {
      case 0:
        textStatic(words, x, y, wraps);
      case 1:
        textDynamic('${_step + _operation}', x, y);
      case 2:
        push();
        translate(x, y);
        rotate(_rng.nextDouble() * 6.28 + _step * 0.02);
        text(words, 0, 0);
        pop();
      default:
        text(words, x, y, wraps);
    }
  }

  void _drawImage() {
    final sprite = _oneOf(_sprites.all);
    final x = _x();
    final y = _y();
    final w = 8 + _rng.nextDouble() * 90;
    final h = _rng.nextBool() ? w : 8 + _rng.nextDouble() * 90;
    switch (_rng.nextInt(5)) {
      case 0:
        image(sprite, x, y);
      case 1:
        push();
        translate(x, y);
        rotate(_rng.nextDouble() * 6.28 + _step * 0.02);
        image(sprite, -w / 2, -h / 2, w, h);
        pop();
      case 2:
        image(sprite, x, y, w, h, 16, 16, 32, 32);
      default:
        image(sprite, x, y, w, h);
    }
  }

  // ── Random values ─────────────────────────────────────────────────────────

  T _oneOf<T>(List<T> options) => options[_rng.nextInt(options.length)];

  /// A position: half of them still from step to step, half drifting.
  double _x() => _drift(_rng.nextDouble() * (width - 40));
  double _y() => _drift(_rng.nextDouble() * (height - 40));

  double _drift(double value) {
    if (_rng.nextInt(4) == 0) value = value.roundToDouble();
    return _operation.isEven ? value : value + math.sin(_step * 0.4 + _operation) * 2.3;
  }

  Color _paletteColor() => _oneOf(_palette);

  Color _anyColor() => Color.fromARGB(
    _rng.nextBool() ? 255 : 40 + _rng.nextInt(200),
    _rng.nextInt(256),
    _rng.nextInt(256),
    _rng.nextInt(256),
  );

  Color _opaqueColor() => Color.fromARGB(
    255,
    _rng.nextInt(256),
    _rng.nextInt(256),
    _rng.nextInt(256),
  );

  Gradient _gradient() {
    final colors = [_anyColor(), _paletteColor(), _anyColor()];
    return _rng.nextBool()
        ? LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: colors,
          )
        : RadialGradient(colors: colors);
  }

  @override
  void disposeScenario() => _sprites.dispose();
}
