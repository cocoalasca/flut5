// Text in sizes that change all the time is laid out once and drawn in all of
// them. That relies on how Flutter draws text. Each group here compares it with
// Flutter's own text in that size, and fails if an update changes any of it:
// * a baseline is put on a whole unit of the size a line is laid out in;
// * letters are made for their size on the screen, in steps too small to see;
// * widths, kerning and line heights grow evenly with the size.
// Run it with `--enable-impeller` too.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flut5/flut5.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'sdk_font.dart';

const String _family = 'TextSizesFont';

const Color _white = Color(0xFFFFFFFF);
const double _pixelsPerUnit = 3;

TextPainter _painter(String text, double size, {String family = _family}) =>
    TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(fontFamily: family, fontSize: size, color: _white),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

Flut5Engine _engine() => Flut5Engine()
  ..textFont(_family)
  ..fill(_white)
  ..noStroke();

Future<Uint8List> _pixels(void Function(Canvas) draw) async {
  final recorder = ui.PictureRecorder();
  draw(Canvas(recorder)..scale(_pixelsPerUnit));
  final picture = recorder.endRecording();
  final image = await picture.toImage(1200, 300);
  picture.dispose();
  final bytes = (await image.toByteData())!.buffer.asUint8List();
  image.dispose();
  return bytes;
}

/// How much light two pictures of white text differ by, as a share of all of it,
/// and the most in one pixel.
({double share, int most}) _difference(Uint8List drawn, Uint8List expected) {
  var most = 0, sum = 0, all = 0;
  for (var i = 3; i < drawn.length; i += 4) {
    final difference = (drawn[i] - expected[i]).abs();
    most = math.max(most, difference);
    sum += difference;
    all += expected[i];
  }
  expect(all, greaterThan(0));
  return (share: sum / all, most: most);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final cache = Flut5TextCache.instance;

  setUpAll(() => loadSdkFont(_family));
  setUp(cache.clear);
  tearDown(() {
    cache.clear();
    Flut5TextCache.debugWidthFactor = null;
  });

  void finishFrame(Flut5Engine engine) {
    final recorder = ui.PictureRecorder();
    engine.renderQueue.execute(Canvas(recorder));
    recorder.endRecording().dispose();
    engine.renderQueue.clear();
    cache.finishFrame();
  }

  /// Draws frames that each have a new size, until new ones are drawn without
  /// glyph rasters.
  void animateSizes(Flut5Engine engine) {
    for (var frame = 0; frame < 6; frame++) {
      engine
        ..textSize(30 + frame * 0.37)
        ..text('A', 0, 0);
      finishFrame(engine);
    }
    expect(cache.stylesAreAnimating, isTrue);
  }

  /// The difference between [text] in [size] and the platform's own.
  Future<({double share, int most})> differenceAt(
    double size,
    String text, {
    double scale = 1,
    double x = 10.4,
    double y = 12.7,
  }) async {
    cache.clear();
    final engine = _engine();
    animateSizes(engine);
    engine
      ..translate(x, y)
      ..scale(scale)
      ..textSize(size)
      ..text(text, 0, 0);
    final rasters = cache.cacheLength;
    final drawn = await _pixels(engine.renderQueue.execute);
    expect(cache.cacheLength, rasters, reason: 'drawn with rasters');
    final expected = await _pixels((canvas) {
      canvas
        ..translate(x, y)
        ..scale(scale);
      _painter(text, size).paint(canvas, Offset.zero);
    });
    return _difference(drawn, expected);
  }

  bool isImpeller() => ui.ImageFilter.isShaderFilterSupported;

  /// Half a pixel up or down would be more than a tenth of the light. Letters
  /// that come in steps eight times as large would be over this as well.
  final invisible = isImpeller() ? 0.006 : 0.003;

  group('A line laid out once looks as if laid out in its size:', () {
    test('it stands on the same pixels', () async {
      // Letters come out exactly the same in these sizes, and the baseline
      // is anywhere between two whole units.
      for (var size = 9.0; size < 64; size += 1.25) {
        final difference = await differenceAt(size, 'AVATAR office');
        expect(
          difference.share,
          lessThanOrEqualTo(isImpeller() ? invisible : 0),
          reason: 'size $size, most ${difference.most}',
        );
      }
    });

    test('its letters are as large', () async {
      for (final size in [11.3, 14.31, 17.031, 19.7, 33.33, 48.77, 63.9]) {
        for (final scale in [0.61, 1.0, 1.37, 3.3]) {
          final difference = await differenceAt(
            size,
            'AVATAR office',
            scale: scale,
          );
          expect(
            difference.share,
            lessThan(invisible),
            reason: 'size $size, scale $scale, most ${difference.most}',
          );
        }
      }
    });

    test('with accents too', () async {
      final difference = await differenceAt(21.25, 'Canción Über ÀÇ');
      expect(difference.share, lessThanOrEqualTo(isImpeller() ? invisible : 0));
    });
  });

  test('widths, kerning and line heights are those of the platform', () {
    final engine = _engine();
    for (var size = 8.0; size < 90; size += 1.37) {
      engine.textSize(size);
      for (final text in ['AVATAR office, Type 0123', 'Canción', 'AV']) {
        final painter = _painter(text, size);
        expect(
          engine.textWidth(text),
          closeTo(painter.width, 1e-4 * size),
          reason: 'width of $text in $size',
        );
        painter.dispose();
      }
      final layout = cache.getOrCreateLayout(
        text: 'AVATAR',
        fontFamily: _family,
        fontSize: size,
        fontWeight: FontWeight.normal,
        fontStyle: FontStyle.normal,
        letterSpacing: 0,
      );
      final painter = _painter('AVATAR', size);
      expect(layout.lines.single.width, closeTo(painter.width, 1e-4 * size));
      expect(
        cache.measureLineHeight(
          fontFamily: _family,
          fontSize: size,
          fontWeight: FontWeight.normal,
          fontStyle: FontStyle.normal,
        ),
        painter.height,
        reason: 'line height in $size',
      );
      painter.dispose();
    }
  });

  group('Laid out in its own size is', () {
    // In this size a scaled line is a little off.
    const size = 11.3;

    test('text of a font that does not scale evenly', () async {
      expect((await differenceAt(size, 'AVATAR')).share, greaterThan(0));
      Flut5TextCache.debugWidthFactor = (size) => size < 20 ? 1.01 : 1;
      expect((await differenceAt(size, 'AVATAR')).share, 0);
      final painter = _painter('AVATAR', size);
      expect((_engine()..textSize(size)).textWidth('AVATAR'), painter.width);
      painter.dispose();
    });

    test('text with letters that may come from another font', () async {
      expect((await differenceAt(size, 'AVATAR \u2192 \u0142')).share, 0);
    });

    test('text of many pixels', () async {
      expect((await differenceAt(65.3, 'AVATAR')).share, 0);
      expect((await differenceAt(size, 'AVATAR', scale: 6)).share, 0);
    });
  });

  test('sizes that come back by chance get no rasters', () {
    final engine = _engine();
    final random = math.Random(1);
    for (var frame = 0; frame < 60; frame++) {
      for (var i = 0; i < 60; i++) {
        engine
          ..textSize(12 + random.nextInt(800) / 40)
          ..text('word', 0, i * 5.0);
      }
      finishFrame(engine);
    }
    expect(cache.stylesAreAnimating, isTrue);
    // What the first frames made, before it was clear that sizes animate. It
    // would be every size times four letters.
    expect(cache.cacheLength, lessThan(1400));
  });

  test('a few sizes that take turns are kept as rasters', () {
    final engine = _engine();
    for (var frame = 0; frame < 60; frame++) {
      engine
        ..textSize(12 + (frame % 6) * 2)
        ..text('word', 0, 0);
      finishFrame(engine);
    }
    expect(cache.cacheLength, 6 * 4);
  });

  test('a line is kept for as long as every frame draws it', () {
    final engine = _engine();
    animateSizes(engine);
    cache.timeoutFrames = 20;
    for (var frame = 0; frame < 10; frame++) {
      for (final word in ['one', 'two', if (frame < 5) 'three']) {
        engine
          ..textSize(14 + frame * 0.37)
          ..text(word, 0, 0);
      }
      finishFrame(engine);
      expect(
        cache.debugSizedLineCount,
        frame < 5 ? 3 : 2,
        reason: 'frame $frame',
      );
    }
    for (var frame = 0; frame < 20; frame++) {
      expect(cache.debugSizedLineCount, 2);
      cache.finishFrame();
    }
    expect(cache.debugSizedLineCount, 0);

    // With a shorter timeout that is over already.
    engine
      ..textSize(21.3)
      ..text('one', 0, 0);
    finishFrame(engine);
    expect(cache.debugSizedLineCount, isNot(0));
    for (var frame = 0; frame < 10; frame++) {
      cache.finishFrame();
    }
    cache
      ..timeoutFrames = 5
      ..finishFrame();
    expect(cache.debugSizedLineCount, 0);
    cache.timeoutFrames = 600;
  });

  test('text is measured again once its font is loaded', () async {
    const late = 'TextSizesLateFont';
    cache.trackFrames();
    final engine = _engine()
      ..textFont(late)
      ..textSize(14);
    final before = engine.textWidth('AVATAR');
    await loadSdkFont(late);
    // The engine tells about it in a message.
    await pumpEventQueue();
    final painter = _painter('AVATAR', 14, family: late);
    expect(engine.textWidth('AVATAR'), painter.width);
    expect(before, isNot(painter.width));
    painter.dispose();
  });
}
