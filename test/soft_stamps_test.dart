import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_shape_mesh.dart';
import 'package:flut5/core/render/flut5_soft_fill.dart';
import 'package:flut5/core/render/flut5_soft_stamps.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// A soft shape that is drawn again and again is kept as an image. Nobody may
/// see when that happens.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // As in a browser. On other platforms neighbours share a path.
    Flut5ShapeMesh.debugIsUsed = true;
    Flut5SoftStamps.clear();
  });
  tearDown(() {
    Flut5SoftStamps.clear();
    Flut5ShapeMesh.debugIsUsed = null;
  });

  void leaf(Flut5Engine e) => e
    ..beginShape()
    ..vertex(-24, 0)
    ..quadraticVertex(0, -22, 24, 0)
    ..quadraticVertex(0, 22, -24, 0)
    ..endShape(close: true);
  final shapes = <String, void Function(Flut5Engine e)>{
    'ellipse': (e) => e.ellipse(0, 0, 54, 26),
    'triangle': (e) => e.triangle(-20, 16, 22, 10, 2, -22),
    'star': (e) => e.star(0, 0, 10, 24, 5),
    'small card': (e) => e.rect(-15, -12, 30, 24, 4),
    'card with different corners': (e) => e.rect(-20, -15, 40, 30, 0, 12, 4, 9),
    'pie': (e) => e.arc(0, 0, 50, 50, 20, 230, ArcMode.pie),
  };
  final edges = <String, void Function(Flut5Engine e)>{
    'blur': (e) => e.blur(3),
    'see-through blur': (e) => e
      ..blur(2.3)
      ..fill(const Color(0x8000A0FF)),
    'shadow': (e) => e.shadow(3, 5, 12, const Color(0xB0FF2000)),
    'shadow of an outline': (e) => e
      ..noFill()
      ..stroke(const Color(0xFF0040FF))
      ..strokeWeight(3)
      ..shadow(0, 0, 9, const Color(0xFFFF2000)),
  };

  // The tests' own renderer is Skia, unless `--enable-impeller` is passed.
  // There, some shapes have a blur of their own and get no stamps.
  void expectStamps(Matcher matcher) {
    if (!Flut5SoftFill.onImpeller) {
      expect(Flut5SoftStamps.debugCount, matcher);
    }
  }

  // Impeller and the browser, on its GPU, round some blurs differently. No
  // browser draws with Impeller.
  Matcher isAsGoodAs(int levels) => lessThanOrEqualTo(
    Flut5SoftFill.onImpeller
        ? 12
        : kIsWeb
        ? levels + 2
        : levels,
  );

  for (final shape in shapes.entries) {
    for (final edge in edges.entries) {
      test('${shape.key}, ${edge.key}: a stamp looks the same', () async {
        void draw(Flut5Engine e) {
          edge.value(e);
          e.translate(60.3, 52.8);
          e.rotate(33);
          shape.value(e);
        }

        final sketch = _Sketch();
        final before = await sketch.pixels(draw);
        for (var frame = 0; frame < 6; frame++) {
          await sketch.pixels(draw);
        }
        expectStamps(equals(1));
        expect(_worst(await sketch.pixels(draw), before), isAsGoodAs(4));
      });
    }
  }

  // What `blur()` would otherwise need a layer for.
  final layered = <String, void Function(Flut5Engine e)>{
    'text': (e) => e
      ..textSize(18)
      ..text('Soft', -20, -10),
    'outlined text': (e) => e
      ..textSize(24)
      ..stroke(const Color(0xFFFF2000))
      ..strokeWeight(2)
      ..text('Soft', -26, -14),
    'static text': (e) => e
      ..textSize(18)
      ..textStatic('Soft', -20, -10),
    'an outlined star': (e) => e
      ..stroke(const Color(0xFFFF2000))
      ..strokeWeight(3)
      ..star(0, 0, 10, 24, 5),
    'the outline of a triangle': (e) => e
      ..noFill()
      ..stroke(const Color(0x80FF2000))
      ..strokeWeight(4)
      ..triangle(-20, 16, 22, 10, 2, -22),
  };
  for (final MapEntry(key: name, value: shape) in layered.entries) {
    test('$name, blurred: a stamp looks like the layer', () async {
      void draw(Flut5Engine e) {
        e
          ..blur(5)
          ..translate(60, 60);
        shape(e);
      }

      final sketch = _Sketch();
      final before = await sketch.pixels(draw);
      for (var frame = 0; frame < 6; frame++) {
        await sketch.pixels(draw);
      }
      expect(Flut5SoftStamps.debugCount, 1);
      expect(_worst(await sketch.pixels(draw), before), isAsGoodAs(9));
    });
  }

  test('text that changes in every frame gets no stamps', () async {
    final sketch = _Sketch();
    for (var frame = 0; frame < 30; frame++) {
      await sketch.pixels(
        (e) => e
          ..blur(5)
          ..textSize(18)
          ..text('$frame frames', 10, 40),
      );
    }
    expect(Flut5SoftStamps.debugCount, 0);
  });

  test('a shape that moves and turns needs one stamp', () async {
    for (final isMesh in [false, true]) {
      Flut5SoftStamps.clear();
      Flut5ShapeMesh.debugIsUsed = isMesh;
      final sketch = _Sketch(), fresh = _Sketch();
      for (final shape in [shapes['triangle']!, if (isMesh) leaf]) {
        Flut5SoftStamps.clear();
        void draw(Flut5Engine e, int frame) {
          e
            ..blur(3)
            ..translate(50 + frame * .37, 55 - frame * .21)
            ..rotate(frame * 7);
          shape(e);
        }

        for (var frame = 0; frame < 12; frame++) {
          await sketch.pixels((e) => draw(e, frame));
        }
        expectStamps(equals(1));
        final stamped = await sketch.pixels((e) => draw(e, 12));
        Flut5SoftStamps.clear();
        final blurred = await fresh.pixels((e) => draw(e, 12));
        expect(_worst(stamped, blurred), isAsGoodAs(4));
      }
    }
  });

  test('a zoomed canvas gets a stamp of its own', () async {
    final sketch = _Sketch();
    void draw(Flut5Engine e, double zoom) => e
      ..blur(3)
      ..translate(60, 60)
      ..scale(zoom)
      ..triangle(-20, 16, 22, 10, 2, -22);
    for (final zoom in [1.0, 1.5]) {
      final before = await sketch.pixels((e) => draw(e, zoom));
      for (var frame = 0; frame < 6; frame++) {
        await sketch.pixels((e) => draw(e, zoom));
      }
      expect(
        _worst(await sketch.pixels((e) => draw(e, zoom)), before),
        isAsGoodAs(4),
      );
    }
    expectStamps(equals(2));
  });

  test('a shape that is new in every frame gets none', () async {
    final sketch = _Sketch();
    for (var frame = 0; frame < 30; frame++) {
      await sketch.pixels(
        (e) => e
          ..blur(3)
          ..ellipse(60, 60, 20 + frame * 1.7, 20),
      );
    }
    expect(Flut5SoftStamps.debugCount, 0);
    expect(Flut5SoftStamps.debugSheetCount, 0);
  });

  test('shapes that grow and shrink share a few', () async {
    final sketch = _Sketch();
    for (final shape in <void Function(Flut5Engine e, double size)>[
      (e, size) => e.ellipse(60, 60, size, 26),
      (e, size) => e.rect(20, 40, size, size * .7, 6),
      (e, size) => e.polygon(60, 60, 5, size),
      (e, size) => e.arc(60, 60, size, size * .8, 20, 230, ArcMode.pie),
    ]) {
      Flut5SoftStamps.clear();
      void draw(Flut5Engine e, int frame) {
        e.shadow(2, 3, 9, const Color(0xFFFF2000));
        for (var i = 0; i < 6; i++) {
          // Those of one colour would share a path.
          e.fill(Color(0xFF000000 | i * 0x102030));
          shape(e, 40 + 8 * math.sin(frame * .05 + i));
        }
      }

      for (var frame = 0; frame < 300; frame++) {
        sketch.frame((e) => draw(e, frame)).dispose();
      }
      expectStamps(inInclusiveRange(12, 40));
      final stamped = await sketch.pixels((e) => draw(e, 300));
      Flut5SoftStamps.clear();
      final blurred = await sketch.pixels((e) => draw(e, 300));
      expect(_worst(stamped, blurred), isAsGoodAs(6));
    }
  });

  test('a shape that grows slowly keeps the last stamp until the next', () {
    final sketch = _Sketch();
    var hadStamp = false;
    for (var frame = 0; frame < 200; frame++) {
      final canvas = _BlurCounter();
      sketch.drawOn(
        canvas,
        (e) => e
          ..blur(3)
          ..ellipse(60, 60, 40 + frame * .05, 26),
      );
      // Once it has one, the engine never blurs it again.
      if (hadStamp) expect(canvas.blurs, 0, reason: 'frame $frame');
      hadStamp = canvas.blurs == 0;
    }
    expect(hadStamp, isTrue);
  });

  test('glows that breathe find their stamps again', () {
    final sketch = _Sketch();
    void draw(Flut5Engine e, int frame) {
      for (var i = 0; i < 12; i++) {
        final pulse = 10 + 6 * math.sin(frame * .07 + i * .5);
        e
          ..fill(Color(0xFF000000 | i * 0x102030))
          ..shadow(0, 0, pulse, const Color(0xFFFF2000))
          ..triangle(20, 16, 62, 10, 42, 60);
      }
    }

    // It takes a few breaths until there is a stamp for every step.
    for (var frame = 0; frame < 500; frame++) {
      sketch.frame((e) => draw(e, frame)).dispose();
    }
    if (Flut5SoftFill.onImpeller) return;
    final stamps = Flut5SoftStamps.debugCount;
    var blurs = 0;
    for (var frame = 500; frame < 600; frame++) {
      final canvas = _BlurCounter();
      sketch.drawOn(canvas, (e) => draw(e, frame));
      blurs += canvas.blurs;
    }
    expect(blurs, 0);
    expect(Flut5SoftStamps.debugCount, stamps);
  });

  test('a glow that grows slowly makes no larger steps than it may', () async {
    final sketch = _Sketch();
    Future<Uint8List> glow(int frame) => sketch.pixels(
      (e) => e
        ..fill(const Color(0xFFFFFFFF))
        ..shadow(0, 0, 8 + frame * .04, const Color(0xFFFFFFFF))
        ..triangle(40, 76, 82, 70, 62, 36),
    );

    var last = await glow(0), largest = 0;
    for (var frame = 1; frame < 100; frame++) {
      final next = await glow(frame);
      largest = math.max(largest, _worst(last, next));
      last = next;
    }
    // Of 255. Drawn by the engine alone it makes steps of 3.
    expect(largest, isAsGoodAs(5));
  });

  test('many alike share one within a frame, and it goes with them', () async {
    final sketch = _Sketch();
    void draw(Flut5Engine e, int frame) {
      e.blur(3 + frame * .2);
      for (var i = 0; i < 60; i++) {
        e.triangle(i * 2, 56, i * 2 + 22, 50, i * 2 + 2, 18);
      }
    }

    for (var frame = 0; frame < 60; frame++) {
      sketch.frame((e) => draw(e, frame)).dispose();
      // It takes some frames to tell.
      if (frame > 20) expectStamps(inInclusiveRange(1, 12));
    }
  });

  test('stamps out of use are given back', () async {
    final sketch = _Sketch();
    for (var frame = 0; frame < 8; frame++) {
      await sketch.pixels(
        (e) => e
          ..blur(3)
          ..triangle(20, 16, 62, 10, 42, 60),
      );
    }
    expectStamps(equals(1));
    for (var frame = 0; frame < 260; frame++) {
      sketch.frame((e) => e.rect(0, 0, 10, 10));
    }
    expect(Flut5SoftStamps.debugCount, 0);
    expect(Flut5SoftStamps.debugSheetCount, 0);
  });

  test('new looks all the time keep to a few sheets', () async {
    final sketch = _Sketch();
    var most = 0;
    for (var frame = 0; frame < 900; frame++) {
      // Every five frames a new one, which stays for a while.
      sketch.frame((e) {
        e.blur(3);
        for (var i = 0; i < 12; i++) {
          e.triangle(20, 16, 62, 10, 42, 30 + (frame ~/ 5 + i) * .1);
        }
      });
      most = most > Flut5SoftStamps.debugSheetCount
          ? most
          : Flut5SoftStamps.debugSheetCount;
    }
    expect(most, lessThanOrEqualTo(8));
  });

  test('a mesh takes soft shapes once they have stamps', () async {
    Flut5Shaders.debugLoadsShapes = true;
    await Flut5Shaders.load();
    addTearDown(() => Flut5Shaders.debugLoadsShapes = false);
    final sketch = _Sketch();
    void draw(Flut5Engine e) {
      e.shadow(2, 4, 10, const Color(0x80000000));
      for (var i = 0; i < 30; i++) {
        e.fill(Color(0xFF000000 | i * 0x070503));
        i.isEven
            ? e.ellipse(20.0 + i * 3, 30, 30, 20)
            : e.circle(20.0 + i * 3, 70, 24);
      }
    }

    final before = await sketch.pixels(draw);
    for (var frame = 0; frame < 6; frame++) {
      await sketch.pixels(draw);
    }
    final mesh = Flut5ShapeMesh(isFrame: true);
    expect(sketch.collects(draw, mesh), isTrue);
    expect(mesh.partCount, 1);
    expect(_worst(await sketch.pixels(draw), before), lessThanOrEqualTo(6));
  }, skip: kIsWeb ? 'needs the shaders, which are assets' : false);
}

/// The largest difference between two pictures, of 255.
int _worst(Uint8List a, Uint8List b) {
  var worst = 0;
  for (var i = 0; i < a.length; i++) {
    final difference = (a[i] - b[i]).abs();
    if (difference > worst) worst = difference;
  }
  return worst;
}

/// Counts what the engine has to blur.
class _BlurCounter() implements Canvas {
  int blurs = 0;

  @override
  Float64List getTransform() => Float64List(16)
    ..[0] = 1
    ..[5] = 1
    ..[10] = 1
    ..[15] = 1;

  @override
  int getSaveCount() => 1;

  @override
  void noSuchMethod(Invocation invocation) {
    for (final argument in invocation.positionalArguments) {
      if (argument is Paint && argument.maskFilter != null) blurs++;
    }
  }
}

/// Draws frame after frame.
class _Sketch() {
  static const int _size = 120;

  Flut5Engine _drawn(void Function(Flut5Engine e) draw) {
    final engine = Flut5Engine()
      ..angleMode = AngleMode.degrees
      ..noStroke()
      ..fill(const Color(0xFF00A0FF));
    engine.renderQueue.pixelRatio = Flut5TextCache.instance.pixelRatio;
    draw(engine);
    return engine;
  }

  void drawOn(Canvas canvas, void Function(Flut5Engine e) draw) {
    _drawn(draw).renderQueue
      ..execute(canvas)
      ..clear();
  }

  ui.Picture frame(void Function(Flut5Engine e) draw) {
    final recorder = ui.PictureRecorder();
    drawOn(Canvas(recorder)..scale(Flut5TextCache.instance.pixelRatio), draw);
    return recorder.endRecording();
  }

  Future<Uint8List> pixels(void Function(Flut5Engine e) draw) async {
    final picture = frame(draw);
    final image = await picture.toImage(_size * 3, _size * 3);
    final bytes = Uint8List.sublistView((await image.toByteData())!);
    image.dispose();
    picture.dispose();
    return bytes;
  }

  bool collects(void Function(Flut5Engine e) draw, Flut5ShapeMesh mesh) =>
      _drawn(draw).renderQueue.collectInto(mesh);
}
