import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/flut5.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const Size _canvas = Size(120, 80);
const double _pixelRatio = 2.0;

void _drawPicture(Flut5Sketch sketch) {
  sketch
    ..background(const Color(0xFF102030))
    ..noStroke()
    ..fill(const Color(0xFFFFB43C))
    ..circle(50.3, 30.7, 21)
    ..stroke(const Color(0xFF6EC8FF))
    ..strokeWeight(1.5)
    ..line(8.2, 70.1, 111.4, 12.6);
}

/// Draws once, in `setup()`, like a p5 sketch without a `draw()`.
class _SetupSketch() extends Flut5Sketch {
  @override
  void setup() => _drawPicture(this);

  @override
  void draw() {}
}

/// Draws the same picture in every frame.
class _DrawSketch() extends Flut5Sketch {
  @override
  void setup() {}

  @override
  void draw() => _drawPicture(this);
}

Future<Uint8List> _screenOf(WidgetTester tester, Flut5Sketch sketch) async {
  final key = GlobalKey();
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: RepaintBoundary(
        key: key,
        child: Flut5Canvas(key: ValueKey(sketch), sketch: sketch),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 20));
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  late Uint8List pixels;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: _pixelRatio);
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    pixels = data!.buffer.asUint8List();
  });
  return pixels;
}

void main() {
  testWidgets('what setup() draws keeps the resolution of the screen', (
    tester,
  ) async {
    tester.view.physicalSize = _canvas * _pixelRatio;
    tester.view.devicePixelRatio = _pixelRatio;
    addTearDown(tester.view.reset);

    final fromDraw = await _screenOf(tester, _DrawSketch());
    final sketch = _SetupSketch();
    final fromSetup = await _screenOf(tester, sketch);

    final snapshot = sketch.flut5.frameSnapshot!;
    expect(Size(snapshot.width + 0.0, snapshot.height + 0.0), _canvas * 2);
    expect(fromSetup, fromDraw);
  });
}
