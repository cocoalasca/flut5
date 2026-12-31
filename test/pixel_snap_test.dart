// Where a canvas lies in the layout, and where on the screen: it begins on a
// whole pixel, however its place comes out.
@TestOn('vm')
library;

import 'dart:typed_data';

import 'package:flut5/core/flut5_pixel_snap.dart';
import 'package:flut5/core/render/flut5_screen_fit.dart';
import 'package:flut5/core/render/flut5_snapshot_size.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const double _pixelRatio = 2;
const Size _view = Size(160, 100);

/// Thin lines and a ball with a trail, which get blurry when a stored picture
/// isn't shown pixel by pixel.
class _TrailSketch() extends Flut5Sketch {
  int step = 0;
  late bool liesOnPixels;

  @override
  void setup() {
    noLoop();
    frameSnapshotResolutionFactor = 1.0;
  }

  @override
  void draw() {
    liesOnPixels = flut5.renderQueue.liesOnScreenPixels;
    background(const Color.fromARGB(30, 20, 30, 60));
    noStroke();
    fill(const Color(0xFFFFB43C));
    circle(12.3 + step * 9.7, 40.6 + (step % 3) * 11.4, 16.2);
    stroke(const Color(0xB46EC8FF));
    strokeWeight(1);
    line(5 + step * 6, 5, 5 + step * 6, 60);
    step++;
  }
}

final GlobalKey _boundary = GlobalKey();

Widget _app(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: RepaintBoundary(key: _boundary, child: child),
);

Widget _at(Rect place, Flut5Sketch sketch) => Stack(
  children: [
    Positioned.fromRect(
      rect: place,
      child: Flut5Canvas(sketch: sketch),
    ),
  ],
);

/// Shows the first frame of [sketch], somewhere in [app].
Future<void> _start(
  WidgetTester tester,
  _TrailSketch sketch,
  Widget app,
) async {
  await tester.pumpWidget(_app(app));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 16));
  expect(sketch.step, 1);
}

Future<void> _drawNext(WidgetTester tester, _TrailSketch sketch) async {
  sketch.redraw();
  await tester.pump(const Duration(milliseconds: 16));
}

Future<Uint8List> _screenAfter(
  WidgetTester tester,
  _TrailSketch sketch,
  Rect place, {
  int frames = 8,
}) async {
  await _start(tester, sketch, _at(place, sketch));
  for (var frame = 1; frame < frames; frame++) {
    await _drawNext(tester, sketch);
  }
  expect(sketch.step, frames);
  final boundary =
      _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  late Uint8List pixels;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: _pixelRatio);
    pixels = (await image.toByteData())!.buffer.asUint8List();
    image.dispose();
  });
  return pixels;
}

/// The largest difference between two screens, or between the parts of them that
/// are [within] so many logical pixels.
int _largestDifference(Uint8List a, Uint8List b, {Size within = _view}) {
  final width = (_view.width * _pixelRatio).toInt();
  var largest = 0;
  for (var i = 0; i < a.length; i++) {
    final column = i ~/ 4 % width, row = i ~/ 4 ~/ width;
    if (column >= within.width * _pixelRatio) continue;
    if (row >= within.height * _pixelRatio) break;
    final difference = (a[i] - b[i]).abs();
    if (difference > largest) largest = difference;
  }
  return largest;
}

void main() {
  void setView(WidgetTester tester) {
    tester.view
      ..physicalSize = _view * _pixelRatio
      ..devicePixelRatio = _pixelRatio;
    addTearDown(tester.view.reset);
  }

  testWidgets('A canvas between two pixels is drawn as on the nearest one', (
    tester,
  ) async {
    setView(tester);
    final exact = await _screenAfter(
      tester,
      _TrailSketch(),
      const Rect.fromLTWH(10.5, 8, 120, 80),
    );
    for (final corner in const [Offset(10.3, 8.2), Offset(10.6, 7.8)]) {
      final sketch = _TrailSketch();
      final moved = await _screenAfter(
        tester,
        sketch,
        corner & const Size(120, 80),
      );
      expect(sketch.liesOnPixels, isTrue);
      expect(sketch.flut5.isFrameSnapshotShown, isTrue);
      expect(_largestDifference(moved, exact), 0, reason: '$corner');
    }
  });

  testWidgets('A trail stays sharp on a canvas that ends between two pixels', (
    tester,
  ) async {
    setView(tester);
    final exact = await _screenAfter(
      tester,
      _TrailSketch(),
      const Rect.fromLTWH(10, 8, 120, 80),
    );
    final sketch = _TrailSketch();
    final uneven = await _screenAfter(
      tester,
      sketch,
      const Rect.fromLTWH(10, 8, 120.2, 80.3),
    );
    expect(sketch.width, moreOrLessEquals(120.2));
    expect(sketch.flut5.isFrameSnapshotShown, isTrue);
    const shared = Size(130, 88);
    expect(_largestDifference(uneven, exact, within: shared), 0);
  });

  testWidgets('Something further up may move the canvas', (tester) async {
    setView(tester);
    final sketch = _TrailSketch(), offset = ValueNotifier(Offset.zero);
    addTearDown(offset.dispose);
    await _start(
      tester,
      sketch,
      ListenableBuilder(
        listenable: offset,
        child: RepaintBoundary(
          child: _at(const Rect.fromLTWH(4, 4, 120, 80), sketch),
        ),
        builder: (context, child) =>
            Transform.translate(offset: offset.value, child: child),
      ),
    );
    expect(sketch.liesOnPixels, isTrue);
    offset.value = const Offset(0, 3.2);
    await _drawNext(tester, sketch);
    expect(sketch.liesOnPixels, isFalse);
    // The next frame moves it, after the sketch has drawn.
    await _drawNext(tester, sketch);
    await _drawNext(tester, sketch);
    expect(sketch.liesOnPixels, isTrue);
    final box = tester.renderObject<RenderFlut5PixelSnap>(
      find.byType(Flut5PixelSnap),
    );
    expect(box.child!.localToGlobal(Offset.zero).dy, moreOrLessEquals(7));
  });

  testWidgets('A canvas that is scaled stays where it is', (tester) async {
    setView(tester);
    final sketch = _TrailSketch();
    await _start(
      tester,
      sketch,
      Transform.scale(
        scale: 0.9,
        child: _at(const Rect.fromLTWH(4.2, 4.2, 120, 80), sketch),
      ),
    );
    expect(sketch.liesOnPixels, isFalse);
    final box = tester.renderObject<RenderFlut5PixelSnap>(
      find.byType(Flut5PixelSnap),
    );
    expect(box.child!.localToGlobal(.zero), box.localToGlobal(.zero));
  });

  test('It moves by half a pixel at most, to a whole one', () {
    for (final ratio in [1.0, 1.1, 1.25, 1.5, 2.0, 2.625, 3.0]) {
      for (var left = 0.0; left < 9; left += 0.07) {
        final shift = Flut5ScreenFit.shiftToPixels(
          Matrix4.translationValues(left, 2 * left, 0),
          pixelRatio: ratio,
        );
        for (final (place, moved) in [(left, shift.dx), (2 * left, shift.dy)]) {
          final pixels = (place + moved) * ratio;
          expect(
            pixels,
            moreOrLessEquals(pixels.roundToDouble(), epsilon: .01),
          );
          expect(moved.abs() * ratio, lessThan(0.5 + 1e-9));
        }
      }
    }
  });

  test('A trail is stored in the pixels under the canvas', () {
    final engine = Flut5Engine()
      ..devicePixelRatio = 1.25
      ..frameSnapshotResolutionFactorMax = 1.0;
    final pixels = Flut5SnapshotSize.best(engine, const Size(601, 480));
    expect((pixels.width, pixels.height), (752, 600));
    expect(pixels.isInPixelsOf(1.25), isTrue);
    expect(pixels.area.width, 752 / 1.25);
    expect(pixels.area.height, 480);
    engine.frameSnapshotMaxResolution = 300;
    final coarse = Flut5SnapshotSize.best(engine, const Size(601, 480));
    expect(coarse.isInPixelsOf(1.25), isFalse);
    expect(coarse.area.width, moreOrLessEquals(601));
  });
}
