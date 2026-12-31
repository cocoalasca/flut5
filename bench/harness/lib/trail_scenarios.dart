import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flut5/flut5.dart';
import 'package:material_ui/material_ui.dart';

import 'scenarios.dart';

const List<int> _captureSteps = [30, 80, 130, 200];

/// What a [TrailGuestsBenchScenario] draws besides its circles and lines.
enum TrailGuest({
  required final String title,
  final Color background = const Color(0x1A0B1020),
}) {
  none(title: 'nothing else'),
  gradients(title: '40 orbs with a radial gradient'),
  difference(title: '40 circles in DIFFERENCE'),
  clip(title: 'a turning fan inside a round clip'),
  container(title: 'a panel with a list that is cut off'),
  blur(title: 'a blur() group of 12 circles'),
  neon(title: 'a neon group of 6 rings'),
  pixels(title: 'an image whose pixels change in every frame'),
  add(
    title: 'ADD on a background that never gets opaque',
    background: Color(0x00000000),
  ),
}

/// One sketch with a trail for each [TrailGuest]. A single thing that WebGL
/// can't draw sends the whole trail back to the slow way, so these should not be
/// far from the one with nothing else.
final List<BenchScenarioSpec> trailScenarioCatalog = [
  for (final guest in TrailGuest.values)
    BenchScenarioSpec(
      id: 'trail_guest_${guest.name}',
      title: 'Trail of 1,200 circles and 400 lines, and ${guest.title}',
      category: 'trail',
      seed: 71,
      elementCount: 1600,
      isTrail: true,
      captureSteps: _captureSteps,
      create: () => TrailGuestsBenchScenario(guest),
    ),
];

/// Circles and lines that orbit with a trail, and a [guest].
class TrailGuestsBenchScenario(final TrailGuest guest, {super.flut5})
    extends BenchScenario {
  static const int _circleCount = 1200;
  static const int _lineCount = 400;
  static const int _pixelColumns = 160;
  static const int _pixelRows = 100;

  late Float64List _radii;
  late Float64List _angles;
  late Float64List _sizes;
  late List<Color> _colours;
  Flut5Image? _screen;

  @override
  String get id => 'trail_guest_${guest.name}';
  @override
  bool get isTrail => true;
  @override
  int get seed => 71;
  @override
  int get elementCount => _circleCount + _lineCount;

  @override
  Future<void> setupScenario() async {
    final rng = math.Random(seed);
    const count = _circleCount + _lineCount;
    _radii = Float64List(count);
    _angles = Float64List(count);
    _sizes = Float64List(count);
    _colours = [
      for (var i = 0; i < count; i++)
        HSVColor.fromAHSV(
          0.4 + rng.nextDouble() * 0.6,
          rng.nextDouble() * 360,
          0.7,
          1,
        ).toColor(),
    ];
    for (var i = 0; i < count; i++) {
      _radii[i] = 0.05 + math.sqrt(rng.nextDouble()) * 0.4;
      _angles[i] = rng.nextDouble() * math.pi * 2;
      _sizes[i] = 3 + rng.nextDouble() * 10;
    }
    if (guest == TrailGuest.pixels) {
      _screen = createImage(_pixelColumns, _pixelRows);
    }
  }

  @override
  void disposeScenario() => _screen?.dispose();

  double _xOf(int i, double turn) =>
      width * (0.5 + math.cos(_angles[i] + turn) * _radii[i]);
  double _yOf(int i, double turn) =>
      height * (0.5 + math.sin(_angles[i] + turn) * _radii[i]);

  @override
  void drawScenario(int step) {
    blendMode(BLEND);
    background(guest.background);
    if (guest == TrailGuest.add) blendMode(ADD);
    final turn = step * 0.012;
    noStroke();
    for (var i = 0; i < _circleCount; i++) {
      fill(_colours[i]);
      circle(_xOf(i, turn), _yOf(i, turn), _sizes[i]);
    }
    strokeWeight(1.5);
    for (var i = _circleCount; i < elementCount; i++) {
      stroke(_colours[i]);
      final x = _xOf(i, -turn), y = _yOf(i, -turn);
      line(x, y, x + 14, y + _sizes[i]);
    }
    noStroke();
    _drawGuest(step);
  }

  void _drawGuest(int step) {
    final turn = step * 0.02;
    switch (guest) {
      case TrailGuest.none:
      case TrailGuest.add:
        break;
      case TrailGuest.gradients:
        for (var i = 0; i < 40; i++) {
          fill(
            RadialGradient(
              colors: [
                _colours[i].withValues(alpha: 0.9),
                _colours[i].withValues(alpha: 0),
              ],
            ),
          );
          circle(_xOf(i, turn), _yOf(i, turn), 40 + _sizes[i] * 4);
        }
      case TrailGuest.difference:
        blendMode(DIFFERENCE);
        for (var i = 0; i < 40; i++) {
          fill(_colours[i]);
          circle(_xOf(i, turn), _yOf(i, turn), 40 + _sizes[i] * 4);
        }
        blendMode(BLEND);
      case TrailGuest.clip:
        push();
        translate(width / 2, height / 2);
        clipRect(-90, -60, 180, 120, radius: 24);
        for (var i = 0; i < 12; i++) {
          fill(_colours[i]);
          rotate(math.pi / 6 + turn * 0.1);
          rect(0, -8, 140, 16);
        }
        pop();
      case TrailGuest.container:
        push();
        clipRect(20, 20, 160, 120);
        fill(const Color(0xCC101828));
        rect(20, 20, 160, 120);
        fill(const Color(0xFFE2E8F0));
        textSize(12);
        for (var i = 0; i < 9; i++) {
          text('Row ${i + 1}', 30, 24 + i * 18 - step % 18);
        }
        pop();
      case TrailGuest.blur:
        beginBlur(8);
        for (var i = 0; i < 12; i++) {
          fill(_colours[i]);
          circle(_xOf(i, turn), _yOf(i, turn), 30 + _sizes[i]);
        }
        endBlur();
      case TrailGuest.neon:
        noFill();
        strokeWeight(4);
        beginNeon();
        for (var i = 0; i < 6; i++) {
          stroke(_colours[i]);
          circle(_xOf(i, turn), _yOf(i, turn), 50 + _sizes[i] * 4);
        }
        endNeon();
      case TrailGuest.pixels:
        final screen = _screen!;
        final pixels = screen.pixels;
        for (var i = 0; i < _pixelColumns * _pixelRows; i++) {
          final light = (i * 7 + step * 5 + (i ~/ _pixelColumns) * 3) & 255;
          pixels[4 * i] = light;
          pixels[4 * i + 1] = 255 - light;
          pixels[4 * i + 2] = 160;
          pixels[4 * i + 3] = 255;
        }
        screen.updatePixels();
        image(screen, 20, 20, 160, 100);
    }
  }
}
