// Points of many colours: which go back into the batch of their colour, and
// that the picture is the one they give drawn one by one. Run it with
// `--platform chrome` too.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flut5/flut5.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

const int _width = 320;
const int _height = 240;

typedef _Scene = void Function(Flut5Engine e, void Function() drawn);

/// Draws [scene] and returns its pixels and how many items it took. With
/// [oneByOne] every line or point is closed off as soon as it is drawn.
Future<(Uint8List, int)> _draw(_Scene scene, {required bool oneByOne}) async {
  final e = Flut5Engine();
  scene(e, oneByOne ? e.renderQueue.flushPending : () {});
  e.renderQueue.flushPending();
  final items = e.renderQueue.itemCount;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawColor(const Color(0xFFFFFFFF), BlendMode.src);
  e.renderQueue.execute(canvas);
  final picture = recorder.endRecording();
  final image = await picture.toImage(_width, _height);
  picture.dispose();
  final bytes = (await image.toByteData())!.buffer.asUint8List();
  image.dispose();
  return (bytes, items);
}

/// Expects [scene] to give the very same bytes batched and one by one, and
/// returns how many items the batched run took.
Future<int> _expectSamePicture(_Scene scene) async {
  final (pixels, items) = await _draw(scene, oneByOne: false);
  final (expected, _) = await _draw(scene, oneByOne: true);
  expect(pixels, expected);
  return items;
}

List<Color> _palette(int size) => [
  for (var i = 0; i < size; i++)
    HSVColor.fromAHSV(1, i * 360 / size, 0.7, 0.9).toColor(),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Points of many colours and weights', () {
    test(
      'more styles than the least number of open batches still batch',
      () async {
        final colours = _palette(40);
        final items = await _expectSamePicture((e, drawn) {
          final rng = math.Random(3);
          for (var i = 0; i < 3000; i++) {
            e.stroke(colours[rng.nextInt(40)]);
            e.strokeWeight(1.0 + i % 3);
            e.point(rng.nextDouble() * _width, rng.nextDouble() * _height);
            drawn();
          }
        });
        // 120 styles: with room for 64 batches only, nearly every point was a
        // call of its own.
        expect(items, lessThan(1500));
      },
    );

    test('a colour of its own per point still draws every point', () async {
      final items = await _expectSamePicture((e, drawn) {
        final rng = math.Random(6);
        e.strokeWeight(3);
        for (var i = 0; i < 600; i++) {
          e.stroke(Color(0xFF000000 | rng.nextInt(0x1000000)));
          e.point(rng.nextDouble() * _width, rng.nextDouble() * _height);
          drawn();
        }
      });
      expect(items, 600);
    });
  });
}
