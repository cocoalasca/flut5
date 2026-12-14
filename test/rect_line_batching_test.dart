// Plain upright rects that change colour from one to the next: by the web's
// rules they join the line batches, as thick lines with flat ends. Checks
// which rects share a call, that every rect still comes after all it shares
// a pixel with, and that the picture is the one the rects gave before. Run
// it with `--platform chrome` too, also with `--wasm`.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flut5/flut5.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const int _width = 320;
const int _height = 240;

typedef _Scene = void Function(Flut5Engine e, void Function() drawn);

/// Where a frame is shown, as the painter tells the queue.
enum _Shown() {
  /// On a canvas that is scaled, turned or between the screen's pixels.
  offPixels,

  /// On the screen's pixels, and in a trail stored with the same.
  onPixels,

  /// On the screen's pixels, and in a trail stored coarser if it joins one.
  onPixelsWithCoarserTrail,
}

final class _Drawing(final Uint8List pixels, final List<Flut5RenderItem> items);

/// Draws [scene] and returns its pixels and its items. With [oneByOne] every
/// element is closed off as soon as it is drawn; without [rectsJoinLines]
/// rects are queued the way they were before they could.
Future<_Drawing> _draw(
  _Scene scene, {
  bool oneByOne = false,
  bool rectsJoinLines = true,
  _Shown shown = _Shown.onPixels,
  double pixelRatio = 1,
}) async {
  Flut5RenderQueue.debugRectsJoinLines = rectsJoinLines ? null : false;
  final e = Flut5Engine()..devicePixelRatio = pixelRatio;
  e.renderQueue
    ..liesOnScreenPixels = shown != _Shown.offPixels
    ..trailKeepsScreenPixels = shown == _Shown.onPixels;
  try {
    scene(e, oneByOne ? e.renderQueue.flushPending : () {});
    e.renderQueue.flushPending();
  } finally {
    Flut5RenderQueue.debugRectsJoinLines = null;
  }
  final items = e.renderQueue.items;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawColor(const Color(0xFFFFFFFF), BlendMode.src);
  canvas.scale(pixelRatio);
  e.renderQueue.execute(canvas);
  final picture = recorder.endRecording();
  final image = await picture.toImage(
    (_width * pixelRatio).round(),
    (_height * pixelRatio).round(),
  );
  picture.dispose();
  final bytes = (await image.toByteData())!.buffer.asUint8List();
  image.dispose();
  return _Drawing(bytes, items);
}

/// How far a channel may be off a picture of the same rects drawn as plain
/// rects. A rect and the line that stands for it are worked out from
/// different numbers (two edges against a middle and a width), which can
/// round an edge pixel one shade the other way in a browser. The software
/// renderer of `flutter test` fills a line as a path instead, some shades
/// off a rect where an edge crosses a pixel, and further where the rect is
/// only a pixel or two wide ([_thinRects]). There the order is checked
/// against lines ([_expectDrawnInOrder]).
const int _shadeTolerance = kIsWeb ? 1 : 8;
const int _thinRects = kIsWeb ? 1 : 32;

void _expectSamePixels(
  Uint8List pixels,
  Uint8List expected, {
  int tolerance = _shadeTolerance,
}) {
  expect(pixels.length, expected.length);
  var worst = 0;
  for (var offset = 0; offset < expected.length; offset++) {
    worst = math.max(worst, (pixels[offset] - expected[offset]).abs());
  }
  expect(worst, lessThanOrEqualTo(tolerance));
}

/// Expects [scene] to give the picture it gave before rects could join the
/// line batches, and returns the items it takes now.
///
/// With [alsoOneByOne] the picture also has to be the one of every element
/// drawn by itself. That only holds for a scene in which no two shapes of
/// one colour follow each other: those have always been drawn together, in
/// one path where they touch.
Future<List<Flut5RenderItem>> _expectSamePicture(
  _Scene scene, {
  bool alsoOneByOne = false,
  _Shown shown = _Shown.onPixels,
  double pixelRatio = 1,
  int tolerance = _shadeTolerance,
}) async {
  final batched = await _draw(scene, shown: shown, pixelRatio: pixelRatio);
  final before = await _draw(
    scene,
    shown: shown,
    pixelRatio: pixelRatio,
    rectsJoinLines: false,
  );
  _expectSamePixels(batched.pixels, before.pixels, tolerance: tolerance);
  if (alsoOneByOne) {
    final apart = await _draw(
      scene,
      shown: shown,
      pixelRatio: pixelRatio,
      oneByOne: true,
    );
    _expectSamePixels(batched.pixels, apart.pixels, tolerance: tolerance);
  }
  return batched.items;
}

/// The picture of [sketch] drawn rect by rect in the order it has them, on
/// a screen of [pixelRatio].
///
/// In a browser each is the `drawRect` it has always been. The software
/// renderer of `flutter test` fills lines by another route than rects
/// ([_shadeTolerance]), so there each rect of which [isLine] says so is the
/// line the batches draw, alone in its call: only the order is left to tell
/// the pictures apart.
Future<Uint8List> _oneByOne(
  List<_Box> sketch,
  List<bool> isLine, {
  double pixelRatio = 1,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawColor(const Color(0xFFFFFFFF), BlendMode.src);
  canvas.scale(pixelRatio);
  for (final (i, box) in sketch.indexed) {
    final width = box.right - box.left, height = box.bottom - box.top;
    final colour = Color(box.argb);
    if (kIsWeb || !isLine[i]) {
      canvas.drawRect(
        Rect.fromLTRB(box.left, box.top, box.right, box.bottom),
        Paint()..color = colour,
      );
      continue;
    }
    final lengthwise = width >= height;
    final middleX = (box.left + box.right) / 2;
    final middleY = (box.top + box.bottom) / 2;
    canvas.drawRawPoints(
      ui.PointMode.lines,
      Float32List.fromList(
        lengthwise
            ? [box.left, middleY, box.right, middleY]
            : [middleX, box.top, middleX, box.bottom],
      ),
      Paint()
        ..color = colour
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.butt
        ..strokeWidth = lengthwise ? height : width,
    );
  }
  final picture = recorder.endRecording();
  final image = await picture.toImage(
    (_width * pixelRatio).round(),
    (_height * pixelRatio).round(),
  );
  picture.dispose();
  final bytes = (await image.toByteData())!.buffer.asUint8List();
  image.dispose();
  return bytes;
}

/// Expects [scene], which draws nothing but the rects it notes in [sketch],
/// to give the picture of those drawn one by one in that order, to a shade.
Future<void> _expectDrawnInOrder(
  _Scene scene,
  List<_Box> sketch, {
  _Shown shown = _Shown.onPixels,
  double pixelRatio = 1,
}) async {
  final batched = await _draw(scene, shown: shown, pixelRatio: pixelRatio);
  final drawn = _boxesOf(batched.items);
  final apart = await _oneByOne(sketch, [
    for (final place in _placesOf(sketch, drawn)) drawn[place].isLine,
  ], pixelRatio: pixelRatio);
  _expectSamePixels(batched.pixels, apart, tolerance: 1);
}

final class _Box(
  final double left,
  final double top,
  final double right,
  final double bottom,
  final int argb, {

  /// Whether it is drawn as a line, among others in one call.
  final bool isLine = false,
});

/// Every rect in [items], in the order it is drawn.
List<_Box> _boxesOf(List<Flut5RenderItem> items) {
  final boxes = <_Box>[];
  for (final item in items) {
    if (item is RectRenderItem && item.rrect == null) {
      final rect = item.rect;
      final argb = item.fillPaint!.color.toARGB32();
      boxes.add(_Box(rect.left, rect.top, rect.right, rect.bottom, argb));
    } else if (item is RectRunRenderItem) {
      final argb = item.strokePaint.color.toARGB32();
      final half = item.strokePaint.strokeWidth / 2;
      final points = item.points;
      if (item.mode == ui.PointMode.points) {
        for (var i = 0; i + 1 < points.length; i += 2) {
          final x = points[i], y = points[i + 1];
          boxes.add(_Box(x - half, y - half, x + half, y + half, argb));
        }
        continue;
      }
      for (var i = 0; i + 3 < points.length; i += 4) {
        final x1 = points[i], y1 = points[i + 1];
        final x2 = points[i + 2], y2 = points[i + 3];
        boxes.add(
          y1 == y2
              ? _Box(x1, y1 - half, x2, y1 + half, argb, isLine: true)
              : _Box(x1 - half, y1, x1 + half, y2, argb, isLine: true),
        );
      }
    }
  }
  return boxes;
}

/// Where in [drawn] each rect of [sketch] is drawn. Expects every one to be
/// there, and nothing else.
List<int> _placesOf(List<_Box> sketch, List<_Box> drawn) {
  expect(drawn.length, sketch.length);
  final placeOf = List<int>.filled(sketch.length, -1);
  final taken = List<bool>.filled(drawn.length, false);
  bool isClose(double a, double b) => (a - b).abs() < 1e-3;
  for (var i = 0; i < sketch.length; i++) {
    final wanted = sketch[i];
    for (var place = 0; place < drawn.length; place++) {
      final box = drawn[place];
      if (taken[place] ||
          box.argb != wanted.argb ||
          !isClose(box.left, wanted.left) ||
          !isClose(box.top, wanted.top) ||
          !isClose(box.right, wanted.right) ||
          !isClose(box.bottom, wanted.bottom)) {
        continue;
      }
      placeOf[i] = place;
      taken[place] = true;
      break;
    }
    expect(placeOf[i], isNot(-1), reason: 'rect $i is not drawn');
  }
  return placeOf;
}

/// How far into a pixel an edge may reach and still count as on the line
/// before it: what the queue allows. Less than a 256th of a rect's colour
/// ends up in that pixel, under half a shade.
const double _onPixelEdge = 1 / 256;

/// Counts the pairs of rects of different colours in [sketch] that have a
/// pixel in common on a screen of [pixelRatio], and expects each to be drawn
/// in [drawn] in the order the sketch has them.
int _expectSharedPixelsInOrder(
  List<_Box> sketch,
  List<_Box> drawn, {
  double pixelRatio = 1,
}) {
  final placeOf = _placesOf(sketch, drawn);
  // The pixels a rect touches, from the first to one past the last.
  int firstPixel(double edge) => (edge * pixelRatio + _onPixelEdge).floor();
  int pastLastPixel(double edge) => (edge * pixelRatio - _onPixelEdge).ceil();
  var sharing = 0;
  for (var first = 0; first < sketch.length; first++) {
    for (var second = first + 1; second < sketch.length; second++) {
      final a = sketch[first], b = sketch[second];
      if (a.argb == b.argb) continue;
      if (firstPixel(a.left) >= pastLastPixel(b.right) ||
          firstPixel(b.left) >= pastLastPixel(a.right) ||
          firstPixel(a.top) >= pastLastPixel(b.bottom) ||
          firstPixel(b.top) >= pastLastPixel(a.bottom)) {
        continue;
      }
      sharing++;
      expect(
        placeOf[first],
        lessThan(placeOf[second]),
        reason: 'rect $second shares a pixel with rect $first',
      );
    }
  }
  return sharing;
}

const List<Color> _colours = [
  Color(0xFFEF476F),
  Color(0xFFFFD166),
  Color(0xFF06D6A0),
  Color(0xFF118AB2),
];

const List<Color> _seeThroughColours = [
  Color(0x80EF476F),
  Color(0xB3FFD166),
  Color(0x4006D6A0),
  Color(0xE6118AB2),
];

/// A grid of cells that touch, in four colours of which no two neighbours
/// share one, also from the end of a row to the start of the next. The
/// cells come one by one, each a fill run of its own.
_Scene _grid(
  double cellWidth,
  double cellHeight, {
  double gap = 0,
  List<_Box>? sketch,
  int columns = 24,
  int rows = 16,
}) => (e, drawn) {
  sketch?.clear();
  e.noStroke();
  for (var row = 0; row < rows; row++) {
    for (var column = 0; column < columns; column++) {
      _rect(
        e,
        sketch ?? [],
        _colours[(column + 2 * row) % 4],
        column * cellWidth,
        row * cellHeight,
        cellWidth - gap,
        cellHeight - gap,
      );
      drawn();
    }
  }
};

/// Draws a plain rect of [colour] on [e] and notes it in [sketch].
void _rect(
  Flut5Engine e,
  List<_Box> sketch,
  Color colour,
  double left,
  double top,
  double width,
  double height,
) {
  e.fill(colour);
  e.rect(left, top, width, height);
  sketch.add(_Box(left, top, left + width, top + height, colour.toARGB32()));
}

const int _gridCells = 24 * 16;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => Flut5RenderQueue.debugWebBatching = true);
  tearDown(() => Flut5RenderQueue.debugWebBatching = null);

  group('The cells of a grid', () {
    test('on whole pixels share one call per colour', () async {
      final sketch = <_Box>[];
      final items = await _expectSamePicture(
        alsoOneByOne: true,
        tolerance: 0,
        _grid(10, 10, sketch: sketch),
      );
      // One call each before.
      expect(items, hasLength(4));
      expect(items, everyElement(isA<RectRunRenderItem>()));
      _expectSharedPixelsInOrder(sketch, _boxesOf(items));
    });

    test('that are not square do as well', () async {
      final items = await _expectSamePicture(tolerance: 0, _grid(13, 6));
      expect(items, hasLength(4));
      final tall = await _expectSamePicture(tolerance: 0, _grid(5, 14));
      expect(tall, hasLength(4));
    });

    test('on whole pixels of a finer screen share calls too', () async {
      for (final (pixelRatio, cell) in [(2.0, 7.5), (1.5, 10.0), (1.25, 8.0)]) {
        final items = await _expectSamePicture(
          tolerance: 0,
          pixelRatio: pixelRatio,
          _grid(cell, cell),
        );
        expect(items, hasLength(4), reason: 'at $pixelRatio');
      }
    });

    test('a hair off the pixels count as on them', () async {
      // 6.4 times a whole number is rarely a whole number of pixels to the
      // last digit.
      final items = await _expectSamePicture(pixelRatio: 1.25, _grid(6.4, 6.4));
      expect(items, hasLength(4));
    });

    test('that end between pixels keep the order they share them in', () async {
      for (final (pixelRatio, cell) in [
        (1.0, 10.3),
        (1.25, 10.0),
        (2.0, 7.3),
      ]) {
        final sketch = <_Box>[];
        final scene = _grid(cell, cell, sketch: sketch);
        final items = await _expectSamePicture(
          alsoOneByOne: true,
          pixelRatio: pixelRatio,
          scene,
        );
        final sharing = _expectSharedPixelsInOrder(
          sketch,
          _boxesOf(items),
          pixelRatio: pixelRatio,
        );
        expect(sharing, greaterThan(_gridCells), reason: 'at $pixelRatio');
        await _expectDrawnInOrder(scene, sketch, pixelRatio: pixelRatio);
      }
    });

    test('with a gap between them share calls wherever they end', () async {
      final sketch = <_Box>[];
      final scene = _grid(10.3, 9.7, gap: 1.6, sketch: sketch);
      final items = await _expectSamePicture(alsoOneByOne: true, scene);
      expect(items, hasLength(4));
      expect(_expectSharedPixelsInOrder(sketch, _boxesOf(items)), 0);
      await _expectDrawnInOrder(scene, sketch);
    });

    test('off the pixels of the screen keep their distance', () async {
      final touching = await _expectSamePicture(
        shown: _Shown.offPixels,
        _grid(10, 10),
      );
      expect(touching.length, greaterThan(_gridCells ~/ 2));
      // Three pixels between two: the clearance of every other shape.
      final apart = await _expectSamePicture(
        shown: _Shown.offPixels,
        _grid(10, 10, gap: 3),
      );
      expect(apart, hasLength(4));
    });

    test('keep their distance in a frame that joins a coarser trail', () async {
      _Scene behind(Color? background) => (e, drawn) {
        if (background != null) e.background(background);
        _grid(10, 10)(e, drawn);
      };
      const shown = _Shown.onPixelsWithCoarserTrail;
      // No background, or one that lets the trail through: the frame is
      // stored, where cells that touch share pixels.
      for (final background in [null, const Color(0x40101820)]) {
        final items = await _expectSamePicture(
          shown: shown,
          behind(background),
        );
        expect(items.length, greaterThan(_gridCells ~/ 2));
      }
      // A background that covers the canvas ends the trail.
      final items = await _expectSamePicture(
        shown: shown,
        behind(const Color(0xFF101820)),
      );
      expect(items.whereType<RectRunRenderItem>(), hasLength(4));
      // Stored with the pixels of the screen, the trail changes nothing.
      final stored = await _expectSamePicture(behind(const Color(0x40101820)));
      expect(stored.whereType<RectRunRenderItem>(), hasLength(4));
    });

    test(
      'under a translation and a scale are placed where they land',
      () async {
        final items = await _expectSamePicture(tolerance: 0, (e, drawn) {
          e.translate(3, 5);
          e.scale(2);
          _grid(5, 5, columns: 20, rows: 12)(e, drawn);
        });
        expect(items, hasLength(4));
        final between = await _expectSamePicture((e, drawn) {
          e.translate(3.4, 5.7);
          _grid(10, 10, columns: 20, rows: 12)(e, drawn);
        });
        expect(between.length, greaterThan(100));
      },
    );

    test('cover what their run says it covers', () async {
      final drawing = await _draw(_grid(10, 10));
      for (final item in drawing.items) {
        final bounds = (item as RectRunRenderItem).bounds;
        for (final box in _boxesOf([item])) {
          expect(bounds.left, lessThanOrEqualTo(box.left));
          expect(bounds.top, lessThanOrEqualTo(box.top));
          expect(bounds.right, greaterThanOrEqualTo(box.right));
          expect(bounds.bottom, greaterThanOrEqualTo(box.bottom));
        }
      }
    });
  });

  group('Rects of several colours and sizes', () {
    for (final shown in [_Shown.onPixels, _Shown.offPixels]) {
      test(
        'piled up, keep the order they were drawn in (${shown.name})',
        () async {
          final sketch = <_Box>[];
          void scene(Flut5Engine e, void Function() drawn) {
            final random = math.Random(4);
            sketch.clear();
            e.noStroke();
            var colour = 0;
            for (var i = 0; i < 700; i++) {
              // Never the colour before: see [_expectSamePicture].
              colour = (colour + 1 + random.nextInt(3)) % 4;
              _rect(
                e,
                sketch,
                _colours[colour],
                100 + random.nextDouble() * 100,
                60 + random.nextDouble() * 100,
                4.0 + random.nextDouble() * 16,
                4.0 + 5 * random.nextInt(4),
              );
              drawn();
            }
          }

          final items = await _expectSamePicture(
            alsoOneByOne: true,
            shown: shown,
            scene,
          );
          final sharing = _expectSharedPixelsInOrder(sketch, _boxesOf(items));
          expect(sharing, greaterThan(5000));
          await _expectDrawnInOrder(scene, sketch, shown: shown);
        },
      );
    }

    test('spread out, share calls by colour and width', () async {
      const count = 2000;
      final sketch = <_Box>[];
      void scene(Flut5Engine e, void Function() drawn) {
        final random = math.Random(23);
        sketch.clear();
        e.noStroke();
        var colour = 0;
        for (var i = 0; i < count; i++) {
          colour = (colour + 1 + random.nextInt(3)) % 4;
          _rect(
            e,
            sketch,
            _colours[colour],
            random.nextDouble() * _width,
            random.nextDouble() * _height,
            2.0 * (1 + random.nextInt(3)),
            3.0 * (1 + random.nextInt(2)),
          );
          drawn();
        }
      }

      final items = await _expectSamePicture(
        alsoOneByOne: true,
        tolerance: _thinRects,
        scene,
      );
      // One call each before: 2,000.
      expect(items.length, lessThan(count ~/ 2));
      _expectSharedPixelsInOrder(sketch, _boxesOf(items));
      await _expectDrawnInOrder(scene, sketch);
    });

    test('see-through, blend in the order they were drawn', () async {
      final sketch = <_Box>[];
      void scene(Flut5Engine e, void Function() drawn) {
        final random = math.Random(9);
        sketch.clear();
        e.noStroke();
        for (var i = 0; i < 900; i++) {
          _rect(
            e,
            sketch,
            _seeThroughColours[random.nextInt(4)],
            random.nextDouble() * _width,
            random.nextDouble() * _height,
            6.0 + 5 * random.nextInt(3),
            4.0 + 7 * random.nextInt(3),
          );
          drawn();
        }
      }

      await _expectSamePicture(scene);
      await _expectDrawnInOrder(scene, sketch);
    });

    test(
      'long bars and tall columns among small rects draw the same',
      () async {
        final sketch = <_Box>[];
        void scene(Flut5Engine e, void Function() drawn) {
          final random = math.Random(12);
          sketch.clear();
          e.noStroke();
          for (var i = 0; i < 240; i++) {
            final colour = _colours[i % 4];
            switch (i % 3) {
              case 0:
                _rect(e, sketch, colour, 4.3, 2.6 + i, 300, 2.5);
              case 1:
                _rect(e, sketch, colour, 6.1 + i * 1.3, 3.4, 1.75, 230);
              default:
                _rect(
                  e,
                  sketch,
                  colour,
                  random.nextDouble() * _width,
                  random.nextDouble() * _height,
                  5,
                  5,
                );
            }
            drawn();
          }
        }

        final items = await _expectSamePicture(
          alsoOneByOne: true,
          tolerance: _thinRects,
          scene,
        );
        expect(items.whereType<RectRunRenderItem>(), isNotEmpty);
        _expectSharedPixelsInOrder(sketch, _boxesOf(items));
        await _expectDrawnInOrder(scene, sketch);
      },
    );

    test('a colour of its own per rect still draws every rect', () async {
      final items = await _expectSamePicture(tolerance: 0, (e, drawn) {
        final random = math.Random(6);
        e.noStroke();
        for (var i = 0; i < 600; i++) {
          e.fill(Color(0xFF000000 | random.nextInt(0x1000000)));
          e.rect(
            random.nextDouble() * _width,
            random.nextDouble() * _height,
            6,
            9,
          );
          drawn();
        }
      });
      expect(items.length, 600);
      // Nothing to share a call with: each is the plain rect it was, and
      // none a line by itself, which a browser draws another way.
      expect(items.whereType<RectRenderItem>().length, 600);
    });

    test('far more rects than a trial of joins all get drawn', () async {
      // Past a thousand tries without a join the line batches rest, and
      // rects go out as they did before.
      final items = await _expectSamePicture(tolerance: 0, (e, drawn) {
        final random = math.Random(8);
        e.noStroke();
        for (var i = 0; i < 2600; i++) {
          e.fill(Color(0xFF000000 | (i * 6151 & 0xFFFFFF)));
          e.rect(
            random.nextDouble() * _width,
            random.nextDouble() * _height,
            7,
            4,
          );
          drawn();
        }
      });
      expect(_boxesOf(items), hasLength(2600));
    });
  });

  group('Rects among other shapes', () {
    test('lines and rects in turn keep their order', () async {
      await _expectSamePicture(alsoOneByOne: true, (e, drawn) {
        final random = math.Random(15);
        for (var i = 0; i < 900; i++) {
          final x = 80 + random.nextDouble() * 160;
          final y = 50 + random.nextDouble() * 140;
          if (random.nextInt(3) == 0) {
            e.stroke(_colours[(i + 2) % 4]);
            e.strokeWeight(1.0 + random.nextInt(3));
            e.line(x, y, x + random.nextDouble() * 30 - 15, y + 12);
          } else {
            e.noStroke();
            e.fill(_colours[i % 4]);
            e.rect(x, y, 5.0 + random.nextInt(9), 4.0 + random.nextInt(7));
          }
          drawn();
        }
      });
    });

    test('circles and rects in turn keep their order', () async {
      await _expectSamePicture(alsoOneByOne: true, (e, drawn) {
        final random = math.Random(17);
        e.noStroke();
        for (var i = 0; i < 900; i++) {
          final x = 80 + random.nextDouble() * 160;
          final y = 50 + random.nextDouble() * 140;
          e.fill(_colours[i % 4]);
          if (i ~/ 5 % 2 == 0) {
            e.circle(x, y, 8);
          } else {
            e.rect(x, y, 9, 6);
          }
          drawn();
        }
      });
    });

    test('points and rects in turn keep their order', () async {
      await _expectSamePicture(alsoOneByOne: true, (e, drawn) {
        final random = math.Random(19);
        for (var i = 0; i < 900; i++) {
          final x = 80 + random.nextDouble() * 160;
          final y = 50 + random.nextDouble() * 140;
          if (i.isEven) {
            e.stroke(_colours[(i ~/ 2 + 1) % 4]);
            e.strokeWeight(5);
            e.point(x, y);
          } else {
            e.noStroke();
            e.fill(_colours[i ~/ 2 % 4]);
            e.rect(x, y, 9, 6);
          }
          drawn();
        }
      });
    });

    test(
      'a turned rect or a rounded one between them is drawn as ever',
      () async {
        await _expectSamePicture((e, drawn) {
          final random = math.Random(21);
          e.noStroke();
          for (var i = 0; i < 600; i++) {
            final x = 20 + random.nextDouble() * 280;
            final y = 20 + random.nextDouble() * 200;
            e.fill(_colours[i % 4]);
            switch (i % 10) {
              case 3:
                e.push();
                e.translate(x, y);
                e.rotate(0.5);
                e.rect(0, 0, 12, 7);
                e.pop();
              case 7:
                e.rect(x, y, 12, 9, 3);
              default:
                e.rect(x, y, 8, 5);
            }
            drawn();
          }
        });
      },
    );

    test('a stroke on the rects keeps them out', () async {
      final drawing = await _draw((e, drawn) {
        final random = math.Random(25);
        e.stroke(const Color(0xFF000000));
        for (var i = 0; i < 40; i++) {
          e.fill(_colours[i % 4]);
          e.rect(random.nextDouble() * 300, random.nextDouble() * 220, 8, 5);
        }
      });
      expect(drawing.items.whereType<RectRunRenderItem>(), isEmpty);
    });
  });
}
