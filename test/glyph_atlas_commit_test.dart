// When glyphs drawn for the first time get onto their atlas page, and that it
// never shows:
// * a page is redrawn once enough sprites were drawn on their own, not each
//   time a glyph is new;
// * until then a sprite comes from its own raster, looking the same;
// * rasters that queued sprites still need outlive their eviction;
// * on engines whose images replay their pictures, a page never holds the one
//   before it;
// * a blurred layer stays in place, and shrunk text keeps its edges, when
//   their glyphs lose their empty margins.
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
      expect(
        worstDifference(mixed, await pixelsOf(sketch)),
        lessThanOrEqualTo(2),
      );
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

  group('Text whose glyphs lose their empty margins', () {
    const size = 64.0;

    // In the font tests use, all of a "p" is below the baseline.
    void tilted(Flut5Engine e) => e
      ..rotate(0.3)
      ..textDynamic('ppp', 70.3, 10.6);

    /// Ends frames until the raster of the "p" is cropped.
    Future<void> waitForCrop() async {
      for (var i = 0; i < 200; i++) {
        final raster = glyph('p', size);
        final slot = cache.atlasSlotFor(raster)!;
        if (slot.bottom - slot.top < raster.image.height) return;
        await Future<void>.delayed(const Duration(milliseconds: 10));
        cache.finishFrame();
      }
      fail('The raster was never cropped.');
    }

    /// What the images drawn by [sketch] cover.
    Rect coverOf(void Function(Flut5Engine e) sketch) {
      final e = engine(size);
      sketch(e);
      final recorder = ui.PictureRecorder();
      final canvas = _CoverCanvas(Canvas(recorder));
      e.renderQueue.execute(canvas);
      recorder.endRecording().dispose();
      return canvas.cover!;
    }

    test('covers as much as before in a blurred layer sized by it', () async {
      final blitter = Flut5GlyphAtlasBlitter.instance;
      final whole = coverOf(tilted);
      await waitForCrop();
      final cropped = coverOf(tilted);
      blitter.openLayer();
      final inLayer = coverOf(tilted);
      blitter.closeLayer();

      expect(cropped.height, lessThan(whole.height - 20));
      expect(inLayer, rectMoreOrLessEquals(whole, epsilon: 0.001));
      expect(coverOf(tilted), cropped);
    });

    test('stays in place when blurred', () async {
      void blurred(Flut5Engine e) {
        e.blur(2);
        tilted(e);
      }

      void blurredTogether(Flut5Engine e) {
        e.beginBlur(2);
        tilted(e);
        e.endBlur();
      }

      for (final sketch in [blurred, blurredTogether]) {
        cache.clear();
        final whole = await pixelsOf(sketch, size: size);
        await waitForCrop();
        final cropped = await pixelsOf(sketch, size: size);
        expect(whole.any((byte) => byte < 128), isTrue);
        expect(
          worstDifference(whole, cropped),
          // The software GPU of `flutter test --enable-impeller` samples a
          // large texture a few levels off.
          lessThanOrEqualTo(ui.ImageFilter.isShaderFilterSupported ? 4 : 2),
        );
      }
    });

    void pixelated(Flut5Engine e) => e
      ..environment = const SketchEnvironment().withSize(const Size(320, 120))
      ..beginPixelate(16)
      ..textDynamic('ppp', 13, 9)
      ..endPixelate();

    void squeezed(Flut5Engine e) => e
      ..scale(0.1, 1)
      ..textDynamic('ppp', 185, 3);

    void shadowed(Flut5Engine e) => e
      ..shadow(2, 2, 6, const Color(0xFF882222))
      ..scale(0.1, 1)
      ..textDynamic('ppp', 185, 3);

    test('keeps its edges when shrunk', () async {
      for (final (name, sketch) in [
        ('pixelated', pixelated),
        ('squeezed', squeezed),
        ('squeezed, with a shadow', shadowed),
      ]) {
        cache.clear();
        final whole = await pixelsOf(sketch, size: size);
        await waitForCrop();
        final cropped = await pixelsOf(sketch, size: size);
        expect(whole.any((byte) => byte < 128), isTrue);
        expect(
          worstDifference(whole, cropped),
          lessThanOrEqualTo(ui.ImageFilter.isShaderFilterSupported ? 4 : 2),
          reason: name,
        );
      }
    });

    test('is drawn whole when shrunk where sprites weaken edges', () async {
      addTearDown(() => Flut5GlyphAtlasBlitter.debugWeakensEdges = null);
      final whole = coverOf(squeezed);
      await waitForCrop();
      Flut5GlyphAtlasBlitter.debugWeakensEdges = false;
      expect(coverOf(squeezed).height, lessThan(whole.height - 20));
      Flut5GlyphAtlasBlitter.debugWeakensEdges = true;
      expect(coverOf(squeezed), rectMoreOrLessEquals(whole, epsilon: 0.001));
    });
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

/// Draws on [_target] and keeps the part of the sketch that images and
/// sprites cover.
class _CoverCanvas(final Canvas _target) implements Canvas {
  Rect? cover;

  void _add(Rect rect) {
    final placed = MatrixUtils.transformRect(
      Matrix4.fromFloat64List(_target.getTransform()),
      rect,
    );
    cover = cover?.expandToInclude(placed) ?? placed;
  }

  @override
  void drawRawAtlas(
    ui.Image atlas,
    Float32List rstTransforms,
    Float32List rects,
    Int32List? colors,
    BlendMode? blendMode,
    Rect? cullRect,
    Paint paint,
  ) {
    Rect? sprites;
    for (var i = 0; i < rects.length; i += 4) {
      final a = rstTransforms[i], b = rstTransforms[i + 1];
      final sprite = MatrixUtils.transformRect(
        Matrix4(
          a,
          b,
          0,
          0, //
          -b,
          a,
          0,
          0,
          0,
          0,
          1,
          0,
          rstTransforms[i + 2],
          rstTransforms[i + 3],
          0,
          1,
        ),
        Offset.zero &
            Size(rects[i + 2] - rects[i], rects[i + 3] - rects[i + 1]),
      );
      sprites = sprites?.expandToInclude(sprite) ?? sprite;
    }
    _add(sprites!);
  }

  @override
  void drawImageRect(ui.Image image, Rect src, Rect dst, Paint paint) =>
      _add(dst);

  @override
  void save() => _target.save();
  @override
  void restore() => _target.restore();
  @override
  void restoreToCount(int count) => _target.restoreToCount(count);
  @override
  int getSaveCount() => _target.getSaveCount();
  @override
  Float64List getTransform() => _target.getTransform();
  @override
  void transform(Float64List matrix4) => _target.transform(matrix4);
  @override
  void translate(double dx, double dy) => _target.translate(dx, dy);
  @override
  void scale(double sx, [double? sy]) => _target.scale(sx, sy);
  @override
  void rotate(double radians) => _target.rotate(radians);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
