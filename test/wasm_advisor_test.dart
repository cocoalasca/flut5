import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flut5/flut5.dart';

class _AdvisorSketch() extends Flut5Sketch {
  @override
  void setup() {}

  @override
  void draw() {
    background(const Color(0xFF101018));
    noStroke();
    fill(const Color(0xFFFF6644));
    circle(60, 60, 20);
  }
}

void main() {
  group('Low-FPS WebAssembly console advisor', () {
    setUp(() {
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
          painter.debugCheckPerformanceAdvisor(engine);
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

    test('recommends --wasm once on JS web sustained low FPS', () {
      Flut5Canvas.debugIsJsWebOverride = true;
      final logs = simulateFrames(_AdvisorSketch(), frames: 55, frameDtMs: 50);

      expect(Flut5Canvas.debugWasmAdviceShown, isTrue);
      final matches = logs.where((m) => m.contains('--wasm')).toList();
      expect(matches.length, 1);
    });

    test('stays silent on non-JS targets even with low FPS', () {
      Flut5Canvas.debugIsJsWebOverride = false;
      final logs = simulateFrames(_AdvisorSketch(), frames: 55, frameDtMs: 50);

      expect(Flut5Canvas.debugWasmAdviceShown, isFalse);
      expect(logs.where((m) => m.contains('--wasm')), isEmpty);
    });

    test('stays silent on JS web when FPS is healthy', () {
      Flut5Canvas.debugIsJsWebOverride = true;
      final logs = simulateFrames(_AdvisorSketch(), frames: 55, frameDtMs: 16);

      expect(Flut5Canvas.debugWasmAdviceShown, isFalse);
      expect(logs.where((m) => m.contains('--wasm')), isEmpty);
    });
  });
}
