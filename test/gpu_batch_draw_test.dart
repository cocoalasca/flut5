import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/flut5.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _EmptySketch() extends Flut5Sketch {
  @override
  void setup() {}

  @override
  void draw() {}
}

class _AdvisorSketch({
  required final int primitiveCount,
  final bool enableGpuBatch = false,
}) extends Flut5Sketch {
  @override
  void setup() {
    frameRate(60);
    if (enableGpuBatch) gpuBatchDraw(true);
  }

  @override
  void draw() {
    background(const Color(0xFF101018));
    noStroke();
    for (var i = 0; i < primitiveCount; i++) {
      fill(Color.fromARGB(255, (i * 37) & 255, (i * 73) & 255, 200));
      circle(10.0 + (i % 30) * 6.0, 10.0 + (i ~/ 30) * 6.0, 4.0);
    }
  }
}

class _DiffMetrics({
  required final int width,
  required final int height,
  required final int differingPixels,
  required final int diffGt2Pixels,
  required final int diffGt8Pixels,
  required final int maxChannelDiff,
  required final double mae,
  required final double psnrDb,
  required final double sharpnessRatio,
}) {
  int get totalPixels => width * height;
  double get pctDiff => 100.0 * differingPixels / totalPixels;
  double get pctGt2 => 100.0 * diffGt2Pixels / totalPixels;
  double get pctGt8 => 100.0 * diffGt8Pixels / totalPixels;
}

double _meanEdgeGradient(Uint8List rgba, int w, int h) {
  var sum = 0.0;
  var count = 0;
  for (var y = 0; y < h - 1; y++) {
    final row = y * w * 4;
    final nextRow = (y + 1) * w * 4;
    for (var x = 0; x < w - 1; x++) {
      final i = row + x * 4;
      final right = i + 4;
      final down = nextRow + x * 4;
      for (var c = 0; c < 3; c++) {
        sum += (rgba[i + c] - rgba[right + c]).abs();
        sum += (rgba[i + c] - rgba[down + c]).abs();
      }
      count += 3;
    }
  }
  return count > 0 ? sum / count : 0.0;
}

_DiffMetrics _compareRgba(Uint8List ref, Uint8List test, int w, int h) {
  var differing = 0;
  var gt2 = 0;
  var gt8 = 0;
  var maxDiff = 0;
  var absSum = 0;
  var sqSum = 0.0;
  final total = w * h;
  for (var p = 0; p < total; p++) {
    final i = p * 4;
    var pMax = 0;
    for (var c = 0; c < 4; c++) {
      final d = (ref[i + c] - test[i + c]).abs();
      absSum += d;
      sqSum += d * d;
      if (d > pMax) pMax = d;
    }
    if (pMax > 0) differing++;
    if (pMax > 2) gt2++;
    if (pMax > 8) gt8++;
    if (pMax > maxDiff) maxDiff = pMax;
  }
  final channels = total * 4;
  final mae = absSum / channels;
  final mse = sqSum / channels;
  final psnr = mse == 0 ? double.infinity : 10.0 * math.log(255.0 * 255.0 / mse) / math.ln10;
  final refGrad = _meanEdgeGradient(ref, w, h);
  final testGrad = _meanEdgeGradient(test, w, h);
  final sharpness = refGrad > 1e-6 ? testGrad / refGrad : 1.0;
  return _DiffMetrics(
    width: w,
    height: h,
    differingPixels: differing,
    diffGt2Pixels: gt2,
    diffGt8Pixels: gt8,
    maxChannelDiff: maxDiff,
    mae: mae,
    psnrDb: psnr,
    sharpnessRatio: sharpness,
  );
}

Future<Uint8List> _renderSceneRgba({
  required double logicalSize,
  required double dpr,
  required bool gpuBatch,
  required void Function(Flut5Engine e) drawScene,
}) async {
  final engine = Flut5Engine()
    ..devicePixelRatio = dpr
    ..updateEnvironmentSize(Size(logicalSize, logicalSize))
    ..gpuBatchDraw(gpuBatch, gpuBatch ? 1 : null);
  drawScene(engine);

  final phys = (logicalSize * dpr).round();
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  if (dpr != 1.0) canvas.scale(dpr, dpr);
  engine.renderQueue.execute(canvas);
  final picture = recorder.endRecording();
  final image = await picture.toImage(phys, phys);
  picture.dispose();
  engine.renderQueue.clear();
  engine.renderQueue.clear(); // also dispose retired vertices
  final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  image.dispose();
  return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('gpuBatchDraw(true) core behavior', () {
    test('loads SDF atlas fragment shader and bakes with shader', () async {
      await Flut5Shaders.load();
      expect(Flut5Shaders.sdfAtlas, isNotNull);
      final paint = Flut5GpuSdfAtlas.paintFor(BlendMode.srcOver);
      expect(paint.shader, isNotNull);
      expect(Flut5GpuSdfAtlas.bakedWithShader, isTrue);
    });

    test('API defaults, toggles, and Flut5 forwarders', () {
      final sketch = _EmptySketch();
      expect(sketch.useGpuBatchDraw, isFalse);
      expect(sketch.gpuBatchDraw(), isFalse);

      expect(sketch.gpuBatchDraw(true), isTrue);
      expect(sketch.useGpuBatchDraw, isTrue);
      expect(sketch.flut5.useGpuBatchDraw, isTrue);

      sketch.noGpuBatchDraw();
      expect(sketch.useGpuBatchDraw, isFalse);
      expect(sketch.gpuBatchDraw(), isFalse);

      sketch.useGpuBatchDraw = true;
      expect(sketch.gpuBatchDraw(), isTrue);
      sketch.gpuBatchDraw(false);
      expect(sketch.useGpuBatchDraw, isFalse);

      // Stroke cap/join forwarders
      expect(sketch.strokeCapVal, StrokeCap.round);
      expect(sketch.strokeJoinVal, StrokeJoin.miter);
      sketch.strokeCap(StrokeCap.square);
      sketch.strokeJoin(StrokeJoin.bevel);
      expect(sketch.strokeCapVal, StrokeCap.square);
      expect(sketch.strokeJoinVal, StrokeJoin.bevel);
    });

    test('1,000 varied-color mixed primitives collapse into 1 draw item', () {
      final engine = Flut5Engine()
        ..devicePixelRatio = 2.0
        ..updateEnvironmentSize(const Size(600, 600))
        ..gpuBatchDraw(true);

      for (var i = 0; i < 1000; i++) {
        final col = Color.fromARGB(
          220,
          (i * 37) & 255,
          (i * 73) & 255,
          (i * 113) & 255,
        );
        final x = 20.0 + (i % 40) * 14.0;
        final y = 20.0 + (i ~/ 40) * 22.0;
        switch (i % 7) {
          case 0:
            engine.noStroke();
            engine.fill(col);
            engine.circle(x, y, 10.0);
          case 1:
            engine.noStroke();
            engine.fill(col);
            engine.ellipse(x, y, 14.0, 8.0);
          case 2:
            engine.noStroke();
            engine.fill(col);
            engine.rect(x, y, 10.0, 12.0);
          case 3:
            engine.noStroke();
            engine.fill(col);
            engine.rect(x, y, 12.0, 10.0, 3.0);
          case 4:
            engine.noStroke();
            engine.fill(col);
            engine.triangle(x, y, x + 10, y, x + 5, y + 10);
          case 5:
            engine.noStroke();
            engine.fill(col);
            engine.quad(x, y, x + 9, y + 1, x + 8, y + 10, x + 1, y + 9);
          case 6:
            engine.stroke(col);
            engine.strokeWeight(2.0);
            engine.line(x, y, x + 10, y + 8);
            engine.point(x + 2, y + 2);
        }
      }

      engine.renderQueue.flushPending();
      expect(engine.renderQueue.items.length, 1);
      expect(engine.renderQueue.items.single, isA<Flut5GpuBatchRenderItem>());
      expect(engine.renderQueue.items.single.inkBounds, isNotNull);
      engine.renderQueue.clear();
      engine.renderQueue.clear();
    });

    test('splits on blend mode change and falls back on unsafe masking modes', () {
      final engine = Flut5Engine()
        ..devicePixelRatio = 1.0
        ..updateEnvironmentSize(const Size(300, 300))
        ..gpuBatchDraw(true, 1)
        ..noStroke();

      engine.blendMode(BlendMode.srcOver);
      engine.fill(const Color(0xFFFF0000));
      engine.circle(30, 30, 20);

      engine.blendMode(BlendMode.plus);
      engine.fill(const Color(0xFF00FF00));
      engine.circle(60, 30, 20);

      engine.blendMode(BlendMode.srcOver);
      engine.fill(const Color(0xFF0000FF));
      engine.circle(90, 30, 20);

      engine.renderQueue.flushPending();
      expect(engine.renderQueue.items.length, 3);
      expect(engine.renderQueue.items[0], isA<Flut5GpuBatchRenderItem>());
      expect(engine.renderQueue.items[1], isA<Flut5GpuBatchRenderItem>());
      expect(engine.renderQueue.items[2], isA<Flut5GpuBatchRenderItem>());
      expect(
        (engine.renderQueue.items[1] as Flut5GpuBatchRenderItem).blendMode,
        BlendMode.plus,
      );
      engine.renderQueue.clear();

      // Unsafe Porter-Duff masking mode falls back to standard rendering.
      engine.blendMode(BlendMode.src);
      engine.fill(const Color(0xFFFF00FF));
      engine.circle(50, 50, 24);
      engine.renderQueue.flushPending();
      expect(engine.renderQueue.items.length, 1);
      expect(engine.renderQueue.items.single, isNot(isA<Flut5GpuBatchRenderItem>()));
      engine.renderQueue.clear();
      engine.renderQueue.clear();
    });

    test('preserves strict z-order around interleaved non-GPU items and transforms', () {
      final engine = Flut5Engine()
        ..devicePixelRatio = 1.0
        ..updateEnvironmentSize(const Size(300, 300))
        ..gpuBatchDraw(true, 1)
        ..noStroke();

      engine.fill(const Color(0xFFFF0000));
      engine.push();
      engine.translate(20, 20);
      engine.rotate(0.4);
      engine.scale(1.5);
      engine.circle(10, 10, 16);
      engine.pop();

      // Interleaved non-GPU text draw
      engine.text('hi', 40, 40);

      // More GPU primitives after text
      engine.fill(const Color(0xFF00FF00));
      engine.rect(80, 80, 30, 20);

      // Non-uniform scale materializes linear transform -> falls back cleanly
      engine.push();
      engine.scale(2.0, 0.5);
      engine.circle(50, 50, 10);
      engine.pop();

      // Back to uniform/identity after pop -> GPU batch resumes
      engine.fill(const Color(0xFF0000FF));
      engine.circle(120, 120, 18);

      engine.renderQueue.flushPending();
      final items = engine.renderQueue.items;
      expect(items.first, isA<Flut5GpuBatchRenderItem>());
      expect(items.last, isA<Flut5GpuBatchRenderItem>());
      final gpuIndices = <int>[];
      for (var i = 0; i < items.length; i++) {
        if (items[i] is Flut5GpuBatchRenderItem) gpuIndices.add(i);
      }
      // Three distinct GPU batch runs separated by text and non-uniform scale
      expect(gpuIndices.length, 3);
      expect(gpuIndices[0] < gpuIndices[1] && gpuIndices[1] < gpuIndices[2], isTrue);
      engine.renderQueue.clear();
      engine.renderQueue.clear();
    });

    test('chunks > 16,000 circles cleanly without Uint16 vertex overflow', () {
      final engine = Flut5Engine()
        ..devicePixelRatio = 1.0
        ..updateEnvironmentSize(const Size(500, 500))
        ..gpuBatchDraw(true)
        ..noStroke();

      for (var i = 0; i < 16500; i++) {
        engine.fill(Color.fromARGB(255, i & 255, (i >> 4) & 255, 180));
        engine.circle((i % 200) * 2.0, (i ~/ 200) * 2.0, 4.0);
      }
      engine.renderQueue.flushPending();
      // 16,500 * 4 = 66,000 vertices > 60,000 chunk limit -> 2 chunks
      expect(engine.renderQueue.items.length, 2);
      expect(engine.renderQueue.items[0], isA<Flut5GpuBatchRenderItem>());
      expect(engine.renderQueue.items[1], isA<Flut5GpuBatchRenderItem>());
      engine.renderQueue.clear();
      engine.renderQueue.clear();
    });

    test('auto-threshold skips short interleaved runs and stays 0/255 exact', () async {
      await Flut5Shaders.load();
      void drawInterleaved(Flut5Engine e) {
        e.background(const Color(0xFF141824));
        for (var row = 0; row < 20; row++) {
          final y = 10.0 + row * 11.0;
          e.noStroke();
          e.fill(Color.fromARGB(255, (row * 41) & 255, (row * 83) & 255, 210));
          e.rect(8, y, 40, 8, 2);
          e.circle(60, y + 4, 6);
          e.circle(72, y + 4, 6);
          e.stroke(Color.fromARGB(255, 255, (row * 53) & 255, 90));
          e.strokeWeight(2);
          e.point(84, y + 4);
          e.line(92, y + 4, 112, y + 4);
          e.noStroke();
          e.fill(const Color(0xFFFFFFFF));
          e.text('R$row', 120, y);
        }
      }

      final eCheck = Flut5Engine()
        ..devicePixelRatio = 1.0
        ..updateEnvironmentSize(const Size(240, 240))
        ..gpuBatchDraw(true);
      expect(eCheck.gpuBatchMinPrimitives, 24);
      drawInterleaved(eCheck);
      eCheck.renderQueue.flushPending();
      expect(
        eCheck.renderQueue.items.whereType<Flut5GpuBatchRenderItem>(),
        isEmpty,
      );
      eCheck.renderQueue.clear();

      Future<Uint8List> renderWith(bool gpu) async {
        final e = Flut5Engine()
          ..devicePixelRatio = 1.0
          ..updateEnvironmentSize(const Size(240, 240))
          ..gpuBatchDraw(gpu);
        drawInterleaved(e);
        final rec = ui.PictureRecorder();
        e.renderQueue.execute(Canvas(rec));
        final pic = rec.endRecording();
        final img = await pic.toImage(240, 240);
        pic.dispose();
        e.renderQueue.clear();
        final bd = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        img.dispose();
        return bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes);
      }

      final ref = await renderWith(false);
      final gpu = await renderWith(true);
      final m = _compareRgba(ref, gpu, 240, 240);
      expect(m.differingPixels, 0);
    });

    test('auto-threshold keeps monochrome runs on standard exact path', () async {
      await Flut5Shaders.load();
      final e = Flut5Engine()
        ..devicePixelRatio = 1.0
        ..updateEnvironmentSize(const Size(200, 200))
        ..gpuBatchDraw(true)
        ..noStroke()
        ..fill(const Color(0xFF44AAFF));
      for (var i = 0; i < 100; i++) {
        e.circle(10.0 + (i % 10) * 18.0, 10.0 + (i ~/ 10) * 18.0, 10.0);
      }
      e.renderQueue.flushPending();
      expect(e.renderQueue.items.whereType<Flut5GpuBatchRenderItem>(), isEmpty);
      e.renderQueue.clear();
    });

    test('auto-threshold promotes >= 24 varied-color primitives into 1 GPU batch', () {
      final e = Flut5Engine()
        ..devicePixelRatio = 1.0
        ..updateEnvironmentSize(const Size(300, 300))
        ..gpuBatchDraw(true)
        ..noStroke();
      for (var i = 0; i < 50; i++) {
        e.fill(Color.fromARGB(255, (i * 37) & 255, (i * 73) & 255, 190));
        e.circle(15.0 + (i % 10) * 26.0, 15.0 + (i ~/ 10) * 26.0, 14.0);
      }
      e.renderQueue.flushPending();
      expect(e.renderQueue.items.length, 1);
      expect(e.renderQueue.items.single, isA<Flut5GpuBatchRenderItem>());
      e.renderQueue.clear();
      e.renderQueue.clear();
    });

    test('auto-threshold preserves folded transforms when flushing short runs to standard', () async {
      await Flut5Shaders.load();
      void drawTransformed(Flut5Engine e) {
        e.background(const Color(0xFF10141C));
        e.noStroke();
        for (var i = 0; i < 5; i++) {
          e.push();
          e.translate(30.0 + i * 32.0, 60.0 + i * 12.0);
          e.rotate(0.25 * (i + 1));
          e.scale(1.0 + i * 0.15);
          e.fill(Color.fromARGB(255, 60 + i * 40, 180, 255 - i * 35));
          e.rect(-12, -8, 24, 16);
          e.pop();
        }
        e.fill(const Color(0xFFFFFFFF));
        e.text('ok', 10, 10);
      }

      Future<Uint8List> renderWith(bool gpu) async {
        final e = Flut5Engine()
          ..devicePixelRatio = 1.0
          ..updateEnvironmentSize(const Size(200, 160))
          ..gpuBatchDraw(gpu);
        drawTransformed(e);
        final rec = ui.PictureRecorder();
        e.renderQueue.execute(Canvas(rec));
        final pic = rec.endRecording();
        final img = await pic.toImage(200, 160);
        pic.dispose();
        e.renderQueue.clear();
        final bd = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        img.dispose();
        return bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes);
      }

      final ref = await renderWith(false);
      final gpu = await renderWith(true);
      final m = _compareRgba(ref, gpu, 200, 160);
      expect(m.differingPixels, 0);
    });
  });

  group('Low-FPS console advisor (gpuBatchDraw + WebAssembly)', () {
    setUp(() {
      Flut5Canvas.debugResetGpuBatchAdvice();
      Flut5Canvas.debugResetWasmAdvice();
      Flut5Canvas.debugIsJsWebOverride = null;
      Flut5Console.flush();
    });

    tearDown(() {
      Flut5Canvas.debugIsJsWebOverride = null;
      Flut5Console.flush();
    });

    List<String> simulateFrames(
      _AdvisorSketch sketch, {
      required int frames,
      required int frameDtMs,
    }) {
      final printed = <String>[];
      final previous = debugPrint;
      debugPrint = (String? msg, {int? wrapWidth}) {
        if (msg != null) printed.add(msg);
      };
      try {
        sketch.setup();
        final engine = sketch.flut5
          ..devicePixelRatio = 1.0
          ..updateEnvironmentSize(const Size(240, 160));
        final painter = Flut5Painter(
          sketch: sketch,
          repaint: Flut5CanvasRepaintController(),
        );
        var nowMs = 1;
        for (var i = 0; i < frames; i++) {
          nowMs += frameDtMs;
          engine.advanceEnvironmentFrame(nowMs);
          engine.noteFramePainted();
          sketch.draw();
          painter.debugCheckPerformanceAdvisor(engine, engine.renderQueue);
          engine.renderQueue.clear();
          Flut5Console.flush();
        }
        engine.renderQueue.clear();
        painter.dispose();
      } finally {
        debugPrint = previous;
      }
      return printed;
    }

    test('recommends gpuBatchDraw(true) once on non-JS low FPS with >= 200 primitives', () {
      Flut5Canvas.debugIsJsWebOverride = false;
      final sketch = _AdvisorSketch(primitiveCount: 250);
      final logs = simulateFrames(sketch, frames: 55, frameDtMs: 50);

      expect(Flut5Canvas.debugGpuBatchAdviceShown, isTrue);
      expect(Flut5Canvas.debugWasmAdviceShown, isFalse);
      final matches = logs.where((m) => m.contains('gpuBatchDraw(true)')).toList();
      expect(matches.length, 1);
      expect(matches.single, isNot(contains('--wasm')));
    });

    test('recommends both gpuBatchDraw(true) and --wasm once on JS web low FPS', () {
      Flut5Canvas.debugIsJsWebOverride = true;
      final sketch = _AdvisorSketch(primitiveCount: 250);
      final logs = simulateFrames(sketch, frames: 55, frameDtMs: 50);

      expect(Flut5Canvas.debugGpuBatchAdviceShown, isTrue);
      expect(Flut5Canvas.debugWasmAdviceShown, isTrue);
      final matches = logs.where((m) => m.contains('gpuBatchDraw(true)')).toList();
      expect(matches.length, 1);
      expect(matches.single, contains('--wasm'));
    });

    test('recommends standalone --wasm on JS web low FPS without 200 varied primitives', () {
      Flut5Canvas.debugIsJsWebOverride = true;
      final sketch = _AdvisorSketch(primitiveCount: 10);
      final logs = simulateFrames(sketch, frames: 55, frameDtMs: 50);

      expect(Flut5Canvas.debugGpuBatchAdviceShown, isFalse);
      expect(Flut5Canvas.debugWasmAdviceShown, isTrue);
      final matches = logs.where((m) => m.contains('--wasm')).toList();
      expect(matches.length, 1);
      expect(matches.single, isNot(contains('gpuBatchDraw(true)')));
    });

    test('stays silent on healthy FPS or non-JS with gpuBatchDraw already enabled', () {
      Flut5Canvas.debugIsJsWebOverride = false;
      final healthy = _AdvisorSketch(primitiveCount: 250);
      final healthyLogs = simulateFrames(healthy, frames: 50, frameDtMs: 16);
      expect(Flut5Canvas.debugGpuBatchAdviceShown, isFalse);
      expect(healthyLogs.where((m) => m.contains('gpuBatchDraw')), isEmpty);

      final alreadyGpu = _AdvisorSketch(primitiveCount: 250, enableGpuBatch: true);
      final gpuLogs = simulateFrames(alreadyGpu, frames: 55, frameDtMs: 50);
      expect(Flut5Canvas.debugGpuBatchAdviceShown, isFalse);
      expect(Flut5Canvas.debugWasmAdviceShown, isFalse);
      expect(gpuLogs.where((m) => m.contains('gpuBatchDraw')), isEmpty);
    });
  });

  group('Visual pixel-diff & high-DPR sharpness evaluation', () {
    final scenes = <String, void Function(Flut5Engine)>{
      '1_filled_circles': (e) {
        e.background(const Color(0xFF141824));
        e.noStroke();
        final rng = math.Random(101);
        for (var i = 0; i < 60; i++) {
          e.fill(Color.fromARGB(
            180 + rng.nextInt(76),
            60 + rng.nextInt(195),
            60 + rng.nextInt(195),
            60 + rng.nextInt(195),
          ));
          final r = 2.0 + rng.nextDouble() * 44.0;
          e.circle(20 + rng.nextDouble() * 210, 20 + rng.nextDouble() * 210, r);
        }
        // Also test a very large circle (r_phys > 152 at DPR 2/3)
        e.fill(const Color(0x66FFCC44));
        e.circle(125, 125, 170);
      },
      '2_stroked_circles': (e) {
        e.background(const Color(0xFF10141C));
        final rng = math.Random(102);
        for (var i = 0; i < 30; i++) {
          if (i.isEven) {
            e.fill(Color.fromARGB(200, 40 + rng.nextInt(180), 90, 210));
          } else {
            e.noFill();
          }
          e.stroke(Color.fromARGB(255, 255, 100 + rng.nextInt(155), 80));
          e.strokeWeight(1.0 + (i % 7) * 1.2);
          e.circle(30 + rng.nextDouble() * 190, 30 + rng.nextDouble() * 190, 12 + rng.nextDouble() * 48);
        }
      },
      '3_ellipses': (e) {
        e.background(const Color(0xFF161622));
        final rng = math.Random(103);
        for (var i = 0; i < 35; i++) {
          e.fill(Color.fromARGB(210, 90 + rng.nextInt(165), 140, 220));
          if (i % 3 == 0) {
            e.stroke(const Color(0xFFFFFFFF));
            e.strokeWeight(2.0);
          } else {
            e.noStroke();
          }
          final w = 12 + rng.nextDouble() * 70;
          final h = (i % 4 == 0) ? w * 0.2 : (12 + rng.nextDouble() * 60);
          e.ellipse(35 + rng.nextDouble() * 180, 35 + rng.nextDouble() * 180, w, h);
        }
      },
      '4_rects_and_rotated': (e) {
        e.background(const Color(0xFF12161E));
        final rng = math.Random(104);
        for (var i = 0; i < 40; i++) {
          e.push();
          e.translate(25 + rng.nextDouble() * 200, 25 + rng.nextDouble() * 200);
          if (i % 2 == 1) e.rotate(rng.nextDouble() * math.pi);
          e.fill(Color.fromARGB(220, 80 + rng.nextInt(175), 180, 90 + rng.nextInt(165)));
          if (i % 3 == 0) {
            e.stroke(const Color(0xFFFFEE88));
            e.strokeWeight(1.0 + (i % 4));
          } else {
            e.noStroke();
          }
          e.rect(-15.3, -10.7, 28.4 + (i % 15), 18.6 + (i % 12));
          e.pop();
        }
      },
      '5_rounded_rects': (e) {
        e.background(const Color(0xFF181420));
        final rng = math.Random(105);
        for (var i = 0; i < 24; i++) {
          e.fill(Color.fromARGB(220, 220, 80 + rng.nextInt(150), 140 + rng.nextInt(100)));
          if (i % 2 == 0) {
            e.stroke(const Color(0xFFCCF0FF));
            e.strokeWeight(2.0);
          } else {
            e.noStroke();
          }
          final x = 15 + rng.nextDouble() * 165;
          final y = 15 + rng.nextDouble() * 165;
          if (i % 3 == 0) {
            e.rect(x, y, 52, 34, 4, 12, 0, 8);
          } else {
            e.rect(x, y, 48, 30, 8);
          }
        }
      },
      '6_triangles_and_quads': (e) {
        e.background(const Color(0xFF101818));
        final rng = math.Random(106);
        for (var i = 0; i < 28; i++) {
          e.fill(Color.fromARGB(215, 70 + rng.nextInt(185), 200, 120 + rng.nextInt(135)));
          if (i % 3 == 0) {
            e.stroke(const Color(0xFFFFFFFF));
            e.strokeWeight(1.5);
          } else {
            e.noStroke();
          }
          final cx = 30 + rng.nextDouble() * 190;
          final cy = 30 + rng.nextDouble() * 190;
          if (i.isEven) {
            e.triangle(cx, cy - 18, cx + 20, cy + 14, cx - 16, cy + 12);
          } else {
            e.quad(cx - 14, cy - 12, cx + 16, cy - 9, cx + 13, cy + 15, cx - 18, cy + 11);
          }
        }
      },
      '7_lines_and_points': (e) {
        e.background(const Color(0xFF0E1018));
        final rng = math.Random(107);
        const caps = [StrokeCap.round, StrokeCap.butt, StrokeCap.square];
        for (var i = 0; i < 45; i++) {
          e.strokeCap(caps[i % 3]);
          e.stroke(Color.fromARGB(235, 100 + rng.nextInt(155), 180, 255));
          e.strokeWeight(1.0 + (i % 6) * 1.4);
          e.line(
            15 + rng.nextDouble() * 220,
            15 + rng.nextDouble() * 220,
            15 + rng.nextDouble() * 220,
            15 + rng.nextDouble() * 220,
          );
        }
        for (var i = 0; i < 60; i++) {
          e.stroke(Color.fromARGB(255, 255, 220, 100));
          e.strokeWeight(1.0 + (i % 6));
          e.point(12 + rng.nextDouble() * 226, 12 + rng.nextDouble() * 226);
        }
      },
      '8_translucent_and_blends': (e) {
        e.background(const Color(0xFF1A1E2E));
        e.noStroke();
        const modes = [BlendMode.srcOver, BlendMode.plus, BlendMode.screen, BlendMode.multiply];
        for (var i = 0; i < 40; i++) {
          e.blendMode(modes[i % modes.length]);
          e.fill(Color.fromARGB(95, (i * 53) & 255, (i * 97) & 255, 220));
          final x = 40.0 + (i % 8) * 24.0;
          final y = 40.0 + (i ~/ 8) * 34.0;
          if (i.isEven) {
            e.circle(x, y, 42);
          } else {
            e.rect(x - 18, y - 14, 36, 28, 6);
          }
        }
        e.blendMode(BlendMode.srcOver);
      },
      '9_mixed_500_scene': (e) {
        e.background(const Color(0xFF111420));
        final rng = math.Random(109);
        for (var i = 0; i < 500; i++) {
          final col = Color.fromARGB(
            140 + rng.nextInt(116),
            40 + rng.nextInt(215),
            40 + rng.nextInt(215),
            40 + rng.nextInt(215),
          );
          final x = 10 + rng.nextDouble() * 230;
          final y = 10 + rng.nextDouble() * 230;
          if (i == 250) {
            // Interleaved non-GPU custom curve
            e.noFill();
            e.stroke(const Color(0xFFFFFFFF));
            e.strokeWeight(2);
            e.beginShape();
            e.vertex(20, 125);
            e.vertex(125, 30);
            e.vertex(230, 125);
            e.endShape();
            continue;
          }
          switch (i % 6) {
            case 0:
              e.noStroke();
              e.fill(col);
              e.circle(x, y, 4 + rng.nextDouble() * 20);
            case 1:
              e.noStroke();
              e.fill(col);
              e.push();
              e.translate(x, y);
              e.rotate(rng.nextDouble() * math.pi);
              e.rect(-7, -5, 14, 10);
              e.pop();
            case 2:
              e.noStroke();
              e.fill(col);
              e.ellipse(x, y, 16, 9);
            case 3:
              e.noStroke();
              e.fill(col);
              e.triangle(x, y - 6, x + 7, y + 6, x - 7, y + 6);
            case 4:
              e.stroke(col);
              e.strokeWeight(1.5);
              e.line(x, y, x + 16, y + 10);
            case 5:
              e.stroke(col);
              e.strokeWeight(2.5);
              e.point(x, y);
          }
        }
      },
    };

    for (final dpr in [1.0, 2.0, 3.0]) {
      test('visual diff & resolution sharpness across 9 scenes at DPR=${dpr.toInt()}x', () async {
        await Flut5Shaders.load();
        final logical = dpr >= 3.0 ? 180.0 : 250.0;
        for (final entry in scenes.entries) {
          final ref = await _renderSceneRgba(
            logicalSize: logical,
            dpr: dpr,
            gpuBatch: false,
            drawScene: entry.value,
          );
          final gpu = await _renderSceneRgba(
            logicalSize: logical,
            dpr: dpr,
            gpuBatch: true,
            drawScene: entry.value,
          );
          final phys = (logical * dpr).round();
          final m = _compareRgba(ref, gpu, phys, phys);
          // ignore: avoid_print
          print(
            'GPU_DIFF dpr=${dpr.toInt()}x ${entry.key.padRight(24)} '
            'diff=${m.pctDiff.toStringAsFixed(2)}% '
            '(>2:${m.pctGt2.toStringAsFixed(2)}% >8:${m.pctGt8.toStringAsFixed(2)}%) '
            'max=${m.maxChannelDiff}/255 mae=${m.mae.toStringAsFixed(3)} '
            'psnr=${m.psnrDb.toStringAsFixed(1)}dB '
            'sharpness=${m.sharpnessRatio.toStringAsFixed(3)}',
          );
          expect(
            m.mae,
            lessThan(1.5),
            reason: '${entry.key} @ ${dpr}x MAE too high: ${m.mae}',
          );
          expect(
            m.psnrDb,
            greaterThan(30.0),
            reason: '${entry.key} @ ${dpr}x PSNR too low: ${m.psnrDb}',
          );
          expect(
            m.sharpnessRatio,
            inInclusiveRange(0.88, 1.15),
            reason:
                '${entry.key} @ ${dpr}x sharpness ratio out of range: ${m.sharpnessRatio}',
          );
        }
      });
    }
  });
}
