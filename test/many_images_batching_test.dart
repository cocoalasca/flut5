// Sketches that draw from many different images: which of them share a call,
// that every image still comes after all it shares a pixel with, and that the
// picture is the one of the images drawn one by one. Run it with
// `--platform chrome` too, also with `--wasm`.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_join_tally.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const int _width = 320;
const int _height = 240;

/// The side of every test image, in its own pixels.
const int _imageSide = 16;

/// One `image()` call: which image, and where its top left corner and its
/// side are.
final class _Placed(
  final int kind,
  final double x,
  final double y, [
  final double side = 16,
]);

/// An image of a colour of its own that lets a third of what is beneath show,
/// so that the order of any two shows, with a mark that tells its corners
/// apart.
ui.Image _testImage(int kind) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, _imageSide.toDouble(), _imageSide.toDouble()),
    Paint()
      ..color = Color.fromARGB(
        170,
        (kind * 67) & 255,
        (kind * 131) & 255,
        (255 - kind * 29) & 255,
      ),
  );
  canvas.drawRect(
    const Rect.fromLTWH(2, 2, 5, 3),
    Paint()..color = const Color(0xFFFFFFFF),
  );
  final picture = recorder.endRecording();
  final image = picture.toImageSync(_imageSide, _imageSide);
  picture.dispose();
  return image;
}

/// Queues [sketch]. With [onPixels] the frame is shown on the pixels of a
/// screen of [pixelRatio] and nowhere else.
List<Flut5RenderItem> _queue(
  Flut5RenderQueue queue,
  List<ui.Image> images,
  List<_Placed> sketch, {
  bool onPixels = true,
  double pixelRatio = 1,
}) {
  queue
    ..pixelRatio = pixelRatio
    ..liesOnScreenPixels = onPixels
    ..trailKeepsScreenPixels = onPixels;
  for (final placed in sketch) {
    queue.appendImage(
      images[placed.kind],
      Rect.fromLTWH(0, 0, _imageSide.toDouble(), _imageSide.toDouble()),
      Rect.fromLTWH(placed.x, placed.y, placed.side, placed.side),
      BlendMode.srcOver,
    );
  }
  queue.flushPending();
  return queue.items;
}

/// The top left corners of the images in the order [items] draws them.
List<(double, double)> _cornersAsDrawn(List<Flut5RenderItem> items) => [
  for (final item in items)
    if (item is ImageAtlasRenderItem)
      for (var i = 0; i < item.transforms.length; i += 4)
        (item.transforms[i + 2], item.transforms[i + 3])
    else if (item is ImageRenderItem)
      (item.dst.left, item.dst.top),
];

/// Expects any two images of [sketch] that come closer than [clearance], or
/// touch the same pixel of a screen of [pixelRatio] when there is none, to be
/// drawn in the order the sketch has them.
void _expectInOrder(
  List<_Placed> sketch,
  List<Flut5RenderItem> items, {
  double pixelRatio = 1,
  double? clearance,
}) {
  final corners = _cornersAsDrawn(items);
  expect(corners, hasLength(sketch.length));
  final turns = List<int>.filled(sketch.length, -1);
  for (var turn = 0; turn < corners.length; turn++) {
    final (x, y) = corners[turn];
    // The transforms are float32.
    final index = sketch.indexWhere(
      (placed) => (placed.x - x).abs() < 1e-3 && (placed.y - y).abs() < 1e-3,
    );
    expect(index, isNot(-1));
    expect(turns[index], -1, reason: 'drawn twice');
    turns[index] = turn;
  }
  (double, double) reach(double start, double side) => clearance == null
      ? (
          (start * pixelRatio + 1 / 256).floorToDouble(),
          ((start + side) * pixelRatio - 1 / 256).ceilToDouble(),
        )
      : (start - clearance / 2, start + side + clearance / 2);
  bool meets((double, double) a, (double, double) b) =>
      a.$1 < b.$2 && b.$1 < a.$2;
  for (var later = 0; later < sketch.length; later++) {
    final b = sketch[later];
    for (var earlier = 0; earlier < later; earlier++) {
      final a = sketch[earlier];
      if (meets(reach(a.x, a.side), reach(b.x, b.side)) &&
          meets(reach(a.y, a.side), reach(b.y, b.side))) {
        expect(turns[earlier], lessThan(turns[later]));
      }
    }
  }
}

Future<Uint8List> _pixels(void Function(Canvas canvas) draw) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawColor(const Color(0xFFFFFFFF), BlendMode.src);
  draw(canvas);
  final picture = recorder.endRecording();
  final image = await picture.toImage(_width, _height);
  picture.dispose();
  final bytes = (await image.toByteData())!.buffer.asUint8List();
  image.dispose();
  return bytes;
}

/// A map of touching tiles, [columns] by [rows], from [kinds] images.
List<_Placed> _tileMap(
  int columns,
  int rows,
  int kinds, {
  double side = 16,
  double left = 0,
}) => [
  for (var row = 0; row < rows; row++)
    for (var column = 0; column < columns; column++)
      _Placed(
        (column * 7 + row * 3) % kinds,
        left + column * side,
        row * side,
        side,
      ),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<ui.Image> images;
  late Flut5RenderQueue queue;
  setUp(() {
    images = List.generate(120, _testImage);
    queue = Flut5RenderQueue();
  });
  tearDown(() {
    queue.clear();
    for (final image in images) {
      image.dispose();
    }
  });

  group('which images share a call', () {
    test('a hundred images taken in turn take a call each', () {
      final sketch = [
        for (var i = 0; i < 600; i++)
          _Placed(i % 100, (i % 30) * 20.0, (i ~/ 30) * 20.0),
      ];
      final items = _queue(queue, images, sketch);
      expect(items, hasLength(100));
      expect(items, everyElement(isA<ImageAtlasRenderItem>()));
      _expectInOrder(sketch, items);
    });

    test('touching tiles on the pixels of the screen share calls', () {
      final sketch = _tileMap(20, 15, 11);
      final items = _queue(queue, images, sketch);
      expect(items, hasLength(11));
      _expectInOrder(sketch, items);
    });

    test('touching tiles keep their order where a frame is shown scaled', () {
      final sketch = _tileMap(20, 15, 11);
      final items = _queue(queue, images, sketch, onPixels: false);
      expect(items.length, greaterThan(11));
      _expectInOrder(sketch, items, clearance: 2);
    });

    test('turned images keep clear of their neighbours', () {
      final engine = Flut5Engine();
      engine.renderQueue
        ..liesOnScreenPixels = true
        ..trailKeepsScreenPixels = true;
      const square = Rect.fromLTWH(0, 0, 16, 16);
      // A quarter turn puts each exactly beside the one before it.
      for (var i = 0; i < 6; i++) {
        engine
          ..push()
          ..translate(40 + i * 16.0, 40)
          ..rotate(math.pi / 2);
        engine.renderQueue.appendImage(
          images[i % 2],
          square,
          square,
          BlendMode.srcOver,
        );
        engine.pop();
      }
      engine.renderQueue.flushPending();
      expect(engine.renderQueue.items, hasLength(6));
    });

    test('images that always overlap are drawn one by one', () {
      final sketch = [
        for (var i = 0; i < 90; i++) _Placed(i % 45, 10 + i * 0.5, 10),
      ];
      final items = _queue(queue, images, sketch);
      expect(items, hasLength(90));
      _expectInOrder(sketch, items);
    });

    test('batching comes back after a rest', () {
      // Nothing can join, so batching rests after a stretch of tries.
      final apart = [
        for (var i = 0; i < Flut5JoinTally.stretchLength + 10; i++)
          _Placed(i % 2, 10 + i * 0.01, 10),
      ];
      _queue(queue, images, apart);
      queue.clear();
      final sketch = _tileMap(20, 15, 11);
      expect(_queue(queue, images, sketch), hasLength(sketch.length));
      var frames = 1;
      while (_restarted(queue, images, sketch) > 11) {
        expect(++frames, lessThan(200));
      }
    });
  });

  group('every image comes after all it shares a pixel with', () {
    for (final pixelRatio in const [1.0, 1.5, 2.0, 3.0]) {
      test('on a screen of $pixelRatio pixels a point', () {
        final random = math.Random(7);
        for (var round = 0; round < 12; round++) {
          final sketch = [
            for (var i = 0; i < 260; i++)
              _Placed(
                random.nextInt(60),
                random.nextDouble() * 300,
                random.nextDouble() * 220,
                8 + random.nextInt(24).toDouble(),
              ),
          ];
          final items = _queue(queue, images, sketch, pixelRatio: pixelRatio);
          expect(items.length, lessThan(sketch.length));
          _expectInOrder(sketch, items, pixelRatio: pixelRatio);
          queue.clear();
        }
      });
    }

    test('in a map whose tiles meet between two pixels', () {
      for (final (side, left) in const [(15.37, 0.0), (16.0, 0.4)]) {
        final sketch = _tileMap(18, 12, 9, side: side, left: left);
        final items = _queue(queue, images, sketch);
        _expectInOrder(sketch, items);
        queue.clear();
      }
    });
  });

  test('the picture is the one of the images drawn one by one', () async {
    final random = math.Random(3);
    for (var round = 0; round < 6; round++) {
      // Whole pixels and no scaling, where a batch and a single image give
      // the same edges: only the order could tell the pictures apart.
      final sketch = [
        for (var i = 0; i < 400; i++)
          _Placed(
            random.nextInt(50),
            random.nextInt(_width - 16).toDouble(),
            random.nextInt(_height - 16).toDouble(),
          ),
        ..._tileMap(20, 6, 40),
      ];
      final items = _queue(queue, images, sketch);
      expect(items.length, lessThan(sketch.length));
      final batched = await _pixels(queue.execute);
      final oneByOne = await _pixels((canvas) {
        final paint = Paint()..filterQuality = FilterQuality.medium;
        for (final placed in sketch) {
          canvas.drawImageRect(
            images[placed.kind],
            Rect.fromLTWH(0, 0, _imageSide.toDouble(), _imageSide.toDouble()),
            Rect.fromLTWH(placed.x, placed.y, placed.side, placed.side),
            paint,
          );
        }
      });
      var worst = 0;
      for (var i = 0; i < batched.length; i++) {
        worst = math.max(worst, (batched[i] - oneByOne[i]).abs());
      }
      expect(worst, lessThanOrEqualTo(kIsWeb ? 1 : 0));
      queue.clear();
    }
  });
}

/// Queues [sketch] as a new frame and returns how many calls it takes.
int _restarted(
  Flut5RenderQueue queue,
  List<ui.Image> images,
  List<_Placed> sketch,
) {
  queue.clear();
  return _queue(queue, images, sketch).length;
}
