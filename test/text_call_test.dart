// What a text() call takes along from the sketch, and where its text lands
// between everything else that is drawn.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flut5/flut5.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const String _family = 'TextCallFont';
const Color _white = Color(0xFFFFFFFF);
const Color _red = Color(0xFFE02030);

/// The software GPU of `flutter test --enable-impeller` samples a large
/// atlas page a few levels off on steep edges; real Metal doesn't.
int get _tolerance => ui.ImageFilter.isShaderFilterSupported ? 4 : 1;

Flut5Font _variableFont() => Flut5Font.internal(
  unitsPerEm: 100,
  numGlyphs: 1,
  numberOfHMetrics: 1,
  charToGlyph: const {65: 0},
  glyphs: [Flut5Glyph.empty],
  advanceWidths: const [50],
  lsbs: const [0],
  axes: const [
    Flut5FontAxis(
      tag: 'wght',
      name: 'Weight',
      minValue: 100,
      defaultValue: 400,
      maxValue: 900,
    ),
  ],
);

Future<Uint8List> _render(Flut5Engine engine, int width, int height) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..drawColor(_white, BlendMode.src);
  engine.renderQueue.execute(canvas);
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  picture.dispose();
  final bytes = (await image.toByteData())!.buffer.asUint8List();
  image.dispose();
  return bytes;
}

int _worst(Uint8List a, Uint8List b) {
  expect(a.length, b.length);
  var worst = 0;
  for (var i = 0; i < a.length; i++) {
    worst = math.max(worst, (a[i] - b[i]).abs());
  }
  return worst;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final cache = Flut5TextCache.instance;

  setUpAll(() async {
    final bytes = await File('agent_assets/Gambarino-Regular.otf')
        .readAsBytes();
    final loader = FontLoader(_family)
      ..addFont(Future.value(ByteData.sublistView(bytes)));
    await loader.load();
  });
  setUp(cache.clear);
  tearDown(cache.clear);

  group('text() is drawn in', () {
    late Flut5Engine engine;
    setUp(() {
      engine = Flut5Engine()
        ..noStroke()
        ..fill(_red);
    });

    TextDynamicRenderItem drawn() {
      engine
        ..text('A', 0, 0)
        ..renderQueue.flushPending();
      return engine.renderQueue.items.last as TextDynamicRenderItem;
    }

    test('the style as it is when it is called', () {
      expect(drawn().fontSize, 12);
      engine.textSize(20);
      expect(drawn().fontSize, 20);
      engine.textSize(12);
      expect(drawn().fontSize, 12);

      engine.textWeight(700);
      expect(drawn().fontWeight, FontWeight.w700);
      engine.textWeight(FontWeight.w300);
      expect(drawn().fontWeight, FontWeight.w300);
      expect(drawn().fontVariationKey, '');
      engine.textWeight(350);
      expect(drawn().fontVariationKey, 'wght:350.0');
      engine.textWeight(400);
      expect(drawn().fontVariationKey, '');
      expect(drawn().fontWeight, FontWeight.normal);

      engine.textStyle(FontStyle.italic);
      expect(drawn().fontStyle, FontStyle.italic);
      engine.textStyle(FontStyle.normal);
      expect(drawn().fontStyle, FontStyle.normal);

      engine.textFont('Other');
      expect(drawn().fontFamily, 'Other');
      engine.textFont(_family);
      expect(drawn().fontFamily, _family);
    });

    test('the axes of a variable font, wherever they were set', () {
      final font = _variableFont();
      engine
        ..textWeight(400)
        ..textFont(font);
      expect(drawn().fontVariationKey, 'wght:400.0');
      engine.textWeight(700);
      expect(drawn().fontVariationKey, 'wght:700.0');
      engine.fontAxis('wght', 250);
      expect(drawn().fontVariationKey, 'wght:250.0');
      expect(engine.textWeight(), 250);

      // Set on the font itself: the next text call to name a weight, the
      // same one included, puts it back.
      font.setAxisValue('wght', 600);
      engine.textWeight(250);
      expect(font.axisValues['wght'], 250);
      expect(drawn().fontVariationKey, 'wght:250.0');

      engine.clearFontAxes();
      expect(drawn().fontVariationKey, 'wght:400.0');
      engine.textFont(_family);
      expect(drawn().fontVariationKey, '');
    });

    test('one shared font while the style stays the same', () {
      engine
        ..textWeight(900)
        ..text('A', 0, 0)
        ..textWeight(900)
        ..textSize(12)
        ..textStyle(FontStyle.normal)
        ..text('B', 0, 0)
        ..renderQueue.flushPending();
      final batch = engine.renderQueue.items.last as TextDynamicBatchRenderItem;
      expect(batch.entries[1].font, same(batch.entries[0].font));
    });

    test('a new font after the cache let go of the last one', () {
      engine.text('A', 0, 0);
      cache.clear();
      engine
        ..text('B', 0, 0)
        ..renderQueue.flushPending();
      final batch = engine.renderQueue.items.last as TextDynamicBatchRenderItem;
      expect(batch.entries[1].font, isNot(same(batch.entries[0].font)));
      expect(cache.isInUse(batch.entries[1].font), isTrue);
    });
  });

  group('Text in a batch looks as it does on its own', () {
    /// Draws [draw] twice: as it batches, and with every call on its own.
    Future<void> expectSame(
      void Function(Flut5Engine engine, void Function() next) draw, {
      int size = 240,
      String? reason,
    }) async {
      final batched = Flut5Engine();
      draw(batched, () {});
      final alone = Flut5Engine();
      draw(alone, alone.renderQueue.flushPending);
      expect(
        batched.renderQueue.items.length,
        lessThan(alone.renderQueue.items.length),
      );
      // Once before, so that both find their glyphs in the same places.
      for (var frame = 0; frame < 3; frame++) {
        await _render(batched, size, size);
        cache.finishFrame();
      }
      expect(
        _worst(
          await _render(batched, size, size),
          await _render(alone, size, size),
        ),
        lessThanOrEqualTo(_tolerance),
        reason: reason,
      );
    }

    test('when thick outlines reach into the line above', () async {
      for (final leading in [24.0, 36.0, 44.0, 60.0]) {
        await expectSame((engine, next) {
          engine
            ..textFont(_family)
            ..textSize(30)
            ..textLeading(leading)
            ..fill(_red)
            ..stroke(const Color(0xFF203080))
            ..strokeWeight(18)
            ..text('Hgj\nAhk', 30, 20);
          next();
          engine.text('gyp\nfdb', 130, 20);
          next();
        }, reason: 'leading $leading');
      }
    });

    test('after text that is filled with a gradient', () async {
      await expectSame((engine, next) {
        engine
          ..textFont(_family)
          ..textSize(30)
          ..noStroke()
          ..fill(
            const LinearGradient(
              colors: [Color(0xFF30A050), Color(0xFF203080)],
            ),
          )
          ..text('Hg', 30, 20);
        next();
        engine
          ..fill(_red)
          ..text('Hg', 30, 80);
        next();
        engine.text('Hg', 30, 140);
        next();
      });
      final engine = Flut5Engine()
        ..textFont(_family)
        ..textSize(60)
        ..noStroke()
        ..fill(const LinearGradient(colors: [_white, _white]))
        ..text('Hg', 10, 10)
        ..fill(_red)
        ..text('Hg', 10, 100);
      final pixels = await _render(engine, 120, 200);
      var red = 0;
      for (var i = 0; i < pixels.length; i += 4) {
        if (pixels[i] == 0xE0 && pixels[i + 1] == 0x20) red++;
      }
      expect(red, greaterThan(100));
    });

    test('with points, lines, shapes and images drawn in between', () async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder)
        ..drawColor(const Color(0xFF30A050), BlendMode.src)
        ..drawRect(
          const Rect.fromLTWH(3, 3, 6, 6),
          Paint()..color = const Color(0xFFFFE040),
        );
      final picture = recorder.endRecording();
      final image = Flut5Image.fromUiImage(await picture.toImage(12, 12));
      picture.dispose();

      for (var seed = 1; seed <= 12; seed++) {
        await expectSame((engine, next) {
          final rng = math.Random(seed);
          double place() => (rng.nextDouble() * 200).roundToDouble();
          engine.textFont(_family);
          for (var i = 0; i < 160; i++) {
            final argb = 0xFF000000 | rng.nextInt(4) * 0x404040 | 0x2010;
            engine
              ..fill(Color(argb))
              ..stroke(Color(argb ^ 0x00A0C0))
              ..strokeWeight(1 + rng.nextInt(3).toDouble());
            final x = place(), y = place();
            switch (rng.nextInt(9)) {
              case 0:
                engine.point(x, y);
              case 1:
                engine.line(x, y, place(), place());
              case 2:
                engine
                  ..noStroke()
                  ..rect(x, y, 30, 18);
              case 3:
                engine.image(image, x, y);
              default:
                engine
                  ..noStroke()
                  ..textSize(10.0 + 8 * rng.nextInt(3))
                  ..text('label $i', x, y);
            }
            next();
          }
        }, reason: 'seed $seed');
      }
      image.dispose();
    });
  });
}
