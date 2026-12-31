// Frames of sprite sheets in a browser: a mesh draws them from one image that has
// them all, each with the pixels around it. They must look like the parts of the
// sketch's own images do, at their edges above all.
//
// `flutter test --platform chrome` has no shaders, so this only runs on the VM.
@TestOn('vm')
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_frame_sheet.dart';
import 'package:flut5/core/render/flut5_shape_mesh.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'skip_on_impeller.dart';

const int _width = 320;
const int _height = 240;
const int _side = 16;

/// A sheet of [columns] by [rows] frames without a gap between them. Each is of
/// a colour far from that of its neighbours, with a mark in one corner that tells
/// how it is turned.
Flut5Image _sheet(int columns, int rows, {int hue = 0}) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final paint = Paint()..isAntiAlias = false;
  for (var i = 0; i < columns * rows; i++) {
    final x = 1.0 * _side * (i % columns), y = 1.0 * _side * (i ~/ columns);
    paint.color = HSVColor.fromAHSV(1, (i * 97 + hue) % 360, .9, .9).toColor();
    canvas.drawRect(Rect.fromLTWH(x, y, 1.0 * _side, 1.0 * _side), paint);
    paint.color = const Color(0xFF101020);
    canvas.drawRect(Rect.fromLTWH(x, y, _side / 2, _side / 4), paint);
  }
  final picture = recorder.endRecording();
  final image = picture.toImageSync(columns * _side, rows * _side);
  picture.dispose();
  return Flut5Image.fromUiImage(image, source: 'frame sheet test');
}

/// Draws the frame of [sheet] at [index] around the origin.
void _drawFrame(Flut5Engine e, Flut5Image sheet, int index, double size) {
  final columns = sheet.uiImage.width ~/ _side;
  final rows = sheet.uiImage.height ~/ _side;
  final frame = index % (columns * rows);
  e.image(
    sheet,
    -size / 2,
    -size / 2,
    size,
    size,
    1.0 * _side * (frame % columns),
    1.0 * _side * (frame ~/ columns),
    1.0 * _side,
    1.0 * _side,
  );
}

/// Draws one frame of a sketch after the other.
class _Sketch(final void Function(Flut5Engine e, int step) _draw) {
  final Flut5Engine _engine = Flut5Engine();
  int _step = 0;

  void _drawOn(Canvas canvas) {
    final queue = _engine.renderQueue
      ..pixelRatio = 2
      ..liesOnScreenPixels = true
      ..trailKeepsScreenPixels = true;
    _engine
      ..background(const Color(0xFFFFFFFF))
      ..noStroke();
    _draw(_engine, _step++);
    queue
      ..flushPending()
      ..execute(canvas)
      ..clear();
  }

  /// What the next frame draws with, except for the background.
  List<Symbol> calls() {
    final canvas = _RecordingCanvas();
    _drawOn(canvas);
    return canvas.draws;
  }

  Future<Uint8List> pixels() async {
    final recorder = ui.PictureRecorder();
    _drawOn(Canvas(recorder)..scale(2));
    final picture = recorder.endRecording();
    final image = await picture.toImage(2 * _width, 2 * _height);
    picture.dispose();
    final bytes = (await image.toByteData())!.buffer.asUint8List();
    image.dispose();
    return bytes;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    Flut5Shaders.debugLoadsShapes = true;
    await Flut5Shaders.load();
  });
  setUp(() {
    Flut5RenderQueue.debugWebBatching = true;
    Flut5ShapeMesh.debugIsUsed = true;
  });
  tearDown(() {
    Flut5RenderQueue.debugWebBatching = null;
    Flut5ShapeMesh.debugIsUsed = null;
    Flut5FrameSheet.shared.clear();
  });

  final sheet = _sheet(4, 4), other = _sheet(3, 2, hue: 40);

  /// Calls [draw] for many places, each somewhere else within a pixel, with a
  /// circle after each: images in a row would share a call.
  void grid(Flut5Engine e, void Function(int i) draw) {
    for (var i = 0; i < 120; i++) {
      final x = 14 + i % 12 * 26 + i * .037, y = 14 + i ~/ 12 * 23 + i * .017;
      e
        ..push()
        ..translate(x, y);
      draw(i);
      e
        ..pop()
        ..fill(Color(0xFF000000 | i * 40503 % 0xFFFFFF))
        ..circle(x + 13, y + 11, 5);
    }
  }

  final scenes = <String, void Function(Flut5Engine e, int i)>{
    'at their own size': (e, i) => _drawFrame(e, sheet, i, 16),
    'of two sheets, enlarged': (e, i) =>
        _drawFrame(e, i.isEven ? sheet : other, i, 26.4),
    'made smaller': (e, i) => _drawFrame(e, sheet, i, 6.3),
    'turned': (e, i) => e
      ..rotate(i * .3)
      ..apply((e) => _drawFrame(e, sheet, i, 20)),
    'mirrored': (e, i) => e
      ..scale(i.isEven ? -1 : 1, 1)
      ..apply((e) => _drawFrame(e, sheet, i, 22)),
  };
  scenes.forEach((name, draw) {
    test('frames $name have the edges they had', () async {
      void scene(Flut5Engine e, int step) => grid(e, (i) => draw(e, i));

      Flut5ShapeMesh.debugIsUsed = false;
      final plain = await _Sketch(scene).pixels();
      Flut5ShapeMesh.debugIsUsed = true;
      final sketch = _Sketch(scene);
      for (var step = 0; step < 4; step++) {
        sketch.calls();
      }
      expect(sketch.calls(), [#drawVertices]);
      final inMesh = await sketch.pixels();
      var sum = 0, farOff = 0;
      for (var i = 0; i < plain.length; i++) {
        final by = (plain[i] - inMesh[i]).abs();
        sum += by;
        if (by > 110) farOff++;
      }
      // The renderer of the tests samples smooth edges in a few places only.
      printOnFailure('mean ${sum / plain.length}, far off $farOff');
      expect(sum / plain.length, lessThan(.5));
      expect(farOff, lessThan(plain.length * .0002));
    }, skip: skipOnImpeller);
  });

  test('a frame on the sheet has its neighbours around it', () async {
    void scene(Flut5Engine e, int step) =>
        grid(e, (i) => _drawFrame(e, sheet, i, 20));
    final sketch = _Sketch(scene);
    for (var step = 0; step < 4; step++) {
      sketch.calls();
    }
    final all = Flut5FrameSheet.shared.image!;
    final copies = (await all.toByteData())!.buffer.asUint32List();
    final source = sheet.uiImage;
    final own = (await source.toByteData())!.buffer.asUint32List();
    for (var frame = 0; frame < 16; frame++) {
      final left = frame % 4 * _side, top = frame ~/ 4 * _side;
      final place = Flut5FrameSheet.shared.placeOf(
        source,
        1.0 * left,
        1.0 * top,
        1.0 * left + _side,
        1.0 * top + _side,
      )!;
      for (var y = -8; y < _side + 8; y++) {
        for (var x = -8; x < _side + 8; x++) {
          // Past the edge of the sheet its last pixels are repeated.
          final fromX = (left + x).clamp(0, source.width - 1);
          final fromY = (top + y).clamp(0, source.height - 1);
          final to = (place.y.toInt() + y) * all.width + place.x.toInt() + x;
          expect(
            copies[to],
            own[fromY * source.width + fromX],
            reason: 'pixel $x, $y of frame $frame',
          );
        }
      }
    }
  });

  test('a sketch has them in a mesh from its fourth frame on', () {
    final sketch = _Sketch(
      (e, step) => grid(e, (i) => _drawFrame(e, sheet, i, 20)),
    );
    expect(
      [for (var step = 0; step < 3; step++) sketch.calls()],
      [
        contains(#drawImageRect),
        contains(#drawImageRect),
        contains(#drawImageRect),
      ],
    );
    expect(sketch.calls(), [#drawVertices]);
  });

  test('all steps of an animation are there when the first one is drawn', () {
    final sketch = _Sketch(
      (e, step) => grid(e, (i) => _drawFrame(e, sheet, step ~/ 5, 20)),
    );
    for (var step = 0; step < 4; step++) {
      sketch.calls();
    }
    final first = Flut5FrameSheet.shared.image;
    for (var step = 4; step < 80; step++) {
      expect(sketch.calls(), [#drawVertices], reason: 'step $step');
    }
    expect(Flut5FrameSheet.shared.image, same(first));
  });

  test('more images than a call has room for take one call', () {
    final files = [for (var i = 0; i < 20; i++) _sheet(1, 1, hue: i * 17)];
    final sketch = _Sketch(
      (e, step) => grid(e, (i) => _drawFrame(e, files[i % 20], 0, 20)),
    );
    expect(sketch.calls().length, greaterThan(1));
    for (var step = 1; step < 4; step++) {
      sketch.calls();
    }
    for (var step = 4; step < 1300; step++) {
      expect(sketch.calls(), [#drawVertices], reason: 'step $step');
    }
  });

  test('images that are new in every frame get no sheet', () {
    var counted = 0;
    for (var step = 0; step < 200; step++) {
      final image = _sheet(2, 2, hue: step).uiImage;
      final place = Flut5FrameSheet.shared.placeOf(image, 0, 0, 16, 16);
      expect(place, isNull);
      // A sketch looks for a mesh again if this is so, which takes time.
      if (Flut5FrameSheet.shared.isAboutToChange) counted++;
      Flut5FrameSheet.shared.noteFrameEnded((_) {});
      Flut5FrameSheet.shared.forget(image);
      image.dispose();
    }
    expect(Flut5FrameSheet.shared.image, isNull);
    expect(counted, lessThan(20));
  });

  test('it lets go of images that are gone', () {
    for (var round = 0; round < 40; round++) {
      final gone = _sheet(2, 2, hue: round * 9);
      final sketch = _Sketch(
        (e, step) => grid(e, (i) => _drawFrame(e, gone, i, 20)),
      );
      for (var step = 0; step < 3; step++) {
        sketch.calls();
      }
      gone.dispose();
    }
    expect(Flut5FrameSheet.shared.debugImageCount, 0);
  });

  test('images nobody disposes of can still be collected', () async {
    final sheet = Flut5FrameSheet();
    // Draws a new image in two frames, as if there were more to come.
    WeakReference<ui.Image> drawNewImage(int hue) {
      final image = _sheet(2, 2, hue: hue).uiImage;
      for (var frame = 0; frame < 2; frame++) {
        sheet.placeOf(image, 0, 0, 16, 16);
        sheet.noteFrameEnded((last) => last.dispose());
      }
      return WeakReference(image);
    }

    final images = [for (var i = 0; i < 40; i++) drawNewImage(i)];
    expect(sheet.image, isNotNull);
    await _collectGarbage(() => images.every((image) => image.target == null));
    final left = images.where((image) => image.target != null).length;
    expect(left, 0);
    sheet.clear();
  });

  test('nothing is kept of images whose parts are too large for it', () {
    final sheet = Flut5FrameSheet();
    final image = _sheet(20, 20).uiImage;
    expect(sheet.placeOf(image, 0, 0, 300, 300), isNull);
    expect(sheet.debugImageCount, 0);
  });

  test('it takes images up to 64 MB', () {
    final sheet = Flut5FrameSheet();
    // 16 MB each.
    final images = [for (var i = 0; i < 6; i++) _sheet(128, 128, hue: i)];
    int placesFound() => images
        .where((image) => sheet.placeOf(image.uiImage, 0, 0, 16, 16) != null)
        .length;
    for (var step = 0; step < 4; step++) {
      placesFound();
      sheet.noteFrameEnded((last) => last.dispose());
    }
    expect(placesFound(), 4);
    for (final image in images) {
      image.dispose();
    }
    sheet.clear();
  });

  test('it is not taken for unused before it was there', () {
    final frames = Flut5FrameSheet();
    void endFrame() => frames.noteFrameEnded((last) => last.dispose());
    for (var step = 0; step < 1000; step++) {
      endFrame();
    }
    for (var step = 0; step < 2; step++) {
      frames.placeOf(sheet.uiImage, 0, 0, 16, 16);
      endFrame();
    }
    expect(frames.image, isNotNull);
    // Another sketch may end its frame before the next one draws from it.
    endFrame();
    expect(frames.image, isNotNull);
    frames.clear();
  });

  test('it goes once nothing is drawn from it, and comes back', () {
    final sketch = _Sketch((e, step) {
      if (step < 10 || step > 700) {
        grid(e, (i) => _drawFrame(e, sheet, i, 20));
      }
    });
    for (var step = 0; step < 10; step++) {
      sketch.calls();
    }
    final first = Flut5FrameSheet.shared.image!;
    for (var step = 10; step < 700; step++) {
      sketch.calls();
    }
    expect(Flut5FrameSheet.shared.image, isNull);
    expect(first.debugDisposed, isTrue);
    expect(Flut5FrameSheet.shared.debugImageCount, 0);
    for (var step = 700; step < 705; step++) {
      sketch.calls();
    }
    expect(sketch.calls(), [#drawVertices]);
  });

  testWidgets('it goes with the last canvas', (tester) async {
    Widget page(int canvases) => Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        children: [
          for (var i = 0; i < canvases; i++)
            Expanded(
              key: ValueKey(i),
              child: Flut5Canvas(sketch: _Empty()),
            ),
        ],
      ),
    );
    await tester.pumpWidget(page(2));
    for (var frame = 0; frame < 4; frame++) {
      Flut5FrameSheet.shared
        ..placeOf(sheet.uiImage, 0, 0, 16, 16)
        ..noteFrameEnded((last) => last.dispose());
    }
    final image = Flut5FrameSheet.shared.image!;
    await tester.pumpWidget(page(1));
    expect(Flut5FrameSheet.shared.image, same(image));
    await tester.pumpWidget(page(0));
    expect(Flut5FrameSheet.shared.image, isNull);
    expect(image.debugDisposed, isTrue);
  });

  test(
    'a sheet has room for the largest frames, and never grows without end',
    () {
      final sheet = Flut5FrameSheet();
      final images = [for (var i = 0; i < 12; i++) _sheet(16, 16, hue: i)];
      var made = 0;
      for (var step = 0; step < 3000; step++) {
        final before = sheet.image;
        for (final image in images.take(1 + step ~/ 200)) {
          sheet.placeOf(image.uiImage, 0, 0, 256, 256);
        }
        sheet.noteFrameEnded((last) => last.dispose());
        if (!identical(sheet.image, before)) made++;
      }
      expect((sheet.image!.width, sheet.image!.height), (2048, 1024));
      expect(made, inInclusiveRange(2, 13));
      sheet.clear();
    },
  );
}

/// Makes garbage until [isDone], or for as long as that may take.
Future<void> _collectGarbage(bool Function() isDone) async {
  for (var round = 0; round < 400 && !isDone(); round++) {
    final garbage = [for (var i = 0; i < 40; i++) Uint8List(1 << 18)];
    garbage.first[0] = round;
    await Future<void>.delayed(Duration.zero);
  }
}

class _Empty() extends Flut5Sketch {
  @override
  void setup() {}

  @override
  void draw() {}
}

extension on Flut5Engine {
  void apply(void Function(Flut5Engine e) draw) => draw(this);
}

/// Notes what is drawn on it, except for the background.
class _RecordingCanvas() implements Canvas {
  final List<Symbol> draws = [];
  int _saves = 1;

  @override
  Float64List getTransform() => Matrix4.identity().storage;

  @override
  int getSaveCount() => _saves;

  @override
  void save() => _saves++;

  @override
  void restore() => _saves--;

  @override
  void noSuchMethod(Invocation invocation) {
    final name = invocation.memberName;
    if (name != #drawColor && '$name'.contains('draw')) draws.add(name);
  }
}
