// The trail of a sketch on a Flut5TrailSurface, which is WebGL in a browser.
// Here a surface that draws with Flutter stands in for it, so a trail on it has
// to look exactly as it does without one, in every single frame: while pictures
// or the pixels of images are still on their way, when a frame can't be drawn
// there, and when the surface breaks.
//
// `flutter test --platform chrome` has no shaders, so this only runs on the VM.
// In a browser the scenes with a trail of `bench/` run on the real one.
@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_gpu_trail.dart';
import 'package:flut5/core/render/flut5_shape_mesh.dart';
import 'package:flut5/core/render/flut5_snapshot_size.dart';
import 'package:flut5/core/render/flut5_trail_proof.dart';
import 'package:flut5/core/render/flut5_trail_shaders.dart';
import 'package:flut5/core/render/flut5_trail_surface.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const double _pixelRatio = 2;
const Size _view = Size(160, 100);

/// Draws its frames with Flutter.
class _FlutterSurface({
  /// Whether a picture is there one frame after it was asked for.
  final bool isLate = false,

  @override var bool isReady = true,
}) implements Flut5TrailSurface {
  bool isClaimed = false;
  int releases = 0;

  Flut5TrailSurface? claim() {
    if (isClaimed) return null;
    isClaimed = true;
    return this;
  }

  final Map<ui.Image, Uint8List> pixels = Map.identity();
  Iterable<ui.Image> get images => pixels.keys;
  ui.Image? _trail;
  ui.Image? _arriving;
  int _arrivingCount = 0;
  int width = 1;
  int height = 1;

  @override
  bool isBroken = false;

  /// What its next [draw] throws.
  Object? failure;

  @override
  void giveUp(Object error) => isBroken = true;

  @override
  int longestSide = 4096;

  @override
  int frameCount = 0;

  @override
  void resize(int width, int height) {
    this.width = width;
    this.height = height;
    clear();
  }

  @override
  void clear() {
    _trail?.dispose();
    _trail = null;
    _arriving?.dispose();
    _arriving = null;
  }

  @override
  void drawPicture(Uint8List rgba, int width, int height) {
    _draw((canvas) {
      for (var i = 0; i < width * height; i++) {
        final alpha = rgba[4 * i + 3];
        if (alpha == 0) continue;
        int straight(int channel) =>
            (rgba[4 * i + channel] * 255 / alpha).round();
        canvas.drawRect(
          Rect.fromLTWH((i % width).toDouble(), (i ~/ width).toDouble(), 1, 1),
          Paint()
            ..isAntiAlias = false
            ..blendMode = BlendMode.src
            ..color = Color.fromARGB(
              alpha,
              straight(0),
              straight(1),
              straight(2),
            ),
        );
      }
    });
  }

  @override
  void addImage(ui.Image image, Uint8List rgba) {
    expect(rgba.length, image.width * image.height * 4);
    pixels[image] = rgba;
  }

  @override
  void removeImage(ui.Image image) => pixels.remove(image);

  @override
  void draw(Flut5ShapeMesh frame, Size size) {
    if (failure case final failure?) throw failure;
    for (final part in frame.parts) {
      for (var i = 0; i < part.images.count; i++) {
        expect(images, contains(part.images.imageAt(i)));
      }
    }
    _draw((canvas) {
      canvas.scale(width / size.width, height / size.height);
      frame.drawParts(canvas);
    });
    frameCount++;
  }

  void _draw(void Function(Canvas canvas) draw) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    if (_trail case final trail?) canvas.drawImage(trail, .zero, Paint());
    draw(canvas);
    final picture = recorder.endRecording();
    _trail?.dispose();
    _trail = picture.toImageSync(width, height);
    picture.dispose();
  }

  @override
  bool get hasPictureAtOnce => !isLate;

  @override
  ({ui.Image image, int frameCount})? takePicture() {
    final asked = _trail?.clone();
    if (!isLate) {
      return asked == null ? null : (image: asked, frameCount: frameCount);
    }
    final there = _arriving;
    final count = _arrivingCount;
    _arriving = asked;
    _arrivingCount = frameCount;
    return there == null ? null : (image: there, frameCount: count);
  }

  @override
  void release() {
    releases++;
    isClaimed = false;
    pixels.clear();
    clear();
  }
}

/// A trail of shapes and, from step [imagesFrom] on, images.
class _TrailSketch({
  final int? imagesFrom,
  final int? clipAt,

  /// Whether every frame has panels that cut off what is drawn in them.
  final bool hasPanels = false,
  final int? opaqueAt,

  /// By default as many as it takes for a mesh without a surface as well.
  final int shapes = 60,
  final bool loops = false,
  final Color? setupColor,

  /// Whether each shape blends in another way than the one before. They are
  /// upright rects on whole pixels then: with that few of a kind, those without a
  /// surface aren't drawn in a mesh, where edges look a little different.
  final bool blends = false,
}) extends Flut5Sketch {
  static const _blendModes = [BLEND, ADD, SCREEN, MULTIPLY];

  int step = 0;
  final List<Flut5Image> pictures = [];

  @override
  void setup() {
    if (!loops) noLoop();
    frameSnapshotResolutionFactor = 1.0;
    if (setupColor case final color?) background(color);
    for (var i = 0; i < 2; i++) {
      pictures.add(Flut5Image.fromUiImage(_picture(18, 14, i)));
    }
  }

  @override
  void draw() {
    final step = this.step++;
    if (step == opaqueAt) {
      background(const Color(0xFF402010));
    } else {
      background(const Color.fromARGB(30, 20, 30, 60));
    }
    noStroke();
    for (var i = 0; i < shapes; i++) {
      fill(Color.fromARGB(200, 40 * i % 256, 255 - 30 * i % 256, 120));
      if (blends) {
        blendMode(_blendModes[i * 7 % 5 % 4]);
        rect(4.0 + step * 11 % 100 + i % 40, 8.0 + (step + i) % 5 * 14, 16, 19);
        continue;
      }
      circle(
        12.3 + step * 11.7 % 100 + i % 40,
        20.6 + (step + i) % 5 * 14.4,
        shapes > 1000 ? 3 : 16.2,
      );
    }
    if (blends) {
      blendMode(BLEND);
    } else {
      stroke(const Color(0xB46EC8FF));
      strokeWeight(1.3);
      line(5.1, 90.2 - step * 4.3, 150.8, 8.4 + step * 6.1);
    }
    if (step >= (imagesFrom ?? 1000)) {
      image(pictures[step % 2], 20.0 + 9 * step, 50);
    }
    if (hasPanels) _drawPanels(step);
    if (step == clipAt) {
      push();
      clipPath([
        const Offset(30, 20),
        const Offset(90, 20),
        const Offset(60, 70),
      ]);
      fill(const Color(0xFFFF2020));
      rect(20, 10, 60, 50);
      pop();
    }
  }

  /// Upright rects on whole pixels, which look the same however they are drawn.
  void _drawPanels(int step) {
    noStroke();
    push();
    translate(20, 10);
    clipRect(0, 0, 50, 40, radius: 9);
    fill(const Color(0xA0204060));
    rect(-10, -10, 80, 80);
    fill(const Color(0xFFFFD040));
    rect(-10.0 + 6 * step, 20, 30, 40);
    pop();
    push();
    clipRect(84, 20, 60, 50);
    fill(const Color(0xFF2050A0));
    rect(80, 10, 70, 70);
    push();
    clipRect(94, 0, 90, 40);
    blendMode(SCREEN);
    fill(const Color(0xC0A03010));
    rect(80, 10.0 + 4 * step, 70, 20);
    pop();
    fill(const Color(0xFF60FF60));
    rect(130, 60, 40, 40);
    pop();
    fill(const Color(0xFFFFFFFF));
    rect(150, 90, 10, 10);
  }
}

class _BlurredSketch() extends Flut5Sketch {
  bool drawsBlurred = true;

  @override
  void setup() => noLoop();

  @override
  void draw() {
    background(const Color.fromARGB(30, 20, 30, 60));
    circle(40, 40, 20);
    if (!drawsBlurred) return;
    blur(2);
    circle(80, 50, 40);
    noBlur();
  }
}

ui.Image _picture(int width, int height, int seed) {
  final recorder = ui.PictureRecorder();
  Canvas(recorder)
    ..drawColor(Color(0xFF3050A0 + seed * 0x503000), BlendMode.src)
    ..drawCircle(
      const Offset(7, 7),
      5,
      Paint()..color = const Color(0x90FFE0A0),
    );
  final picture = recorder.endRecording();
  final image = picture.toImageSync(width, height);
  picture.dispose();
  return image;
}

final GlobalKey _boundary = GlobalKey();

Future<void> _show(
  WidgetTester tester,
  List<Flut5Sketch> sketches, {
  Size? size,
}) => tester.pumpWidget(
  Directionality(
    textDirection: TextDirection.ltr,
    child: RepaintBoundary(
      key: _boundary,
      child: Stack(
        children: [
          for (final sketch in sketches)
            Positioned(
              key: ValueKey(sketch),
              left: 0,
              top: 0,
              width: (size ?? _view).width,
              height: (size ?? _view).height,
              child: Flut5Canvas(sketch: sketch),
            ),
        ],
      ),
    ),
  ),
);

/// Impeller doesn't hand out the pixels of a snapshot during a widget test, for
/// a trail to go on from. It never has to: only browsers have a surface.
final bool _readsNoSnapshots = ui.ImageFilter.isShaderFilterSupported;

/// Lets what was asked for in the last frame arrive.
Future<void> _wait(WidgetTester tester) => tester.runAsync(
  () => Future<void>.delayed(const Duration(milliseconds: 10)),
);

Future<Uint8List> _screen(WidgetTester tester) async {
  final boundary =
      _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  late Uint8List pixels;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: _pixelRatio);
    pixels = (await image.toByteData())!.buffer.asUint8List();
    image.dispose();
  });
  return pixels;
}

/// What the screen shows after each of [frames] frames of [sketch].
Future<List<Uint8List>> _screens(
  WidgetTester tester,
  _TrailSketch sketch, {
  required int frames,
  Flut5TrailSurface? Function()? claim,
  void Function(int frame)? beforeFrame,
}) async {
  Flut5TrailSurface.debugClaim = claim ?? () => null;
  await _show(tester, [sketch]);
  await tester.pump();
  final screens = <Uint8List>[];
  for (var frame = 0; frame < frames; frame++) {
    beforeFrame?.call(frame);
    if (frame > 0) sketch.redraw();
    await tester.pump(const Duration(milliseconds: 16));
    screens.add(await _screen(tester));
    await _wait(tester);
  }
  expect(sketch.flut5.frameCount, frames);
  await tester.pumpWidget(const SizedBox());
  return screens;
}

int _largestDifference(Uint8List a, Uint8List b) {
  expect(a.length, b.length);
  var largest = 0;
  for (var i = 0; i < a.length; i++) {
    final difference = (a[i] - b[i]).abs();
    if (difference > largest) largest = difference;
  }
  return largest;
}

/// Pictures that went through [_FlutterSurface.drawPicture] are rounded once
/// more.
void _expectSameScreens(List<Uint8List> actual, List<Uint8List> expected) {
  for (var frame = 0; frame < expected.length; frame++) {
    expect(
      _largestDifference(actual[frame], expected[frame]),
      lessThanOrEqualTo(2),
      reason: 'frame $frame',
    );
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    Flut5Shaders.debugLoadsShapes = true;
    await Flut5Shaders.load();
  });
  setUp(() {
    Flut5ShapeMesh.debugIsUsed = true;
    Flut5RenderQueue.debugWebBatching = true;
  });
  tearDown(() {
    Flut5RenderQueue.debugWebBatching = null;
    Flut5ShapeMesh.debugIsUsed = null;
    Flut5TrailSurface.debugClaim = null;
  });

  void setView(WidgetTester tester) {
    tester.view.physicalSize = _view * _pixelRatio;
    tester.view.devicePixelRatio = _pixelRatio;
    addTearDown(tester.view.reset);
  }

  for (final isLate in [false, true]) {
    final arrival = isLate ? 'a frame later' : 'at once';
    group('A trail on a surface whose pictures arrive $arrival looks the same '
        'in every frame', () {
      Future<_FlutterSurface> expectSame(
        WidgetTester tester,
        _TrailSketch Function() create, {
        int frames = 9,
        bool isReady = true,
        void Function(_FlutterSurface surface, int frame)? beforeFrame,
      }) async {
        setView(tester);
        final expected = await _screens(tester, create(), frames: frames);
        final surface = _FlutterSurface(isLate: isLate, isReady: isReady);
        final actual = await _screens(
          tester,
          create(),
          frames: frames,
          claim: surface.claim,
          beforeFrame: (frame) => beforeFrame?.call(surface, frame),
        );
        _expectSameScreens(actual, expected);
        expect(surface.releases, 1);
        return surface;
      }

      testWidgets('with shapes', (tester) async {
        final surface = await expectSame(tester, _TrailSketch.new);
        expect(surface.frameCount, 9);
      });

      testWidgets('with shapes that blend in different ways', (tester) async {
        final surface = await expectSame(
          tester,
          () => _TrailSketch(
            setupColor: const Color(0xFF305070),
            blends: true,
            imagesFrom: 2,
          ),
        );
        expect(surface.frameCount, greaterThan(6));
      });

      testWidgets('over what setup() drew', (tester) async {
        final surface = await expectSame(
          tester,
          () => _TrailSketch(setupColor: const Color(0xFF305070)),
        );
        expect(surface.frameCount, greaterThan(5));
      });

      testWidgets('while it waits for the pixels of images', (tester) async {
        final surface = await expectSame(
          tester,
          () => _TrailSketch(imagesFrom: 3),
        );
        expect(surface.frameCount, greaterThan(6));
      });

      testWidgets('when a frame has something else in it', (tester) async {
        final surface = await expectSame(tester, () => _TrailSketch(clipAt: 4));
        expect(surface.frameCount, inInclusiveRange(3, 4));
      });

      testWidgets('with panels that cut off what is in them', (tester) async {
        final surface = await expectSame(
          tester,
          () => _TrailSketch(
            hasPanels: true,
            setupColor: const Color(0xFF402010),
          ),
        );
        expect(surface.frameCount, greaterThan(5));
      });

      testWidgets('when a frame covers the trail', (tester) async {
        final surface = await expectSame(
          tester,
          () => _TrailSketch(opaqueAt: 4),
        );
        expect(surface.frameCount, 8);
      });

      testWidgets('when it breaks', (tester) async {
        final surface = await expectSame(
          tester,
          _TrailSketch.new,
          beforeFrame: (surface, frame) => surface.isBroken = frame >= 5,
        );
        expect(surface.frameCount, 5);
      });

      testWidgets('when drawing on it fails', (tester) async {
        final surface = await expectSame(
          tester,
          _TrailSketch.new,
          beforeFrame: (surface, frame) {
            if (frame >= 5) surface.failure = StateError('no such program');
          },
        );
        expect(surface.frameCount, 5);
        expect(surface.isBroken, isTrue);
      });

      testWidgets('when it is ready later than the sketch', (tester) async {
        final surface = await expectSame(
          tester,
          _TrailSketch.new,
          isReady: false,
          beforeFrame: (surface, frame) => surface.isReady = frame >= 4,
        );
        expect(surface.frameCount, inInclusiveRange(3, 5));
      });
    });
  }

  testWidgets('Another size of the canvas starts a new trail on it', (
    tester,
  ) async {
    setView(tester);
    final surface = _FlutterSurface();
    Flut5TrailSurface.debugClaim = surface.claim;
    final sketch = _TrailSketch();
    await _show(tester, [sketch]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect((surface.width, surface.height), (320, 200));
    await _show(tester, [sketch], size: const Size(100, 60));
    for (var frame = 0; frame < 40; frame++) {
      sketch.redraw();
      await tester.pump(const Duration(milliseconds: 16));
      await _wait(tester);
    }
    expect((surface.width, surface.height), (200, 120));
    expect(sketch.flut5.frameSnapshot!.width, 200);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Two sketches share it one after the other', (tester) async {
    setView(tester);
    final surface = _FlutterSurface();
    Flut5TrailSurface.debugClaim = surface.claim;
    Flut5.instanceMode = true;
    addTearDown(() => Flut5.instanceMode = false);
    final first = _TrailSketch(), second = _TrailSketch();
    Future<void> frames(List<_TrailSketch> sketches, int count) async {
      for (var frame = 0; frame < count; frame++) {
        for (final sketch in sketches) {
          sketch.redraw();
        }
        await tester.pump(const Duration(milliseconds: 16));
        await _wait(tester);
      }
    }

    await _show(tester, [first, second]);
    await tester.pump();
    await frames([first, second], 4);
    final drawnForOne = surface.frameCount;
    expect(drawnForOne, inInclusiveRange(4, 5));
    await _show(tester, [second]);
    expect(surface.releases, 1);
    await frames([second], 60);
    expect(surface.frameCount, greaterThan(drawnForOne));
    await tester.pumpWidget(const SizedBox());
  }, skip: _readsNoSnapshots);

  testWidgets('A sketch it could not draw never asks for it', (tester) async {
    setView(tester);
    final surface = _FlutterSurface();
    Flut5TrailSurface.debugClaim = surface.claim;
    final sketch = _BlurredSketch();
    await _show(tester, [sketch]);
    await tester.pump();
    for (var frame = 0; frame < 70; frame++) {
      sketch.redraw();
      await tester.pump(const Duration(milliseconds: 16));
      expect(surface.isClaimed, isFalse);
    }
    sketch.drawsBlurred = false;
    for (var frame = 0; frame < 70; frame++) {
      sketch.redraw();
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(surface.isClaimed, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('A sketch without a trail gives it back', (tester) async {
    setView(tester);
    final surface = _FlutterSurface();
    Flut5TrailSurface.debugClaim = surface.claim;
    final sketch = _SwitchingSketch();
    await _show(tester, [sketch]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(surface.isClaimed, isTrue);
    sketch.isOpaque = true;
    for (var frame = 0; frame < 121; frame++) {
      sketch.redraw();
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(surface.isClaimed, isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  group('Pictures that arrive a frame later', () {
    Future<(_TrailSketch, _FlutterSurface)> run(
      WidgetTester tester, {
      required int shapes,
      double? frameRate,
    }) async {
      setView(tester);
      final surface = _FlutterSurface(isLate: true);
      Flut5TrailSurface.debugClaim = surface.claim;
      final sketch = _TrailSketch(shapes: shapes, loops: true);
      await _show(tester, [sketch]);
      await tester.pump();
      if (frameRate != null) sketch.frameRate(frameRate);
      while (sketch.flut5.frameCount < 45) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      return (sketch, surface);
    }

    testWidgets('are shown as they are while frames are large, and the last '
        'frame is on the screen when the sketch stops', (tester) async {
      final (sketch, _) = await run(tester, shapes: 2500);
      expect(sketch.flut5.isFrameSnapshotShown, isTrue);
      final frames = sketch.flut5.frameCount;
      final late = await _screen(tester);
      sketch.noLoop();
      await tester.pump(const Duration(milliseconds: 100));
      expect(sketch.flut5.frameCount, frames, reason: 'draw() was not called');
      final last = await _screen(tester);
      expect(_largestDifference(late, last), greaterThan(20));

      // The next picture is the one after that.
      sketch.redraw();
      await tester.pump(const Duration(milliseconds: 100));
      expect(sketch.flut5.frameCount, frames + 1);
      expect(sketch.flut5.isFrameSnapshotShown, isFalse);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('get the newer frame drawn over them while frames are small', (
      tester,
    ) async {
      final (sketch, _) = await run(tester, shapes: 5);
      expect(sketch.flut5.isFrameSnapshotShown, isFalse);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('get it as well at a low frame rate', (tester) async {
      final (sketch, _) = await run(tester, shapes: 2500, frameRate: 12);
      expect(sketch.flut5.isFrameSnapshotShown, isFalse);
      await tester.pumpWidget(const SizedBox());
    });
  });

  group('The images on a surface', () {
    const canvas = Size(100, 80);

    Flut5RenderQueue queueOf(List<ui.Image> images) {
      final engine = Flut5Engine();
      engine.renderQueue
        ..pixelRatio = 1
        ..liesOnScreenPixels = true
        ..trailKeepsScreenPixels = true;
      engine.background(const Color(0x20000000));
      for (final image in images) {
        engine.image(Flut5Image.fromUiImage(image), 10, 10);
      }
      return engine.renderQueue;
    }

    late _FlutterSurface surface;
    late Flut5GpuTrail trail;
    late Flut5SnapshotSize pixels;
    setUp(() {
      surface = _FlutterSurface();
      Flut5TrailSurface.debugClaim = surface.claim;
      trail = Flut5GpuTrail();
      final engine = Flut5Engine()
        ..devicePixelRatio = 1
        ..frameSnapshotResolutionFactor = 1;
      pixels = Flut5SnapshotSize.best(engine, canvas);
    });

    Future<void> read() =>
        Future<void>.delayed(const Duration(milliseconds: 10));

    /// Draws frames with [images], each once their pixels are there.
    Future<void> draw(List<ui.Image> images, int frames) async {
      for (var frame = 0; frame < frames; frame++) {
        expect(trail.add(queueOf(images)), isTrue);
        trail.draw()?.image.dispose();
        trail.noteFrameEnded();
        if (frame < 3) await read();
      }
    }

    test('are read a few at a time before it starts', () async {
      final images = [for (var i = 0; i < 5; i++) _picture(300, 14, i)];
      final counts = <int>[];
      while (!trail.canStart(pixels) || !trail.prepare(queueOf(images))) {
        await read();
        counts.add(surface.images.length);
      }
      expect(counts, [2, 4, 5]);
      trail
        ..start(null, size: canvas, pixels: pixels)
        ..add(queueOf(images));
      expect(trail.showsNewFrame, isTrue);
      trail.dispose();
    });

    test('are read all at once if they are small', () async {
      final images = [
        for (var i = 0; i < 90; i++) _picture(20 + i * 2, 14 + i % 7 * 9, i),
      ];
      expect(trail.canStart(pixels), isTrue);
      expect(trail.prepare(queueOf(images)), isFalse);
      await read();
      expect(surface.images, unorderedEquals(images));
      expect(trail.prepare(queueOf(images)), isTrue);
      for (final image in images) {
        final expected = (await image.toByteData())!.buffer.asUint8List();
        expect(surface.pixels[image], expected);
      }
      trail.dispose();
    });

    test('go away when they are not drawn for a while', () async {
      expect(trail.canStart(pixels), isTrue);
      trail.start(null, size: canvas, pixels: pixels);
      final first = _picture(18, 14, 0), second = _picture(18, 14, 1);
      await draw([first], 4);
      expect(surface.images, [first]);
      await draw([second], 4);
      expect(surface.images, [first, second]);
      await draw([second], 310);
      expect(surface.images, [second]);
      expect(trail.debugImageCount, 1);
      trail.dispose();
      expect(surface.releases, 1);
      expect(trail.debugImageCount, 0);
    });

    test('keep it from starting when every frame has a new one', () async {
      var tries = 0;
      for (var frame = 0; frame < 300; frame++) {
        if (trail.canStart(pixels)) {
          tries++;
          expect(trail.prepare(queueOf([_picture(4, 4, frame)])), isFalse);
        }
        trail.noteFrameEnded();
        await Future<void>.delayed(Duration.zero);
      }
      expect(tries, lessThan(270));
      expect(trail.debugImageCount, lessThan(300));
      trail.dispose();
    });

    test('end it when every frame has a new one from then on', () async {
      expect(trail.canStart(pixels), isTrue);
      trail.start(null, size: canvas, pixels: pixels);
      var frames = 0;
      while (trail.add(queueOf([_picture(4, 4, frames)]))) {
        trail.draw()?.image.dispose();
        trail.noteFrameEnded();
        await read();
        expect(++frames, lessThan(100));
      }
      expect(frames, greaterThan(20));
      expect(trail.isRunning, isFalse);
      expect(trail.canStart(pixels), isFalse, reason: 'it rests');
      trail.dispose();
    });

    test('end it for a moment when they take too long to read', () async {
      expect(trail.canStart(pixels), isTrue);
      trail.start(null, size: canvas, pixels: pixels);
      final image = _picture(18, 14, 0);
      var frames = 0;
      while (trail.add(queueOf([image]))) {
        expect(trail.draw(), isNull);
        expect(++frames, lessThan(20));
      }
      await read();
      expect(trail.canStart(pixels), isTrue);
      expect(trail.prepare(queueOf([image])), isTrue);
      trail.dispose();
    });
  });

  test('A frame keeps images in their places when the blend mode changes', () {
    final frame = Flut5ShapeMesh(isFrame: true)..canMultiply = true;
    const box = Rect.fromLTWH(0, 0, 9, 9);
    final images = [for (var i = 0; i < 3; i++) _picture(9, 9, i)];
    for (final (i, image) in images.indexed) {
      expect(frame.takesMode(Flut5TrailShaders.mixedModes[i]), isTrue);
      frame.addImage(image, box, box, 0xFFFFFFFF, FilterQuality.low);
    }
    expect(frame.partCount, 3);
    for (var i = 1; i < 3; i++) {
      final part = frame.partAt(i);
      expect(part.images.startsWith(frame.partAt(i - 1).images), isTrue);
      expect(part.images.count, i + 1);
      // The last corner before and the first one again, to go on from there.
      final positions = frame.positions, first = 2 * part.firstVertex;
      expect(positions[first], positions[first - 2]);
      expect(positions[first + 2], positions[first + 4]);
      expect(positions[first + 3], positions[first + 5]);
    }
  });

  test('The proof of a surface is what Flutter draws', () async {
    const side = Flut5TrailProof.side;
    Future<bool> isProvenBy(Iterable<Flut5ShapeMesh> frames) async {
      final surface = _FlutterSurface()..resize(side, side);
      for (final frame in frames) {
        surface.draw(frame, const Size(2, 2));
      }
      final picture = surface.takePicture()!.image;
      final pixels = (await picture.toByteData())!;
      picture.dispose();
      return Flut5TrailProof.isIn(pixels);
    }

    expect(await isProvenBy(Flut5TrailProof.frames()), isTrue);
    expect(await isProvenBy(Flut5TrailProof.frames().take(1)), isFalse);
    expect(await isProvenBy(Flut5TrailProof.frames().reversed), isFalse);
  });

  group('The programs in WebGL', () {
    final functions = File('shaders/flut5_shapes.glsl').readAsStringSync();

    test('work out shapes and sprites with the text of the shaders', () async {
      expect(Flut5Shaders.shapeFunctions, functions);
      const included = '#include "flut5_shapes.glsl"';
      for (final name in ['shapes', 'shapes_light', 'sprites']) {
        final shader = File('shaders/flut5_$name.frag').readAsStringSync();
        expect(shader, contains(included), reason: name);
      }
      for (final isMixed in [false, true]) {
        final shapes = Flut5TrailShaders.shapes(functions, isMixed: isMixed);
        final both = Flut5TrailShaders.shapesAndSprites(
          functions,
          isMixed: isMixed,
        );
        for (final text in [shapes, both]) {
          expect(text, startsWith('#version 300 es\n'));
          expect(functions.allMatches(text), hasLength(1));
          expect('void show(vec4 color)'.allMatches(text), hasLength(1));
          expect(
            text.contains('#extension GL_EXT_blend_func_extended : require'),
            isMixed,
          );
        }
      }
    });

    test('blend the opaque pixels of a run that were drawn for depth', () {
      // Both programs have to give a sprite the very same depth, or the topmost
      // letters would be taken for hidden ones.
      expect(Flut5TrailShaders.run, contains('invariant gl_Position;'));
      // And the same opacity, clip included.
      const shown = 'show(v_color * texture(u_image, v_place));';
      expect(Flut5TrailShaders.runPixels, contains(shown));
      expect(Flut5TrailShaders.runCover, contains(shown));
    });

    test('find a sprite where the mesh puts it', () {
      double numberAfter(String start) => double.parse(
        RegExp('${RegExp.escape(start)}([0-9.]+)').firstMatch(functions)![1]!,
      );
      final originX = numberAfter('kSpriteOrigin = vec2(');
      final originY = numberAfter('kSpriteOrigin = vec2($originX, ');
      final field = numberAfter('kField = ');

      final frame = Flut5ShapeMesh(isFrame: true);
      final images = [for (var i = 0; i < 12; i++) _picture(9, 7, i)];
      const whole = Rect.fromLTWH(0, 0, 9, 7);
      for (final (number, image) in images.indexed) {
        frame.clear();
        for (final earlier in images.take(number)) {
          frame.addImage(earlier, whole, whole, 0xFFFFFFFF, FilterQuality.low);
        }
        frame.addImage(image, whole, whole, 0xFFFFFFFF, FilterQuality.low);
        final coordinates = frame.coordinates;
        // Its four corners, as sprite_image() and sprite_place() see them.
        for (var i = coordinates.length - 8; i < coordinates.length; i += 2) {
          final x = -coordinates[i] - originX,
              y = -coordinates[i + 1] - originY;
          final column = ((x + 64) / field).floor();
          final row = ((y + 64) / field).floor();
          expect(coordinates[i], lessThan(-512));
          expect(coordinates[i + 1], isNegative);
          expect(column + 3 * row, number);
          // With half a pixel around it, for a soft edge.
          expect(x - column * field, inInclusiveRange(-1, 10));
          expect(y - row * field, inInclusiveRange(-1, 8));
        }
      }
    });
  });
}

class _SwitchingSketch() extends Flut5Sketch {
  bool isOpaque = false;

  @override
  void setup() => noLoop();

  @override
  void draw() {
    background(isOpaque ? const Color(0xFF102030) : const Color(0x20102030));
    circle(50, 50, 20);
  }
}
