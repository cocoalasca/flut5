// Simple shapes, images and text that go out together as one mesh in a
// browser. Checks that a mesh gives the picture they give one by one, that
// everything is still drawn in the sketch's order, what ends a mesh, and that
// the paints it keeps go away again.
//
// `flutter test --platform chrome` has no shaders, so this only runs on the VM.
// In a browser the scene `shape_kinds` of `bench/` shows the same shapes.
@TestOn('vm')
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_mesh_paints.dart';
import 'package:flut5/core/render/flut5_shape_mesh.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const String _family = 'ShapeMeshFont';

const int _width = 320;
const int _height = 240;

typedef _Scene = void Function(Flut5Engine e);

/// Draws [scene] at [pixelRatio] and returns its pixels.
Future<Uint8List> _draw(
  _Scene scene, {
  required bool meshes,
  double pixelRatio = 2,
}) async {
  Flut5ShapeMesh.debugIsUsed = meshes;
  final engine = _queued(scene, pixelRatio: pixelRatio);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(pixelRatio);
  engine.renderQueue.execute(canvas);
  engine.renderQueue.clear();
  final picture = recorder.endRecording();
  final image = await picture.toImage(
    (_width * pixelRatio).round(),
    (_height * pixelRatio).round(),
  );
  picture.dispose();
  final bytes = (await image.toByteData())!.buffer.asUint8List();
  image.dispose();
  return bytes;
}

Flut5Engine _queued(_Scene scene, {double pixelRatio = 2}) {
  final engine = Flut5Engine();
  engine.renderQueue
    ..pixelRatio = pixelRatio
    ..liesOnScreenPixels = true
    ..trailKeepsScreenPixels = true;
  engine.background(const Color(0xFFFFFFFF));
  scene(engine);
  engine.renderQueue.flushPending();
  return engine;
}

/// The canvas calls that [scene] takes with meshes, by name, in order.
List<Symbol> _calls(_Scene scene, {bool onScreenPixels = true}) {
  Flut5ShapeMesh.debugIsUsed = true;
  final engine = _queued(scene);
  engine.renderQueue.liesOnScreenPixels = onScreenPixels;
  final canvas = _RecordingCanvas();
  engine.renderQueue.execute(canvas);
  engine.renderQueue.clear();
  return canvas.calls;
}

class _RecordingCanvas() implements Canvas {
  final List<Symbol> calls = [];
  int _saves = 1;

  @override
  Float64List getTransform() => Matrix4.identity().storage;

  @override
  int getSaveCount() => _saves;

  @override
  void save() {
    _saves++;
    calls.add(#save);
  }

  @override
  void restore() {
    _saves--;
    calls.add(#restore);
  }

  @override
  void noSuchMethod(Invocation invocation) => calls.add(invocation.memberName);
}

({int worst, double mean}) _compare(Uint8List a, Uint8List b) {
  expect(a.length, b.length);
  var worst = 0, sum = 0;
  for (var i = 0; i < a.length; i++) {
    final off = (a[i] - b[i]).abs();
    sum += off;
    worst = math.max(worst, off);
  }
  return (worst: worst, mean: sum / a.length);
}

/// How far a channel of an edge pixel may be off what the shape gives by
/// itself. The software renderer of `flutter test` samples an edge in a few
/// places only, so it is off by itself; a shape that is missing, in the wrong
/// place or in the wrong order would be off by whole colours. How close edges
/// are to the truth takes a browser to see.
const int _edgeTolerance = 110;

Future<void> _expectSamePicture(
  _Scene scene, {
  double pixelRatio = 2,
  double meanTolerance = 1,
  String? reason,
}) async {
  final off = _compare(
    await _draw(scene, meshes: true, pixelRatio: pixelRatio),
    await _draw(scene, meshes: false, pixelRatio: pixelRatio),
  );
  expect(off.worst, lessThanOrEqualTo(_edgeTolerance), reason: reason);
  expect(off.mean, lessThanOrEqualTo(meanTolerance), reason: reason);
}

Color _colorOf(int i, {double alpha = 1}) =>
    HSVColor.fromAHSV(alpha, i * 47 % 360, 0.8, 0.9).toColor();

/// Calls [drawAt] for places in a grid of shapes that keep clear of each other,
/// each somewhere else within a pixel.
void _grid(void Function(int i, double x, double y) drawAt) {
  for (var i = 0; i < 48; i++) {
    drawAt(i, 20 + i % 8 * 40 + i * 0.137, 20 + i ~/ 8 * 40 + i * 0.071);
  }
}

Float32List _corners(int count, double turn, double x, double y) {
  final corners = Float32List(2 * count);
  for (var i = 0; i < count; i++) {
    final angle = turn + i * 2 * math.pi / count;
    corners[2 * i] = x + 12 * math.cos(angle);
    corners[2 * i + 1] = y + 12 * math.sin(angle);
  }
  return corners;
}

Future<void> _loadFont() async {
  final bytes = await File('agent_assets/Gambarino-Regular.otf').readAsBytes();
  final loader = FontLoader(_family)
    ..addFont(Future.value(ByteData.sublistView(bytes)));
  await loader.load();
}

/// Draws [scene] until its letters have moved to a page they share.
Future<void> _settleText(_Scene scene) async {
  for (var frame = 0; frame < 45; frame++) {
    _calls(scene);
    Flut5TextCache.instance.finishFrame();
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
}

/// An image of [width] by [height] pixels whose four corners differ.
Flut5Image _picture(int width, int height, int hue) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final wide = width / 2, high = height / 2;
  for (var part = 0; part < 4; part++) {
    canvas.drawRect(
      Rect.fromLTWH(part % 2 * wide, part ~/ 2 * high, wide, high),
      Paint()..color = _colorOf(hue + 2 * part),
    );
  }
  final picture = recorder.endRecording();
  final image = picture.toImageSync(width, height);
  picture.dispose();
  return Flut5Image.fromUiImage(image, source: 'mesh test');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await _loadFont();
    Flut5Shaders.debugLoadsShapes = true;
    await Flut5Shaders.load();
    expect(Flut5Shaders.shapes, isNotNull);
    expect(Flut5Shaders.sprites, isNotNull);
  });
  setUp(() => Flut5RenderQueue.debugWebBatching = true);
  tearDown(() {
    Flut5RenderQueue.debugWebBatching = null;
    Flut5ShapeMesh.debugIsUsed = null;
  });

  group('A mesh gives the picture of its shapes one by one:', () {
    final kinds = <String, _Scene>{
      'filled circles of all sizes': (e) {
        e.noStroke();
        _grid((i, x, y) {
          e.fill(_colorOf(i));
          e.circle(x, y, 0.6 + i * 0.78);
        });
      },
      'large circles': (e) {
        e.noStroke();
        for (var i = 0; i < 10; i++) {
          e.fill(_colorOf(i, alpha: 0.4));
          e.circle(60.3 + i * 21, 118.6, 60 + i * 19.7);
        }
      },
      'outlined circles': (e) {
        _grid((i, x, y) {
          e.fill(_colorOf(i));
          e.stroke(_colorOf(i + 5));
          e.strokeWeight(const [0.5, 1.0, 1.5, 2.0][i % 4]);
          e.circle(x, y, 6 + i * 0.6);
        });
      },
      'thick outlines around circles': (e) {
        e.noFill();
        _grid((i, x, y) {
          e.stroke(_colorOf(i));
          e.strokeWeight(2.5 + i * 0.1);
          e.circle(x, y, 14 + i * 0.35);
        });
      },
      'thick outlines around small holes': (e) {
        _grid((i, x, y) {
          final width = 3.0 + i % 9, hole = 0.6 + i * 0.15;
          e.fill(_colorOf(i));
          e.stroke(_colorOf(i + 5));
          e.strokeWeight(width);
          e.circle(x, y, 2 * hole + width);
        });
      },
      'outlines of many widths': (e) {
        e.noFill();
        _grid((i, x, y) {
          e.stroke(_colorOf(i));
          e.strokeWeight(0.5 + i * 0.03);
          e.circle(x, y, 20);
        });
      },
      'rects': (e) {
        e.noStroke();
        _grid((i, x, y) {
          e.fill(_colorOf(i));
          e.rect(x - 9, y - 7, 1 + i * 0.6, 28.4 - i * 0.55);
        });
      },
      'outlined rects': (e) {
        _grid((i, x, y) {
          e.fill(_colorOf(i));
          e.stroke(_colorOf(i + 5));
          e.strokeWeight(0.5 + i % 7);
          e.rect(x - 10, y - 9, 20.3, 17.6);
        });
      },
      'rounded rects': (e) {
        _grid((i, x, y) {
          e.fill(_colorOf(i));
          i.isEven ? e.noStroke() : e.stroke(_colorOf(i + 5));
          e.strokeWeight(1.5);
          e.rect(x - 12, y - 10, 25.3, 21.7, 3.0 + i % 6);
        });
      },
      'lines with every cap': (e) {
        _grid((i, x, y) {
          e.stroke(_colorOf(i));
          e.strokeWeight(0.5 + i % 9);
          e.strokeCap(StrokeCap.values[i % 3]);
          final angle = i * 0.4;
          e.line(x, y, x + 15 * math.cos(angle), y + 15 * math.sin(angle));
        });
      },
      'ellipses': (e) {
        _grid((i, x, y) {
          e.push();
          e.translate(x, y);
          e.rotate(i * 0.4);
          e.fill(_colorOf(i));
          i.isEven ? e.noStroke() : e.stroke(_colorOf(i + 5));
          e.ellipse(0, 0, 12.0 + i % 9 * 2, 26);
          e.pop();
        });
      },
      'polygons': (e) {
        _grid((i, x, y) {
          e.fill(_colorOf(i));
          i.isEven ? e.noStroke() : e.stroke(_colorOf(i + 5));
          e.strokeWeight(1.5);
          final corners = 3 + i % 6;
          e.beginShape();
          for (var corner = 0; corner < corners; corner++) {
            final angle = i * 0.3 + corner * 2 * math.pi / corners;
            e.vertex(x + 13 * math.cos(angle), y + 13 * math.sin(angle));
          }
          e.endShape(close: true);
        });
      },
      'thick outlines around rounded rects': (e) {
        _grid((i, x, y) {
          e.fill(_colorOf(i));
          e.stroke(_colorOf(i + 5));
          e.strokeWeight(3.0 + i % 5);
          e.rect(x - 12, y - 11, 24.3, 21.7, 6.0 + i % 3);
        });
      },
      'points': (e) {
        _grid((i, x, y) {
          e.stroke(_colorOf(i));
          e.strokeWeight(1 + i * 0.4);
          e.point(x, y);
        });
      },
      'turned and scaled shapes': (e) {
        _grid((i, x, y) {
          e.push();
          e.translate(x, y);
          e.rotate(i * 0.31);
          e.scale(0.5 + i % 4 * 0.4);
          e.fill(_colorOf(i));
          e.stroke(_colorOf(i + 5));
          e.strokeWeight(2);
          i.isEven ? e.rect(-9, -6, 18, 12) : e.circle(0, 0, 15);
          e.pop();
        });
      },
      'mirrored shapes': (e) {
        _grid((i, x, y) {
          e.push();
          e.translate(x, y);
          e.scale(-1, 1);
          e.fill(_colorOf(i));
          e.stroke(_colorOf(i + 5));
          e.rect(-3, -6, 14, 12);
          e.pop();
        });
      },
      'translucent shapes on top of each other': (e) {
        for (var i = 0; i < 60; i++) {
          e.fill(_colorOf(i, alpha: 0.35));
          e.stroke(_colorOf(i + 7, alpha: 0.6));
          e.strokeWeight(1.5);
          final x = 60 + i * 37 % 200 + 0.3, y = 50 + i * 53 % 140 + 0.6;
          i % 3 == 0 ? e.rect(x, y, 41, 33) : e.circle(x, y, 38);
        }
      },
    };
    for (final MapEntry(key: kind, value: scene) in kinds.entries) {
      test(kind, () async {
        expect(_calls(scene), contains(#drawVertices));
        for (final pixelRatio in [1.0, 2.0, 2.625]) {
          await _expectSamePicture(
            scene,
            pixelRatio: pixelRatio,
            reason: '$pixelRatio pixels per unit',
          );
        }
      });
    }
  });

  // Where two triangles of a shape overlap, a translucent one gets too dark.
  group('A mesh paints no pixel of a shape twice:', () {
    final fill = Paint()..color = const Color(0x80FF0000);
    Paint outline(double width) => Paint()
      ..color = const Color(0x80FF0000)
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    const widths = [1.0, 1.3, 2.0, 3.5, 4.5, 8.0];
    final kinds = <String, bool Function(Flut5ShapeMesh, int, double, double)>{
      'filled circles': (mesh, i, x, y) =>
          mesh.addCircle(x, y, 0.7 + i * 0.3, fill),
      'outlined circles': (mesh, i, x, y) =>
          mesh.addCircle(x, y, 6 + i * 0.1, outline(widths[i % 6])),
      'outlines around small holes': (mesh, i, x, y) =>
          mesh.addCircle(x, y, 1.2 + i * 0.05 + 3, outline(6)),
      'rects': (mesh, i, x, y) => mesh.addRect(
        Rect.fromLTWH(x - 9, y - 9, 1 + i * 0.4, 20 - i * 0.3),
        fill,
      ),
      'outlined rects': (mesh, i, x, y) => mesh.addRect(
        Rect.fromLTWH(x - 9, y - 9, 18.4, 17.1),
        outline(widths[i % 6]),
      ),
      'rounded rects': (mesh, i, x, y) => mesh.addCard(
        RRect.fromLTRBR(x - 9, y - 9, x + 9, y + 8, Radius.circular(2 + i / 9)),
        fill,
      ),
      'outlined rounded rects': (mesh, i, x, y) => mesh.addCard(
        RRect.fromLTRBR(
          x - 9,
          y - 9,
          x + 9,
          y + 8,
          Radius.circular(5 + i / 16),
        ),
        outline(widths[i % 6]),
      ),
      'ellipses': (mesh, i, x, y) => mesh.addEllipse(
        Rect.fromCenter(center: Offset(x, y), width: 9 + i * 0.3, height: 21),
        fill,
      ),
      'outlined ellipses': (mesh, i, x, y) => mesh.addEllipse(
        Rect.fromCenter(center: Offset(x, y), width: 13 + i * 0.1, height: 23),
        outline(widths[i % 5]),
      ),
      'polygons': (mesh, i, x, y) =>
          mesh.addPolygon(_corners(3 + i % 6, i * 0.3, x, y), fill),
      'outlined polygons': (mesh, i, x, y) => mesh.addPolygon(
        _corners(3 + i % 6, i * 0.3, x, y),
        outline(widths[i % 4]),
      ),
      'lines': (mesh, i, x, y) => mesh.addLine(
        x - 6 * math.cos(i * 0.3),
        y - 6 * math.sin(i * 0.3),
        x + 6 * math.cos(i * 0.3),
        y + 6 * math.sin(i * 0.3),
        outline(widths[i % 6])..strokeCap = StrokeCap.values[i % 3],
      ),
    };
    for (final MapEntry(key: kind, value: add) in kinds.entries) {
      test(kind, () async {
        final mesh = Flut5ShapeMesh()..place(1, 0, 0, 1, 0, 0, scale: 1);
        _grid((i, x, y) => expect(add(mesh, i, x, y), isTrue, reason: '$i'));
        final recorder = ui.PictureRecorder();
        mesh.draw(Canvas(recorder));
        final picture = recorder.endRecording();
        final image = await picture.toImage(_width + 40, _height + 40);
        picture.dispose();
        final pixels = (await image.toByteData())!.buffer.asUint8List();
        image.dispose();
        var most = 0, paintedTwice = 0;
        for (var at = 3; at < pixels.length; at += 4) {
          most = math.max(most, pixels[at]);
          if (pixels[at] > 129) paintedTwice++;
        }
        expect(most, greaterThanOrEqualTo(120));
        // The renderer of these tests rounds where corners meet. A GPU doesn't.
        expect(paintedTwice, lessThanOrEqualTo(6));
      });
    }
  });

  group('What a mesh takes', () {
    void circles(Flut5Engine e, int count) {
      e.noStroke();
      for (var i = 0; i < count; i++) {
        e.fill(_colorOf(i));
        e.circle(20 + i * 5, 50, 20 + i % 5);
      }
    }

    test('shapes of any colour take one call', () {
      final calls = _calls((e) => circles(e, 200));
      expect(calls.where((call) => call != #drawColor), [#drawVertices]);
    });

    test('a few shapes stay as they are', () {
      final calls = _calls((e) => circles(e, 3));
      expect(calls, isNot(contains(#drawVertices)));
    });

    test(
      'many points of one colour, though they are one call already',
      () async {
        void scene(Flut5Engine e) {
          e.stroke(const Color(0xFF1D3557));
          e.strokeWeight(3);
          for (var i = 0; i < 300; i++) {
            e.point(10 + i % 30 * 9.3, 10 + i ~/ 30 * 9.7);
          }
        }

        expect(_calls(scene).where((call) => call != #drawColor), [
          #drawVertices,
        ]);
        await _expectSamePicture(scene);
      },
    );

    test('no long run of images, which the canvas is as fast at', () {
      final picture = _picture(8, 8, 1);
      void images(Flut5Engine e, int count) {
        for (var i = 0; i < count; i++) {
          e.image(picture, 5.0 + i % 40 * 7, 60.0 + i ~/ 40 * 10);
        }
      }

      final calls = _calls((e) {
        circles(e, 40);
        images(e, 200);
      });
      expect(calls, containsAllInOrder([#drawVertices, #drawRawAtlas]));
    });

    test('a frame that may be shown on other pixels has none', () {
      final calls = _calls((e) => circles(e, 200), onScreenPixels: false);
      expect(calls, isNot(contains(#drawVertices)));
    });

    test('arcs, clips, backgrounds and gradient text end it', () {
      final others = <String, _Scene>{
        'gradient text': (e) {
          e.fill(const LinearGradient(colors: [Colors.red, Colors.blue]));
          e.text('between', 20, 45);
        },
        'arc': (e) => e.arc(100, 50, 60, 20, 0, 2),
        'background': (e) => e.background(const Color(0x40FFFFFF)),
        'clip': (e) => e.clipRect(0, 0, 200, 200),
      };
      others.forEach((kind, drawOther) {
        final calls = _calls((e) {
          circles(e, 40);
          drawOther(e);
          circles(e, 40);
        });
        final first = calls.indexOf(#drawVertices);
        final last = calls.lastIndexOf(#drawVertices);
        expect(first, isNonNegative, reason: kind);
        expect(last, greaterThan(first + 1), reason: kind);
      });
    });

    test('a mesh has one blend mode', () async {
      void scene(Flut5Engine e) {
        e.background(const Color(0xFF203040));
        for (final mode in [
          BlendMode.srcOver,
          BlendMode.plus,
          BlendMode.screen,
          BlendMode.srcOver,
        ]) {
          e.blendMode(mode);
          for (var i = 0; i < 60; i++) {
            e.fill(_colorOf(i, alpha: 0.3));
            e.stroke(_colorOf(i + 7, alpha: 0.4));
            e.circle(40 + i * 37 % 240 + 0.3, 40 + i * 53 % 160 + 0.6, 38);
          }
        }
      }

      final calls = _calls(scene).where((call) => call != #drawColor);
      expect(calls, List.filled(4, #drawVertices));
      await _expectSamePicture(scene);
    });

    test('MULTIPLY takes one call on what is known to be opaque', () async {
      _Scene scene({required bool hasHole}) => (e) {
        e.background(const Color(0xFFE8E0D0));
        if (hasHole) {
          e.blendMode(BlendMode.dstOut);
          e.circle(100, 100, 60);
        }
        e.blendMode(BlendMode.multiply);
        for (var i = 0; i < 60; i++) {
          e.fill(_colorOf(i, alpha: 0.2 + i % 5 * 0.2));
          e.stroke(_colorOf(i + 7, alpha: 0.4));
          e.strokeWeight(1 + i % 4);
          e.circle(40 + i * 37 % 240 + 0.3, 40 + i * 53 % 160 + 0.6, 38);
        }
      };

      final calls = _calls(scene(hasHole: false));
      expect(calls.where((call) => call != #drawColor), [#drawVertices]);
      await _expectSamePicture(scene(hasHole: false));

      // Elsewhere it takes two calls for each shape.
      expect(_calls(scene(hasHole: true)), isNot(contains(#drawVertices)));
      await _expectSamePicture(scene(hasHole: true));
    });

    test('shapes between others with a slow blend mode are taken', () async {
      void scene(Flut5Engine e) {
        circles(e, 40);
        e.blendMode(BlendMode.multiply);
        circles(e, 5);
        e.blendMode(BlendMode.srcOver);
        circles(e, 40);
      }

      expect(_calls(scene).where((call) => call == #drawVertices).length, 2);
      await _expectSamePicture(scene);
    });

    test('other blend modes, gradients and blurs are left out', () {
      final special = <String, _Scene>{
        'blend mode': (e) => e.blendMode(BlendMode.darken),
        'blur': (e) => e.blur(3),
        'shadow': (e) => e.shadow(2, 2, 4, const Color(0xFF000000)),
      };
      special.forEach((kind, change) {
        final calls = _calls((e) {
          change(e);
          circles(e, 40);
        });
        expect(calls, isNot(contains(#drawVertices)), reason: kind);
      });
    });
  });

  group('Images and text between shapes', () {
    final images = [for (var i = 0; i < 15; i++) _picture(24, 24, i)];

    void shape(Flut5Engine e, int i, double x, double y) {
      e.fill(_colorOf(i + 3));
      e.stroke(_colorOf(i + 9));
      e.circle(x + 8, y + 6, 14);
    }

    final scenes = <String, _Scene>{
      'images': (e) => _grid((i, x, y) {
        e.image(images[i % 3], x.roundToDouble() - 12, y.roundToDouble() - 12);
        shape(e, i, x, y);
      }),
      'stretched images': (e) => _grid((i, x, y) {
        e.image(images[i % 3], x - 12, y - 12, 18.4 + i * 0.3, 25.7);
        shape(e, i, x, y);
      }),
      'turned images': (e) => _grid((i, x, y) {
        e.push();
        e.translate(x, y);
        e.rotate(i * 0.3);
        e.image(images[i % 3], -12, -12);
        e.pop();
        shape(e, i, x, y);
      }),
      'tinted images': (e) => _grid((i, x, y) {
        e.tint(_colorOf(i, alpha: 0.6));
        e.image(images[i % 3], x.roundToDouble() - 12, y.roundToDouble() - 12);
        shape(e, i, x, y);
      }),
      'more images than a call has room for': (e) => _grid((i, x, y) {
        e.image(images[i % 15], x.roundToDouble() - 12, y.roundToDouble() - 12);
        shape(e, i, x, y);
      }),
      'text': (e) => _grid((i, x, y) {
        shape(e, i, x, y);
        e.noStroke();
        e.fill(_colorOf(i));
        e.text('Ag$i', x - 14, y - 12);
      }),
      'changing text': (e) => _grid((i, x, y) {
        shape(e, i, x, y);
        e.noStroke();
        e.fill(_colorOf(i));
        e.textDynamic('Ag$i', x - 14, y - 12);
      }),
      'turned text': (e) => _grid((i, x, y) {
        shape(e, i, x, y);
        e.push();
        e.translate(x, y);
        e.rotate(i * 0.3);
        e.fill(_colorOf(i));
        e.textDynamic('Ag$i', -14, -12);
        e.pop();
      }),
      'text with a shadow': (e) => _grid((i, x, y) {
        e.noShadow();
        shape(e, i, x, y);
        e.shadow(2, 2, i % 2 * 3, const Color(0x80000000));
        e.noStroke();
        e.fill(_colorOf(i));
        e.textDynamic('Ag$i', x - 14, y - 12);
      }),
    };
    for (final MapEntry(key: kind, value: scene) in scenes.entries) {
      test('look the same in a mesh: $kind', () async {
        void withFont(Flut5Engine e) {
          e.textFont(_family);
          e.textSize(15);
          scene(e);
        }

        if (kind.contains('text')) await _settleText(withFont);
        final calls = _calls(withFont).where((call) => call != #drawColor);
        expect(calls, everyElement(#drawVertices));
        expect(calls.length, lessThan(kind.startsWith('more') ? 30 : 4));
        await _expectSamePicture(withFont);
      });
    }

    test('a part of an image is drawn on its own', () async {
      void scene(Flut5Engine e) => _grid((i, x, y) {
        e.image(images[0], x - 9, y - 9, 18.4, 18.4, 6, 6, 12, 12);
        shape(e, i, x, y);
      });

      expect(_calls(scene), contains(#drawImageRect));
      await _expectSamePicture(scene);
    });
  });

  group('Transforms', () {
    void squares(Flut5Engine e) {
      for (var i = 0; i < 20; i++) {
        e.fill(_colorOf(i));
        e.stroke(_colorOf(i + 3));
        e.rect(i * 6, i * 3, 20, 20);
      }
    }

    test('what follows a mesh is drawn where it belongs', () async {
      // The mesh ends inside a push(), whose rotation has to stay.
      void scene(Flut5Engine e) {
        e.push();
        e.translate(60, 40);
        e.rotate(0.3);
        squares(e);
        e.fill(const Color(0xFF203040));
        e.ellipse(80, 60, 90, 30);
        squares(e);
        e.pop();
        e.ellipse(80, 60, 90, 30);
        squares(e);
      }

      expect(_calls(scene), contains(#drawVertices));
      await _expectSamePicture(scene);
    });

    test('a canvas stretched one way keeps its shapes out', () async {
      void scene(Flut5Engine e) {
        e.push();
        e.scale(1.5, 0.75);
        squares(e);
        e.pop();
        squares(e);
      }

      await _expectSamePicture(scene);
    });

    test('a pop() without a push() changes nothing', () async {
      void scene(Flut5Engine e) {
        squares(e);
        e.pop();
        squares(e);
      }

      await _expectSamePicture(scene);
    });
  });

  test('more shapes than one call can take', () async {
    void scene(Flut5Engine e) {
      e.strokeWeight(1);
      for (var i = 0; i < 40000; i++) {
        e.fill(_colorOf(i));
        e.circle(3 + i % 310 + 0.5, 3 + i * 7 % 230 + 0.5, 4 + i % 3);
      }
    }

    final meshes = _calls(scene).where((call) => call == #drawVertices).length;
    expect(meshes, inInclusiveRange(2, 10));
    // Nearly every pixel is on some edge here.
    await _expectSamePicture(scene, meanTolerance: 4);
  });

  group('The paints a mesh keeps', () {
    test('for images that are gone go away again', () {
      final paints = Flut5MeshPaints();
      for (var frame = 0; frame < 1000; frame++) {
        final image = _picture(8, 8, frame).uiImage;
        final images = Flut5MeshImages()..placeOf(image, FilterQuality.low);
        for (var more = 0; more < 5 && paints.canMake(1); more++) {
          paints.of(images);
        }
        paints.noteFrameEnded();
        expect(paints.count, lessThanOrEqualTo(64 + 241));
      }
      for (var frame = 0; frame < 300; frame++) {
        paints.noteFrameEnded();
      }
      expect(paints.count, 0);
    });

    test('hold on to a limited amount of old images', () {
      final paints = Flut5MeshPaints();
      var most = 0;
      for (var frame = 0; frame < 300; frame++) {
        final image = _picture(1024, 1024, frame).uiImage;
        final images = Flut5MeshImages()..placeOf(image, FilterQuality.low);
        if (paints.canMake(1)) paints.of(images);
        paints.noteFrameEnded();
        most = math.max(most, paints.count);
      }
      // Of 4 MB each.
      expect(most, lessThanOrEqualTo(19));
    });

    test('are the same ones for the same images', () {
      final paints = Flut5MeshPaints();
      final a = _picture(8, 8, 1).uiImage, b = _picture(8, 8, 1).uiImage;
      Paint paintOf(ui.Image image, FilterQuality quality) =>
          paints.of(Flut5MeshImages()..placeOf(image, quality));
      final first = paintOf(a, FilterQuality.low);
      expect(paintOf(a, FilterQuality.low), same(first));
      expect(paintOf(b, FilterQuality.low), isNot(same(first)));
      expect(paintOf(a, FilterQuality.medium), isNot(same(first)));
    });
  });

  test('a sketch that gains nothing from meshes gets none, ever', () {
    Flut5ShapeMesh.debugIsUsed = true;
    final engine = Flut5Engine();
    engine.renderQueue
      ..pixelRatio = 2
      ..liesOnScreenPixels = true
      ..trailKeepsScreenPixels = true;
    final framesWithMesh = <int>[];
    for (var frame = 0; frame < 100; frame++) {
      engine.background(const Color(0xFFFFFFFF));
      engine.noStroke();
      // Ten shapes that go into a mesh, and many more that don't get into one
      // because something else comes after every seven.
      for (var i = 0; i < 150; i++) {
        engine.fill(_colorOf(i));
        engine.circle(20.0 + i, 50, 20);
        if (i >= 10 && i % 7 == 2) engine.arc(100, 50, 60, 20, 0, 2);
      }
      engine.renderQueue.flushPending();
      final canvas = _RecordingCanvas();
      engine.renderQueue.execute(canvas);
      engine.renderQueue.clear();
      if (canvas.calls.contains(#drawVertices)) framesWithMesh.add(frame);
    }
    expect(framesWithMesh, [0]);
  });
}
