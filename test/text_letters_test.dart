// Texts that are new in every frame, such as counters: once a font has drawn a
// few, they are put together and measured from a table of its letters. They have
// to come out as if they had been split into words and measured whole.
import 'package:flut5/flut5.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'sdk_font.dart';

const String _family = 'TextLettersFont';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final cache = Flut5TextCache.instance;

  setUpAll(() => loadSdkFont(_family));
  setUp(cache.clear);
  tearDown(() {
    cache.clear();
    Flut5TextCache.debugWidthFactor = null;
  });

  Flut5GlyphFont fontOf(double size) => cache.fontFor(
    _family,
    size,
    FontWeight.normal,
    FontStyle.normal,
    null,
    '',
  );

  Flut5TextLine lineOf(String text, double size) =>
      cache.linesOf(fontOf(size), text, null, null).single;

  /// Lays out as many texts as it takes for [size] to get a table.
  void drawTexts(double size) {
    for (var i = 0; i < 40; i++) {
      lineOf('To: $i', size);
    }
  }

  const texts = [
    'Score: 1204',
    'AVATAR To Ya',
    '  two  spaces ',
    ' ',
    '~{|}!"%',
    'x',
    // Joined letters, letters from elsewhere and wide spaces.
    'office fi',
    'Canción',
    'a\tb',
    '\u2192 12',
  ];

  test('a line is the same with a table and without', () {
    const first = 14.0;
    for (final size in [first, 23.7]) {
      fontOf(first);
      final without = [for (final text in texts) lineOf(text, size)];
      expect(Flut5TextCache.debugHasLetterTable(fontOf(size)), isFalse);
      cache.clear();
      fontOf(first);
      drawTexts(size);
      expect(Flut5TextCache.debugHasLetterTable(fontOf(size)), isTrue);
      for (final (index, text) in texts.indexed) {
        final line = lineOf(text, size), expected = without[index];
        final reason = '"$text" in $size';
        expect(line.glyphs, expected.glyphs, reason: reason);
        expect(line.width, closeTo(expected.width, 1e-3), reason: reason);
        expect(line.sourceText, text, reason: reason);
        expect(line.hasChars, isTrue, reason: reason);
        expect(
          line.widthWithSpacing(3),
          closeTo(expected.widthWithSpacing(3), 1e-3),
          reason: reason,
        );
        for (var i = 0; i < line.glyphs.length; i++) {
          for (final spacing in [0.0, 3.0]) {
            expect(
              line.offsetWithSpacing(i, spacing),
              closeTo(expected.offsetWithSpacing(i, spacing), 1e-3),
              reason: '$reason, glyph $i',
            );
          }
        }
      }
      cache.clear();
    }
  });

  test('textWidth() of a new text is that of the platform', () {
    final engine = Flut5Engine()
      ..textFont(_family)
      ..textSize(14);
    drawTexts(14);
    // Every pair of digits, and each after a space.
    lineOf([for (var i = 0; i < 100; i++) '$i'.padLeft(2, '0')].join(), 14);
    lineOf([for (var i = 0; i < 10; i++) ' $i'].join(), 14);
    final widths = cache.debugEntryCounts['widths'];
    for (var value = 1000; value < 9000; value += 171) {
      final painter = TextPainter(
        text: TextSpan(
          text: 'To: $value',
          style: const TextStyle(fontFamily: _family, fontSize: 14),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      expect(engine.textWidth('To: $value'), closeTo(painter.width, 2e-3));
      painter.dispose();
    }
    // They were added up, and none of them is kept.
    expect(cache.debugEntryCounts['widths'], widths);
    // Letters nobody has drawn yet aren't measured one by one.
    engine.textWidth('WQ#@');
    expect(cache.debugEntryCounts['widths'], widths! + 1);
  });

  test('texts with other letters get no table in each size', () {
    fontOf(14);
    for (final size in [14.0, 15.0, 23.7]) {
      for (var i = 0; i < 60; i++) {
        lineOf('\u2192 $i', size);
      }
      final font = fontOf(size);
      expect(Flut5TextCache.debugHasLetterTable(font, '\u2192'), isFalse);
    }
  });

  test('a font that does not scale evenly gets no table', () {
    Flut5TextCache.debugWidthFactor = (size) => size < 20 ? 1.01 : 1;
    for (final size in [14.0, 15.0]) {
      drawTexts(size);
      expect(Flut5TextCache.debugHasLetterTable(fontOf(size)), isFalse);
    }
  });
}
