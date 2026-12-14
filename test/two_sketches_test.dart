import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flut5/flut5.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Impeller draws the same text a little differently, depending on what its
/// glyph atlas holds at the time. In a browser the edges in the small picture
/// that blocks are made from depend on where it lies in the GPU's memory.
final int _tolerance = kIsWeb
    ? 14
    : ui.ImageFilter.isShaderFilterSupported
    ? 4
    : 0;

const double _pixelRatio = 2;
const Size _half = Size(160, 150);
const int _frames = 14;

/// Draws with all that is kept from frame to frame or shared by sketches:
/// a trail, glyphs of changing size, shadows, blurs, blocks, blend modes and
/// vectors turned by an angle.
class _BusySketch({
  required final String word,
  required final Color ink,
  required final double turn,
  required final int backgroundAlpha,
}) extends Flut5Sketch {
  int step = 0;

  @override
  void setup() {
    noLoop();
    frameSnapshotResolutionFactor = 1;
  }

  @override
  void draw() {
    background(Color.fromARGB(backgroundAlpha, 244, 239, 230));
    noStroke();
    _drawFigures();
    _drawWords();
    _drawFilters();
    step++;
  }

  void _drawFigures() {
    fill(ink);
    final arm = Flut5Vector(30, 0);
    for (var i = 0; i < 5; i++) {
      arm.rotate2D(turn);
      circle(40 + arm.x, 40 + arm.y, 12);
      square(76 + arm.x, 34 + arm.y, 7);
    }
    blendMode(BlendMode.multiply);
    fill(const Color(0xFFFFC27A));
    push();
    translate(60, 48);
    rotate(turn * step);
    ellipse(0, 0, 44, 18);
    pop();
    blendMode(BlendMode.srcOver);
  }

  void _drawWords() {
    fill(ink);
    textSize(15 + step % 4);
    text(word, 12 + step * 1.5, 78);
    shadow(2, 3, 4, const Color(0xA0203040));
    textSize(21);
    text('$word $step', 10, 96);
    noShadow();
  }

  void _drawFilters() {
    blur(3 + turn);
    circle(30 + step * 4, 130, 18);
    noBlur();
    beginBlur(2);
    textSize(18);
    text(word, 84, 118);
    endBlur();
    beginPixelate(6 + (turn * 4).roundToDouble());
    textSize(26);
    text(word, 70 + math.sin(step) * 6, 20);
    rect(96, 124, 40, 14);
    endPixelate();
  }
}

_BusySketch _leftSketch() => _BusySketch(
  word: 'Left',
  ink: const Color(0xFF1D4E89),
  turn: 0.4,
  backgroundAlpha: 40,
);

_BusySketch _rightSketch() => _BusySketch(
  word: 'Right',
  ink: const Color(0xFFB0413E),
  turn: 1.1,
  backgroundAlpha: 255,
);

/// Lets fonts load and the engine finish what the sketches have asked it for.
Future<void> _letAnswersArrive(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 3)),
    );
    await tester.idle();
  }
}

/// The screen after each frame of [left] and [right], either of which may be
/// missing: its half then stays empty.
Future<List<Uint8List>> _screens(
  WidgetTester tester, {
  Flut5Sketch? left,
  Flut5Sketch? right,
}) async {
  final boundaryKey = GlobalKey();
  final sketches = [?left, ?right];
  // An opaque background() isn't limited to its canvas.
  Widget half(Flut5Sketch? sketch) => SizedBox.fromSize(
    size: _half,
    child: sketch == null ? null : ClipRect(child: Flut5Canvas(sketch: sketch)),
  );
  await tester.pumpWidget(
    Directionality(
      key: UniqueKey(),
      textDirection: TextDirection.ltr,
      child: RepaintBoundary(
        key: boundaryKey,
        child: Row(children: [half(left), half(right)]),
      ),
    ),
  );
  await tester.pump();
  while (sketches.any((sketch) => !sketch.isReady)) {
    await _letAnswersArrive(tester);
    await tester.pump();
  }
  final screens = <Uint8List>[];
  for (var frame = 0; frame < _frames; frame++) {
    if (frame > 0) {
      for (final sketch in sketches) {
        sketch.redraw();
      }
    }
    await tester.pump(const Duration(milliseconds: 16));
    await _letAnswersArrive(tester);
    await tester.runAsync(() async {
      final boundary =
          boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: _pixelRatio);
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      screens.add(data!.buffer.asUint8List());
    });
  }
  for (final sketch in sketches) {
    expect(sketch.flut5.frameCount, _frames);
  }
  return screens;
}

/// The largest difference between two screens in the left or the right half.
int _largestDifference(Uint8List a, Uint8List b, {required bool inLeftHalf}) {
  expect(a.length, b.length);
  final halfRow = (_half.width * _pixelRatio).toInt() * 4;
  var largest = 0;
  for (var i = 0; i < a.length; i++) {
    if ((i % (halfRow * 2) < halfRow) != inLeftHalf) continue;
    largest = math.max(largest, (a[i] - b[i]).abs());
  }
  return largest;
}

void main() {
  setUp(() => Flut5.instanceMode = true);
  tearDown(() => Flut5.instanceMode = false);

  testWidgets(
    'two sketches side by side each look as they do alone',
    skip: kIsWasm,
    (tester) async {
      tester.view
        ..physicalSize = Size(_half.width * 2, _half.height) * _pixelRatio
        ..devicePixelRatio = _pixelRatio;
      addTearDown(tester.view.reset);

      final together = await _screens(
        tester,
        left: _leftSketch(),
        right: _rightSketch(),
      );
      final leftAlone = await _screens(tester, left: _leftSketch());
      final rightAlone = await _screens(tester, right: _rightSketch());

      for (var frame = 0; frame < _frames; frame++) {
        expect(
          _largestDifference(
            together[frame],
            leftAlone[frame],
            inLeftHalf: true,
          ),
          lessThanOrEqualTo(_tolerance),
          reason: 'left sketch, frame $frame',
        );
        expect(
          _largestDifference(
            together[frame],
            rightAlone[frame],
            inLeftHalf: false,
          ),
          lessThanOrEqualTo(_tolerance),
          reason: 'right sketch, frame $frame',
        );
      }
    },
  );
}
