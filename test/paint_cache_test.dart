// A plain colour keeps one fill paint, one stroke paint and one point paint
// for as long as the engine has room for them, so that a colour that comes
// round again finds the batch the render queue has open for it. Run it with
// `--platform chrome` and `--platform chrome --wasm` too: the tables hash by
// whole-number arithmetic, which each of the three does its own way.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/flut5.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const int _width = 320;
const int _height = 240;

typedef _Scene = void Function(Flut5Engine e, void Function() drawn);

/// Draws [scene] and returns its pixels and how many items it took. With
/// [oneByOne] every shape is closed off as soon as it is drawn.
Future<(Uint8List, int)> _draw(_Scene scene, {required bool oneByOne}) async {
  final e = Flut5Engine();
  scene(e, oneByOne ? e.renderQueue.flushPending : () {});
  e.renderQueue.flushPending();
  final items = e.renderQueue.itemCount;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawColor(const Color(0xFF000000), BlendMode.src);
  e.renderQueue.execute(canvas);
  final picture = recorder.endRecording();
  final image = await picture.toImage(_width, _height);
  picture.dispose();
  final bytes = (await image.toByteData())!.buffer.asUint8List();
  image.dispose();
  return (bytes, items);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // A fading sketch draws one colour at many opacities, and the opacity is
  // the top byte of a packed colour. The paints were kept by bits of the
  // colour that byte never reached: every opacity looked for room in the
  // same four slots, a fifth one pushed the first out, and a colour that
  // came round again got a new paint the queue had no batch for.
  group('One colour a step at a time', () {
    final channels = <String, Color Function(int step)>{
      'opacity': (step) => Color.fromARGB(step, 255, 255, 255),
      'red': (step) => Color.fromARGB(255, step, 40, 90),
      'green': (step) => Color.fromARGB(255, 40, step, 90),
      'blue': (step) => Color.fromARGB(255, 40, 90, step),
    };
    for (final MapEntry(key: channel, value: colourAt) in channels.entries) {
      test('every $channel keeps its fill, stroke and point paint', () {
        final e = Flut5Engine()..strokeWeight(2);
        List<Paint> paintsAt(int step) {
          e
            ..fill(colourAt(step))
            ..stroke(colourAt(step));
          return [
            e.snapshotFillPaint()!,
            e.snapshotStrokePaint()!,
            e.snapshotPointPaint()!,
          ];
        }

        final first = [for (var step = 1; step < 256; step++) paintsAt(step)];
        for (var step = 1; step < 256; step++) {
          final again = paintsAt(step);
          for (var kind = 0; kind < again.length; kind++) {
            expect(
              identical(again[kind], first[step - 1][kind]),
              isTrue,
              reason: '$channel $step, paint $kind',
            );
            expect(again[kind].color.toARGB32(), colourAt(step).toARGB32());
          }
        }
      });
    }

    test('the opacities of a fade set by number keep their paints', () {
      final e = Flut5Engine()..strokeWeight(2);
      const steps = 30;
      Paint paintAt(int step) {
        e.stroke(255, step / steps * 155);
        return e.snapshotPointPaint()!;
      }

      final first = [for (var step = 1; step <= steps; step++) paintAt(step)];
      for (var step = 1; step <= steps; step++) {
        expect(identical(paintAt(step), first[step - 1]), isTrue);
      }
    });

    test('fading points take one call per opacity', () async {
      const opacities = 40;
      const rounds = 30;
      void scene(Flut5Engine e, void Function() drawn) {
        e.strokeWeight(2);
        for (var i = 0; i < opacities * rounds; i++) {
          e.stroke(255, 40 + (i % opacities) * 5);
          e.point(4 + (i % 50) * 6.0, 4 + (i ~/ 50) * 6.0);
          drawn();
        }
      }

      final (pixels, items) = await _draw(scene, oneByOne: false);
      final (expected, itemsOneByOne) = await _draw(scene, oneByOne: true);
      expect(items, opacities);
      expect(itemsOneByOne, opacities * rounds);
      // The points keep six pixels apart, so no edge depends on a neighbour.
      expect(pixels, expected);
    });
  });
}
