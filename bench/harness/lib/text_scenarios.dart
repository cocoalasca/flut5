import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flut5/flut5.dart';
import 'package:material_ui/material_ui.dart';

import 'scenarios.dart';

const List<int> _movingCaptureSteps = [0, 5, 12, 30];
const List<int> _trailCaptureSteps = [9, 16, 23, 30];

/// What sketches do with text that the other scenes don't cover: words that
/// grow and shrink, words that rise and fade, labels as wide as their text, and
/// words in other blend modes.
final List<BenchScenarioSpec> textScenarioCatalog = [
  BenchScenarioSpec(
    id: 'pulsing_words_300',
    title:
        'Pulsing words: 300 that stay and grow and shrink, a third by scale()',
    category: 'text',
    seed: 91,
    elementCount: 300,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => PulsingWordsBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'rising_words_200',
    title: 'Rising words: 200 that grow and fade over a trail',
    category: 'text',
    seed: 92,
    elementCount: 200,
    isTrail: true,
    captureSteps: _trailCaptureSteps,
    create: () => RisingWordsBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'measured_labels_400',
    title: 'Labels: 400 changing values, each on a box as wide as its text',
    category: 'text',
    seed: 93,
    elementCount: 400,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => MeasuredLabelsBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'blended_words_300',
    title: 'Blended words: 300 moving words in SCREEN and ADD',
    category: 'text',
    seed: 94,
    elementCount: 300,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => BlendedWordsBenchScenario(),
  ),
  BenchScenarioSpec(
    id: 'gradient_words_100',
    title: 'Gradient words: 100 moving words, each filled with a gradient',
    category: 'text',
    seed: 95,
    elementCount: 100,
    isTrail: false,
    captureSteps: _movingCaptureSteps,
    create: () => GradientWordsBenchScenario(),
  ),
];

const List<String> _words = [
  'Wave', 'flow', 'AVATAR', 'light', 'Orbit', 'To', 'river', 'Yes!', //
  'office', 'Type', 'noise', 'form', 'Kern', 'loop', 'Data', 'sketch',
];

const List<Color> _colours = [
  Color(0xFFE63946),
  Color(0xFFF1FAEE),
  Color(0xFFA8DADC),
  Color(0xFFFFB703),
  Color(0xFF8ECAE6),
  Color(0xFF90BE6D),
];

abstract class _PlacedWordsScenario({super.flut5}) extends BenchScenario {
  late Float64List xs;
  late Float64List ys;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    xs = Float64List(elementCount);
    ys = Float64List(elementCount);
    for (var i = 0; i < elementCount; i++) {
      xs[i] = rng.nextDouble() * (width - 60);
      ys[i] = rng.nextDouble() * (height - 30);
    }
  }
}

/// Words of a tag cloud or a title that breathe: always the same text in the
/// same colour, in a size of its own in every frame.
class PulsingWordsBenchScenario({super.flut5}) extends _PlacedWordsScenario {
  @override
  String get id => 'pulsing_words_300';

  @override
  int get seed => 91;

  @override
  int get elementCount => 300;

  @override
  void drawScenario(int step) {
    background(const Color(0xFF1D2433));
    noStroke();
    for (var i = 0; i < elementCount; i++) {
      final pulse = math.sin(step * 0.07 + i * 0.37);
      final word = _words[i % _words.length];
      fill(_colours[i % _colours.length]);
      if (i % 3 == 0) {
        textAlign(TextAlign.left);
        textSize(20);
        push();
        translate(xs[i], ys[i]);
        scale(1 + pulse * 0.4);
        text(word, 0, 0);
        pop();
      } else {
        textAlign(i % 3 == 1 ? TextAlign.center : TextAlign.left);
        textSize(20 + pulse * 8);
        text(word, xs[i], ys[i]);
      }
    }
  }
}

/// Points scored, or what somebody says, rising from where it happened.
class RisingWordsBenchScenario({super.flut5}) extends _PlacedWordsScenario {
  static const int _life = 60;

  @override
  String get id => 'rising_words_200';

  @override
  int get seed => 92;

  @override
  int get elementCount => 200;

  @override
  bool get isTrail => true;

  @override
  void drawScenario(int step) {
    background(const Color(0x40101820));
    noStroke();
    textAlign(TextAlign.center);
    for (var i = 0; i < elementCount; i++) {
      final age = ((step + i * 7) % _life) / _life;
      final colour = _colours[i % _colours.length];
      fill(colour.withAlpha((255 * (1 - age)).round()));
      textSize(12 + age * 20);
      text('+${(i * 37) % 200}', xs[i], ys[i] - age * 40);
    }
  }
}

/// Labels of values: the text decides how wide the box behind it is.
class MeasuredLabelsBenchScenario({super.flut5}) extends _PlacedWordsScenario {
  @override
  String get id => 'measured_labels_400';

  @override
  int get seed => 93;

  @override
  int get elementCount => 400;

  @override
  void drawScenario(int step) {
    background(const Color(0xFFF4F1EA));
    noStroke();
    textAlign(TextAlign.left);
    textSize(12);
    for (var i = 0; i < elementCount; i++) {
      final x = xs[i] + math.sin(step * 0.03 + i) * 4;
      final y = ys[i];
      final value = (math.sin(step * 0.02 + i) * 500).toStringAsFixed(1);
      final label = '${_words[i % _words.length]} $value';
      final labelWidth = textWidth(label);
      fill(_colours[i % _colours.length]);
      rect(x, y, labelWidth + 12, 20, 5);
      fill(const Color(0xFF20242C));
      text(label, x + 6, y + 3);
    }
  }
}

/// Words that light up where they lie over each other.
class BlendedWordsBenchScenario({super.flut5}) extends _PlacedWordsScenario {
  @override
  String get id => 'blended_words_300';

  @override
  int get seed => 94;

  @override
  int get elementCount => 300;

  @override
  void drawScenario(int step) {
    background(const Color(0xFF10131C));
    noStroke();
    textAlign(TextAlign.left);
    textSize(22);
    for (var i = 0; i < elementCount; i++) {
      blendMode(i < 200 ? SCREEN : ADD);
      fill(_colours[i % _colours.length]);
      final x = xs[i] + math.sin(step * 0.03 + i) * 10;
      text(_words[i % _words.length], x, ys[i]);
    }
    blendMode(BLEND);
  }
}

/// Titles filled with a gradient that spans the text.
class GradientWordsBenchScenario({super.flut5}) extends _PlacedWordsScenario {
  static const List<LinearGradient> _gradients = [
    LinearGradient(colors: [Color(0xFFE63946), Color(0xFFFFB703)]),
    LinearGradient(colors: [Color(0xFF8ECAE6), Color(0xFF90BE6D)]),
    LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0xFFF1FAEE), Color(0xFF6A4C93)],
    ),
  ];

  @override
  String get id => 'gradient_words_100';

  @override
  int get seed => 95;

  @override
  int get elementCount => 100;

  @override
  void drawScenario(int step) {
    background(const Color(0xFF10131C));
    noStroke();
    textAlign(TextAlign.left);
    textSize(28);
    for (var i = 0; i < elementCount; i++) {
      fill(_gradients[i % _gradients.length]);
      final x = xs[i] + math.sin(step * 0.03 + i) * 10;
      text(_words[i % _words.length], x, ys[i]);
    }
  }
}
