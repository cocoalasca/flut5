import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_blend_canvas.dart';
import 'package:flut5/core/render/flut5_blend_modes.dart';
import 'package:flut5/core/render/flut5_soft_fill.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Everything a sketch draws blends with all that was drawn before it, in the
/// mode it was drawn with, however many things one call draws and whatever
/// stands in for a slow mode.
///
/// `flutter test` blends on the CPU, where engines do all of this by
/// themselves. The bugs were on GPUs, so run this file with `--enable-impeller`
/// and with `--platform chrome` too.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Flut5Image sprite;
  setUpAll(() async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..drawRect(
        const Rect.fromLTWH(1, 1, 22, 22),
        Paint()..color = const Color(0xC040B0F0),
      )
      ..drawRect(
        const Rect.fromLTWH(5, 5, 9, 14),
        Paint()..color = const Color(0xFFF0E040),
      );
    final picture = recorder.endRecording();
    sprite = Flut5Image.fromUiImage(await picture.toImage(24, 24));
    picture.dispose();
  });

  const oneColor = Color(0xB040A0E0);
  Color own(int i) => Color.fromARGB(
    130 + i * 37 % 126,
    40 + i * 53 % 215,
    40 + i * 97 % 215,
    40 + i * 31 % 215,
  );
  void filled(Flut5Engine e, Color color) => e
    ..noStroke()
    ..fill(color);
  void outlined(Flut5Engine e, Color color, double weight) => e
    ..noFill()
    ..stroke(color)
    ..strokeWeight(weight);
  void blurred(Flut5Engine e, void Function() draw) {
    e.blur(2);
    draw();
    e.noBlur();
  }

  /// Everything at `x`, `y` is drawn over part of the one before.
  final drawings = <String, _Drawing>{
    'circles': (e, i, x, y) {
      filled(e, own(i));
      e.circle(x, y, 34);
    },
    'circles of one colour': (e, i, x, y) {
      filled(e, oneColor);
      e.circle(x, y, 34);
    },
    'turned ellipses': (e, i, x, y) {
      filled(e, own(i));
      e.push();
      e.translate(x, y);
      e.rotate(i * .4);
      e.ellipse(0, 0, 38, 24);
      e.pop();
    },
    'rects': (e, i, x, y) {
      filled(e, own(i));
      e.rect(x - 15, y - 12, 30, 24);
    },
    'cards': (e, i, x, y) {
      filled(e, own(i));
      e.rect(x - 15, y - 12, 30, 24, 6);
    },
    'triangles': (e, i, x, y) {
      filled(e, own(i));
      e.triangle(x - 18, y - 12, x + 18, y - 6, x - 4, y + 18);
    },
    'custom shapes': (e, i, x, y) {
      filled(e, own(i));
      e.beginShape();
      e.vertex(x - 16, y - 14);
      e.vertex(x + 16, y - 10);
      e.vertex(x + 4, y);
      e.vertex(x + 14, y + 16);
      e.vertex(x - 14, y + 12);
      e.endShape(close: true);
    },
    'rings': (e, i, x, y) {
      outlined(e, own(i), 8);
      e.circle(x, y, 28);
    },
    'lines of one colour': (e, i, x, y) {
      outlined(e, oneColor, 9);
      e.line(x - 16, y + (i.isEven ? 9 : -9), x + 16, y);
    },
    'dots': (e, i, x, y) {
      outlined(e, own(i), 30);
      e.point(x, y);
    },
    'dots of one colour': (e, i, x, y) {
      outlined(e, oneColor, 30);
      e.point(x, y);
    },
    'images': (e, i, x, y) => e.image(sprite, x - 12, y - 12),
    'turned images': (e, i, x, y) {
      e.push();
      e.translate(x, y);
      e.rotate(i * .4);
      e.image(sprite, -18, -18, 36, 36);
      e.pop();
    },
    'tinted images': (e, i, x, y) {
      e.tint(own(i));
      e.image(sprite, x - 12, y - 12);
      e.noTint();
    },
    'text': (e, i, x, y) {
      filled(e, own(i));
      e.textSize(30);
      e.text('H', x - 15, y - 15);
    },
    'gradients': (e, i, x, y) {
      e.noStroke();
      e.fill(LinearGradient(colors: [own(i), own(i + 3)]));
      e.rect(x - 15, y - 12, 30, 24);
    },
    'blurred circles': (e, i, x, y) {
      filled(e, own(i));
      blurred(e, () => e.circle(x, y, 34));
    },
    'blurred triangles': (e, i, x, y) {
      filled(e, own(i));
      blurred(
        e,
        () => e.triangle(x - 18, y - 12, x + 18, y - 6, x - 4, y + 18),
      );
    },
    'blurred rings': (e, i, x, y) {
      outlined(e, own(i), 8);
      blurred(e, () => e.circle(x, y, 28));
    },
    'blurred dots': (e, i, x, y) {
      outlined(e, own(i), 30);
      blurred(e, () => e.point(x, y));
    },
    'blurred images': (e, i, x, y) =>
        blurred(e, () => e.image(sprite, x - 15, y - 15, 30, 30)),
  };

  const backs = {
    'an opaque background': Color(0xFFD8B890),
    'a translucent background': Color(0xA0D8B890),
    'nothing': Color(0x00000000),
  };

  // The modes that Impeller computes by itself are up to 19 off on the software
  // GPU of `flutter test`, two of them up to 67.
  double tolerance(_Blend blend) => !Flut5SoftFill.onImpeller
      ? 9
      : switch (blend) {
          _Blend.difference || _Blend.exclusion => 75,
          _ => 22,
        };

  for (final MapEntry(key: name, value: drawing) in drawings.entries) {
    test('overlapping $name blend with each other in every mode', () async {
      const count = 5;
      void drawOne(Flut5Engine e, int i) =>
          drawing(e, i, 27 + i * 12, 27 + (i.isEven ? 0 : 11) + i * 6);
      final alone = [
        for (var i = 0; i < count; i++)
          await _pixels(Colors.transparent, (e) => drawOne(e, i)),
      ];
      final flat = _withoutEdges(alone);
      expect(flat.where((isFlat) => isFlat).length, greaterThan(2000));
      for (final mode in _Blend.values) {
        for (final MapEntry(key: backName, value: back) in backs.entries) {
          final drawn = await _pixels(back, (e) {
            e.blendMode(mode.mode);
            for (var i = 0; i < count; i++) {
              drawOne(e, i);
            }
          });
          final exact = _blended(alone, back, mode);
          expect(
            _mostOff(drawn, exact, flat),
            lessThan(tolerance(mode)),
            reason: '${mode.name} on $backName',
          );
        }
      }
    });
  }

  test('a shape in REPLACE leaves what is around it alone', () async {
    const back = Color(0xFFD8B890);
    for (final (name, draw) in <(String, void Function(Flut5Engine e))>[
      ('circle', (e) => e.circle(60, 60, 50)),
      (
        'ring',
        (e) {
          outlined(e, oneColor, 10);
          e.circle(60, 60, 40);
        },
      ),
      ('ellipse', (e) => e.ellipse(60, 60, 50, 36)),
      ('blurred circle', (e) => blurred(e, () => e.circle(60, 60, 50))),
    ]) {
      final drawn = await _pixels(back, (e) {
        e.blendMode(BlendMode.src);
        filled(e, const Color(0xFF3060A0));
        draw(e);
      });
      // The corners of its box.
      for (final (x, y) in [(38, 38), (82, 38), (38, 82), (82, 82)]) {
        final at = (y * _side + x) * 4;
        final off = [
          for (final (c, whole) in [(0, 0xD8), (1, 0xB8), (2, 0x90), (3, 255)])
            (drawn[at + c] - whole).abs(),
        ];
        expect(off.reduce(math.max), lessThan(4), reason: '$name at $x, $y');
      }
    }
  });

  for (final impeller in [false, true]) {
    group('Calls on ${impeller ? 'Impeller' : 'Skia'}:', () {
      setUp(() => Flut5SoftFill.debugImpeller = impeller);
      tearDown(() => Flut5SoftFill.debugImpeller = null);

      test('a frame without slow modes is drawn without a detour', () {
        final canvas = Canvas(ui.PictureRecorder());
        for (final modes in [
          [BlendMode.srcOver],
          [BlendMode.srcOver, BlendMode.plus, BlendMode.dstOver],
          if (!impeller) [BlendMode.srcOver, BlendMode.screen, BlendMode.src],
        ]) {
          expect(
            Flut5BlendCanvas.over(canvas, Flut5BlendModes.setOf(modes)),
            same(canvas),
            reason: '$modes',
          );
        }
        for (final mode in [
          BlendMode.multiply,
          BlendMode.darken,
          BlendMode.difference,
          if (impeller) ...[BlendMode.screen, BlendMode.src],
        ]) {
          expect(
            Flut5BlendCanvas.over(canvas, Flut5BlendModes.bitOf(mode)),
            isA<Flut5BlendCanvas>(),
            reason: '$mode',
          );
        }
      });

      test('MULTIPLY is one call on an opaque background, else two', () {
        for (final draw in <void Function(Flut5Engine e)>[
          (e) => e.circle(20, 20, 10),
          (e) => e.rect(20, 20, 10, 10),
          (e) => e.triangle(20, 20, 30, 20, 20, 30),
        ]) {
          expect(
            _modes((e) {
              e.background(200);
              e.blendMode(BlendMode.multiply);
              draw(e);
            }),
            [BlendMode.modulate],
          );
          for (final back in <void Function(Flut5Engine e)>[
            (e) {},
            (e) => e.background(200, 90),
            (e) => e.background(Colors.transparent),
          ]) {
            expect(
              _modes((e) {
                back(e);
                e.blendMode(BlendMode.multiply);
                draw(e);
              }),
              [BlendMode.modulate, BlendMode.dstOver],
            );
          }
        }
      });

      test('only a background behind everything makes the canvas opaque', () {
        List<BlendMode> after(void Function(Flut5Engine e) draw) {
          final modes = _modes((e) {
            draw(e);
            e.blendMode(BlendMode.multiply);
            e.circle(20, 20, 10);
          });
          return modes.sublist(modes.indexOf(BlendMode.modulate));
        }

        const once = [BlendMode.modulate];
        const twice = [BlendMode.modulate, BlendMode.dstOver];
        expect(after((e) => e.background(0)), once);
        // Clipped, it is opaque in one part only.
        expect(
          after((e) {
            e.clipRect(10, 10, 60, 60);
            e.background(0);
          }),
          twice,
        );
        // Erasing makes holes, also when it comes first in the frame.
        expect(
          after((e) {
            e.background(0);
            e.blendMode(BlendMode.dstOut);
            e.circle(40, 40, 60);
          }),
          twice,
        );
      });

      test('SCREEN is left to Skia, and is two calls on Impeller', () {
        expect(
          _modes((e) {
            e.background(200);
            e.blendMode(BlendMode.screen);
            e.circle(20, 20, 10);
          }),
          impeller ? [BlendMode.modulate, BlendMode.plus] : [BlendMode.screen],
        );
        // Its opacity would come out wrong.
        expect(
          _modes((e) {
            e.blendMode(BlendMode.screen);
            e.circle(20, 20, 10);
          }),
          [BlendMode.screen],
        );
        // Impeller doesn't smooth an image with the filter that takes.
        expect(
          _modes((e) {
            e.background(200);
            e.blendMode(BlendMode.screen);
            e.image(sprite, 20, 20);
          }),
          [BlendMode.screen],
        );
      });

      test('a faded image on Impeller is drawn in its own mode', () {
        List<BlendMode> image(double opacity) {
          final modes = <BlendMode>[];
          Flut5BlendCanvas.over(
            _PaintCanvas(
              Canvas(ui.PictureRecorder()),
              (name, paint) => modes.add(paint.blendMode),
            ),
            Flut5BlendModes.bitOf(BlendMode.multiply),
          ).drawImage(
            sprite.uiImage,
            Offset.zero,
            Paint()
              ..color = Color.fromRGBO(0, 0, 0, opacity)
              ..blendMode = BlendMode.multiply,
          );
          return modes;
        }

        const inTwo = [BlendMode.modulate, BlendMode.dstOver];
        expect(image(1), inTwo);
        expect(image(.5), impeller ? [BlendMode.multiply] : inTwo);
      });

      test('a trail that fills the canvas is opaque for SCREEN only', () {
        List<BlendMode> inTrail(BlendMode mode) => _modes((e) {
          e.blendMode(mode);
          e.circle(20, 20, 10);
        }, isOpaque: true);
        expect(
          inTrail(BlendMode.screen),
          impeller ? [BlendMode.modulate, BlendMode.plus] : [BlendMode.screen],
        );
        // Past its edges there is nothing to multiply with.
        expect(inTrail(BlendMode.multiply), [
          BlendMode.modulate,
          BlendMode.dstOver,
        ]);
      });

      test('a hairline on Impeller is drawn in its own mode', () {
        List<BlendMode> lineOf(double weight, {double scale = 1}) =>
            _modes((e) {
              e.background(200);
              e.blendMode(BlendMode.multiply);
              e.stroke(Colors.red);
              e.scale(scale);
              e.strokeWeight(weight);
              e.line(5, 5, 30, 20);
            });
        expect(lineOf(1), [BlendMode.modulate]);
        expect(lineOf(.6, scale: 2), [BlendMode.modulate]);
        expect(lineOf(.6), [
          impeller ? BlendMode.multiply : BlendMode.modulate,
        ]);
      });

      test('images that overlap get calls of their own', () {
        int calls(BlendMode mode, double step) => _modes((e) {
          e.background(200);
          e.blendMode(mode);
          for (var i = 0; i < 6; i++) {
            e.image(sprite, i * step, 10);
          }
        }).length;
        for (final mode in [BlendMode.darken, BlendMode.difference]) {
          expect(calls(mode, 5), 6, reason: '$mode, overlapping');
          expect(calls(mode, 30), 1, reason: '$mode, side by side');
        }
        // Skia multiplies by one after the other within a call.
        expect(calls(BlendMode.multiply, 5), impeller ? 6 : 1);
        expect(calls(BlendMode.srcOver, 5), 1);
        expect(calls(BlendMode.plus, 5), 1);
      });

      test('dots that overlap get calls of their own where they need it', () {
        int calls(BlendMode mode, double step) => _modes((e) {
          e.background(200);
          e.blendMode(mode);
          e.stroke(oneColor);
          e.strokeWeight(20);
          for (var i = 0; i < 6; i++) {
            e.point(i * step, 10);
          }
        }).length;
        expect(calls(BlendMode.darken, 5), 6);
        expect(calls(BlendMode.darken, 30), 1);
        expect(calls(BlendMode.multiply, 5), 1);
        expect(calls(BlendMode.plus, 5), 1);
      });

      test('the layer of a blur carries the mode', () {
        List<BlendMode> ring(BlendMode mode) => _modes((e) {
          e.background(200);
          e.blendMode(mode);
          outlined(e, oneColor, 8);
          blurred(e, () => e.circle(40, 40, 30));
        }, layers: true);
        expect(ring(BlendMode.plus).first, BlendMode.plus);
        expect(ring(BlendMode.multiply).first, BlendMode.multiply);
        expect(ring(BlendMode.srcOver).first, BlendMode.srcOver);
        // Erasing needs something in the layer, and REPLACE would empty all
        // around the ring.
        expect(ring(BlendMode.dstOut), [BlendMode.dstOut, BlendMode.srcOver]);
        expect(ring(BlendMode.src), [BlendMode.srcOver, BlendMode.src]);
      });

      test('a blurred fill needs no layer in any mode but REPLACE', () {
        for (final mode in [
          BlendMode.plus,
          BlendMode.multiply,
          BlendMode.darken,
        ]) {
          final e = Flut5Engine()
            ..noStroke()
            ..blendMode(mode)
            ..blur(4)
            ..circle(20, 20, 10);
          e.renderQueue.flushPending();
          expect(e.renderQueue.items.single, isA<CircleRenderItem>());
        }
        final e = Flut5Engine()
          ..noStroke()
          ..blendMode(BlendMode.src)
          ..blur(4)
          ..circle(20, 20, 10);
        e.renderQueue.flushPending();
        expect(e.renderQueue.items.single, isA<BlurRenderItem>());
      });

      test('a mitred outline keeps its tips', () {
        // Native apps can't read the miter limit of a paint, so nothing that
        // stands in for one may copy it.
        final limits = <double>[];
        _record((e) {
          e.background(200);
          e.blendMode(BlendMode.multiply);
          outlined(e, oneColor, 4);
          e.strokeJoin(StrokeJoin.miter);
          e.triangle(10, 40, 20, 5, 30, 40);
        }, onPaint: (name, paint) => limits.add(paint.strokeMiterLimit));
        expect(limits.toSet(), {Paint().strokeMiterLimit});
      });
    });
  }

  test('a mode only counts in the frames that are drawn with it', () {
    final queue = (Flut5Engine()..blendMode(BlendMode.multiply)).renderQueue;
    final multiply = Flut5BlendModes.bitOf(BlendMode.multiply);
    expect(queue.usedBlendModes & multiply, isNot(0));
    queue.clear();
    expect(queue.usedBlendModes, multiply, reason: 'still the active one');
    queue.setBlendMode(BlendMode.srcOver);
    queue.clear();
    expect(queue.usedBlendModes, Flut5BlendModes.bitOf(BlendMode.srcOver));
  });
}

typedef _Drawing = void Function(Flut5Engine e, int i, double x, double y);

const int _side = 120;

Future<Uint8List> _pixels(Color back, void Function(Flut5Engine e) draw) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final e = _engine();
  if (back.a > 0) e.background(back);
  draw(e);
  e.renderQueue.execute(canvas);
  final picture = recorder.endRecording();
  final image = await picture.toImage(_side, _side);
  final data = await image.toByteData();
  image.dispose();
  picture.dispose();
  return data!.buffer.asUint8List();
}

Flut5Engine _engine() {
  final e = Flut5Engine();
  return e
    ..environment = e.environment.withSize(
      Size(_side.toDouble(), _side.toDouble()),
    );
}

/// The blend modes of the calls that [draw] comes to, without the background.
/// With [layers], those of the layers too.
List<BlendMode> _modes(
  void Function(Flut5Engine e) draw, {
  bool isOpaque = false,
  bool layers = false,
}) {
  final modes = <BlendMode>[];
  _record(
    draw,
    isOpaque: isOpaque,
    onPaint: (name, paint) {
      if (layers || name != #saveLayer) modes.add(paint.blendMode);
    },
  );
  return modes;
}

void _record(
  void Function(Flut5Engine e) draw, {
  required void Function(Symbol name, Paint paint) onPaint,
  bool isOpaque = false,
}) {
  final e = _engine()..noStroke();
  draw(e);
  e.renderQueue.execute(
    _PaintCanvas(Canvas(ui.PictureRecorder()), onPaint),
    isOpaque: isOpaque,
  );
}

/// Reports the paint of every call, and keeps the transforms and the saves.
class _PaintCanvas(
  final Canvas _canvas,
  final void Function(Symbol name, Paint paint) _onPaint,
) implements Canvas {
  @override
  void save() => _canvas.save();
  @override
  void saveLayer(Rect? bounds, Paint paint) {
    _onPaint(#saveLayer, paint);
    _canvas.save();
  }

  @override
  void restore() => _canvas.restore();
  @override
  void restoreToCount(int count) => _canvas.restoreToCount(count);
  @override
  int getSaveCount() => _canvas.getSaveCount();
  @override
  Float64List getTransform() => _canvas.getTransform();
  @override
  Rect getLocalClipBounds() => _canvas.getLocalClipBounds();
  @override
  Rect getDestinationClipBounds() => _canvas.getDestinationClipBounds();
  @override
  void transform(Float64List matrix4) => _canvas.transform(matrix4);
  @override
  void translate(double dx, double dy) => _canvas.translate(dx, dy);
  @override
  void scale(double sx, [double? sy]) => _canvas.scale(sx, sy);
  @override
  void rotate(double radians) => _canvas.rotate(radians);

  @override
  dynamic noSuchMethod(Invocation invocation) {
    for (final argument in invocation.positionalArguments) {
      if (argument is Paint) _onPaint(invocation.memberName, argument);
    }
  }
}

/// The modes to check, by their definition for colours without opacity: what
/// [mix] makes of a colour of the canvas and one drawn onto it.
enum _Blend(
  final BlendMode mode,
  final double Function(double b, double s) mix,
) {
  add(BlendMode.plus, _drawn),
  multiply(BlendMode.multiply, _product),
  screen(BlendMode.screen, _screened),
  darkest(BlendMode.darken, math.min),
  lightest(BlendMode.lighten, math.max),
  difference(BlendMode.difference, _difference),
  exclusion(BlendMode.exclusion, _exclusion),
  hardLight(BlendMode.hardLight, _hardLight),
  erase(BlendMode.dstOut, _drawn);

  static double _drawn(double b, double s) => s;
  static double _product(double b, double s) => b * s;
  static double _screened(double b, double s) => b + s - b * s;
  static double _difference(double b, double s) => (b - s).abs();
  static double _exclusion(double b, double s) => b + s - 2 * b * s;
  static double _hardLight(double b, double s) =>
      s <= .5 ? 2 * b * s : 1 - 2 * (1 - b) * (1 - s);

  /// One channel, all values premultiplied: [s] with the opacity [sa] onto [d]
  /// with [da].
  double channel(double d, double da, double s, double sa) => switch (this) {
    add => math.min(1, s + d),
    erase => d * (1 - sa),
    _ =>
      s * (1 - da) +
          d * (1 - sa) +
          (da == 0 ? 0 : sa * da * mix(d / da, s / sa)),
  };

  double opacity(double da, double sa) => switch (this) {
    add => math.min(1, sa + da),
    erase => da * (1 - sa),
    _ => sa + da - sa * da,
  };
}

/// The drawings [alone], blended one after the other onto [back], from 0 to 1.
Float64List _blended(List<Uint8List> alone, Color back, _Blend blend) {
  final start = [back.r * back.a, back.g * back.a, back.b * back.a, back.a];
  final result = Float64List(_side * _side * 4);
  for (var at = 0; at < result.length; at++) {
    result[at] = start[at % 4];
  }
  for (final drawing in alone) {
    for (var at = 0; at < result.length; at += 4) {
      final sa = drawing[at + 3] / 255, da = result[at + 3];
      if (sa == 0) continue;
      for (var c = 0; c < 3; c++) {
        result[at + c] = blend.channel(
          result[at + c],
          da,
          drawing[at + c] / 255,
          sa,
        );
      }
      result[at + 3] = blend.opacity(da, sa);
    }
  }
  return result;
}

/// Which pixels have no edge of a drawing next to them. How an engine smooths
/// edges that cross is its own affair.
List<bool> _withoutEdges(List<Uint8List> alone) {
  final flat = List.filled(_side * _side, true);
  bool isEdge(Uint8List drawing, int at, int next) {
    for (var c = 0; c < 4; c++) {
      if ((drawing[at + c] - drawing[next + c]).abs() > 24) return true;
    }
    return false;
  }

  for (final drawing in alone) {
    for (var y = 1; y < _side - 2; y++) {
      for (var x = 1; x < _side - 2; x++) {
        final at = (y * _side + x) * 4;
        if (!isEdge(drawing, at, at + 4) &&
            !isEdge(drawing, at, at + _side * 4)) {
          continue;
        }
        for (var dy = -1; dy <= 2; dy++) {
          for (var dx = -1; dx <= 2; dx++) {
            flat[(y + dy) * _side + x + dx] = false;
          }
        }
      }
    }
  }
  return flat;
}

/// The largest difference of 255 in the pixels that count.
double _mostOff(Uint8List drawn, Float64List exact, List<bool> counts) {
  var most = 0.0;
  for (var at = 0; at < drawn.length; at++) {
    if (!counts[at ~/ 4]) continue;
    most = math.max(most, (drawn[at] - exact[at] * 255).abs());
  }
  return most;
}
