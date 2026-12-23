// When the browser's GPU is asked to give back what a sketch no longer draws:
// * only after enough has become unused, not all the time, and never in a
//   native app;
// * down to what is still drawn, so that nothing has to be sent to it again;
// * with the usual limit in place again right after;
// * and never where an image could be at the end of a long chain that would have
//   to be replayed for its pixels.
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_picture_images.dart';
import 'package:flut5/core/render/flut5_skia_cache.dart';
import 'package:flut5/core/render/flut5_trail_chain.dart';
import 'package:flut5/image/flut5_image.dart';
import 'package:flut5/image/flut5_image_handles.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const int _megabyte = 1 << 20;
const int _usualLimit = 256 * _megabyte;

void main() {
  final limits = <int>[];

  Future<void> drawFrames(
    WidgetTester tester,
    int count, {
    List<ui.Image> images = const [],
  }) async {
    for (var i = 0; i < count; i++) {
      images.forEach(Flut5ImageHandles.hold);
      tester.binding.scheduleFrame();
      await tester.pump();
      images.forEach(Flut5ImageHandles.release);
    }
  }

  /// Runs [body] with [limits] as the ones Skia was given, and leaves nothing
  /// behind for the next test.
  void testLimits(
    String description,
    Future<void> Function(WidgetTester tester) body, {
    bool inBrowser = true,
  }) {
    testWidgets(description, (tester) async {
      Flut5SkiaCache.debugIsNeeded = inBrowser;
      limits.clear();
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.skia, (call) async {
        if (call.method == 'Skia.setResourceCacheMaxBytes') {
          limits.add(call.arguments as int);
        }
        return null;
      });
      try {
        await body(tester);
        Flut5PictureImages.debugForgetChains();
        Flut5SkiaCache.noteUnused(16 * _megabyte);
        await drawFrames(tester, 1300);
      } finally {
        Flut5SkiaCache.debugIsNeeded = null;
        messenger.setMockMethodCallHandler(SystemChannels.skia, null);
      }
    });
  }

  testLimits('gives back once there is enough to win', (tester) async {
    Flut5SkiaCache.noteUnused(10 * _megabyte);
    await drawFrames(tester, 100);
    expect(limits, isEmpty);

    Flut5SkiaCache.noteUnused(10 * _megabyte);
    await drawFrames(tester, 100);
    expect(limits, hasLength(2));
    expect(limits.first, lessThan(32 * _megabyte));
    expect(limits.last, _usualLimit);
  });

  testLimits('leaves native apps alone', (tester) async {
    Flut5SkiaCache.noteUnused(200 * _megabyte);
    await drawFrames(tester, 100);
    expect(limits, isEmpty);
  }, inBrowser: false);

  testLimits('keeps the images that are drawn', (tester) async {
    Flut5SkiaCache.noteUnused(20 * _megabyte);
    await drawFrames(tester, 100);
    final withoutImages = limits.first;
    await drawFrames(tester, 600);
    limits.clear();

    // 40 MB, one of them only drawn now and then.
    final often = _FakeImage(2048, 2560), rarely = _FakeImage(2048, 2560);
    Flut5SkiaCache.noteUnused(20 * _megabyte);
    await drawFrames(tester, 20, images: [often]);
    await drawFrames(tester, 1, images: [often, rarely]);
    await drawFrames(tester, 60, images: [often]);
    expect(limits, [withoutImages + 40 * _megabyte, _usualLimit]);
  });

  testLimits('keeps images that two canvases draw in turns', (tester) async {
    Flut5SkiaCache.noteUnused(20 * _megabyte);
    await drawFrames(tester, 100);
    final withoutImages = limits.first;
    await drawFrames(tester, 600);
    limits.clear();

    // One canvas always still holds it when the other lets go.
    final shared = _FakeImage(2048, 2560);
    Flut5ImageHandles.hold(shared);
    Flut5SkiaCache.noteUnused(20 * _megabyte);
    await drawFrames(tester, 80, images: [shared]);
    Flut5ImageHandles.release(shared);
    expect(limits, [withoutImages + 20 * _megabyte, _usualLimit]);
  });

  testLimits('does not count images that are gone', (tester) async {
    Flut5SkiaCache.noteUnused(20 * _megabyte);
    await drawFrames(tester, 100);
    final withoutImages = limits.first;
    await drawFrames(tester, 600);
    limits.clear();

    Flut5SkiaCache.noteUnused(20 * _megabyte);
    for (var i = 0; i < 80; i++) {
      // Like a sketch that changes the pixels of an image in every frame.
      final image = _FakeImage(2048, 2560);
      await drawFrames(tester, 1, images: [image]);
      Flut5ImageHandles.disposeWhenReleased(image);
      expect(image.isGone, isTrue);
    }
    // At most the one that was there at the end.
    expect(limits.first, lessThanOrEqualTo(withoutImages + 20 * _megabyte));
  });

  testLimits('changes nothing where nearly all of it is drawn', (tester) async {
    final images = [for (var i = 0; i < 4; i++) _FakeImage(4096, 4096)];
    Flut5SkiaCache.noteUnused(20 * _megabyte);
    await drawFrames(tester, 100, images: images);
    expect(limits, isEmpty);
  });

  group('where images replay their pictures', () {
    setUp(() {
      debugPictureImagesReplay = true;
      Flut5PictureImages.debugForgetChains();
    });
    tearDown(() {
      debugPictureImagesReplay = null;
      Flut5PictureImages.debugForgetChains();
    });

    ui.Picture emptyPicture() {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder);
      return recorder.endRecording();
    }

    testLimits('waits for a trail to end its chain', (tester) async {
      final chain = Flut5TrailChain(onCaughtUp: () {});
      final picture = emptyPicture();
      chain.add(picture.toImageSync(1, 1), [picture]);
      Flut5SkiaCache.noteUnused(20 * _megabyte);
      await drawFrames(tester, 40);
      // Its last image is drawn a little longer.
      chain.end();
      await drawFrames(tester, 100);
      expect(limits, isEmpty);

      await drawFrames(tester, 100);
      expect(limits, hasLength(2));
      chain.dispose();
    });

    testLimits('counts the links of a chain that has ended', (tester) async {
      final chain = Flut5TrailChain(onCaughtUp: () {});
      final picture = emptyPicture();
      for (var i = 0; i < 6; i++) {
        chain.add(_FakeImage(1024, 1024), [picture]);
      }
      await drawFrames(tester, 200);
      expect(limits, isEmpty);

      chain.end();
      await drawFrames(tester, 100);
      expect(limits, hasLength(2));
      picture.dispose();
      chain.dispose();
    });

    testLimits('allows images made from images', (tester) async {
      var image = Flut5Image.create(8, 8);
      for (var i = 0; i < 3; i++) {
        image = image.getRegion(0, 0, 8, 8);
      }
      Flut5SkiaCache.noteUnused(20 * _megabyte);
      await drawFrames(tester, 100);
      expect(limits, hasLength(2));
    });

    testLimits('stops for long chains of images', (tester) async {
      final image = Flut5Image.create(8, 8);
      for (var i = 0; i < 6; i++) {
        image.resize(9 + i, 8);
      }
      Flut5SkiaCache.noteUnused(20 * _megabyte);
      await drawFrames(tester, 700);
      expect(limits, isEmpty);
    });

    testLimits('stops for images it knows nothing about', (tester) async {
      final picture = emptyPicture();
      Flut5Image.fromUiImage(picture.toImageSync(1, 1));
      picture.dispose();
      Flut5SkiaCache.noteUnused(20 * _megabyte);
      await drawFrames(tester, 700);
      expect(limits, isEmpty);
    });
  });

  testLimits('waits a while before it does so again', (tester) async {
    Flut5SkiaCache.noteUnused(20 * _megabyte);
    await drawFrames(tester, 100);
    expect(limits, hasLength(2));

    Flut5SkiaCache.noteUnused(20 * _megabyte);
    await drawFrames(tester, 450);
    expect(limits, hasLength(2));
    await drawFrames(tester, 150);
    expect(limits, hasLength(4));
  });
}

/// An image that is only a size.
class _FakeImage(@override final int width, @override final int height)
    extends Fake
    implements ui.Image {
  bool isGone = false;

  @override
  void dispose() => isGone = true;
}
