import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/flut5.dart';
import 'package:flut5/core/render/flut5_trail_renderer.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _TrailBatchSketch({required final int batchFrames}) extends Flut5Sketch {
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
  }

  @override
  void draw() {
    if (skipDraw) return;
    if (drawOpaqueOnce) {
      drawOpaqueOnce = false;
      background(const Color(0xFF000000));
      return;
    }
    background(const Color.fromARGB(30, 20, 30, 60));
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

    test('autoFramesPerSnapshot scales down for heavy frames', () {
      expect(Flut5TrailRenderer.autoFramesPerSnapshot(1, 10), 1);
      expect(Flut5TrailRenderer.autoFramesPerSnapshot(8, 0), 8);
      expect(Flut5TrailRenderer.autoFramesPerSnapshot(8, 8), 8);
      expect(Flut5TrailRenderer.autoFramesPerSnapshot(8, 2000), 8);
      expect(Flut5TrailRenderer.autoFramesPerSnapshot(8, 5000), 5);
      expect(Flut5TrailRenderer.autoFramesPerSnapshot(8, 20000), 2);
      expect(Flut5TrailRenderer.autoFramesPerSnapshot(8, 60000), 1);
    });

    testWidgets(
      'batched trail ring buffer matches per-frame capture at full resolution',
      (tester) async {
        tester.view.physicalSize = const Size(240, 160);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        Future<Uint8List> runSketch(int batchFrames) async {
          final key = GlobalKey();
          final sketch = _TrailBatchSketch(batchFrames: batchFrames);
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
    );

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
    );
  });
}
