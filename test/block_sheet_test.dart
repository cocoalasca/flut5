// In a browser, all scopes of a frame that take the colours of a palette or of
// shades share one image. The picture must not change: what lies between them
// stays between them, and the pattern of a dither stays where it was.
@TestOn('vm')
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_block_sheet.dart';
import 'package:flut5/core/render/flut5_scope_passes.dart';
import 'package:flut5/core/render/flut5_shape_mesh.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _size = 160;
const _red = Color(0xFFE04060);
const _blue = Color(0xFF20A0F0);
const _palette = [_red, _blue, Color(0xFFF0E8D0), Color(0xFF202030)];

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
    Flut5BlockSheet.debugIsUsed = null;
  });

  void ball(
    Flut5Engine e,
    double x,
    double y,
    Color color, [
    double size = 40,
  ]) => e
    ..beginDithering(resolution: 3)
    ..fill(color)
    ..circle(x, y, size)
    ..fill(const Color(0x40FFFFFF))
    ..circle(x - 6, y - 6, size / 2)
    ..endDithering();

  final scenes = <String, void Function(Flut5Engine e)>{
    'side by side, with shapes in between': (e) {
      ball(e, 40, 40, _red);
      e
        ..fill(const Color(0xFF30B050))
        ..rect(30, 30, 60, 60);
      ball(e, 80, 80, _blue);
      e.circle(100, 100, 30);
      ball(e, 110, 50, _red);
    },
    'between open push() and pop()': (e) {
      e
        ..push()
        ..translate(20, 10)
        ..rotate(.2);
      ball(e, 40, 40, _red);
      e
        ..push()
        ..scale(1.4);
      ball(e, 50, 50, _blue);
      e
        ..rect(20, 60, 30, 10)
        ..pop()
        ..fill(_red)
        ..rect(80, 20, 20, 20)
        ..pop()
        ..rect(120, 120, 20, 20);
    },
    'more than one row of the image has room for': (e) {
      for (var i = 0; i < 24; i++) {
        ball(e, 14 + i % 6 * 26, 20 + i ~/ 6 * 38, i.isEven ? _red : _blue, 30);
        e
          ..fill(const Color(0x8030B050))
          ..rect(10 + i % 6 * 26, 30 + i ~/ 6 * 38, 20, 6);
      }
    },
    'with a palette and in a blur': (e) {
      ball(e, 40, 40, _red);
      e
        ..beginBlur(3)
        ..beginPixelate(5, _palette)
        ..fill(_blue)
        ..circle(100, 60, 50)
        ..endPixelate()
        ..endBlur()
        ..beginPixelate(6, _palette)
        ..fill(_red)
        ..circle(70, 110, 60)
        ..endPixelate()
        ..fill(_blue)
        ..rect(60, 100, 20, 20);
    },
    'next to a clip': (e) {
      e
        ..push()
        ..clipRect(20, 20, 100, 100);
      ball(e, 40, 40, _red);
      ball(e, 110, 110, _blue);
      e.pop();
      ball(e, 130, 40, _blue);
    },
  };

  Future<Uint8List> pictureOf(
    void Function(Flut5Engine e) draw, {
    required bool shares,
    required bool drawsMeshes,
  }) async {
    Flut5BlockSheet.debugIsUsed = shares;
    Flut5ShapeMesh.debugIsUsed = drawsMeshes;
    Flut5ScopePasses.debugUsesLayers = true;
    final e = Flut5Engine()
      ..environment = const SketchEnvironment().withSize(
        Size(_size.toDouble(), _size.toDouble()),
      )
      ..noStroke()
      ..background(const Color(0xFFF4F0E8));
    draw(e);
    final recorder = ui.PictureRecorder();
    // As a widget that isn't at the top left of the window.
    final canvas = Canvas(recorder)..translate(2, 1);
    e.renderQueue.execute(canvas);
    final image = await recorder.endRecording().toImage(_size, _size);
    return (await image.toByteData())!.buffer.asUint8List();
  }

  scenes.forEach((name, draw) {
    test('$name: ${name == 'next to a clip' ? 'no' : 'one'} sheet', () {
      Flut5BlockSheet.debugIsUsed = true;
      final e = Flut5Engine();
      draw(e);
      final items = e.renderQueue.items;
      final sheet = Flut5BlockSheet.forReplay(
        Canvas(ui.PictureRecorder()),
        items,
        scopes: items.whereType<PixelateBeginRenderItem>().length,
      );
      expect(sheet, name == 'next to a clip' ? isNull : isNotNull);
    });
  });

  test('a single scope needs no sheet', () {
    Flut5BlockSheet.debugIsUsed = true;
    final e = Flut5Engine();
    ball(e, 40, 40, _red);
    final canvas = Canvas(ui.PictureRecorder());
    expect(
      Flut5BlockSheet.forReplay(canvas, e.renderQueue.items, scopes: 1),
      isNull,
    );
  });

  for (final MapEntry(key: name, value: draw) in scenes.entries) {
    for (final drawsMeshes in [false, true]) {
      test('$name${drawsMeshes ? ', as meshes' : ''}', () async {
        final alone = await pictureOf(
          draw,
          shares: false,
          drawsMeshes: drawsMeshes,
        );
        final shared = await pictureOf(
          draw,
          shares: true,
          drawsMeshes: drawsMeshes,
        );
        var largest = 0;
        for (var i = 0; i < alone.length; i++) {
          largest = math.max(largest, (alone[i] - shared[i]).abs());
        }
        expect(largest, 0);
      });
    }
  }
}
