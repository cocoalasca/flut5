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
      void Function(Flut5Engine engine)? prepare,
      Map<int, int> pauses = const {},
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
        prepare?.call(engine);
        final painter = Flut5Painter(
          sketch: sketch,
          repaint: Flut5CanvasRepaintController(),
        );
        var nowMs = 1;
        for (var i = 0; i < frames; i++) {
          nowMs += pauses[i] ?? frameDtMs;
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
      final logs = simulateFrames(_AdvisorSketch(), frames: 100, frameDtMs: 50);

      expect(Flut5Canvas.debugWasmAdviceShown, isTrue);
      final matches = logs.where((m) => m.contains('--wasm')).toList();
      expect(matches.length, 1);
      expect(matches.single, contains('about 20 fps, below its 60'));
    });

    test('stays silent on non-JS targets even with low FPS', () {
      Flut5Canvas.debugIsJsWebOverride = false;
      final logs = simulateFrames(_AdvisorSketch(), frames: 100, frameDtMs: 50);

      expect(Flut5Canvas.debugWasmAdviceShown, isFalse);
      expect(logs.where((m) => m.contains('--wasm')), isEmpty);
    });

    void expectSilence(
      String reason, {
      required int frameDtMs,
      void Function(Flut5Engine engine)? prepare,
      Map<int, int> pauses = const {},
    }) {
      Flut5Canvas.debugIsJsWebOverride = true;
      final logs = simulateFrames(
        _AdvisorSketch(),
        frames: 200,
        frameDtMs: frameDtMs,
        prepare: prepare,
        pauses: pauses,
      );
      expect(logs, isEmpty, reason: reason);
      expect(Flut5Canvas.debugWasmAdviceShown, isFalse, reason: reason);
    }

    test('judges a cap above 60 by 60, which is all many screens show', () {
      expectSilence(
        'a 60 Hz screen',
        frameDtMs: 16,
        prepare: (engine) => engine.frameRate(120),
      );
    });

    test('judges a sketch that asks for less by what it asks for', () {
      expectSilence(
        '24 fps on purpose',
        frameDtMs: 42,
        prepare: (engine) => engine.frameRate(24),
      );
    });

    test('a long pause is one slow frame', () {
      expectSilence(
        'a page back from the background',
        frameDtMs: 16,
        pauses: {60: 30000, 90: 30000, 120: 30000},
      );
    });

    test('a sketch that redraws on demand has no frame rate to miss', () {
      expectSilence(
        'noLoop()',
        frameDtMs: 500,
        prepare: (engine) => engine.noLoop(),
      );
    });

    test('stays silent on JS web when FPS is healthy', () {
      Flut5Canvas.debugIsJsWebOverride = true;
      final logs = simulateFrames(_AdvisorSketch(), frames: 100, frameDtMs: 16);

      expect(Flut5Canvas.debugWasmAdviceShown, isFalse);
      expect(logs.where((m) => m.contains('--wasm')), isEmpty);
    });
  });
}
