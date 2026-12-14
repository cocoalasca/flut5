// Plain circles that change colour or size from one to the next: by the
// web's rules, on Skia, they join the point batches. Checks which circles
// share a call, that every circle still comes after all it lies on, and that
// the picture is the one the circles gave before. Run it with
// `--platform chrome` too, also with `--wasm`.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flut5/flut5.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const int _width = 320;
const int _height = 240;

/// Whether a circle and a round point are one and the same draw here. Under
/// `--enable-impeller` they are not, and circles keep out of the point
/// batches.
final bool _skia = !ui.ImageFilter.isShaderFilterSupported;

typedef _Scene = void Function(Flut5Engine e, void Function() drawn);

final class _Drawing(final Uint8List pixels, final List<Flut5RenderItem> items);

/// Draws [scene] and returns its pixels and its items. With [oneByOne] every
/// element is closed off as soon as it is drawn; without [circlesJoinPoints]
/// circles are queued the way they were before they could.
Future<_Drawing> _draw(
  _Scene scene, {
  bool oneByOne = false,
  bool circlesJoinPoints = true,
}) async {
  Flut5RenderQueue.debugCirclesAsPoints = circlesJoinPoints ? null : false;
  final e = Flut5Engine();
  try {
    scene(e, oneByOne ? e.renderQueue.flushPending : () {});
    e.renderQueue.flushPending();
  } finally {
    Flut5RenderQueue.debugCirclesAsPoints = null;
  }
  final items = e.renderQueue.items;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawColor(const Color(0xFFFFFFFF), BlendMode.src);
  e.renderQueue.execute(canvas);
  final picture = recorder.endRecording();
  final image = await picture.toImage(_width, _height);
  picture.dispose();
  final bytes = (await image.toByteData())!.buffer.asUint8List();
  image.dispose();
  return _Drawing(bytes, items);
}

/// How far a channel may be off the picture compared with, on the VM. The
/// software renderer of `flutter test` gives a few edge pixels of a point a
/// shade more or less than those of a circle; circles drawn in the wrong
/// order differ by whole colours, far beyond this.
const int _vmShadeTolerance = 2;

/// How many pixels may differ in a browser, where a round point is the very
/// draw a circle is. Its renderer groups dots that reach it in one call, and
/// what else the frame holds decides how: a pixel on the edge of a dot was
/// seen to come out one shade different once more dots shared a call. That
/// every circle comes after all it lies on is checked by itself
/// ([_expectOverlapsInOrder]).
const int _webStrayPixels = 4;

void _expectSamePixels(Uint8List pixels, Uint8List expected) {
  var worst = 0;
  var differing = 0;
  for (var offset = 0; offset < expected.length; offset += 4) {
    var off = 0;
    for (var channel = 0; channel < 4; channel++) {
      off = math.max(
        off,
        (pixels[offset + channel] - expected[offset + channel]).abs(),
      );
    }
    if (off > 0) differing++;
    worst = math.max(worst, off);
  }
  if (kIsWeb) {
    expect(differing, lessThanOrEqualTo(_webStrayPixels));
  } else {
    expect(worst, lessThanOrEqualTo(_vmShadeTolerance));
  }
}

/// Expects [scene] to give the picture it gave before circles could join
/// the point batches, and returns the items it takes now.
///
/// With [alsoOneByOne] the picture also has to be the one of every element
/// drawn by itself. That only holds for a scene in which no two shapes of
/// one colour follow each other: those have always been drawn together, in
/// one path where they overlap.
Future<List<Flut5RenderItem>> _expectSamePicture(
  _Scene scene, {
  bool alsoOneByOne = false,
}) async {
  final batched = await _draw(scene);
  final before = await _draw(scene, circlesJoinPoints: false);
  _expectSamePixels(batched.pixels, before.pixels);
  if (alsoOneByOne) {
    final apart = await _draw(scene, oneByOne: true);
    _expectSamePixels(batched.pixels, apart.pixels);
  }
  return batched.items;
}

final class _Disc(
  final double x,
  final double y,
  final double radius,
  final int argb,
);

/// Every circle in [items], in the order it is drawn.
List<_Disc> _discsOf(List<Flut5RenderItem> items) {
  final discs = <_Disc>[];
  for (final item in items) {
    if (item is CircleRenderItem) {
      final argb = item.fillPaint!.color.toARGB32();
      discs.add(_Disc(item.center.dx, item.center.dy, item.radius, argb));
    } else if (item is CircleRunRenderItem) {
      final argb = item.pointPaint.color.toARGB32();
      final centres = item.centres;
      for (var i = 0; i + 1 < centres.length; i += 2) {
        discs.add(_Disc(centres[i], centres[i + 1], item.radius, argb));
      }
    }
  }
  return discs;
}

/// Counts the pairs of overlapping circles of different colours in [sketch],
/// and expects each to be drawn in [drawn] in the order the sketch has them.
int _expectOverlapsInOrder(List<_Disc> sketch, List<_Disc> drawn) {
  expect(drawn.length, sketch.length);
  final placeOf = List<int>.filled(sketch.length, -1);
  final taken = List<bool>.filled(drawn.length, false);
  for (var i = 0; i < sketch.length; i++) {
    final wanted = sketch[i];
    for (var place = 0; place < drawn.length; place++) {
      final disc = drawn[place];
      if (taken[place] ||
          disc.argb != wanted.argb ||
          disc.radius != wanted.radius ||
          (disc.x - wanted.x).abs() > 1e-3 ||
          (disc.y - wanted.y).abs() > 1e-3) {
        continue;
      }
      placeOf[i] = place;
      taken[place] = true;
      break;
    }
    expect(placeOf[i], isNot(-1), reason: 'circle $i is not drawn');
  }
  var overlapping = 0;
  for (var first = 0; first < sketch.length; first++) {
    for (var second = first + 1; second < sketch.length; second++) {
      final a = sketch[first], b = sketch[second];
      if (a.argb == b.argb) continue;
      final dx = a.x - b.x, dy = a.y - b.y, reach = a.radius + b.radius + 1;
      if (dx * dx + dy * dy >= reach * reach) continue;
      overlapping++;
      expect(
        placeOf[first],
        lessThan(placeOf[second]),
        reason: 'circle $second lies on circle $first',
      );
    }
  }
  return overlapping;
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => Flut5RenderQueue.debugWebBatching = true);
  tearDown(() => Flut5RenderQueue.debugWebBatching = null);

  group('Circles of several colours and sizes', () {
    test('spread out, they share calls by colour and size', () async {
      const count = 2000;
      final items = await _expectSamePicture(alsoOneByOne: true, (e, drawn) {
        final random = math.Random(23);
        e.noStroke();
        for (var i = 0; i < count; i++) {
          e.fill(_colours[i & 3]);
          e.circle(
            random.nextDouble() * _width,
            random.nextDouble() * _height,
            2.0 * (1 + random.nextInt(3)),
          );
          drawn();
        }
      });
      if (_skia) {
        // One call each before: 2,000.
        expect(items.length, lessThan(count ~/ 2));
      } else {
        expect(items.length, count);
      }
    });

    test('piled up, they keep the order they were drawn in', () async {
      final sketch = <_Disc>[];
      final items = await _expectSamePicture(alsoOneByOne: true, (e, drawn) {
        final random = math.Random(4);
        sketch.clear();
        e.noStroke();
        var colour = 0;
        for (var i = 0; i < 700; i++) {
          // Never the colour before: see [_expectSamePicture].
          colour = (colour + 1 + random.nextInt(3)) % 4;
          final x = 110 + random.nextDouble() * 100;
          final y = 70 + random.nextDouble() * 100;
          final diameter = 8.0 + 6 * random.nextInt(3);
          e.fill(_colours[colour]);
          e.circle(x, y, diameter);
          sketch.add(_Disc(x, y, diameter / 2, _colours[colour].toARGB32()));
          drawn();
        }
      });
      final overlapping = _expectOverlapsInOrder(sketch, _discsOf(items));
      expect(overlapping, greaterThan(10000));
      if (_skia) expect(items.length, lessThan(600));
    });

    test('spread wide, every pair that touches keeps its order', () async {
      final sketch = <_Disc>[];
      final items = await _expectSamePicture(alsoOneByOne: true, (e, drawn) {
        final random = math.Random(29);
        sketch.clear();
        e.noStroke();
        for (var i = 0; i < 3000; i++) {
          final x = random.nextDouble() * _width;
          final y = random.nextDouble() * _height;
          final diameter = 4.0 + 2 * random.nextInt(4);
          final colour = _colours[i & 3];
          e.fill(colour);
          e.circle(x, y, diameter);
          sketch.add(_Disc(x, y, diameter / 2, colour.toARGB32()));
          drawn();
        }
      });
      final overlapping = _expectOverlapsInOrder(sketch, _discsOf(items));
      expect(overlapping, greaterThan(2000));
      if (_skia) expect(items.length, lessThan(2000));
    });

    test('see-through, they blend in the order they were drawn', () async {
      await _expectSamePicture((e, drawn) {
        final random = math.Random(9);
        e.noStroke();
        for (var i = 0; i < 900; i++) {
          e.fill(_seeThroughColours[random.nextInt(4)]);
          e.circle(
            random.nextDouble() * _width,
            random.nextDouble() * _height,
            6.0 + 5 * random.nextInt(3),
          );
          drawn();
        }
      });
    });

    test('sizes that are not whole numbers batch the same', () async {
      final items = await _expectSamePicture((e, drawn) {
        final random = math.Random(31);
        const sizes = [0.5, 1.3, 2.75, 5.1, 9.999, 14.2];
        e.noStroke();
        for (var i = 0; i < 1200; i++) {
          e.fill(_colours[i % 3]);
          e.circle(
            random.nextDouble() * _width,
            random.nextDouble() * _height,
            sizes[random.nextInt(sizes.length)],
          );
          drawn();
        }
      });
      if (_skia) expect(items.length, lessThan(900));
    });

    test('a colour of its own per circle still draws every circle', () async {
      final items = await _expectSamePicture((e, drawn) {
        final random = math.Random(6);
        e.noStroke();
        for (var i = 0; i < 600; i++) {
          e.fill(Color(0xFF000000 | random.nextInt(0x1000000)));
          e.circle(
            random.nextDouble() * _width,
            random.nextDouble() * _height,
            6,
          );
          drawn();
        }
      });
      expect(items.length, 600);
      // Nothing to share a call with: each is the plain circle it was.
      expect(items.whereType<CircleRenderItem>().length, 600);
    });

    test('far more circles than a trial of joins all get drawn', () async {
      // Past a thousand tries without a join the point batches rest, and
      // circles go out as they did before.
      final items = await _expectSamePicture((e, drawn) {
        final random = math.Random(8);
        e.noStroke();
        for (var i = 0; i < 2600; i++) {
          e.fill(Color(0xFF000000 | (i * 6151 & 0xFFFFFF)));
          e.circle(
            random.nextDouble() * _width,
            random.nextDouble() * _height,
            4,
          );
          drawn();
        }
      });
      expect(items.length, 2600);
    });
  });

  group('What a circle is queued as', () {
    test('circles of one colour and size in a row are one run', () async {
      final items = await _expectSamePicture((e, drawn) {
        final random = math.Random(2);
        e.noStroke();
        e.fill(_colours[1]);
        for (var i = 0; i < 300; i++) {
          e.circle(
            random.nextDouble() * _width,
            random.nextDouble() * _height,
            6,
          );
          drawn();
        }
      });
      expect(items.length, 1);
      expect(items.single, isA<CircleRunRenderItem>());
    });

    test('a lone circle between other shapes is the circle it was', () async {
      final items = await _expectSamePicture((e, drawn) {
        e.noStroke();
        e.fill(_colours[0]);
        e.rect(20, 20, 80, 60);
        drawn();
        e.fill(_colours[1]);
        e.circle(90, 70, 50);
        drawn();
        e.fill(_colours[2]);
        e.rect(80, 60, 90, 70);
        drawn();
        e.fill(_colours[3]);
        e.circle(170, 120, 44);
        drawn();
      });
      expect(items.whereType<CircleRenderItem>().length, 2);
      expect(items.whereType<CircleRunRenderItem>(), isEmpty);
      expect(items.whereType<MultiPointRenderItem>(), isEmpty);
    });

    test('circles that came back together measure with their size', () async {
      final e = Flut5Engine();
      e.noStroke();
      for (var i = 0; i < 6; i++) {
        e.fill(_colours[i & 1]);
        e.circle(100.0 + i * 40, 100, 20);
      }
      e.renderQueue.flushPending();
      final items = e.renderQueue.items;
      if (!_skia) return;
      expect(items.length, 2);
      // A container sizes its content by these: the whole circles count.
      expect(items[0].bounds, const Rect.fromLTRB(90, 90, 270, 110));
      expect(items[1].bounds, const Rect.fromLTRB(130, 90, 310, 110));
    });

    test('the same frame drawn again takes the same items', () async {
      final e = Flut5Engine();
      List<Type> frame() {
        final random = math.Random(12);
        e.renderQueue.clear();
        e.noStroke();
        for (var i = 0; i < 400; i++) {
          e.fill(_colours[i & 3]);
          e.circle(
            random.nextDouble() * _width,
            random.nextDouble() * _height,
            4.0 + 2 * (i % 3),
          );
        }
        e.renderQueue.flushPending();
        return [for (final item in e.renderQueue.items) item.runtimeType];
      }

      final first = frame();
      expect(frame(), first);
      expect(frame(), first);
    });
  });

  group('Circles among other things', () {
    test('a point between circles stays between them', () async {
      await _expectSamePicture((e, drawn) {
        // Points first, so a batch of their paint is open when the circles
        // come: the last point lies on a circle and has to stay on top.
        e.stroke(const Color(0xFF202020));
        e.strokeWeight(18);
        e.point(60, 60);
        drawn();
        e.noStroke();
        e.fill(_colours[0]);
        e.circle(70, 66, 30);
        drawn();
        e.fill(_colours[2]);
        e.circle(84, 70, 30);
        drawn();
        e.stroke(const Color(0xFF202020));
        e.strokeWeight(18);
        e.noFill();
        e.point(80, 72);
        drawn();
        e.noStroke();
        e.fill(_colours[0]);
        e.circle(92, 80, 26);
        drawn();
      });
    });

    test('points and circles of many styles mixed at random', () async {
      await _expectSamePicture((e, drawn) {
        final random = math.Random(41);
        for (var i = 0; i < 1500; i++) {
          final x = 60 + random.nextDouble() * 200;
          final y = 40 + random.nextDouble() * 160;
          final colour = _colours[random.nextInt(4)];
          if (random.nextBool()) {
            e.noStroke();
            e.fill(colour);
            e.circle(x, y, 8.0 + 4 * random.nextInt(3));
          } else {
            e.noFill();
            e.stroke(colour);
            e.strokeWeight(6.0 + 5 * random.nextInt(2));
            e.point(x, y);
          }
          drawn();
        }
      });
    });

    test('a line drawn across circles stays where it was drawn', () async {
      await _expectSamePicture((e, drawn) {
        final random = math.Random(13);
        for (var i = 0; i < 400; i++) {
          if (i % 9 == 4) {
            e.stroke(const Color(0xFF101010));
            e.strokeWeight(5);
            e.line(
              random.nextDouble() * _width,
              random.nextDouble() * _height,
              random.nextDouble() * _width,
              random.nextDouble() * _height,
            );
          } else {
            e.noStroke();
            e.fill(_colours[random.nextInt(4)]);
            e.circle(
              random.nextDouble() * _width,
              random.nextDouble() * _height,
              20,
            );
          }
          drawn();
        }
      });
    });

    test('rects and circles of the same colours keep their order', () async {
      await _expectSamePicture((e, drawn) {
        final random = math.Random(19);
        e.noStroke();
        for (var i = 0; i < 500; i++) {
          final x = 40 + random.nextDouble() * 240;
          final y = 30 + random.nextDouble() * 180;
          // Colour changes only now and then, so runs mix both shapes.
          if (i % 3 == 0) e.fill(_colours[random.nextInt(4)]);
          if (random.nextInt(3) == 0) {
            e.rect(x, y, 22, 16);
          } else {
            e.circle(x, y, 18);
          }
          drawn();
        }
      });
    });

    test('circles of many sizes in one colour, then another', () async {
      await _expectSamePicture((e, drawn) {
        final random = math.Random(27);
        e.noStroke();
        for (var i = 0; i < 600; i++) {
          if (i % 40 == 0) e.fill(_colours[(i ~/ 40) & 3]);
          e.circle(
            random.nextDouble() * _width,
            random.nextDouble() * _height,
            3 + random.nextDouble() * 20,
          );
          drawn();
        }
      });
    });

    test('a stroked circle between plain ones stays in its place', () async {
      await _expectSamePicture((e, drawn) {
        final random = math.Random(33);
        for (var i = 0; i < 300; i++) {
          final x = 80 + random.nextDouble() * 160;
          final y = 60 + random.nextDouble() * 120;
          e.fill(_colours[random.nextInt(4)]);
          if (i % 7 == 3) {
            e.stroke(const Color(0xFF000000));
            e.strokeWeight(3);
          } else {
            e.noStroke();
          }
          e.circle(x, y, 26);
          drawn();
        }
      });
    });

    test('a change of blend mode ends what came before it', () async {
      await _expectSamePicture((e, drawn) {
        final random = math.Random(37);
        e.noStroke();
        for (var i = 0; i < 400; i++) {
          if (i % 50 == 0) {
            e.blendMode(i % 100 == 0 ? BlendMode.srcOver : BlendMode.multiply);
          }
          e.fill(_colours[random.nextInt(4)]);
          e.circle(
            80 + random.nextDouble() * 160,
            60 + random.nextDouble() * 120,
            24,
          );
          drawn();
        }
        e.blendMode(BlendMode.srcOver);
      });
    });

    test('moved and scaled evenly, they land where circles do', () async {
      await _expectSamePicture((e, drawn) {
        final random = math.Random(43);
        e.noStroke();
        e.push();
        e.translate(30, 20);
        e.scale(1.5);
        for (var i = 0; i < 500; i++) {
          e.fill(_colours[i & 3]);
          e.circle(
            random.nextDouble() * 170,
            random.nextDouble() * 130,
            4.0 + 3 * (i % 3),
          );
          drawn();
        }
        e.pop();
      });
    });

    test(
      'turned, they land where circles do',
      () async {
        await _expectSamePicture((e, drawn) {
          final random = math.Random(47);
          e.noStroke();
          e.push();
          e.translate(160, 120);
          e.rotate(0.4);
          for (var i = 0; i < 500; i++) {
            e.fill(_colours[i & 3]);
            e.circle(
              random.nextDouble() * 200 - 100,
              random.nextDouble() * 160 - 80,
              4.0 + 3 * (i % 3),
            );
            drawn();
          }
          e.pop();
        });
      },
      // The software renderer of `flutter test` draws a turned point a
      // shade off a turned circle; the browsers' renderers draw the same.
      skip: kIsWeb ? false : 'the VM renderer draws turned points differently',
    );
  });
}
