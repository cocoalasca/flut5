// The font object a text style shares, and what the cache keeps on it:
// widths, kerning, line heights and layouts live exactly as long there as in
// the cache's own maps.
import 'package:flut5/flut5.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final cache = Flut5TextCache.instance;

  setUp(() {
    cache.clear();
    cache.timeoutFrames = 600;
  });
  tearDown(() {
    cache.clear();
    cache.timeoutFrames = 600;
    cache.maxLayoutCacheSize = 1024;
    cache.autoGrow = true;
  });

  Flut5GlyphFont font(
    double size, {
    FontWeight weight = FontWeight.normal,
    FontStyle style = FontStyle.normal,
    String family = '',
    String variationKey = '',
  }) => cache.fontFor(family, size, weight, style, null, variationKey);

  Flut5TextLayout layoutOf(String text, double size) => cache.getOrCreateLayout(
    text: text,
    fontFamily: '',
    fontSize: size,
    fontWeight: FontWeight.normal,
    fontStyle: FontStyle.normal,
    letterSpacing: 0,
  );

  group('A text style', () {
    test('has one font object, told apart by every part of the style', () {
      final plain = font(12);
      expect(font(12), same(plain));
      expect({
        plain,
        font(12.5),
        font(12, weight: FontWeight.bold),
        font(12, style: FontStyle.italic),
        font(12, family: 'Other'),
        font(12, variationKey: 'wght:350'),
      }, hasLength(6));
      expect(font(12), same(plain));
    });

    test('keeps its object through a size that animates beside it', () {
      final plain = font(12);
      for (var frame = 0; frame < 3000; frame++) {
        expect(font(12), same(plain));
        font(20 + frame / 100);
        cache.finishFrame();
      }
    });

    test('lets go of sizes no longer used once there are many', () {
      final early = font(20);
      for (var frame = 0; frame < 3000; frame++) {
        font(30 + frame / 100);
        cache.finishFrame();
      }
      expect(cache.isInUse(early), isFalse);
      expect(font(20), isNot(same(early)));
    });

    test('takes sizes that make no sense without failing', () {
      for (final size in [0.0, -4.0, double.infinity, double.nan, 1e300]) {
        expect(font(size).size, size.isNaN ? isNaN : size);
      }
    });

    test('gets a new object once the cache is cleared', () {
      final before = font(12);
      expect(cache.isInUse(before), isTrue);
      cache.clear();
      expect(cache.isInUse(before), isFalse);
      expect(font(12), isNot(same(before)));
    });
  });

  group('What a font keeps', () {
    // One character, and text: they are kept in different places.
    for (final text in ['A', 'AV test', 'é']) {
      test('is the layout the cache holds for "$text"', () {
        cache.timeoutFrames = 3;
        final first = layoutOf(text, 12);
        expect(layoutOf(text, 12), same(first));
        cache.finishFrame();
        expect(layoutOf(text, 12), same(first));
        expect(layoutOf(text, 13), isNot(same(first)));
        for (var frame = 0; frame < 4; frame++) {
          cache.finishFrame();
        }
        expect(cache.layoutCacheLength, 0);
        expect(layoutOf(text, 12), isNot(same(first)));
        expect(cache.layoutCacheLength, 1);
      });

      test('is the width the cache holds for "$text"', () {
        cache.timeoutFrames = 3;
        final style = font(12);
        final width = cache.widthOf(style, text);
        expect(cache.debugEntryCounts['widths'], 1);
        for (var frame = 0; frame < 8; frame++) {
          cache.finishFrame();
          expect(cache.widthOf(style, text), width);
        }
        expect(cache.debugEntryCounts['widths'], 1);
        for (var frame = 0; frame < 4; frame++) {
          cache.finishFrame();
        }
        expect(cache.debugEntryCounts['widths'], 0);
        expect(cache.widthOf(style, text), width);
        expect(cache.debugEntryCounts['widths'], 1);
      });
    }

    test('goes when a full layout cache evicts', () {
      cache
        ..autoGrow = false
        ..maxLayoutCacheSize = 8;
      final first = layoutOf('first', 12);
      for (var i = 0; i < 8; i++) {
        layoutOf('text $i', 12);
      }
      expect(cache.layoutCacheLength, lessThanOrEqualTo(8));
      expect(layoutOf('first', 12), isNot(same(first)));
      expect(layoutOf('first', 12), same(layoutOf('first', 12)));
    });

    test('goes when the cache is cleared', () {
      final style = font(12);
      final lines = cache.linesOf(style, 'AV', null, null);
      expect(cache.linesOf(style, 'AV', null, null), same(lines));
      cache.clear();
      expect(cache.linesOf(style, 'AV', null, null), isNot(same(lines)));
    });

    test('serves every letter spacing from one layout', () {
      final style = font(12);
      final lines = cache.linesOf(style, 'spacing', null, null);
      for (var spacing = -2.0; spacing < 10; spacing += 0.25) {
        expect(cache.linesOf(style, 'spacing', spacing, null), same(lines));
      }
      expect(cache.layoutCacheLength, 1);
      // Wrapped text breaks its lines by it, so those are separate.
      cache.linesOf(style, 'spacing out', 1, 40);
      cache.linesOf(style, 'spacing out', 2, 40);
      expect(cache.layoutCacheLength, 3);
    });
  });
}
