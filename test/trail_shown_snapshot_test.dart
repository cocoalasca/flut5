import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_screen_fit.dart';
import 'package:flut5/core/render/flut5_soft_fill.dart';
import 'package:flut5/core/render/flut5_wide_gamut.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const double _pixelRatio = 2.0;
const Size _view = Size(160, 100);
const int _steps = 9;

/// How far apart pictures may be that were put together in different ways.
/// Impeller smooths edges with four samples per pixel, and one of them may
/// fall on the other side of an edge then.
final int _oneSample = Flut5SoftFill.onImpeller ? 255 ~/ 4 : 0;

/// Leaves a trail, one step per frame or, as the reference, all steps in one.
class _TrailSketch({
  final int stepsPerFrame = 1,
  final BlendMode blend = BlendMode.srcOver,
  final bool opaqueSetup = false,
  final Color ball = const Color(0xFFFFB43C),
}) extends Flut5Sketch {
  int step = 0;

  @override
  void setup() {
    noLoop();
    frameSnapshotResolutionFactor = 1.0;
    if (opaqueSetup) background(const Color(0xFF203040));
  }

  @override
  void draw() {
    for (var i = 0; i < stepsPerFrame; i++) {
      _drawStep(step++);
    }
  }

  void _drawStep(int step) {
    blendMode(BlendMode.srcOver);
    background(const Color.fromARGB(30, 20, 30, 60));
    blendMode(blend);
    noStroke();
    fill(ball);
    circle(12.3 + step * 13.7, 40.6 + (step % 3) * 11.4, 22.2);
    stroke(const Color(0xB46EC8FF));
    strokeWeight(1.3);
    line(5.1, 90.2 - step * 4.3, 150.8, 8.4 + step * 6.1);
  }
}

Widget _onWhite(Widget canvas) =>
    ColoredBox(color: const Color(0xFFFFFFFF), child: canvas);

Widget _app(
  Flut5Sketch sketch,
  GlobalKey key, {
  Widget Function(Widget canvas)? place,
}) {
  final canvas = Flut5Canvas(key: ValueKey(sketch), sketch: sketch);
  return Directionality(
    textDirection: TextDirection.ltr,
    child: RepaintBoundary(key: key, child: place?.call(canvas) ?? canvas),
  );
}

/// Pumps [sketch] until it has drawn [frames] frames, each with the snapshot
/// of the one before in place.
Future<GlobalKey> _run(
  WidgetTester tester,
  Flut5Sketch sketch, {
  required int frames,
  Widget Function(Widget canvas)? place,
}) async {
  final key = GlobalKey();
  await tester.pumpWidget(_app(sketch, key, place: place));
  await tester.pump();
  for (var frame = 0; frame < frames; frame++) {
    if (frame > 0) sketch.redraw();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.runAsync(() async {
      while (sketch.flut5.isFrameSnapshotInFlight) {
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
    });
  }
  expect(sketch.flut5.frameCount, frames);
  return key;
}

/// The colour values of [screen] at [position], in logical pixels.
Uint8List _pixelAt(Uint8List screen, Offset position) {
  final column = (position.dx * _pixelRatio).toInt();
  final row = (position.dy * _pixelRatio).toInt();
  final start = (row * (_view.width * _pixelRatio).toInt() + column) * 4;
  return screen.sublist(start, start + 4);
}

Future<Uint8List> _screen(WidgetTester tester, GlobalKey key) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  late Uint8List pixels;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: _pixelRatio);
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    pixels = data!.buffer.asUint8List();
  });
  return pixels;
}

/// What the steps of the sketches that [create] makes look like when no
/// stored picture is shown as the frame.
///
/// On Skia they are all drawn in one frame for that. Impeller smooths the
/// edges of a frame once it is complete, so steps in frames of their own come
/// out differently there, and each is drawn over the trail of the others.
Future<Uint8List> _reference(
  WidgetTester tester,
  _TrailSketch Function({int stepsPerFrame}) create, {
  Widget Function(Widget canvas)? place,
}) => Flut5SoftFill.onImpeller
    ? _drawnOver(tester, create(), place: place)
    : _drawnAtOnce(tester, create(stepsPerFrame: _steps), place: place);

Future<Uint8List> _drawnAtOnce(
  WidgetTester tester,
  _TrailSketch sketch, {
  Widget Function(Widget canvas)? place,
}) async =>
    _screen(tester, await _run(tester, sketch, frames: 1, place: place));

/// Runs [sketch] while a colour beyond sRGB is in use. Every frame is drawn
/// over its trail then.
Future<Uint8List> _drawnOver(
  WidgetTester tester,
  _TrailSketch sketch, {
  Widget Function(Widget canvas)? place,
}) async {
  Flut5WideGamut.noteColor(
    const Color.from(
      alpha: 1,
      red: 1,
      green: 0,
      blue: 0,
      colorSpace: ui.ColorSpace.displayP3,
    ),
  );
  final key = await _run(tester, sketch, frames: _steps, place: place);
  expect(sketch.flut5.isFrameSnapshotShown, isFalse);
  Flut5WideGamut.debugReset();
  return _screen(tester, key);
}

/// The largest difference between two screens, of the pixels [counts] picks.
int _largestDifference(
  Uint8List a,
  Uint8List b, {
  bool Function(Offset position)? counts,
}) {
  expect(a.length, b.length);
  final columns = (_view.width * _pixelRatio).toInt();
  var largest = 0;
  for (var i = 0; i < a.length; i++) {
    final difference = (a[i] - b[i]).abs();
    if (difference <= largest) continue;
    final pixel = i ~/ 4;
    final position = Offset(
      (pixel % columns + 0.5) / _pixelRatio,
      (pixel ~/ columns + 0.5) / _pixelRatio,
    );
    if (counts == null || counts(position)) largest = difference;
  }
  return largest;
}

const Rect _middle = Rect.fromLTWH(30, 20, 100, 60);

Widget _inMiddle(Widget canvas) => Center(
  child: SizedBox.fromSize(size: _middle.size, child: canvas),
);

void main() {
  void setView(WidgetTester tester) {
    tester.view.physicalSize = _view * _pixelRatio;
    tester.view.devicePixelRatio = _pixelRatio;
    addTearDown(tester.view.reset);
  }

  tearDown(Flut5WideGamut.debugReset);

  group('a trail whose stored picture is shown', () {
    testWidgets('has the pixels of drawing everything directly', (
      tester,
    ) async {
      setView(tester);
      final reference = await _reference(tester, _TrailSketch.new);
      final sketch = _TrailSketch();
      final key = await _run(tester, sketch, frames: _steps);

      expect(sketch.flut5.isFrameSnapshotShown, isTrue);
      expect(sketch.flut5.frameSnapshot!.width, _view.width * _pixelRatio);
      expect(sketch.flut5.frameSnapshot!.height, _view.height * _pixelRatio);
      expect(sketch.flut5.frameSnapshotDroppedCount, 0);
      expect(await _screen(tester, key), reference);
    });

    testWidgets('keeps showing what a frame draws outside the canvas', (
      tester,
    ) async {
      setView(tester);
      final outside = await _drawnOver(
        tester,
        _TrailSketch(),
        place: _inMiddle,
      );
      final inside = await _reference(
        tester,
        _TrailSketch.new,
        place: _inMiddle,
      );

      final sketch = _TrailSketch();
      final key = await _run(tester, sketch, frames: _steps, place: _inMiddle);
      expect(sketch.flut5.isFrameSnapshotShown, isTrue);
      final screen = await _screen(tester, key);
      expect(
        _largestDifference(screen, inside, counts: _middle.contains),
        lessThanOrEqualTo(_oneSample),
      );
      expect(
        _largestDifference(
          screen,
          outside,
          counts: (position) => !_middle.contains(position),
        ),
        0,
      );
    });

    testWidgets('mixes colours over a setup() background', (tester) async {
      setView(tester);
      for (final blend in const [
        BlendMode.plus,
        BlendMode.multiply,
        BlendMode.screen,
        BlendMode.difference,
      ]) {
        final reference = await _reference(
          tester,
          ({stepsPerFrame = 1}) => _TrailSketch(
            stepsPerFrame: stepsPerFrame,
            blend: blend,
            opaqueSetup: true,
          ),
        );
        final sketch = _TrailSketch(blend: blend, opaqueSetup: true);
        final key = await _run(tester, sketch, frames: _steps);
        expect(sketch.flut5.isFrameSnapshotShown, isTrue, reason: '$blend');
        expect(
          _largestDifference(await _screen(tester, key), reference),
          lessThanOrEqualTo(1),
          reason: '$blend',
        );
      }
    });

    testWidgets('mixes colours once backgrounds have covered the page', (
      tester,
    ) async {
      setView(tester);
      const frames = 120;
      // Left of everything that is drawn.
      const besideShapes = Offset(1, 50);
      for (final blend in const [
        BlendMode.plus,
        BlendMode.multiply,
        BlendMode.screen,
      ]) {
        final covered = _TrailSketch(blend: blend, opaqueSetup: true);
        final reference = await _screen(
          tester,
          await _run(tester, covered, frames: frames, place: _onWhite),
        );

        final sketch = _TrailSketch(blend: blend);
        final key = await _run(tester, sketch, frames: 40, place: _onWhite);
        expect(sketch.flut5.isFrameSnapshotShown, isFalse, reason: '$blend');
        var before = _pixelAt(await _screen(tester, key), besideShapes);
        for (var frame = 40; frame < frames; frame++) {
          sketch.redraw();
          await tester.pump(const Duration(milliseconds: 16));
          final pixel = _pixelAt(await _screen(tester, key), besideShapes);
          for (var channel = 0; channel < 4; channel++) {
            expect(
              (pixel[channel] - before[channel]).abs(),
              lessThanOrEqualTo(1),
              reason: '$blend jumps in frame $frame',
            );
          }
          before = pixel;
        }
        expect(sketch.flut5.isFrameSnapshotShown, isTrue, reason: '$blend');
        // With 8 bits a colour stops up to 4 short of the background, here from
        // below and in the reference from above.
        expect(
          _largestDifference(await _screen(tester, key), reference),
          lessThanOrEqualTo(8 + _oneSample),
          reason: '$blend',
        );
      }
    });

    testWidgets('takes over the frames a batch has collected', (tester) async {
      setView(tester);
      final reference = await _screen(
        tester,
        await _run(tester, _TrailSketch(stepsPerFrame: 4), frames: 1),
      );
      final sketch = _TrailSketch();
      final key = await _run(tester, sketch, frames: 1);
      sketch.frameSnapshotBatchFrames = 4;
      for (var frame = 0; frame < 3; frame++) {
        if (frame == 2) sketch.frameSnapshotBatchFrames = null;
        sketch.redraw();
        await tester.pump(const Duration(milliseconds: 16));
        expect(sketch.flut5.isFrameSnapshotShown, frame == 2);
      }
      expect(
        _largestDifference(await _screen(tester, key), reference),
        lessThanOrEqualTo(1 + _oneSample),
      );
    });

    testWidgets('starts over when the picture could not be stored', (
      tester,
    ) async {
      setView(tester);
      final sketch = _TrailSketch();
      await _run(tester, sketch, frames: 2);
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(const Color(0xFFFF0000), BlendMode.src);
      final picture = recorder.endRecording();
      sketch.flut5.setFrameSnapshot(picture.toImageSync(200000, 10), _view);
      picture.dispose();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      sketch.redraw();
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.takeException(), isNull);
      expect(sketch.flut5.frameSnapshot!.width, _view.width * _pixelRatio);
    });
  });

  group('the frame is drawn over its trail instead', () {
    Future<void> expectDrawnOver(
      WidgetTester tester,
      _TrailSketch sketch, {
      void Function()? change,
      Widget Function(Widget canvas)? place,
    }) async {
      setView(tester);
      await _run(tester, sketch, frames: 2, place: place);
      change?.call();
      sketch.redraw();
      await tester.pump(const Duration(milliseconds: 16));
      expect(sketch.flut5.frameCount, 3);
      expect(sketch.flut5.isFrameSnapshotShown, isFalse);
    }

    testWidgets('where a blend mode meets a see-through trail', (tester) async {
      await expectDrawnOver(tester, _TrailSketch(blend: BlendMode.multiply));
    });

    testWidgets('after a blend mode that takes pixels away', (tester) async {
      await expectDrawnOver(
        tester,
        _TrailSketch(blend: BlendMode.dstOut, opaqueSetup: true),
      );
    });

    testWidgets('with colours beyond sRGB', (tester) async {
      await expectDrawnOver(
        tester,
        _TrailSketch(
          ball: const Color.from(
            alpha: 1,
            red: 1,
            green: 0.2,
            blue: 0.1,
            colorSpace: ui.ColorSpace.displayP3,
          ),
        ),
      );
    });

    testWidgets('between two pixels', (tester) async {
      await expectDrawnOver(
        tester,
        _TrailSketch(),
        place: (canvas) => Padding(
          padding: const EdgeInsets.only(left: 10.2, right: 9.8),
          child: canvas,
        ),
      );
    });

    testWidgets('when the canvas is scaled', (tester) async {
      await expectDrawnOver(
        tester,
        _TrailSketch(),
        place: (canvas) => Transform.scale(scale: 0.5, child: canvas),
      );
    });

    testWidgets('when the canvas is larger than the view', (tester) async {
      await expectDrawnOver(
        tester,
        _TrailSketch(),
        place: (canvas) => SingleChildScrollView(
          child: SizedBox(width: 160, height: 300, child: canvas),
        ),
      );
    });

    for (final (name, limit) in <(String, void Function(Flut5Sketch))>[
      ('a lower resolution', (s) => s.frameSnapshotMaxPixels = 4000),
      ('an interval', (s) => s.frameSnapshotInterval = 2),
      ('a batch', (s) => s.frameSnapshotBatchFrames = 3),
      ('layers', (s) => s.useLayeredTrails = true),
    ]) {
      testWidgets('when the sketch asks for $name', (tester) async {
        final sketch = _TrailSketch();
        await expectDrawnOver(tester, sketch, change: () => limit(sketch));
      });
    }

    testWidgets('while an iPhone app is in the background', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      setView(tester);
      final sketch = _TrailSketch();
      await _run(tester, sketch, frames: 2);
      expect(sketch.flut5.isFrameSnapshotShown, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      sketch.redraw();
      await tester.pump(const Duration(milliseconds: 16));
      expect(sketch.flut5.isFrameSnapshotShown, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      debugDefaultTargetPlatformOverride = null;
    });
  });

  group('Flut5ScreenFit', () {
    testWidgets('is full on every pixel ratio a screen may have', (
      tester,
    ) async {
      addTearDown(tester.view.reset);
      for (final (physical, ratio) in const [
        (Size(1080, 2400), 2.625),
        (Size(1080, 2340), 2.75),
        (Size(1440, 3088), 3.5),
        (Size(1179, 2556), 3.0),
        (Size(1920, 1009), 1.25),
        (Size(2560, 1377), 1.5),
        (Size(3456, 2168), 2.0),
        (Size(1366, 705), 1.0),
      ]) {
        tester.view.physicalSize = physical;
        tester.view.devicePixelRatio = ratio;
        Flut5ScreenFit fitOf(Size canvas, double left, double top) =>
            Flut5ScreenFit.of(
              canvas,
              toScreen: Matrix4.translationValues(left, top, 0),
              view: tester.view,
              pixelRatio: ratio,
            );
        final logical = physical / ratio;
        expect(fitOf(logical, 0, 0), Flut5ScreenFit.full, reason: '$ratio');
        expect(
          fitOf((physical - const Offset(40, 60) as Size) / ratio, 0, 0),
          Flut5ScreenFit.aligned,
          reason: '$ratio',
        );
        expect(
          fitOf(logical, 0.3 / ratio, 0),
          Flut5ScreenFit.loose,
          reason: '$ratio',
        );
      }
    });

    testWidgets('is loose without a view or with another pixel ratio', (
      tester,
    ) async {
      setView(tester);
      expect(
        Flut5ScreenFit.of(
          _view,
          toScreen: Matrix4.identity(),
          view: null,
          pixelRatio: _pixelRatio,
        ),
        Flut5ScreenFit.loose,
      );
      expect(
        Flut5ScreenFit.of(
          _view,
          toScreen: Matrix4.identity(),
          view: tester.view,
          pixelRatio: 1,
        ),
        Flut5ScreenFit.loose,
      );
    });
  });
}
