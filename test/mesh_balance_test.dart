// When a page with a thread of its own for drawing goes without meshes, since
// they keep the app's thread busy for longer.
@TestOn('vm')
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_mesh_balance.dart';
import 'package:flut5/core/render/flut5_mesh_replay.dart';
import 'package:flut5/core/render/flut5_shape_mesh.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// A sketch whose frames take this long, in milliseconds. [replayMs] is part of
/// what the app's thread does.
class _Load({
  required final double sketchMs,
  required final double meshMs,
  required final double callsMs,
  required final double drawingWithMeshes,
  required final double drawingWithCalls,
}) {
  /// Runs [windows] times as many frames as [balance] judges by. Returns how
  /// often it changed its mind.
  int run(Flut5MeshBalance balance, {int windows = 1}) {
    var changes = 0;
    for (var i = 0; i < windows * Flut5MeshBalance.framesPerWindow; i++) {
      final usesMeshes = balance.usesMeshes;
      final replayMs = usesMeshes ? meshMs : callsMs;
      balance
        ..addReplay(replayMs)
        ..addFrame(
          appMs: sketchMs + replayMs,
          drawingMs: usesMeshes ? drawingWithMeshes : drawingWithCalls,
        );
      if (balance.wantsComparison) {
        comparisons++;
        balance.addComparison(meshMs: meshMs, callsMs: callsMs);
      }
      if (balance.usesMeshes != usesMeshes) changes++;
    }
    return changes;
  }

  /// Frames that were drawn once more, out of sight.
  int comparisons = 0;
}

void main() {
  test('A sketch that is busy itself does without what costs it more', () {
    final balance = Flut5MeshBalance();
    final busy = _Load(
      sketchMs: 12,
      meshMs: 4,
      callsMs: 1.5,
      drawingWithMeshes: 4,
      drawingWithCalls: 8,
    );
    expect(balance.usesMeshes, isTrue);
    // Soon: until then the sketch runs slower than it has to.
    expect(busy.run(balance, windows: 2), 1);
    expect(balance.usesMeshes, isFalse);
    expect(busy.run(balance, windows: 100), 0, reason: 'It stays that way.');
  });

  test('Drawing that only waits for the display holds nothing up', () {
    final balance = Flut5MeshBalance();
    final paced = _Load(
      sketchMs: 12,
      meshMs: 4,
      callsMs: 1.5,
      drawingWithMeshes: 16.6,
      drawingWithCalls: 16.6,
    );
    expect(paced.run(balance, windows: 100), 1);
    expect(balance.usesMeshes, isFalse);
  });

  test('With time to spare, nothing changes', () {
    final balance = Flut5MeshBalance();
    final light = _Load(
      sketchMs: 1,
      meshMs: 4,
      callsMs: 1.5,
      drawingWithMeshes: 4,
      drawingWithCalls: 8,
    );
    expect(light.run(balance, windows: 100), 0);
    expect(balance.usesMeshes, isTrue);
  });

  test('Where the drawing thread holds it up, meshes are back for good', () {
    final balance = Flut5MeshBalance();
    final manyShapes = _Load(
      sketchMs: 5,
      meshMs: 4,
      callsMs: 1.5,
      drawingWithMeshes: 6,
      drawingWithCalls: 14,
    );
    expect(manyShapes.run(balance, windows: 10), 2);
    expect(balance.usesMeshes, isTrue);
    expect(manyShapes.run(balance, windows: 5000), 2, reason: 'Once more.');
    expect(balance.usesMeshes, isTrue);
  });

  test('Where meshes save the app work, nobody sees that it compares', () {
    final balance = Flut5MeshBalance();
    final turnedShapes = _Load(
      sketchMs: 8,
      meshMs: 2,
      callsMs: 11,
      drawingWithMeshes: 2,
      drawingWithCalls: 16,
    );
    expect(turnedShapes.run(balance, windows: 1000), 0);
    expect(balance.usesMeshes, isTrue);
    // Three after 0, 20, 60, 140, 300 and 620 windows, more or less.
    expect(turnedShapes.comparisons, inInclusiveRange(15, 18));
  });

  test('It goes back once the drawing thread falls behind', () {
    final balance = Flut5MeshBalance();
    _Load(
      sketchMs: 12,
      meshMs: 4,
      callsMs: 1.5,
      drawingWithMeshes: 4,
      drawingWithCalls: 8,
    ).run(balance, windows: 6);
    expect(balance.usesMeshes, isFalse);
    _Load(
      sketchMs: 3,
      meshMs: 4,
      callsMs: 1.5,
      drawingWithMeshes: 4,
      drawingWithCalls: 9,
    ).run(balance, windows: 2);
    expect(balance.usesMeshes, isTrue);
  });

  test('Frames without shapes for a mesh decide nothing', () {
    final balance = Flut5MeshBalance();
    for (var i = 0; i < 10 * Flut5MeshBalance.framesPerWindow; i++) {
      balance.addFrame(appMs: 20, drawingMs: 1);
    }
    expect(balance.usesMeshes, isTrue);
  });

  test('A queue follows it', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    Flut5Shaders.debugLoadsShapes = true;
    await Flut5Shaders.load();
    final balance = Flut5MeshBalance();
    Flut5RenderQueue.debugWebBatching = true;
    Flut5ShapeMesh.debugIsUsed = true;
    Flut5MeshReplay.debugBalance = balance;
    addTearDown(() {
      Flut5RenderQueue.debugWebBatching = null;
      Flut5ShapeMesh.debugIsUsed = null;
      Flut5MeshReplay.debugBalance = null;
    });
    final engine = Flut5Engine();
    engine.renderQueue
      ..pixelRatio = 1
      ..liesOnScreenPixels = true
      ..trailKeepsScreenPixels = true;

    _CountingCanvas drawFrame() {
      engine
        ..background(const Color(0xFFFFFFFF))
        ..noStroke();
      for (var i = 0; i < 200; i++) {
        engine
          ..fill(Color.fromARGB(255, i, 0, 0))
          ..circle(20.0 + i, 40, 20);
      }
      final recorder = ui.PictureRecorder();
      final canvas = _CountingCanvas(ui.Canvas(recorder));
      engine.renderQueue
        ..execute(canvas)
        ..clear();
      recorder.endRecording().dispose();
      return canvas;
    }

    final first = drawFrame();
    expect((first.meshes, first.others), (1, 0));

    // A frame that compares looks like any other.
    for (var i = 0; i < 3 * Flut5MeshBalance.framesPerWindow; i++) {
      if (balance.wantsComparison) break;
      balance
        ..addReplay(4)
        ..addFrame(appMs: 16, drawingMs: 4);
    }
    expect(balance.wantsComparison, isTrue);
    final compared = drawFrame();
    expect((compared.meshes, compared.others), (1, 0));
    expect(balance.wantsComparison, isFalse);
    _Load(
      sketchMs: 12,
      meshMs: 4,
      callsMs: 1.5,
      drawingWithMeshes: 4,
      drawingWithCalls: 8,
    ).run(balance, windows: 6);
    expect(balance.usesMeshes, isFalse);
    final later = drawFrame();
    expect((later.meshes, later.others), (0, 200));
  });
}

/// Counts the meshes and what else is drawn, except for backgrounds.
class _CountingCanvas(final ui.Canvas _canvas) implements ui.Canvas {
  int meshes = 0;
  int others = 0;

  @override
  Float64List getTransform() => _canvas.getTransform();

  @override
  int getSaveCount() => _canvas.getSaveCount();

  @override
  void drawColor(Color color, BlendMode blendMode) {}

  @override
  void drawVertices(ui.Vertices vertices, BlendMode blendMode, Paint paint) =>
      meshes++;

  @override
  void noSuchMethod(Invocation invocation) {
    if ('${invocation.memberName}'.contains('draw')) others++;
  }
}
