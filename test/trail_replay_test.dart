// Trails in an engine whose images go on replaying the pictures they were made
// from, as in WebAssembly. The sketch keeps pace with the worker that draws
// them, and from time to time the trail starts over from plain pixels, without
// a pixel changing.
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_picture_images.dart';
import 'package:flut5/core/render/flut5_snapshot_size.dart';
import 'package:flut5/core/render/flut5_trail_chain.dart';
import 'package:flut5/core/render/flut5_trail_copy.dart';
import 'package:flut5/core/render/flut5_trail_fence.dart';
import 'package:flut5/core/render/flut5_trail_pace.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const Size _canvas = Size(101, 67);

/// WebAssembly draws with Skia. Impeller rounds the last bits of a pixel
/// differently when frames are drawn over each other in one picture.
final Object? _needsSkia = ui.ImageFilter.isShaderFilterSupported
    ? 'WebAssembly draws with Skia'
    : null;

ui.Picture _record(void Function(Canvas canvas) draw) {
  final recorder = ui.PictureRecorder();
  draw(Canvas(recorder));
  return recorder.endRecording();
}

Future<Uint8List> _pixelsOf(ui.Image image) async {
  final data = await image.toByteData();
  return data!.buffer.asUint8List();
}

/// One frame of a trail: it fades what is there and draws a few dots.
ui.Picture _frame(int number) => _record((canvas) {
  final random = math.Random(number);
  canvas.drawColor(const Color(0x1E142840), BlendMode.srcOver);
  for (var i = 0; i < 6; i++) {
    canvas.drawCircle(
      Offset(random.nextDouble() * 101, random.nextDouble() * 67),
      3 + random.nextDouble() * 12,
      Paint()..color = Color(0x60000000 | random.nextInt(0x1000000)),
    );
  }
});

/// Sets up an engine for [_canvas] on a screen with [pixelRatio].
Flut5SnapshotSize _sizeAt(double pixelRatio) {
  final engine = Flut5Engine()
    ..updateEnvironmentSize(_canvas)
    ..devicePixelRatio = pixelRatio;
  return Flut5SnapshotSize.best(engine, _canvas);
}

/// Stores [frames] frames one after the other the way the trail renderer does,
/// with the help of [chain] if there is one.
Future<({Uint8List pixels, int restarts})> _store(
  int frames, {
  required Flut5SnapshotSize size,
  Flut5TrailChain? chain,
  void Function()? everyFrame,
}) async {
  ui.Image? trail;
  var restarts = 0;
  for (var number = 0; number < frames; number++) {
    everyFrame?.call();
    final frame = _frame(number);
    final last = trail;
    final picture = _record((canvas) {
      canvas.scale(size.scaleX, size.scaleY);
      if (chain?.drawCopy(canvas, size) ?? false) {
        restarts++;
      } else if (last != null) {
        canvas
          ..save()
          ..scale(1 / size.scaleX, 1 / size.scaleY)
          ..drawImage(last, Offset.zero, Paint())
          ..restore();
      }
      canvas.drawPicture(frame);
    });
    final snapshot = trail = picture.toImageSync(size.width, size.height);
    picture.dispose();
    last?.dispose();
    if (!(chain?.add(snapshot, [frame]) ?? false)) frame.dispose();
    // Lets the answers and the strips arrive.
    if (chain != null) await Future<void>.delayed(Duration.zero);
  }
  final pixels = await _pixelsOf(trail!);
  trail.dispose();
  return (pixels: pixels, restarts: restarts);
}

/// Leaves a trail, one step per frame or, as the reference, all in one.
class _TrailSketch({
  final int stepsPerFrame = 1,
  final bool loops = false,
  final bool layered = false,
  final BlendMode blend = BlendMode.srcOver,

  /// Steps that cover the trail.
  final bool Function(int step)? covers,
}) extends Flut5Sketch {
  int step = 0;

  @override
  void setup() {
    if (!loops) noLoop();
    flut5
      ..frameRateCap = null
      ..useLayeredTrails = layered
      ..frameSnapshotResolutionFactor = 1.0;
  }

  @override
  void draw() {
    for (var i = 0; i < stepsPerFrame; i++) {
      _drawStep(step++);
    }
  }

  void _drawStep(int step) {
    blendMode(BlendMode.srcOver);
    final isCovered = covers?.call(step) ?? false;
    background(Color.fromARGB(isCovered ? 255 : 30, 20, 30, 60));
    blendMode(blend);
    noStroke();
    fill(const Color(0xFFFFB43C));
    circle(12.3 + (step * 13.7) % 90, 20.6 + (step % 3) * 11.4, 22.2);
    stroke(const Color(0xB46EC8FF));
    strokeWeight(1.3);
    line(5.1, 60.2 - step % 12, 90.8, 8.4 + (step * 6.1) % 50);
  }
}

Future<GlobalKey> _show(WidgetTester tester, Flut5Sketch sketch) async {
  tester.view.physicalSize = _canvas * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final key = GlobalKey();
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: RepaintBoundary(
        key: key,
        child: Flut5Canvas(key: ValueKey(sketch), sketch: sketch),
      ),
    ),
  );
  await tester.pump();
  return key;
}

/// Lets the worker answer and the pixels of a copy arrive.
Future<void> _catchUp(WidgetTester tester) => tester.runAsync(
  () => Future<void>.delayed(const Duration(milliseconds: 30)),
);

Future<Uint8List> _screen(WidgetTester tester, GlobalKey key) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  late Uint8List pixels;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    pixels = await _pixelsOf(image);
    image.dispose();
  });
  return pixels;
}

/// What the screen shows after [steps] steps drawn in a single frame.
Future<Uint8List> _reference(WidgetTester tester, Flut5Sketch sketch) async {
  debugPictureImagesReplay = null;
  final key = await _show(tester, sketch);
  final pixels = await _screen(tester, key);
  debugPictureImagesReplay = true;
  return pixels;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => debugPictureImagesReplay = true);
  tearDown(() => debugPictureImagesReplay = null);

  group('the pace of a sketch with a trail', () {
    late double now;
    late Flut5TrailPace pace;

    setUp(() {
      now = 0;
      pace = Flut5TrailPace(clock: () => now);
    });

    void addFrames(int count, {required double every}) {
      for (var i = 0; i < count; i++) {
        if (i > 0) now += every;
        pace.frameAdded();
      }
    }

    test('goes by what frames take on a busy worker', () {
      addFrames(6, every: 1);
      now = 60;
      pace.framesDrawn(6);
      expect(pace.frameMs, 10);
    });

    test('leaves out the time the worker waits for the sketch', () {
      addFrames(6, every: 16);
      now += 4;
      pace.framesDrawn(6);
      expect(pace.frameMs, 4);
    });

    test('begins a frame when the worker has little left', () {
      addFrames(6, every: 1);
      now = 60;
      pace.framesDrawn(6);
      expect(pace.wait, Duration.zero);

      // Three frames of 10 ms: done at 90, and one and a half are left at 75.
      addFrames(3, every: 0);
      expect(pace.wait, const Duration(milliseconds: 15));
      expect(pace.waitAfterNext, const Duration(milliseconds: 25));
      now = 75;
      expect(pace.wait, Duration.zero);
    });

    test('never holds back a sketch the worker keeps up with', () {
      for (var round = 0; round < 40; round++) {
        for (var frame = 0; frame < 6; frame++) {
          now += 8;
          expect(pace.wait, Duration.zero);
          expect(pace.waitAfterNext, Duration.zero);
          pace.frameAdded();
        }
        now += 5;
        pace.framesDrawn(6);
      }
    });

    test('forgets what frames took when the trail is over', () {
      addFrames(6, every: 1);
      now = 600;
      pace.framesDrawn(6);
      addFrames(3, every: 0);
      expect(pace.wait, isNot(Duration.zero));
      pace.reset();
      expect(pace.frameMs, isNull);
      expect(pace.wait, Duration.zero);
      expect(pace.waitAfterNext, Duration.zero);
    });
  });

  group('asking the worker for a pixel', () {
    const longest = Duration(seconds: 2);
    late double now;
    late int wakes;
    late List<Completer<void>> answers;
    late Flut5TrailFence fence;
    late ui.Image snapshot;

    setUp(() {
      now = 0;
      wakes = 0;
      answers = [];
      fence = Flut5TrailFence(
        () => wakes++,
        askForPixel: (_) {
          answers.add(Completer());
          return answers.last.future;
        },
        clock: () => now,
      );
      snapshot = _record((_) {}).toImageSync(1, 1);
    });

    void add(int snapshots) {
      for (var i = 0; i < snapshots; i++) {
        fence.add(snapshot);
      }
    }

    test('has the sketch wait while two questions are open', () async {
      add(3);
      expect(answers, isEmpty);
      add(1);
      expect(answers, hasLength(1));
      add(3);
      expect(fence.wait(afterNext: false), Duration.zero);
      // The next snapshot brings the second question.
      expect(fence.wait(afterNext: true), longest);
      expect(fence.isFull, isFalse);
      add(1);
      expect(answers, hasLength(2));
      expect(fence.wait(afterNext: false), longest);
      // Twelve in a row overflow the worker's stack while a page starts.
      expect(fence.isFull, isTrue, reason: 'Eight are enough.');

      answers.first.complete();
      await pumpEventQueue();
      expect(wakes, 1);
      expect(fence.wait(afterNext: false), Duration.zero);
      expect(fence.isFull, isFalse);
    });

    test('goes on without a worker that stays silent', () {
      add(8);
      now = 1500;
      expect(fence.wait(afterNext: false), const Duration(milliseconds: 500));
      now = 2100;
      expect(fence.wait(afterNext: false), Duration.zero);
      // But stores no more snapshots that it would have to draw at once.
      expect(fence.isFull, isTrue);
    });

    test('takes a failure for an answer', () async {
      add(8);
      answers.first.completeError(StateError('lost'));
      await pumpEventQueue();
      expect(wakes, 1);
      expect(fence.isFull, isFalse);
    });

    test('leaves out the questions about a trail that is over', () async {
      add(8);
      fence.reset();
      expect(fence.wait(afterNext: false), Duration.zero);
      expect(fence.isFull, isFalse);
      for (final answer in answers) {
        answer.complete();
      }
      await pumpEventQueue();
      expect(wakes, 0);

      add(8);
      expect(answers, hasLength(4));
      expect(fence.isFull, isTrue);
    });
  });

  group('a trail that starts over from a copy', () {
    for (final pixelRatio in [1.0, 1.25, 1.5, 2.0, 2.625]) {
      test('has the same pixels at a pixel ratio of $pixelRatio', () async {
        final size = _sizeAt(pixelRatio);
        final snapshot = _record(
          (canvas) => canvas
            ..scale(size.scaleX, size.scaleY)
            ..drawPicture(_frame(1))
            ..drawPicture(_frame(2)),
        ).toImageSync(size.width, size.height);
        final copy = Flut5TrailCopy(snapshot, strips: 5);
        final laterFrames = <ui.Picture>[];
        for (var number = 3; !copy.isReady; number++) {
          copy
            ..addLaterFrames([_frame(number)])
            ..advance();
          laterFrames.add(_frame(number));
          await Future<void>.delayed(const Duration(milliseconds: 1));
        }
        expect(copy.laterFrameCount, greaterThanOrEqualTo(5));

        final expected = _record((canvas) {
          canvas.drawImage(snapshot, Offset.zero, Paint());
          canvas.scale(size.scaleX, size.scaleY);
          laterFrames.forEach(canvas.drawPicture);
        }).toImageSync(size.width, size.height);
        final actual = _record((canvas) {
          canvas.scale(size.scaleX, size.scaleY);
          copy.drawOn(canvas, scaleX: size.scaleX, scaleY: size.scaleY);
        }).toImageSync(size.width, size.height);
        expect(await _pixelsOf(actual), await _pixelsOf(expected));
        copy.dispose();
      });
    }

    test('does so before its chain gets too long', () async {
      final size = _sizeAt(2);
      final plain = await _store(600, size: size);
      final chained = await _store(
        600,
        size: size,
        chain: Flut5TrailChain(onCaughtUp: () {}),
      );
      expect(chained.restarts, 2);
      expect(chained.pixels, plain.pixels);
    });

    test('does so on a clock too coarse to time a frame', () async {
      final size = _sizeAt(1);
      final chained = await _store(
        300,
        size: size,
        chain: Flut5TrailChain(onCaughtUp: () {}, clock: () => 0),
      );
      expect(chained.restarts, 1);
    });

    test('does so earlier when the frames draw a lot of new images', () async {
      final size = _sizeAt(1);
      final plain = await _store(60, size: size);
      final images = <ui.Image>[];
      final chained = await _store(
        60,
        size: size,
        chain: Flut5TrailChain(onCaughtUp: () {}),
        everyFrame: () =>
            images.add(Flut5PictureImages.make(_record((_) {}), 1280, 1024)),
      );
      // 5 MB each, and 96 MB are the limit.
      expect(chained.restarts, 2);
      expect(chained.pixels, plain.pixels);
      for (final image in images) {
        image.dispose();
      }
    });

    test('makes a new copy when the trail has changed its size', () async {
      final chain = Flut5TrailChain(onCaughtUp: () {});
      expect((await _store(257, size: _sizeAt(1), chain: chain)).restarts, 0);
      final size = _sizeAt(2);
      _record((canvas) => expect(chain.drawCopy(canvas, size), isFalse))
          .dispose();
      final chained = await _store(20, size: size, chain: chain);
      expect(chained.restarts, 1);
      expect(chained.pixels, (await _store(20, size: size)).pixels);
    });
  }, skip: _needsSkia);

  group('a sketch whose stored pictures replay', () {
    testWidgets('waits for the worker and goes on when it answers', (
      tester,
    ) async {
      final sketch = _TrailSketch(loops: true);
      await _show(tester, sketch);
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final waitingAt = sketch.step;
      expect(waitingAt, lessThanOrEqualTo(12));
      expect(tester.hasRunningAnimations, isFalse);

      await _catchUp(tester);
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(sketch.step, greaterThan(waitingAt));
      // Ends the wait that is open now.
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('keeps every frame of a trail that is redrawn too fast', (
      tester,
    ) async {
      const steps = 34;
      final reference = await _reference(
        tester,
        _TrailSketch(stepsPerFrame: steps),
      );
      final sketch = _TrailSketch();
      final key = await _show(tester, sketch);
      // The worker can't answer in between.
      for (var i = 1; i < steps - 1; i++) {
        sketch.redraw();
        await tester.pump();
      }
      expect(sketch.flut5.frameSnapshotDroppedCount, 0);
      await _catchUp(tester);
      sketch.redraw();
      await tester.pump();
      expect(sketch.step, steps);
      expect(await _screen(tester, key), reference);
    });

    for (final (what, sketchWith) in <(String, _TrailSketch Function(int))>[
      ('a trail', (steps) => _TrailSketch(stepsPerFrame: steps)),
      (
        'blend modes that mix with the page',
        (steps) =>
            _TrailSketch(stepsPerFrame: steps, blend: BlendMode.multiply),
      ),
      (
        'a background that covers the trail now and then',
        (steps) => _TrailSketch(
          stepsPerFrame: steps,
          covers: (step) => step % 290 == 289,
        ),
      ),
    ]) {
      testWidgets('shows the same pixels with $what', (tester) async {
        const steps = 300;
        final plain = sketchWith(1);
        debugPictureImagesReplay = null;
        final plainKey = await _show(tester, plain);
        Future<void> run(_TrailSketch sketch) async {
          for (var i = 1; i < steps; i++) {
            sketch.redraw();
            await tester.pump();
            await tester.runAsync(() => Future<void>.delayed(Duration.zero));
          }
          expect(sketch.step, steps);
        }

        await run(plain);
        final expected = await _screen(tester, plainKey);

        debugPictureImagesReplay = true;
        final sketch = sketchWith(1);
        final key = await _show(tester, sketch);
        await run(sketch);
        expect(sketch.flut5.frameSnapshotDroppedCount, 0);
        expect(await _screen(tester, key), expected);
      });
    }

    testWidgets('keeps the frames of a layered trail', (tester) async {
      const steps = 30;
      Future<Uint8List> trailOf(_TrailSketch sketch) async {
        await _show(tester, sketch);
        for (var i = 1; i < steps; i++) {
          sketch.redraw();
          await tester.pump();
        }
        await _catchUp(tester);
        sketch.redraw();
        await tester.pump();
        await _catchUp(tester);
        late Uint8List pixels;
        await tester.runAsync(
          () async => pixels = await _pixelsOf(sketch.flut5.frameSnapshot!),
        );
        return pixels;
      }

      final sketch = _TrailSketch(layered: true);
      final layered = await trailOf(sketch);
      expect(sketch.flut5.frameSnapshotDroppedCount, 0);
      expect(layered, await trailOf(_TrailSketch()));
    });
  }, skip: _needsSkia);
}
