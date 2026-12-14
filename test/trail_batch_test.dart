import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_picture_images.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter/foundation.dart' show kIsWasm;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _TrailBatchSketch({
  required final int? batchFrames,

  /// What covers the earlier frames, or `null` for no background at all.
  final Color? backgroundColor = _fade,
  final BlendMode? mode,

  /// Whether `setup()` covers the page behind the canvas.
  final bool coversPage = false,
}) extends Flut5Sketch {
  static const Color _fade = Color.fromARGB(30, 20, 30, 60);

  int step = 0;
  bool drawOpaqueOnce = false;
  bool skipDraw = false;

  @override
  void setup() {
    noLoop();
    frameSnapshotResolutionFactor = 1.0;
    frameSnapshotResolutionFactorMax = 1.0;
    frameSnapshotBatchFrames = batchFrames;
    useSyncSnapshotCapture = false;
    if (coversPage) background(const Color(0xFFFFFFFF));
  }

  @override
  void draw() {
    if (skipDraw) return;
    if (drawOpaqueOnce) {
      drawOpaqueOnce = false;
      background(const Color(0xFF000000));
      return;
    }
    if (backgroundColor case final color?) background(color);
    if (mode case final mode?) blendMode(mode);
    noStroke();
    fill(const Color.fromARGB(255, 255, 180, 60));
    circle(40.0 + step * 14.0, 60.0 + (step % 3) * 18.0, 22.0);
    step++;
  }
}

Future<Uint8List> _captureBoundaryRgba(
  WidgetTester tester,
  GlobalKey key,
) async {
  late Uint8List bytes;
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await boundary.toImage(pixelRatio: 1.0);
    final data = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    img.dispose();
    bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  });
  return bytes;
}

Future<void> _pumpAndWaitCapture(
  WidgetTester tester,
  Flut5Sketch sketch,
) async {
  sketch.redraw();
  await tester.pump();
  await tester.runAsync(() async {
    for (var i = 0; i < 40 && sketch.flut5.isFrameSnapshotInFlight; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  });
}

/// A widget test under wasm never gets the font manifest that a canvas loads
/// before `setup()`, an asset no test is served: the load neither ends nor
/// fails there, so the sketch never starts and has no frames to compare.
const bool _sketchNeverStarts = kIsWasm;

void main() {
  group('Trail Picture ring buffer (frameSnapshotBatchFrames)', () {
    test('defaults, validation, and Flut5 forwarders', () {
      final sketch = _TrailBatchSketch(batchFrames: 4);
      expect(sketch.frameSnapshotBatchFrames, isNull);
      expect(sketch.effectiveFrameSnapshotBatchFrames, 1);

      sketch.setFrameSnapshotBatchFrames(6);
      expect(sketch.frameSnapshotBatchFrames, 6);
      expect(sketch.effectiveFrameSnapshotBatchFrames, 6);
      expect(sketch.snapshotBatchFrames(), 6);

      expect(sketch.snapshotBatchFrames(3), 3);
      expect(sketch.frameSnapshotBatchFrames, 3);

      sketch.frameSnapshotBatchFrames = null;
      expect(sketch.frameSnapshotBatchFrames, isNull);
      expect(sketch.effectiveFrameSnapshotBatchFrames, 1);

      expect(() => sketch.frameSnapshotBatchFrames = 0, throwsArgumentError);
      expect(() => sketch.setFrameSnapshotBatchFrames(-2), throwsArgumentError);
    });

    for (final (name, backgroundColor) in [
      ('that fades it', _TrailBatchSketch._fade),
      ('that is fully transparent', const Color(0x00000000)),
      ('left out', null),
    ]) {
      testWidgets(
        'a batched trail matches per-frame capture, with the background $name',
        (tester) async {
          tester.view.physicalSize = const Size(240, 160);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          Future<Uint8List> runSketch(int batchFrames) async {
            final key = GlobalKey();
            final sketch = _TrailBatchSketch(
              batchFrames: batchFrames,
              backgroundColor: backgroundColor,
            );
            await tester.pumpWidget(
              Directionality(
                textDirection: TextDirection.ltr,
                child: Center(
                  child: SizedBox(
                    width: 240,
                    height: 160,
                    child: RepaintBoundary(
                      key: key,
                      child: Flut5Canvas(sketch: sketch),
                    ),
                  ),
                ),
              ),
            );
            await tester.pump();
            for (var i = 0; i < 11; i++) {
              await _pumpAndWaitCapture(tester, sketch);
            }
            expect(sketch.effectiveFrameSnapshotBatchFrames, batchFrames);
            final rgba = await _captureBoundaryRgba(tester, key);
            await tester.pumpWidget(const SizedBox.shrink());
            return rgba;
          }

          final singleFrameRgba = await runSketch(1);
          final batchedRgba = await runSketch(4);

          expect(batchedRgba.length, singleFrameRgba.length);
          var maxDiff = 0;
          for (var i = 0; i < singleFrameRgba.length; i++) {
            final d = (batchedRgba[i] - singleFrameRgba[i]).abs();
            if (d > maxDiff) maxDiff = d;
          }
          expect(maxDiff, lessThanOrEqualTo(1));
        },
        skip: _sketchNeverStarts,
      );
    }

    /// What [sketch] looks like after [frames] frames on a canvas that covers
    /// the middle of a page in [pageColor]. Circles cross its right edge.
    Future<Uint8List> renderOnPage(
      WidgetTester tester,
      _TrailBatchSketch sketch, {
      required int frames,
      Color pageColor = const Color(0xFFFFFFFF),
    }) async {
      tester.view.physicalSize = const Size(240, 160);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: RepaintBoundary(
            key: key,
            child: ColoredBox(
              color: pageColor,
              child: Center(
                child: SizedBox(
                  width: 100,
                  height: 120,
                  child: Flut5Canvas(sketch: sketch),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      for (var i = 0; i < frames; i++) {
        await _pumpAndWaitCapture(tester, sketch);
      }
      final rgba = await _captureBoundaryRgba(tester, key);
      await tester.pumpWidget(const SizedBox.shrink());
      return rgba;
    }

    int worstDifference(Uint8List a, Uint8List b) {
      expect(a.length, b.length);
      var worst = 0;
      for (var i = 0; i < a.length; i++) {
        worst = math.max(worst, (a[i] - b[i]).abs());
      }
      return worst;
    }

    testWidgets("the trail ends at the canvas's edges", (tester) async {
      for (final frames in [3, 4, 6]) {
        final single = await renderOnPage(
          tester,
          _TrailBatchSketch(batchFrames: 1),
          frames: frames,
        );
        final batched = await renderOnPage(
          tester,
          _TrailBatchSketch(batchFrames: 4),
          frames: frames,
        );
        // Each way rounds the see-through trail over the page differently, and
        // the circles that cross the edge have other edges to be cut at.
        expect(worstDifference(single, batched), lessThanOrEqualTo(8));
      }
    });

    testWidgets('colours that mix with the page are stored at once', (
      tester,
    ) async {
      Future<Uint8List> render(int batchFrames) => renderOnPage(
        tester,
        _TrailBatchSketch(
          batchFrames: batchFrames,
          backgroundColor: null,
          mode: BlendMode.multiply,
        ),
        frames: 3,
        pageColor: const Color(0xFF203040),
      );
      expect(worstDifference(await render(1), await render(4)), 0);
    });

    test(
      'frames stay on screen while their snapshot is being stored',
      () async {
        const size = Size(100, 120);

        /// The fifth frame, painted with or without time in between for a
        /// snapshot to be finished.
        Future<Uint8List> fifthFrame({
          required int batchFrames,
          required bool pauses,
        }) async {
          final sketch = _TrailBatchSketch(batchFrames: batchFrames)
            ..setup()
            ..isReady = true;
          final painter = Flut5Painter(sketch: sketch);
          late ui.Picture picture;
          for (var i = 0; i < 5; i++) {
            final recorder = ui.PictureRecorder();
            painter.paint(Canvas(recorder), size);
            picture = recorder.endRecording();
            while (pauses && sketch.flut5.isFrameSnapshotInFlight) {
              await Future<void>.delayed(const Duration(milliseconds: 1));
            }
          }
          final image = await picture.toImage(100, 120);
          final data = await image.toByteData();
          painter.dispose();
          sketch.dispose();
          return data!.buffer.asUint8List();
        }

        final expected = await fifthFrame(batchFrames: 1, pauses: true);
        for (final pauses in [true, false]) {
          final batched = await fifthFrame(batchFrames: 2, pauses: pauses);
          expect(worstDifference(expected, batched), lessThanOrEqualTo(3));
        }
      },
    );

    group('in a browser that is slow to store pictures', () {
      const size = Size(60, 40);
      late _TrailBatchSketch sketch;
      late Flut5Painter painter;

      void start(_TrailBatchSketch newSketch) {
        sketch = newSketch
          ..setup()
          ..isReady = true;
        painter = Flut5Painter(sketch: sketch)..storeSetupDrawing(size);
      }

      setUp(() {
        TestWidgetsFlutterBinding.ensureInitialized();
        Flut5Canvas.debugIsJsWebOverride = true;
        debugPictureImagesReplay = false;
        start(_TrailBatchSketch(batchFrames: null));
      });
      tearDown(() {
        painter.dispose();
        sketch.dispose();
        Flut5Canvas.debugIsJsWebOverride = null;
        debugPictureImagesReplay = null;
      });

      /// Paints [count] frames and reports that each took [workMs], and
      /// [storeMs] more if it stored a picture.
      Future<void> paintFrames(
        int count, {
        required double workMs,
        required double storeMs,
      }) async {
        final dispatcher =
            TestWidgetsFlutterBinding.instance.platformDispatcher;
        for (var i = 0; i < count; i++) {
          final lastSnapshot = sketch.flut5.frameSnapshot;
          final recorder = ui.PictureRecorder();
          painter.paint(Canvas(recorder), size);
          recorder.endRecording().dispose();
          while (sketch.flut5.isFrameSnapshotInFlight) {
            await Future<void>.delayed(Duration.zero);
          }
          final isStored = !identical(lastSnapshot, sketch.flut5.frameSnapshot);
          final micros = ((workMs + (isStored ? storeMs : 0)) * 1000).round();
          dispatcher.onReportTimings?.call([
            ui.FrameTiming(
              vsyncStart: 0,
              buildStart: 0,
              buildFinish: micros,
              rasterStart: micros,
              rasterFinish: micros,
              rasterFinishWallTime: 0,
              frameNumber: dispatcher.frameData.frameNumber,
            ),
          ]);
        }
      }

      test('a sketch that keeps its frame rate stores every frame', () async {
        expect(sketch.frameRateCap, 60);
        for (var frame = 0; frame < 100; frame++) {
          await paintFrames(1, workMs: 4, storeMs: 11);
          expect(sketch.effectiveFrameSnapshotBatchFrames, 1);
        }
        expect(sketch.step, 100);
      });

      test('one that is late shares a picture between frames', () async {
        expect(sketch.frameRateCap, 60);
        await paintFrames(190, workMs: 8, storeMs: 11);
        expect(sketch.effectiveFrameSnapshotBatchFrames, 8);
      });

      test('and so does one without a frame rate', () async {
        sketch.frameRateCap = null;
        await paintFrames(190, workMs: 4, storeMs: 11);
        expect(sketch.effectiveFrameSnapshotBatchFrames, 8);
      });

      group('without a background', () {
        Future<int> framesPerPicture({
          BlendMode? mode,
          bool coversPage = false,
        }) async {
          painter.dispose();
          sketch.dispose();
          start(
            _TrailBatchSketch(
              batchFrames: null,
              backgroundColor: null,
              mode: mode,
              coversPage: coversPage,
            ),
          );
          await paintFrames(190, workMs: 8, storeMs: 11);
          return sketch.effectiveFrameSnapshotBatchFrames;
        }

        test('frames share a picture as well', () async {
          expect(await framesPerPicture(), 8);
        });

        test('but not where colours mix with the page', () async {
          expect(await framesPerPicture(mode: BlendMode.multiply), 1);
          expect(
            await framesPerPicture(mode: BlendMode.multiply, coversPage: true),
            8,
          );
        });
      });

      test('the resolution is chosen before that', () async {
        // No picture is cheap enough, which takes the longest to find out.
        sketch
          ..frameRateCap = null
          ..frameSnapshotBudgetMs = 1e-6
          ..frameSnapshotResolutionFactor = 0.5;
        var framesToChoose = 0;
        while (sketch.flut5.frameSnapshotCalibrating && framesToChoose < 60) {
          await paintFrames(1, workMs: 4, storeMs: 11);
          expect(sketch.effectiveFrameSnapshotBatchFrames, 1);
          framesToChoose++;
        }
        expect(framesToChoose, inInclusiveRange(30, 48));
        await paintFrames(190, workMs: 4, storeMs: 11);
        expect(sketch.effectiveFrameSnapshotBatchFrames, 8);
      });
    });

    testWidgets(
      'clearFrameSnapshot, opaque background, and empty frames handle pending trail pictures cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(160, 120);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final key = GlobalKey();
        final sketch = _TrailBatchSketch(batchFrames: 6);
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: SizedBox(
                width: 160,
                height: 120,
                child: RepaintBoundary(
                  key: key,
                  child: Flut5Canvas(sketch: sketch),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await _pumpAndWaitCapture(tester, sketch);
        await _pumpAndWaitCapture(tester, sketch);
        expect(sketch.flut5.frameSnapshot, isNull);

        sketch.skipDraw = true;
        await _pumpAndWaitCapture(tester, sketch);
        final withPending = await _captureBoundaryRgba(tester, key);
        var litPixels = 0;
        for (var i = 0; i < withPending.length; i += 4) {
          if (withPending[i] > 100) litPixels++;
        }
        expect(litPixels, greaterThan(50));

        sketch.clearFrameSnapshot();
        await _pumpAndWaitCapture(tester, sketch);
        final afterClear = await _captureBoundaryRgba(tester, key);
        var litAfterClear = 0;
        for (var i = 0; i < afterClear.length; i += 4) {
          if (afterClear[i] > 100) litAfterClear++;
        }
        expect(litAfterClear, 0);

        sketch.skipDraw = false;
        await _pumpAndWaitCapture(tester, sketch);
        sketch.drawOpaqueOnce = true;
        await _pumpAndWaitCapture(tester, sketch);
        final afterOpaque = await _captureBoundaryRgba(tester, key);
        expect(afterOpaque[0], 0);
        expect(afterOpaque[1], 0);
        expect(afterOpaque[2], 0);
        expect(afterOpaque[3], 255);

        await tester.pumpWidget(const SizedBox.shrink());
      },
      skip: _sketchNeverStarts,
    );
  });
}
