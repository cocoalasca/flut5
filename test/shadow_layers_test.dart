// In a browser, the soft shadows of large outlines and of batches of shapes are
// drawn in a blur scope, on the GPU. They must look like the blur of a mask they
// were before.
@TestOn('vm')
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_scope_passes.dart';
import 'package:flut5/core/render/flut5_shape_mesh.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'skip_on_impeller.dart';

const _size = 700;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    Flut5Shaders.debugLoadsShapes = true;
    return Flut5Shaders.load();
  });
  tearDownAll(() => Flut5Shaders.debugLoadsShapes = null);
  tearDown(() {
    Flut5ShapeMesh.debugIsUsed = null;
    Flut5ScopePasses.debugUsesLayers = null;
  });

  void cards(Flut5Engine e) {
    e
      ..noStroke()
      ..fill(const Color(0xFFFFFFFF));
    for (var i = 0; i < 20; i++) {
      e.rect(40 + i % 5 * 120, 40 + i ~/ 5 * 150, 90, 56 + i * 3, 10);
    }
  }

  final scenes = <String, void Function(Flut5Engine e)>{
    'cards of one batch, some over others': (e) {
      e.shadow(0, 4, 14, const Color(0x59000000));
      cards(e);
      e
        ..rect(80, 60, 200, 30, 8)
        ..noShadow()
        ..fill(const Color(0xFF3060C0))
        ..circle(300, 300, 80);
    },
    'cards on a moved canvas': (e) {
      e
        ..translate(20, -10)
        ..rotate(.1)
        ..shadow(6, 3, 10, const Color(0xCC203080));
      cards(e);
      e.noShadow();
    },
    'see-through outlines over each other': (e) {
      e
        ..noFill()
        ..strokeWeight(6);
      for (var i = 0; i < 5; i++) {
        e
          ..stroke(Color.fromARGB(200, 40 * i, 120, 220))
          ..shadow(3, 5, 12, 2, Color.fromARGB(150, 220, 40 * i, 60))
          ..star(300 + i * 25, 320 + i * 12, 220, 560, 5 + i);
      }
      e.noShadow();
    },
    'a long wave': (e) {
      e
        ..noFill()
        ..strokeWeight(3)
        ..stroke(const Color(0xFF2060E0))
        ..shadow(0, 0, 16, const Color(0xFF2060E0))
        ..beginShape();
      for (var i = 0; i < 80; i++) {
        e.vertex(i * 9.0, 350 + math.sin(i * .2) * 100);
      }
      e
        ..endShape()
        ..noShadow();
    },
  };

  Future<Uint8List> render(
    void Function(Flut5Engine e) draw, {
    required bool usesLayers,
    required bool usesMeshes,
  }) async {
    Flut5ShapeMesh.debugIsUsed = usesMeshes;
    Flut5ScopePasses.debugUsesLayers = usesLayers;
    final engine = Flut5Engine()
      ..environment = const SketchEnvironment().withSize(
        const Size(_size * 1.0, _size * 1.0),
      )
      ..background(const Color(0xFFE8ECF2));
    draw(engine);
    final recorder = ui.PictureRecorder();
    engine.renderQueue.execute(Canvas(recorder));
    final picture = recorder.endRecording();
    final image = await picture.toImage(_size, _size);
    final bytes = await image.toByteData();
    image.dispose();
    picture.dispose();
    return bytes!.buffer.asUint8List();
  }

  List<Flut5RenderItem> itemsOf(void Function(Flut5Engine e) draw) {
    Flut5ScopePasses.debugUsesLayers = true;
    final engine = Flut5Engine()..background(const Color(0xFFE8ECF2));
    draw(engine);
    engine.renderQueue.execute(Canvas(ui.PictureRecorder()));
    return engine.renderQueue.items;
  }

  scenes.forEach((name, draw) {
    test('$name: in a blur scope', () {
      final items = itemsOf(draw);
      expect(items.whereType<BlurBeginRenderItem>(), isNotEmpty);
      expect(
        items.whereType<PathRenderItem>().where((item) => item.shadow != null),
        isEmpty,
      );
    });
  });

  test('small shapes, hard shadows and those that grow stay as they are', () {
    final items = itemsOf((e) {
      e
        ..noStroke()
        ..fill(const Color(0xFFFFFFFF))
        ..shadow(0, 2, 6, const Color(0xFF000000))
        ..star(60, 60, 20, 40, 5)
        ..shadow(6, 6, 0, const Color(0xFF000000))
        ..star(300, 300, 250, 500, 5)
        ..shadow(0, 0, 12, 4, const Color(0xFF000000))
        ..star(320, 300, 250, 500, 5)
        ..noShadow();
    });
    expect(items.whereType<BlurBeginRenderItem>(), isEmpty);
  });

  test('a shadow that is never turned off counts in every frame', () {
    Flut5ScopePasses.debugUsesLayers = true;
    final engine = Flut5Engine()..shadow(0, 4, 14, const Color(0x59000000));
    for (var frame = 0; frame < 3; frame++) {
      engine
        ..noFill()
        ..stroke(const Color(0xFF2060E0))
        ..star(320, 300, 250, 500, 5);
      final queue = engine.renderQueue..execute(Canvas(ui.PictureRecorder()));
      expect(queue.items.whereType<BlurBeginRenderItem>(), hasLength(1));
      queue.clear();
    }
  });

  for (final usesMeshes in [false, true]) {
    scenes.forEach((name, draw) {
      test('$name, ${usesMeshes ? 'in' : 'without'} meshes', () async {
        final before = await render(
          draw,
          usesLayers: false,
          usesMeshes: usesMeshes,
        );
        final after = await render(
          draw,
          usesLayers: true,
          usesMeshes: usesMeshes,
        );
        var largest = 0, sum = 0;
        for (var i = 0; i < before.length; i++) {
          final off = (before[i] - after[i]).abs();
          largest = math.max(largest, off);
          sum += off;
        }
        printOnFailure('largest $largest, mean ${sum / before.length}');
        expect(largest, lessThanOrEqualTo(10));
        expect(sum / before.length, lessThan(.5));
      }, skip: skipOnImpeller);
    });
  }
}
