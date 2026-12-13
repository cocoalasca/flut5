import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_paint_bounds.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const int _side = 240;

Future<ui.Image> _draw(void Function(Canvas canvas) draw) async {
  final recorder = ui.PictureRecorder();
  draw(Canvas(recorder));
  final picture = recorder.endRecording();
  final image = await picture.toImage(_side, _side);
  picture.dispose();
  return image;
}

/// The smallest box around every pixel [item] touches.
Future<Rect?> _touched(Flut5RenderItem item) async {
  final image = await _draw(item.execute);
  final bytes = (await image.toByteData())!;
  image.dispose();
  Rect? box;
  for (var y = 0; y < _side; y++) {
    for (var x = 0; x < _side; x++) {
      if (bytes.getUint8((y * _side + x) * 4 + 3) == 0) continue;
      final pixel = Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1);
      box = box == null ? pixel : box.expandToInclude(pixel);
    }
  }
  return box;
}

/// What a filter's layer, a pixelate scope or a scroll container has to cover
/// for a draw. It may be larger than what is painted, never smaller.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    Flut5RenderQueue.debugWebBatching = false;
    Flut5RenderQueue.debugCirclesAsPoints = true;
    RectOutlineRenderItem.debugImpeller = true;
  });
  tearDown(() {
    Flut5RenderQueue.debugWebBatching = null;
    Flut5RenderQueue.debugCirclesAsPoints = null;
    RectOutlineRenderItem.debugImpeller = null;
  });

  final drawings = <String, (Type, void Function(Flut5Engine e))>{
    'a run of equal circles': (
      CircleRunRenderItem,
      (e) {
        e.noStroke();
        for (var i = 0; i < 12; i++) {
          e.circle(70.3 + i * 9.1, 90.6 + i * 7.7, 11.4);
        }
      },
    ),
    'an outlined grid': (
      RectOutlineRenderItem,
      (e) {
        e.strokeWeight(5);
        for (var i = 0; i < 48; i++) {
          e.rect(60.5 + i % 8 * 12.3, 70.25 + i ~/ 8 * 12.3, 12.3, 12.3);
        }
      },
    ),
    'a blurred outlined rect': (
      BlurRenderItem,
      (e) {
        e.blur(6);
        e.strokeWeight(7);
        e.rect(90, 80, 50, 40);
      },
    ),
    'a blurred line': (
      BlurRenderItem,
      (e) {
        e.blur(3);
        e.strokeWeight(9);
        e.line(80, 80, 150, 130);
      },
    ),
    'a short line lost in its blur': (
      SoftStrokeRenderItem,
      (e) {
        e.blur(6);
        e.strokeWeight(4);
        e.line(100, 100, 104, 103);
      },
    ),
    'a point lost in its blur': (
      SoftStrokeRenderItem,
      (e) {
        e.blur(9);
        e.strokeWeight(12);
        e.point(100, 100);
      },
    ),
    'a blurred rect from its far corner': (
      RectRenderItem,
      (e) {
        e.blur(7);
        e.noStroke();
        e.rect(150, 140, -60, -40);
      },
    ),
    'a blurred card': (
      RectRenderItem,
      (e) {
        e.blur(4);
        e.noStroke();
        e.rect(80, 90, 60, 40, 20, 4, 12, 0);
      },
    ),
    'a triangle lost in its blur': (
      PathRenderItem,
      (e) {
        e.blur(12);
        e.noStroke();
        e.triangle(100, 100, 125, 108, 104, 121);
      },
    ),
    'a triangle with a sharp corner': (
      PathRenderItem,
      (e) {
        e.strokeWeight(14);
        e.triangle(120, 70, 101, 140, 139, 140);
      },
    ),
    'a slice with a sharp corner': (
      PathRenderItem,
      (e) {
        e.strokeWeight(14);
        e.arc(110, 120, 80, 80, 0, .6, ArcMode.pie);
      },
    ),
    'a blurred triangle with a shadow': (
      BlurRenderItem,
      (e) {
        e.blur(3);
        e.strokeWeight(4);
        e.shadow(14, 9, 6, 2, Colors.blue);
        e.triangle(80, 90, 140, 80, 110, 150);
      },
    ),
  };

  for (final MapEntry(key: name, value: (type, draw)) in drawings.entries) {
    test('$name knows what it paints', () async {
      final e = Flut5Engine()
        ..fill(Colors.white)
        ..stroke(Colors.red);
      draw(e);
      e.renderQueue.flushPending();
      final item = e.renderQueue.items.single;
      expect(item.runtimeType, type);
      final bounds = flut5PaintBounds(item, 1);
      final touched = (await _touched(item))!;
      expect(bounds, isNotNull);
      expect(bounds!.expandToInclude(touched), bounds, reason: '$touched');
      // Not just "anywhere": miters may reach four strokes out, and little of
      // a blur is left at three sigmas.
      expect(touched.inflate(40).expandToInclude(bounds), touched.inflate(40));
    });
  }

  test('a blur group is as large as the run of circles in it', () async {
    final e = Flut5Engine()
      ..fill(Colors.white)
      ..noStroke()
      ..beginBlur(4);
    for (var i = 0; i < 6; i++) {
      e.circle(100 + i * 8, 120, 10);
    }
    e.endBlur();
    e.renderQueue.flushPending();
    final items = e.renderQueue.items;
    final group = items.whereType<BlurBeginRenderItem>().single;
    expect(items.whereType<CircleRunRenderItem>(), hasLength(1));
    expect(group.contentBounds, const Rect.fromLTRB(95, 115, 145, 125));

    // The same picture as blurring the whole canvas.
    final sized = await _draw(e.renderQueue.execute);
    final whole = await _draw((canvas) {
      canvas.saveLayer(null, group.layerPaint!);
      items.whereType<CircleRunRenderItem>().single.execute(canvas);
      canvas.restore();
    });
    final a = (await sized.toByteData())!, b = (await whole.toByteData())!;
    var most = 0;
    for (var i = 0; i < a.lengthInBytes; i++) {
      final off = (a.getUint8(i) - b.getUint8(i)).abs();
      if (off > most) most = off;
    }
    expect(most, lessThanOrEqualTo(3));
  }, skip: BlurRenderItem.boundLayers ? false : 'Impeller sizes layers itself');

  test('a pixelate scope draws the same blocks whatever it covers', () async {
    for (final MapEntry(key: name, value: (_, draw)) in drawings.entries) {
      Future<ui.Image> pixelated({required bool wholeCanvas}) {
        final e = Flut5Engine()
          ..environment = const SketchEnvironment().withSize(
            Size(_side.toDouble(), _side.toDouble()),
          )
          ..fill(Colors.white)
          ..stroke(Colors.red)
          ..beginPixelate(9);
        // A scope inside makes the extent unknown.
        if (wholeCanvas) {
          e
            ..beginBlur(0)
            ..endBlur();
        }
        draw(e);
        e
          ..noBlur()
          ..noShadow()
          ..endPixelate();
        return _draw(e.renderQueue.execute);
      }

      final sized = await pixelated(wholeCanvas: false);
      final whole = await pixelated(wholeCanvas: true);
      expect(
        (await sized.toByteData())!.buffer.asUint8List(),
        (await whole.toByteData())!.buffer.asUint8List(),
        reason: name,
      );
    }
  });
}
