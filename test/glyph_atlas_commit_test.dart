// When glyphs drawn for the first time get onto their atlas page, and that it
// never shows:
// * a page is redrawn once enough sprites were drawn on their own, not each
//   time a glyph is new;
// * until then a sprite comes from its own raster, looking the same;
// * rasters that queued sprites still need outlive their eviction;
// * on engines whose images replay their pictures, a page never holds the one
//   before it.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_picture_images.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final cache = Flut5TextCache.instance;
  setUp(cache.clear);
  tearDown(() {
    debugPictureImagesReplay = null;
    cache
      ..clear()
      ..maxCacheSize = 1024
      ..autoGrow = true;
  });

  /// The raster a sketch draws [text] from, at the start of a pixel.
  Flut5CachedText glyph(String text, double size) => cache.getOrCreate(
    text: text,
    fontFamily: 'sans-serif',
    fontSize: size,
    fontWeight: FontWeight.normal,
    fontStyle: FontStyle.normal,
    textLeading: null,
    align: TextAlign.left,
    paintingStyle: 0,
    strokeWidth: 0,
  );

  Flut5Engine engine(double size) => Flut5Engine()
    ..fill(const Color(0xFF2266CC))
    ..noStroke()
    ..textSize(size);

  /// Draws [sketch] the way the canvas does, without ending the frame.
  void paint(void Function(Flut5Engine e) sketch, {double size = 20}) {
    final e = engine(size);
    sketch(e);
    final recorder = ui.PictureRecorder();
    e.renderQueue.execute(Canvas(recorder));
    recorder.endRecording().dispose();
  }

  Future<Uint8List> pixelsOf(
    void Function(Flut5Engine e) sketch, {
    double size = 20,
  }) async {
    final e = engine(size);
    sketch(e);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..drawColor(const Color(0xFFFFFFFF), BlendMode.src);
    e.renderQueue.execute(canvas);
    final picture = recorder.endRecording();
    final image = await picture.toImage(320, 120);
    picture.dispose();
    final bytes = await image.toByteData();
    image.dispose();
    return bytes!.buffer.asUint8List();
  }

  int worstDifference(Uint8List a, Uint8List b) {
    var worst = 0;
    for (var i = 0; i < a.length; i++) {
      final difference = (a[i] - b[i]).abs();
      if (difference > worst) worst = difference;
    }
    return worst;
  }

  /// Draws [text] often enough to have its page redrawn.
  void drawOften(Flut5Engine e, String text) {
    for (var i = 0; i < 300 ~/ text.length; i++) {
      e.textDynamic(text, 10, 10.0 + i);
    }
  }

  void drawPagesFull(Flut5Engine e) => drawOften(e, 'abcdefgh');

  group('Glyphs waiting for their atlas page', () {
    test('look the same as once they are on it', () async {
      void sketch(Flut5Engine e) {
        e
          ..textDynamic('abcdefgh', 12, 12)
          ..push()
          ..translate(200, 60)
          ..rotate(0.4)
          ..textDynamic('hgfedcba', 0, 0)
          ..pop();
      }

      final waiting = await pixelsOf(sketch);
      final slot = cache.atlasSlotFor(glyph('a', 20))!;
      expect(slot.isOnPage, isFalse);
      expect(slot.page.image, isNull);

      paint(drawPagesFull);
      expect(slot.isOnPage, isTrue);
      final onPage = await pixelsOf(sketch);

      expect(waiting.any((byte) => byte != 255), isTrue);
      expect(worstDifference(waiting, onPage), lessThanOrEqualTo(2));
    });

    test('mix with glyphs that are on it, in order', () async {
      paint(drawPagesFull);
      void sketch(Flut5Engine e) {
        // Overlapping, so a sprite out of order would show.
        for (var i = 0; i < 12; i++) {
          e
            ..fill(i.isEven ? const Color(0xFFCC2222) : const Color(0xFF22AA44))
            ..textDynamic(i.isEven ? 'abc' : 'XYZ', 20.0 + i * 7, 20);
        }
      }

      final mixed = await pixelsOf(sketch);
      expect(cache.atlasSlotFor(glyph('a', 20))!.isOnPage, isTrue);
      expect(cache.atlasSlotFor(glyph('X', 20))!.isOnPage, isFalse);

      paint((e) => drawOften(e, 'XYZ'));
      expect(cache.atlasSlotFor(glyph('X', 20))!.isOnPage, isTrue);
      expect(worstDifference(mixed, await pixelsOf(sketch)), lessThanOrEqualTo(2));
    });

    test('a few new ones each frame seldom redraw the page', () {
      paint(drawPagesFull);
      final page = cache.atlasSlotFor(glyph('a', 20))!.page;
      var image = page.image;
      var redraws = 0;
      for (var frame = 0; frame < 30; frame++) {
        paint((e) {
          e
            ..textDynamic('abcdefgh', 10, 10)
            ..rect(0, 0, 5, 5)
            ..textDynamic(String.fromCharCode(0x41 + frame % 26), 10, 40)
            ..rect(0, 0, 5, 5);
        }, size: 20.0 + frame ~/ 26);
        cache.finishFrame();
        if (!identical(page.image, image)) redraws++;
        image = page.image;
      }
      expect(redraws, lessThanOrEqualTo(3));
    });
  });

  test('more shadows on one glyph than are kept all draw', () async {
    void shadowed(Flut5Engine e, int i) {
      e
        ..shadow(3, 3, 2.0 + i, const Color(0xFF000000))
        ..textDynamic('a', 20.0 + i * 40, 30);
    }

    final together = await pixelsOf((e) {
      for (var i = 0; i < 7; i++) {
        shadowed(e, i);
      }
    });
    for (var i = 0; i < 7; i++) {
      cache.clear();
      final alone = await pixelsOf((e) => shadowed(e, i));
      // The column of pixels this one has to itself.
      final left = 15 + i * 40, right = 50 + i * 40;
      var worst = 0;
      for (var y = 0; y < 120; y++) {
        for (var x = left; x < right && x < 320; x++) {
          for (var channel = 0; channel < 4; channel++) {
            final at = (y * 320 + x) * 4 + channel;
            final difference = (together[at] - alone[at]).abs();
            if (difference > worst) worst = difference;
          }
        }
      }
      expect(worst, lessThanOrEqualTo(2), reason: 'shadow $i');
    }
  });

  group('Where images replay their pictures', () {
    setUp(() => debugPictureImagesReplay = true);

    /// Whether any pixel of [slot] is set on its page.
    Future<bool> isInkAt(Flut5GlyphAtlasSlot slot) async {
      final image = slot.page.image!;
      final bytes = (await image.toByteData())!;
      for (var y = slot.top.toInt(); y < slot.bottom; y++) {
        for (var x = slot.left.toInt(); x < slot.right; x++) {
          if (bytes.getUint32((y * image.width + x) * 4) != 0) return true;
        }
      }
      return false;
    }

    test('a page is drawn from its glyphs, never from the last page', () async {
      cache.autoGrow = false;
      // Small, so no glyph gets its empty edges cropped and the page moved.
      const size = 12.0;
      paint(drawPagesFull, size: size);
      final gone = cache.atlasSlotFor(glyph('a', size))!;
      final kept = cache.atlasSlotFor(glyph('h', size))!;
      expect(await isInkAt(gone), isTrue);
      expect(await isInkAt(kept), isTrue);

      // Push the oldest glyph out, then bring the page to be redrawn.
      for (final char in 'bcdefgh'.split('')) {
        glyph(char, size);
      }
      cache.maxCacheSize = 8;
      glyph('Q', size);
      cache.finishFrame();
      paint((e) => drawOften(e, 'Q'), size: size);

      final added = cache.atlasSlotFor(glyph('Q', size))!;
      expect(identical(added.page, kept.page), isTrue);
      expect(added.isOnPage, isTrue);
      expect(await isInkAt(added), isTrue);
      expect(await isInkAt(kept), isTrue);
      expect(await isInkAt(gone), isFalse);
    });

    test('an evicted raster lives until the frame ends', () {
      cache.autoGrow = false;
      final first = glyph('a', 20);
      cache.maxCacheSize = 8;
      for (final char in 'bcdefghij'.split('')) {
        glyph(char, 20);
      }
      expect(identical(glyph('a', 20), first), isFalse);
      expect(first.image.debugDisposed, isFalse);
      cache.finishFrame();
      expect(first.image.debugDisposed, isTrue);
    });
  });
}
