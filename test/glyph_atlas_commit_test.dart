// What happens to glyphs drawn for the first time, and that it never shows:
// * all that come in together are made in one image, and drawn from there;
// * once it is worth it they move to a page of the atlas, between two frames
//   and without their empty margins;
// * the image they were made in is freed then, and comes back as it was if it
//   is needed again;
// * rasters that queued sprites still need outlive their eviction;
// * on engines whose images replay their pictures, a page never holds the one
//   before it;
// * a blurred layer stays in place, and shrunk text keeps its edges, when
//   their glyphs lose their empty margins.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_picture_images.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter/foundation.dart' show kIsWasm, kIsWeb;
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

  /// How many of the screen's pixels a unit is wide. Glyphs are made for that.
  const screenScale = 3;
  const screenWidth = 320 * screenScale, screenHeight = 120 * screenScale;

  /// The pixels of a screen of 320 × 120 units with [sketch] on it.
  Future<Uint8List> pixelsOf(
    void Function(Flut5Engine e) sketch, {
    double size = 20,
  }) async {
    final e = engine(size);
    sketch(e);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..drawColor(const Color(0xFFFFFFFF), BlendMode.src)
      ..scale(screenScale.toDouble());
    e.renderQueue.execute(canvas);
    final picture = recorder.endRecording();
    final image = await picture.toImage(screenWidth, screenHeight);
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

  /// How far upright text from images of different sizes may differ. The
  /// software GPU of `flutter test --enable-impeller` is the least exact.
  final mostRounding = ui.ImageFilter.isShaderFilterSupported ? 6 : 2;

  /// Draws [text] often enough to have its page redrawn.
  void drawOften(Flut5Engine e, String text) {
    for (var i = 0; i < 300 ~/ text.length; i++) {
      e.textDynamic(text, 10, 10.0 + i);
    }
  }

  void drawPagesFull(Flut5Engine e) => drawOften(e, 'abcdefgh');

  Flut5GlyphAtlasPage? pageOf(String text, double size) =>
      cache.atlasSlotFor(glyph(text, size))!.page;

  /// Ends a frame, and lets the atlas find out where the ink of new glyphs is.
  Future<void> endFrame() {
    cache.finishFrame();
    return Future<void>.delayed(const Duration(milliseconds: 5));
  }

  /// Ends frames until every glyph in the last one is on its page.
  Future<void> moveToPages() async {
    for (var i = 0; i < 20; i++) {
      await endFrame();
    }
  }

  group('Glyphs drawn for the first time', () {
    test('are made in one image', () {
      paint((e) => e.textDynamic('abcdefghijklmnopqrstuvwxyz', 10, 10));
      final image = glyph('a', 20).image;
      for (final char in 'bcdefghijklmnopqrstuvwxyz'.split('')) {
        expect(glyph(char, 20).image, same(image), reason: char);
      }
      // With some room in between, for sprites that are turned.
      final places = [
        for (final char in 'abcdefghijklmnopqrstuvwxyz'.split(''))
          glyph(char, 20).srcRect,
      ];
      for (final (i, place) in places.indexed) {
        for (final other in places.skip(i + 1)) {
          expect(place.inflate(1).overlaps(other.inflate(1)), isFalse);
        }
      }
      // The ones after those get another.
      paint((e) => e.textDynamic('ABC', 10, 10));
      expect(glyph('A', 20).image, isNot(same(image)));
      expect(glyph('B', 20).image, same(glyph('A', 20).image));
    });

    test('have their soft shadows made in one image', () {
      void shadowed(Flut5Engine e) => e
        ..shadow(3, 3, 4, const Color(0xFF000000))
        ..textDynamic('abcdefgh', 10, 10);

      final atlases = <ui.Image>[];
      final e = engine(20);
      shadowed(e);
      final recorder = ui.PictureRecorder();
      e.renderQueue.execute(_CoverCanvas(Canvas(recorder), atlases: atlases));
      recorder.endRecording().dispose();
      // A shadow lies beneath its own letters, so the two take turns at most
      // once for this one text.
      expect(atlases, hasLength(2));
      expect(atlases.last, same(glyph('a', 20).image));
    });

    test('share sheets although each takes turns with its shadow', () {
      final e = engine(20)..shadow(2, 2, 4, const Color(0xFF000000));
      for (var i = 0; i < 8; i++) {
        e.textDynamic('abcdefgh'[i], 10.0 + i * 30, 10);
      }
      final recorder = ui.PictureRecorder();
      final atlases = <ui.Image>[];
      e.renderQueue.execute(_CoverCanvas(Canvas(recorder), atlases: atlases));
      recorder.endRecording().dispose();
      expect(atlases, hasLength(16));
      // One sheet for the letters, one for the shadows.
      expect(atlases.toSet(), hasLength(2));
      expect(atlases.last, same(glyph('a', 20).image));
    });

    test(
      'are on their page soon where drawing them takes many calls',
      () async {
        const letters = 'abcdefghijklmnopqrstuvwxyz';
        const sizes = [30.0, 36.0, 42.0, 48.0];
        // Twenty sheets or so. Frames with fewer calls read two of them each.
        void sketch(Flut5Engine e) {
          e.shadow(2, 2, 4, const Color(0xFF000000));
          for (var i = 0; i < 3000; i++) {
            e
              ..textSize(sizes[i ~/ letters.length % sizes.length])
              ..textDynamic(letters[i % letters.length], 10, 10);
          }
        }

        for (var frame = 0; frame < 4; frame++) {
          paint(sketch);
          await endFrame();
          await Future<void>.delayed(const Duration(milliseconds: 300));
        }
        for (final size in sizes) {
          for (final letter in letters.split('')) {
            expect(pageOf(letter, size), isNotNull, reason: '$letter $size');
          }
        }
      },
    );

    test('look like ones with an image of their own', () async {
      void sketch(Flut5Engine e) => e
        ..textDynamic('abcdefgh', 12, 12)
        ..push()
        ..translate(200, 60)
        ..rotate(0.4)
        ..textDynamic('hgfedcba', 0, 0)
        ..pop();

      for (var i = 0; i < 8; i++) {
        glyph('abcdefgh'[i], 20);
      }
      final apart = await pixelsOf(sketch);
      expect(glyph('a', 20).image, isNot(same(glyph('b', 20).image)));
      cache.clear();
      final together = await pixelsOf(sketch);
      expect(together.any((byte) => byte != 255), isTrue);
      expect(worstDifference(together, apart), lessThanOrEqualTo(2));
    });

    test('look the same once they are on their page', () async {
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
      expect(pageOf('a', 20), isNull);

      paint(drawPagesFull);
      await moveToPages();
      expect(pageOf('a', 20), isNotNull);
      final slot = cache.atlasSlotFor(glyph('a', 20))!;
      final raster = glyph('a', 20).srcRect;
      expect(slot.right - slot.left, lessThan(raster.width));
      expect(slot.bottom - slot.top, lessThan(raster.height));

      final onPage = await pixelsOf(sketch);
      expect(waiting.any((byte) => byte != 255), isTrue);
      expect(
        worstDifference(waiting, onPage),
        // How a turned sprite is rounded depends on the size of its image, and
        // most on the software GPU of `flutter test --enable-impeller`. On the
        // GPU of a Mac the same text stays within 4.
        lessThanOrEqualTo(ui.ImageFilter.isShaderFilterSupported ? 14 : 2),
      );
    });

    test('mix with glyphs that are on a page, in order', () async {
      paint(drawPagesFull);
      await moveToPages();
      void sketch(Flut5Engine e) {
        // Overlapping, so a sprite out of order would show.
        for (var i = 0; i < 12; i++) {
          e
            ..fill(i.isEven ? const Color(0xFFCC2222) : const Color(0xFF22AA44))
            ..textDynamic(i.isEven ? 'abc' : 'XYZ', 20.0 + i * 7, 20);
        }
      }

      final mixed = await pixelsOf(sketch);
      expect(pageOf('a', 20), isNotNull);
      expect(pageOf('X', 20), isNull);

      paint((e) => drawOften(e, 'XYZ'));
      await moveToPages();
      expect(pageOf('X', 20), isNotNull);
      expect(
        worstDifference(mixed, await pixelsOf(sketch)),
        lessThanOrEqualTo(mostRounding),
      );
    });

    test('stay where they are while few are drawn', () async {
      Future<void> drawFrames(int frames) async {
        for (var i = 0; i < frames; i++) {
          paint((e) => e.textDynamic('ab', 10, 10));
          await endFrame();
        }
      }

      // Drawing the smallest page costs as much as 64 sprites.
      await drawFrames(25);
      expect(pageOf('a', 20), isNull);
      await drawFrames(25);
      expect(pageOf('a', 20), isNotNull);
    });

    test('wait for each other, so the page is drawn once for all', () async {
      var redraws = 0;
      ui.Image? image;
      for (var frame = 0; frame < 50; frame++) {
        // A new one every frame, and enough sprites to be worth a page.
        paint((e) => drawOften(e, 'A${String.fromCharCode(0x42 + frame)}'));
        await endFrame();
        final now = pageOf('A', 20)?.image;
        if (!identical(now, image)) redraws++;
        image = now;
      }
      expect(redraws, inInclusiveRange(1, 2));
    });

    test('leave little of their page empty', () async {
      const letters = 'abcdefghijklmnopqrstuvwxyz';
      const sizes = [44.0, 12.0, 36.0, 20.0, 28.0];
      // Large and small ones take turns.
      void sketch(Flut5Engine e) {
        for (var i = 0; i < 1000; i++) {
          e
            ..textSize(sizes[i % sizes.length])
            ..textDynamic(letters[i % letters.length], 10, 10);
        }
      }

      for (var i = 0; i < 20; i++) {
        paint(sketch);
        await endFrame();
      }
      var ink = 0.0;
      final pages = <Flut5GlyphAtlasPage>{};
      final places = <Rect>[];
      for (final size in sizes) {
        for (final letter in letters.split('')) {
          final slot = cache.atlasSlotFor(glyph(letter, size))!;
          final place = Rect.fromLTRB(
            slot.left,
            slot.top,
            slot.right,
            slot.bottom,
          );
          expect(slot.page, isNotNull, reason: '$letter $size');
          expect(places.any(place.overlaps), isFalse);
          places.add(place);
          pages.add(slot.page!);
          ink += place.width * place.height;
        }
      }
      final page = pages.single;
      expect(ink / (page.width * page.height), greaterThan(0.6));
    });

    test('take the place of those no longer in use', () async {
      paint(drawPagesFull);
      await moveToPages();
      final slot = cache.atlasSlotFor(glyph('a', 20))!;
      expect(slot.isValid, isTrue);

      final timeout = cache.timeoutFrames;
      addTearDown(() => cache.timeoutFrames = timeout);
      cache.timeoutFrames = 2;
      for (var i = 0; i < 4; i++) {
        paint((e) => drawOften(e, 'ab'));
        await endFrame();
      }
      // Most of the page was empty, so it was started over.
      expect(slot.isValid, isFalse);
      cache.timeoutFrames = timeout;
      paint((e) => drawOften(e, 'ab'));
      await moveToPages();
      expect(pageOf('a', 20), isNotNull);
      expect(pageOf('a', 20), isNot(same(slot.page)));
    });

    test('fit on a page once their empty margins are gone', () async {
      const size = 150.0;
      paint((e) => drawOften(e, 'pp'), size: size);
      const most = Flut5GlyphAtlasPage.maxGlyphExtent;
      expect(glyph('p', size).srcRect.height, greaterThan(most));
      expect(cache.atlasSlotFor(glyph('p', size)), isNull);

      await moveToPages();
      final slot = cache.atlasSlotFor(glyph('p', size))!;
      expect(slot.page, isNotNull);
      expect(slot.bottom - slot.top, lessThan(most));
    });

    test('take one place each, however long their page waits', () async {
      const size = 150.0;
      // Too tall for sprites until their margins are gone, and so few that it
      // takes a while until drawing their page is worth it.
      for (var i = 0; i < 40; i++) {
        paint((e) => e.textDynamic('Hello', 10, 10), size: size);
        await endFrame();
      }
      const most = Flut5GlyphAtlasPage.maxGlyphExtent;
      expect(glyph('H', size).srcRect.height, greaterThan(most));
      expect(cache.atlasSlotFor(glyph('H', size)), isNull);
      expect(cache.atlasPageCount, 1);

      for (var i = 0; i < 5; i++) {
        paint((e) => drawOften(e, 'Hello'), size: size);
        await endFrame();
      }
      var ink = 0.0;
      for (final letter in 'Helo'.split('')) {
        final slot = cache.atlasSlotFor(glyph(letter, size))!;
        expect(slot.page, same(cache.atlasPage(0)), reason: letter);
        ink += (slot.right - slot.left) * (slot.bottom - slot.top);
      }
      expect(cache.atlasPageCount, 1);
      final page = cache.atlasPage(0)!;
      expect(ink / (page.width * page.height), greaterThan(0.5));
    });

    test('are all drawn when the cache has room for fewer', () async {
      void sketch(Flut5Engine e) => e
        ..textDynamic('abcdefghijklm', 10, 10)
        ..textDynamic('nopqrstuvwxyz', 10, 50);

      final roomy = await pixelsOf(sketch);
      cache
        ..clear()
        ..autoGrow = false
        ..maxCacheSize = 5;
      final cramped = await pixelsOf(sketch);
      expect(roomy.any((byte) => byte != 255), isTrue);
      expect(worstDifference(roomy, cramped), lessThanOrEqualTo(2));
    });

    test('free their image with the last of them', () {
      paint((e) => e.textDynamic('ab', 10, 10));
      final image = glyph('a', 20).image;
      cache.finishFrame();
      final timeout = cache.timeoutFrames;
      addTearDown(() => cache.timeoutFrames = timeout);
      cache.timeoutFrames = 2;
      for (var i = 0; i < 4; i++) {
        glyph('b', 20);
        cache.finishFrame();
      }
      expect(image.debugDisposed, isFalse);
      for (var i = 0; i < 4; i++) {
        cache.finishFrame();
      }
      expect(image.debugDisposed, isTrue);
    });

    test('leave nothing for the next frame when drawing them fails', () {
      void draw(double x, _CoverCanvas canvas) {
        final e = engine(20)..textDynamic('abc', x, 10);
        e.renderQueue.execute(canvas);
      }

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      expect(
        () => draw(200, _CoverCanvas(canvas, isOutOfMemory: true)),
        throwsStateError,
      );
      final next = _CoverCanvas(canvas);
      draw(10, next);
      recorder.endRecording().dispose();
      expect(next.cover!.right, lessThan(100));
    });

    test('outlive their eviction until the frame ends', () {
      cache.autoGrow = false;
      paint((e) => e.textDynamic('a', 10, 10));
      final first = glyph('a', 20);
      cache.maxCacheSize = 8;
      for (final char in 'bcdefghij'.split('')) {
        glyph(char, 20);
      }
      expect(glyph('a', 20), isNot(same(first)));
      expect(first.image.debugDisposed, isFalse);
      cache.finishFrame();
      expect(first.image.debugDisposed, isTrue);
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
      final left = (15 + i * 40) * screenScale;
      final right = math.min((50 + i * 40) * screenScale, screenWidth);
      var worst = 0;
      for (var y = 0; y < screenHeight; y++) {
        for (var x = left; x < right; x++) {
          for (var channel = 0; channel < 4; channel++) {
            final at = (y * screenWidth + x) * 4 + channel;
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

    /// Gets the "p" onto its page, where it has no empty margins.
    Future<void> waitForCrop() async {
      paint((e) => drawOften(e, 'ppp'), size: size);
      await moveToPages();
      final slot = cache.atlasSlotFor(glyph('p', size))!;
      expect(slot.page, isNotNull);
      expect(
        slot.bottom - slot.top,
        lessThan(glyph('p', size).srcRect.height - 20),
      );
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

    void Function(Flut5Engine e) blurred(double radius) => (e) {
      e.blur(radius);
      tilted(e);
    };

    void Function(Flut5Engine e) blurredTogether(double radius) => (e) {
      e.beginBlur(radius);
      tilted(e);
      e.endBlur();
    };

    test('covers as much as before in blurred layers', () async {
      final whole = coverOf(tilted);
      await waitForCrop();
      expect(coverOf(tilted).height, lessThan(whole.height - 20));
      for (final sketch in [blurred(2), blurredTogether(2)]) {
        expect(coverOf(sketch), rectMoreOrLessEquals(whole, epsilon: 0.001));
      }
    }, skip: kIsWeb && !kIsWasm ? 'CanvasKit never shrinks a layer' : false);

    test('stays in place when blurred', () async {
      for (final sketch in [blurred(2), blurredTogether(2)]) {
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
        expect(whole.any((byte) => byte < 200), isTrue);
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

  for (final replays in [false, true]) {
    test('Text looks the same whatever happens to its pages'
        '${replays ? ', where images replay their pictures' : ''}', () async {
      debugPictureImagesReplay = replays;
      const letters = 'abcdefghijklmnopqrstuvwxyz';
      // Some share letters and sizes, so parts of a page stay in use.
      void drawSketch(Flut5Engine e, int number) {
        final random = math.Random(number);
        if (number % 3 == 0) e.shadow(2, 2, 3, const Color(0xFF884400));
        for (var i = 0; i < 24; i++) {
          final first = random.nextInt(20);
          e
            ..textSize(const [12.0, 18.0, 26.0, 40.0][random.nextInt(4)])
            ..textDynamic(
              letters.substring(first, first + 1 + random.nextInt(5)),
              280 * random.nextDouble(),
              90 * random.nextDouble(),
            );
        }
      }

      const sketchCount = 12;
      final expected = <Uint8List>[];
      for (var number = 0; number < sketchCount; number++) {
        cache.clear();
        expected.add(await pixelsOf((e) => drawSketch(e, number)));
        expect(expected.last.any((byte) => byte != 255), isTrue);
      }

      cache.clear();
      final timeout = cache.timeoutFrames;
      addTearDown(() => cache.timeoutFrames = timeout);
      cache.timeoutFrames = 40;
      final random = math.Random(5);
      final pages = <ui.Image>{};
      for (var round = 0; round < 40; round++) {
        final number = random.nextInt(sketchCount);
        final frames = 5 + random.nextInt(60);
        for (var frame = 0; frame < frames; frame++) {
          paint((e) => drawSketch(e, number));
          cache.finishFrame();
          if (frame % 8 == 0) await endFrame();
        }
        final now = await pixelsOf((e) => drawSketch(e, number));
        expect(
          worstDifference(now, expected[number]),
          lessThanOrEqualTo(mostRounding),
          reason: 'round $round, sketch $number',
        );
        final page = cache.atlasPage(0)?.image;
        if (page != null) pages.add(page);
      }
      // They have been drawn again and again meanwhile.
      expect(pages.length, greaterThan(5));
    });
  }

  group('The image glyphs were made in', () {
    Future<Uint8List> bytesOf(ui.Image image) async =>
        (await image.toByteData())!.buffer.asUint8List();

    /// Goes on drawing [sketch] for [frames] frames.
    void drawFor(int frames, void Function(Flut5Engine e) sketch) {
      for (var i = 0; i < frames; i++) {
        paint(sketch);
        cache.finishFrame();
      }
    }

    /// Draws the letters a to h until only their page is left.
    Future<void> leaveOnlyThePage() async {
      paint(drawPagesFull);
      await moveToPages();
      drawFor(120, drawPagesFull);
      expect(cache.atlasSheetCount, 0);
    }

    void sketch(Flut5Engine e) => e
      ..textDynamic('abcdefgh', 12, 12)
      ..push()
      ..translate(200, 60)
      ..rotate(0.4)
      ..textDynamic('hgfedcba', 0, 0)
      ..pop();

    test('goes once all of them are on a page', () async {
      paint(drawPagesFull);
      final image = glyph('a', 20).image;
      await moveToPages();
      expect(image.debugDisposed, isFalse);
      final before = await pixelsOf(sketch);

      drawFor(120, drawPagesFull);
      expect(image.debugDisposed, isTrue);
      expect(cache.atlasSheetCount, 0);
      final after = await pixelsOf(sketch);
      expect(before.any((byte) => byte != 255), isTrue);
      expect(worstDifference(before, after), 0);
      expect(cache.atlasSheetCount, 0);
    });

    test('stays while one of them is on no page', () async {
      const small = 10.0, tooBig = 172.0;
      void drawSmall(Flut5Engine e) {
        e.textSize(small);
        drawPagesFull(e);
      }

      paint((e) {
        drawSmall(e);
        e
          ..textSize(tooBig)
          ..textDynamic('Z', 10, 10);
      });
      final image = glyph('a', small).image;
      expect(glyph('Z', tooBig).image, same(image));
      await moveToPages();
      drawFor(120, drawSmall);
      expect(cache.atlasSlotFor(glyph('Z', tooBig)), isNull);
      expect(pageOf('a', small), isNotNull);
      expect(image.debugDisposed, isFalse);
    });

    test('is made again as it was when it is needed', () async {
      paint(drawPagesFull);
      final before = await bytesOf(glyph('a', 20).image);
      await moveToPages();
      drawFor(120, drawPagesFull);
      expect(cache.atlasSheetCount, 0);

      final again = glyph('a', 20).image;
      expect(cache.atlasSheetCount, 1);
      final after = await bytesOf(again);
      expect(before.any((byte) => byte != 0), isTrue);
      expect(after, before);
    });

    test('is kept longer after it was needed again', () async {
      await leaveOnlyThePage();
      final again = glyph('a', 20).image;
      drawFor(90, drawPagesFull);
      expect(again.debugDisposed, isFalse);
      drawFor(90, drawPagesFull);
      expect(again.debugDisposed, isTrue);
    });

    test('is there for a shadow that comes later', () async {
      void shadowed(Flut5Engine e) => e
        ..shadow(3, 3, 4, const Color(0xFF000000))
        ..textDynamic('abcdefgh', 12, 12);

      final expected = await pixelsOf(shadowed);
      cache.clear();
      await leaveOnlyThePage();
      final late = await pixelsOf(shadowed);
      expect(expected.any((byte) => byte != 255), isTrue);
      expect(worstDifference(expected, late), lessThanOrEqualTo(2));
    });

    test('is not needed to start a page over', () async {
      await leaveOnlyThePage();
      void few(Flut5Engine e) => drawOften(e, 'ab');
      final before = await pixelsOf((e) => e.textDynamic('ab', 12, 12));
      final slot = cache.atlasSlotFor(glyph('a', 20))!;

      final timeout = cache.timeoutFrames;
      addTearDown(() => cache.timeoutFrames = timeout);
      cache.timeoutFrames = 2;
      drawFor(4, few);
      expect(slot.isValid, isFalse);
      expect(pageOf('a', 20), isNotNull);
      expect(cache.atlasSheetCount, 0);
      final after = await pixelsOf((e) => e.textDynamic('ab', 12, 12));
      expect(before.any((byte) => byte != 255), isTrue);
      expect(worstDifference(before, after), lessThanOrEqualTo(2));
    });
  });

  group('Where images replay their pictures', () {
    setUp(() => debugPictureImagesReplay = true);

    test('sheets stay with their glyphs, and go with them', () async {
      paint(drawPagesFull);
      final image = glyph('a', 20).image;
      await moveToPages();
      for (var i = 0; i < 120; i++) {
        paint(drawPagesFull);
        cache.finishFrame();
      }
      expect(image.debugDisposed, isFalse);
      expect(cache.atlasSheetCount, 1);

      final timeout = cache.timeoutFrames;
      addTearDown(() => cache.timeoutFrames = timeout);
      cache.timeoutFrames = 2;
      for (var i = 0; i < 40; i++) {
        cache.finishFrame();
      }
      expect(image.debugDisposed, isTrue);
      expect(cache.atlasSheetCount, 0);
    });

    /// Whether any pixel of [slot] is set on its page.
    Future<bool> isInkAt(Flut5GlyphAtlasSlot slot) async {
      final image = slot.page!.image!;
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
      paint(drawPagesFull);
      await moveToPages();
      final gone = cache.atlasSlotFor(glyph('a', 20))!;
      final kept = cache.atlasSlotFor(glyph('h', 20))!;
      expect(await isInkAt(gone), isTrue);
      expect(await isInkAt(kept), isTrue);

      // Push the oldest glyph out, then bring the page to be redrawn.
      for (final char in 'bcdefgh'.split('')) {
        glyph(char, 20);
      }
      cache.maxCacheSize = 8;
      glyph('Q', 20);
      paint((e) => drawOften(e, 'Q'));
      await moveToPages();

      final added = cache.atlasSlotFor(glyph('Q', 20))!;
      expect(added.page, same(kept.page));
      expect(await isInkAt(added), isTrue);
      expect(await isInkAt(kept), isTrue);
      expect(await isInkAt(gone), isFalse);
    });
  });
}

/// Draws on [_target] and keeps the part of the sketch that images and
/// sprites cover, and the images that sprites come from.
class _CoverCanvas(
  final Canvas _target, {
  final List<ui.Image>? _atlases,
  final bool _isOutOfMemory = false,
}) implements Canvas {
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
    if (_isOutOfMemory) throw StateError('Out of memory');
    _atlases?.add(atlas);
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
