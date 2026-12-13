import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_soft_fill.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// A blur spreads a shape's light and takes none away, whatever the shape, the
/// engine and the way there: `blur()` or a soft `shadow()`.
///
/// `flutter test` draws with Skia unless `--enable-impeller` is passed, and
/// the shapes went wrong on Impeller only, so run this file both ways.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Convex shapes of [size] around the origin, each drawn by one call.
  final shapes = <String, void Function(Flut5Engine e, double size)>{
    'triangle': (e, size) => e.triangle(
      -size / 2,
      size * .4,
      size / 2,
      size * .15,
      size * .05,
      -size / 2,
    ),
    'quad': (e, size) => e.quad(
      -size / 2,
      -size * .3,
      size * .4,
      -size / 2,
      size / 2,
      size * .35,
      -size * .35,
      size / 2,
    ),
    'polygon': (e, size) => e.polygon(0, 0, 5, size),
    'ellipse': (e, size) => e.ellipse(0, 0, size, size * .6),
    'card with different corners': (e, size) =>
        e.rect(-size / 2, -size / 2, size, size, size * .4, 0, size * .1, 0),
    'pie': (e, size) => e.arc(0, 0, size, size, 20, 130, ArcMode.pie),
    'chord': (e, size) => e.arc(0, 0, size, size, 20, 230, ArcMode.chord),
    'arc drawn backwards': (e, size) =>
        e.arc(0, 0, size, size * .8, 130, 20, ArcMode.pie),
    'open arc': (e, size) => e.arc(0, 0, size, size, 20, 230),
    'custom polygon': (e, size) {
      e.beginShape();
      for (var corner = 0; corner < 6; corner++) {
        final angle = corner * math.pi / 3 + .2;
        e.vertex(size / 2 * math.cos(angle), size * .4 * math.sin(angle));
      }
      e.endShape(close: true);
    },
    'custom curve': (e, size) {
      e.beginShape();
      e.vertex(-size / 2, 0);
      e.bezierVertex(-size / 2, -size * .6, size / 2, -size * .6, size / 2, 0);
      e.endShape(close: true);
    },
    'custom curve left open': (e, size) {
      e.beginShape();
      for (var at = -1; at < 5; at++) {
        final angle = at * math.pi / 3;
        e.curveVertex(size * .4 * math.cos(angle), size / 2 * math.sin(angle));
      }
      e.endShape();
    },
    'explicit batch of one triangle': (e, size) => e
      ..beginBatch()
      ..triangle(-size / 2, size * .4, size / 2, size * .15, 0, -size / 2)
      ..endBatch(),
    'circle': (e, size) => e.circle(0, 0, size),
    'square': (e, size) => e.square(-size / 2, -size / 2, size),
    'card': (e, size) {
      final r = size * .25;
      e.rect(-size / 2, -size / 2, size, size, r, r, r, r);
    },
  };

  for (final shape in shapes.entries) {
    test('${shape.key}: blur() keeps the light', () async {
      final sharp = await _light((e) => shape.value(e, 16));
      for (final radius in [2.0, 5.0, 8.0]) {
        final soft = await _light((e) {
          e.blur(radius);
          shape.value(e, 16);
        });
        expect(soft / sharp, _closeToOne, reason: 'blur($radius)');
      }
    });

    test('${shape.key}: a soft shadow has the light of a hard one', () async {
      Future<double> shadowLight(double blur) => _light((e) {
        e.shadow(60, 0, blur, _shadowColor);
        shape.value(e, 16);
      }, ofShadow: true);
      final hard = await shadowLight(0);
      for (final blur in [3.0, 8.0, 13.0]) {
        expect(
          await shadowLight(blur) / hard,
          _closeToOne,
          reason: 'shadow blur $blur',
        );
      }
    });

    test('${shape.key}: a stretched canvas keeps the light', () async {
      final sharp = await _light((e) {
        e.scale(3, 1);
        shape.value(e, 20);
      });
      final soft = await _light((e) {
        e.scale(3, 1);
        e.blur(1.5);
        shape.value(e, 20);
      });
      expect(soft / sharp, _closeToOne);
    });
  }

  // Small for its blur a shape is drawn as a blurred rect. That has to be in
  // the right place, as large, as bright and turned the same way.
  final lines = <String, void Function(Flut5Engine e, double size)>{
    for (final cap in StrokeCap.values)
      'line with ${cap.name} ends': (e, size) => e
        ..stroke(_fillColor)
        ..strokeWeight(size * .3)
        ..strokeCap(cap)
        ..line(-size * .3, -size * .1, size * .3, size * .2),
    'line wider than long': (e, size) => e
      ..stroke(_fillColor)
      ..strokeWeight(size * .6)
      ..strokeCap(StrokeCap.butt)
      ..line(0, size * .1, size * .05, -size * .1),
    'upright line': (e, size) => e
      ..stroke(_fillColor)
      ..strokeWeight(size * .25)
      ..line(0, -size * .4, 0, size * .4),
    'point': (e, size) => e
      ..stroke(_fillColor)
      ..strokeWeight(size)
      ..point(size * .2, -size * .1),
  };
  final concave = <String, void Function(Flut5Engine e, double size)>{
    'star': (e, size) => e.star(0, 0, size * .2, size / 2, 5),
    'most of a pie': (e, size) => e.arc(0, 0, size, size, 40, 330, ArcMode.pie),
  };
  // What Impeller has always blurred for real there is narrower.
  final narrow = {...lines.keys, ...concave.keys};
  final ways = <String, void Function(Flut5Engine e)>{
    'moved': (e) => e.translate(7.3, -4.6),
    'turned and moved': (e) => e
      ..rotate(37)
      ..translate(6.2, 3.1),
    'scaled': (e) => e
      ..translate(-3.3, 2.2)
      ..scale(1.4),
  };
  for (final shape in {...shapes, ...lines, ...concave}.entries) {
    // These are left to the engine, which is rougher.
    if (const {
      'explicit batch of one triangle',
      'circle',
      'square',
      'card',
    }.contains(shape.key)) {
      continue;
    }
    for (final way in ways.entries) {
      test('${shape.key}, ${way.key}: a large blur is an exact one', () async {
        const size = 14.0, radius = 9.0;
        final turned = way.key == 'scaled' ? 1.4 : 1.0;
        final sharp = await _alpha((e) {
          way.value(e);
          shape.value(e, size);
        });
        final soft = await _alpha((e) {
          way.value(e);
          e.blur(radius);
          shape.value(e, size);
        });
        final width = Flut5SoftFill.onImpeller && narrow.contains(shape.key)
            ? .88
            : 1.0;
        final exact = _blurred(sharp, radius * turned * 2 * width);
        expect(_worst(soft, exact), lessThan(4.5));
      });
    }
  }

  // Impeller's shortcut for convex shapes is 39 to 89 levels off here.
  for (final shape in <String, void Function(Flut5Engine e)>{
    'a flat ellipse': (e) => e.ellipse(0, 0, 70, 14),
    'an arrow head': (e) => e.triangle(-35, 3, 35, -8, 33, 10),
    'a slice of a pie': (e) => e.arc(-30, 0, 120, 120, -9, 11, ArcMode.pie),
    'a leaf': (e) {
      e.beginShape();
      e.vertex(-35, 0);
      e.quadraticVertex(0, -16, 35, 0);
      e.quadraticVertex(0, 16, -35, 0);
      e.endShape(close: true);
    },
    'a flat custom shape': (e) {
      e.beginShape();
      for (var at = 0; at < 40; at++) {
        e.vertex(
          35 * math.cos(at * math.pi / 20),
          7 * math.sin(at * math.pi / 20),
        );
      }
      e.endShape(close: true);
    },
  }.entries) {
    test('${shape.key}: a blur as wide as the shape is flat', () async {
      final sharp = await _alpha(shape.value);
      for (final radius in [1.5, 2.2, 3.0]) {
        final soft = await _alpha((e) {
          e.blur(radius);
          shape.value(e);
        });
        expect(
          _worst(soft, _blurred(sharp, radius * 2)),
          lessThan(30),
          reason: 'blur($radius)',
        );
      }
    });
  }

  test('a soft shadow is as exact, and lies where it should', () async {
    for (final shape in {...shapes, ...concave}.entries) {
      if (!const {
        'triangle',
        'ellipse',
        'card with different corners',
        'custom polygon',
        'custom curve',
        'chord',
        'star',
        'most of a pie',
      }.contains(shape.key)) {
        continue;
      }
      Future<List<double>> shadow(double blur) => _alpha((e) {
        e.translate(7.3, -4.6);
        e.shadow(60, 12, blur, _shadowColor);
        shape.value(e, 14);
      }, ofShadow: true);
      const blur = 16.0;
      final sigma = Shadow.convertRadiusToSigma(blur);
      final width = Flut5SoftFill.onImpeller && concave.containsKey(shape.key)
          ? .88
          : 1;
      expect(
        _worst(
          await shadow(blur),
          _blurred(await shadow(0), sigma * 2 * width),
        ),
        lessThan(4.5),
        reason: shape.key,
      );
    }
  });

  test('lines and points cast soft shadows like that too', () async {
    for (final draws in <void Function(Flut5Engine e)>[
      (e) => e.line(-4, -2, 4, 3),
      (e) => e.point(3, 2),
      // A run casts its shadows in one go. Far apart, for halos that overlap
      // don't add up.
      (e) => e
        ..line(-54, -2, -48, 3)
        ..line(5, -9, 5, -3)
        ..line(60, 2, 65, 2),
      // See-through, each line casts its own.
      (e) => e
        ..stroke(const Color(0x010000FF))
        ..line(-4, -2, 4, 3),
    ]) {
      Future<List<double>> shadow(double blur) => _alpha((e) {
        e.stroke(_fillColor);
        e.strokeWeight(4);
        e.shadow(0, 50, blur, 1.5, _shadowColor);
        draws(e);
      }, ofShadow: true);
      const blur = 14.0;
      final sigma = Shadow.convertRadiusToSigma(blur);
      final width = Flut5SoftFill.onImpeller ? .88 : 1;
      expect(
        _worst(
          await shadow(blur),
          _blurred(await shadow(0), sigma * 2 * width),
        ),
        lessThan(8),
      );
    }
  });

  test('a see-through colour stays see-through', () async {
    Future<Uint8List> drawn(int alpha) => _pixels((e) {
      e
        ..blur(9)
        ..fill(_fillColor.withAlpha(alpha))
        ..triangle(-7, 5, 7, 2, 1, -7);
    });
    final solid = await drawn(255), glass = await drawn(102);
    for (var at = 3; at < solid.length; at += 4) {
      expect(glass[at], closeTo(solid[at] * .4, 1));
    }
  });

  for (final cap in StrokeCap.values) {
    test('long lines with ${cap.name} ends: a blur is an exact one', () async {
      for (final (length, radius) in const [
        (11.0, 4.0),
        (20.0, 5.0),
        (31.0, 4.0),
        (90.0, 6.0),
      ]) {
        for (final weight in [1.0, 3.5, 6.5]) {
          for (final angle in [0.0, 90.0, 27.0]) {
            void line(Flut5Engine e) => e
              ..translate(20, 0)
              ..rotate(angle)
              ..stroke(_fillColor)
              ..strokeWeight(weight)
              ..strokeCap(cap)
              ..line(-length / 2, 1, length / 2, 1);
            final soft = await _alpha((e) {
              e.blur(radius);
              line(e);
            });
            final width = Flut5SoftFill.onImpeller ? .88 : 1;
            expect(
              _worst(soft, _blurred(await _alpha(line), radius * 2 * width)),
              lessThan(Flut5SoftFill.onImpeller ? 12 : 7),
              reason: '$length by $weight at $angle, blur($radius)',
            );
          }
        }
      }
    });
  }

  // Impeller's formula makes rects too bright that are taller than wide.
  test('an upright rect or card has the blur of the same one lying', () async {
    for (final (short, long) in [(4.0, 34.0), (8.0, 30.0), (14.0, 40.0)]) {
      for (final corner in [0.0, 1.5, short / 2]) {
        for (final ofShadow in [false, true]) {
          Future<List<double>> drawn({
            required bool upright,
            bool sharp = false,
          }) {
            final width = upright ? short : long;
            final height = upright ? long : short;
            return _alpha((e) {
              if (ofShadow) {
                final blur = sharp ? 0.0 : 7.0;
                e.shadow(
                  upright ? 0 : 60,
                  upright ? 60 : 0,
                  blur,
                  _shadowColor,
                );
              } else if (!sharp) {
                e.blur(4);
              }
              e.rect(-width / 2, -height / 2, width, height, corner);
            }, ofShadow: ofShadow);
          }

          final lying = await drawn(upright: false);
          final upright = await drawn(upright: true);
          final reason = '$short by $long, corners $corner, shadow $ofShadow';
          // The origin is at (160, 200).
          var worst = 0.0;
          for (var y = -150; y < 150; y++) {
            for (var x = -150; x < 150; x++) {
              final apart =
                  lying[(200 + y) * 400 + 160 + x] -
                  upright[(200 + x) * 400 + 160 + y];
              worst = math.max(worst, apart.abs());
            }
          }
          expect(worst, lessThan(3), reason: reason);
          final sigma = ofShadow ? Shadow.convertRadiusToSigma(7) : 4;
          expect(
            _worst(
              upright,
              _blurred(await drawn(upright: true, sharp: true), sigma * 2),
            ),
            lessThan(26),
            reason: reason,
          );
        }
      }
    }
  });

  // A circle's box is square only as far as rounding leaves it so.
  for (final (name, draw) in [
    ('circle()', (Flut5Engine e, double x, double y) => e.circle(x, y, 23.3)),
    ('ellipse()', (e, x, y) => e.ellipse(x, y, 23.3, 23.3)),
  ]) {
    test('the glow of a moving $name is steady', () async {
      final lights = [
        for (var step = 0; step < 12; step++)
          await _light((e) {
            e.shadow(0, 0, 11.3, _shadowColor);
            draw(e, step * .731, step * .377);
          }, ofShadow: true),
      ];
      final least = lights.reduce(math.min), most = lights.reduce(math.max);
      expect(most / least, lessThan(1.015));
    });
  }

  test('an outline shows nothing of the contour that helps the blur', () async {
    Future<Uint8List> middle({required bool impeller}) {
      Flut5SoftFill.debugImpeller = impeller;
      return _pixels((e) {
        e.stroke(_shadowColor);
        e.strokeWeight(3);
        e.shadow(0, 0, 8, _shadowColor);
        e.triangle(-20, 16, 20, 6, 2, -20);
      });
    }

    final with_ = await middle(impeller: true);
    final without = await middle(impeller: false);
    Flut5SoftFill.debugImpeller = null;
    // The middle of the triangle, where the second contour lies.
    for (var y = 190; y < 200; y++) {
      for (var x = 155; x < 165; x++) {
        final at = (y * 400 + x) * 4;
        expect(with_.sublist(at, at + 4), [0, 0, 255, 255]);
        expect(without.sublist(at, at + 4), [0, 0, 255, 255]);
      }
    }
  });

  for (final impeller in [false, true]) {
    final engine = impeller ? 'Impeller' : 'Skia';
    group('What is drawn on $engine:', () {
      setUp(() => Flut5SoftFill.debugImpeller = impeller);
      tearDown(() => Flut5SoftFill.debugImpeller = null);

      Flut5RenderItem last(void Function(Flut5Engine e) draw) {
        final e = Flut5Engine()
          ..angleMode = AngleMode.degrees
          ..noStroke();
        draw(e);
        e.renderQueue.flushPending();
        return e.renderQueue.items.last;
      }

      /// How the fill of the last shape [draw] queues is blurred.
      Flut5SoftFill? soft(void Function(Flut5Engine e) draw) =>
          (last(draw) as ShapeRenderItem).soft;

      final rect = isA<Flut5SoftRect>(), asIs = isA<Flut5SoftAsIs>();
      final path = isA<Flut5SoftPath>(), circle = isA<Flut5SoftCircle>();

      test('a rect for what is small, under blur() and soft shadows', () {
        for (final name in [
          'triangle',
          'quad',
          'polygon',
          'ellipse',
          'card with different corners',
          'custom polygon',
          'pie',
          'chord',
          'open arc',
          'arc drawn backwards',
          'custom curve',
          'custom curve left open',
        ]) {
          Flut5SoftFill? blurred(double radius, double size) => soft((e) {
            e.blur(radius);
            shapes[name]!(e, size);
          });
          Flut5SoftFill? shadowed(double radius, double size) => soft((e) {
            e.shadow(0, 0, radius);
            shapes[name]!(e, size);
          });
          for (final way in [blurred, shadowed]) {
            expect(way(100, 100), rect, reason: name);
            expect(way(30, 100), impeller ? path : asIs, reason: name);
            // Impeller's shortcut holds as long as it stays off the middle.
            expect(way(4, 100), asIs, reason: name);
          }
          expect(soft((e) => shapes[name]!(e, 100)), isNull, reason: name);
        }
      });

      test('concave shapes are blurred for real on Impeller', () {
        for (final name in concave.keys) {
          for (final radius in [4.0, 12.0]) {
            final drawn = soft((e) {
              e.blur(radius);
              concave[name]!(e, 100);
            });
            expect(drawn, impeller ? path : asIs, reason: name);
            if (drawn is Flut5SoftPath) expect(drawn.blur, isNull);
          }
          expect(
            soft((e) {
              e.blur(100);
              concave[name]!(e, 100);
            }),
            rect,
            reason: name,
          );
        }
      });

      test('an arc beyond a full turn as the full oval it was', () {
        for (final stop in [370.0, 800.0, -400.0]) {
          final drawn = last(
            (e) => e
              ..blur(50)
              ..arc(0, 0, 40, 40, 10, 10 + stop),
          );
          expect(drawn, isA<ArcRenderItem>());
        }
      });

      test('a shape with a hole for real as well', () {
        for (final radius in [4.0, 100.0]) {
          final drawn = soft((e) {
            e.blur(radius);
            e.beginShape();
            e
              ..vertex(0, 0)
              ..vertex(60, 0)
              ..vertex(60, 60)
              ..vertex(0, 60);
            e.beginContour();
            e
              ..vertex(20, 20)
              ..vertex(20, 40)
              ..vertex(40, 40)
              ..vertex(40, 20);
            e.endContour();
            e.endShape(close: true);
          });
          if (!impeller && radius == 4) {
            expect(drawn, asIs);
          } else {
            expect(drawn, path);
            expect((drawn! as Flut5SoftPath).blur, isNull);
          }
        }
      });

      test('shapes with a blur of their own as they are', () {
        for (final blur in [4.0, 100.0]) {
          // A plain rect blurs right whoever draws it.
          final square = last(
            (e) => e
              ..blur(blur)
              ..square(0, 0, 20),
          );
          expect(square, isA<RectRenderItem>());
          expect((square as RectRenderItem).outline, isNull);
          expect(
            last(
              (e) => e
                ..blur(blur)
                ..circle(0, 0, 20),
            ),
            isA<CircleRenderItem>(),
          );
          expect(
            soft(
              (e) => e
                ..blur(blur)
                ..ellipse(0, 0, 20, 20),
            ),
            impeller ? circle : asIs,
          );
          expect(
            soft(
              (e) => e
                ..blur(blur)
                ..rect(0, 0, 20, 20, 5, 5, 5, 5),
            ),
            impeller || blur == 4 ? asIs : rect,
          );
        }
      });

      test('an upright rect or card lying on Impeller', () {
        final upright = isA<Flut5SoftUpright>();
        for (final soften in <void Function(Flut5Engine e)>[
          (e) => e.blur(4),
          (e) => e.shadow(0, 0, 4),
        ]) {
          Flut5SoftFill? drawn(void Function(Flut5Engine e) draw) => soft((e) {
            soften(e);
            draw(e);
          });
          for (final corner in [0.0, 5.0]) {
            expect(drawn((e) => e.rect(3, 4, 30, 20, corner)), asIs);
            expect(drawn((e) => e.rect(3, 4, 20, 20, corner)), asIs);
            final drawing = drawn((e) => e.rect(3, 4, 20, 30, corner));
            expect(drawing, impeller ? upright : asIs);
            if (drawing is! Flut5SoftUpright) continue;
            expect(drawing.rect, const Rect.fromLTWH(3, 4, 20, 30));
            expect(drawing.radius, corner);
          }
        }
        // Several in one path blur for real.
        expect(
          soft(
            (e) => e
              ..shadow(0, 0, 4)
              ..rect(0, 0, 20, 30)
              ..rect(40, 0, 20, 30),
          ),
          asIs,
        );
        // Nothing to know about a hard shadow.
        expect(
          soft(
            (e) => e
              ..shadow(3, 3, 0)
              ..rect(0, 0, 20, 30),
          ),
          isNull,
        );
      });

      test('several shapes in one path as they are', () {
        expect(
          soft(
            (e) => e
              ..shadow(0, 0, 60)
              ..triangle(0, 0, 20, 0, 10, 20)
              ..triangle(40, 0, 60, 0, 50, 20),
          ),
          asIs,
        );
        expect(
          soft(
            (e) => e
              ..shadow(0, 0, 60)
              ..square(0, 0, 20),
          ),
          asIs,
        );
      });

      test('a circle alone under a soft shadow as one', () {
        Flut5SoftFill? drawn(double blur, {bool two = false}) => soft((e) {
          e.shadow(3, 3, blur);
          e.circle(12.5, 30.25, 23.3);
          if (two) e.circle(60, 30.25, 23.3);
        });
        final alone = drawn(9);
        expect(alone, impeller ? circle : asIs);
        if (alone is Flut5SoftCircle) {
          expect(alone.center.dx, closeTo(12.5, 1e-9));
          expect(alone.center.dy, closeTo(30.25, 1e-9));
          expect(alone.radius, closeTo(11.65, 1e-9));
        }
        expect(drawn(9, two: true), asIs);
        // Nothing to know about a hard one.
        expect(drawn(0), isNull);
      });

      test('a stretched canvas counts only while it lasts', () {
        Flut5SoftFill? after(void Function(Flut5Engine e) transform) =>
            soft((e) {
              e.shadow(0, 0, 6);
              transform(e);
              e.triangle(-50, 40, 50, 40, 0, -50);
            });
        final stretched = impeller ? path : asIs;
        expect(after((e) => e.scale(2)), asIs);
        expect(after((e) => e.scale(1, -1)), asIs);
        expect(after((e) => e.rotate(30)), asIs);
        expect(after((e) => e.scale(3, 1)), stretched);
        expect(after((e) => e.shearX(20)), stretched);
        expect(
          after(
            (e) => e
              ..push()
              ..scale(3, 1)
              ..circle(0, 0, 10)
              ..pop(),
          ),
          asIs,
        );
        expect(
          after(
            (e) => e
              ..scale(3, 1)
              ..push()
              ..rotate(30)
              ..circle(0, 0, 10)
              ..pop(),
          ),
          stretched,
        );
        // Skia doesn't stretch the blur of a shadow, and a rect can't tell.
        expect(
          soft(
            (e) => e
              ..scale(3, 1)
              ..shadow(0, 0, 60)
              ..triangle(0, 0, 20, 0, 10, 20),
          ),
          impeller ? rect : asIs,
        );
      });

      test('a rect for lines and points under blur()', () {
        Flut5RenderItem stroked(void Function(Flut5Engine e) draw) => last((e) {
          e
            ..stroke(_fillColor)
            ..strokeWeight(6)
            ..blur(5);
          draw(e);
        });
        final standIn = isA<SoftStrokeRenderItem>();
        final layer = isA<BlurRenderItem>();
        expect(stroked((e) => e.point(5, 5)), standIn);
        expect(stroked((e) => e.line(5, 5, 7, 5)), standIn);
        expect(stroked((e) => e.line(5, 5, 90, 5)), standIn);
        // Too wide to lose its round ends. Straight ones need not get lost.
        void wide(Flut5Engine e) => e
          ..strokeWeight(20)
          ..line(5, 5, 90, 5);
        expect(stroked(wide), layer);
        expect(
          stroked((e) => wide(e..strokeCap(StrokeCap.butt))),
          impeller ? layer : standIn,
        );
        expect(
          stroked(
            (e) => e
              ..strokeWeight(20)
              ..point(5, 5),
          ),
          layer,
        );
        // What a paint can't say by itself takes a layer.
        expect(
          stroked(
            (e) => e
              ..shadow(2, 2, 5)
              ..point(5, 5),
          ),
          layer,
        );
        expect(
          stroked(
            (e) => e
              ..scale(3, 1)
              ..point(5, 5),
          ),
          impeller ? standIn : layer,
        );
        // Nothing there, or nowhere.
        expect(
          stroked(
            (e) => e
              ..strokeCap(StrokeCap.butt)
              ..line(5, 5, 5, 5),
          ),
          layer,
        );
      });
    });
  }

  test('a line or point under blur() knows how far it reaches', () async {
    for (final draw in <void Function(Flut5Engine e)>[
      (e) => e.line(-4, -2, 4, 3),
      (e) => e
        ..strokeCap(StrokeCap.square)
        ..line(-4, 0, 4, 0),
      (e) => e.point(3, 4),
    ]) {
      final e = Flut5Engine()
        ..stroke(_fillColor)
        ..strokeWeight(5)
        ..blur(9);
      draw(e);
      final item = e.renderQueue.items.single as SoftStrokeRenderItem;
      final reach = item.inkBounds!;
      final pixels = await _pixels((e) {
        e
          ..stroke(_fillColor)
          ..strokeWeight(5)
          ..blur(9);
        draw(e);
      });
      for (var y = 0; y < 400; y++) {
        for (var x = 0; x < 400; x++) {
          if (pixels[(y * 400 + x) * 4 + 3] < 2) continue;
          final at = Offset((x + .5) / 2 - 80, (y + .5) / 2 - 100);
          expect(reach.inflate(1).contains(at), isTrue, reason: '$at');
        }
      }
    }
  });

  group('A shape as a blur sees it:', () {
    /// Area, middle and spread of what lies inside [path], counted on a grid.
    void expectLike(Flut5SoftShape shape, Path path, {double within = 1}) {
      final box = path.getBounds(), step = box.longestSide / 900;
      var count = 0, x = 0.0, y = 0.0, xx = 0.0, yy = 0.0, xy = 0.0;
      for (var py = box.top + step / 2; py < box.bottom; py += step) {
        for (var px = box.left + step / 2; px < box.right; px += step) {
          if (!path.contains(Offset(px, py))) continue;
          count++;
          x += px;
          y += py;
          xx += px * px;
          yy += py * py;
          xy += px * py;
        }
      }
      x /= count;
      y /= count;
      final size = box.longestSide, near = size * size * .0005 * within;
      expect(
        shape.area,
        closeTo(count * step * step, size * size * .003 * within),
      );
      expect(shape.x, closeTo(x, size * .002 * within));
      expect(shape.y, closeTo(y, size * .002 * within));
      // Turned back into the spread along both axes and their product.
      final cos = shape.cos, sin = shape.sin;
      final along = shape.along, across = shape.across;
      expect(along, greaterThanOrEqualTo(across));
      expect(
        along * cos * cos + across * sin * sin,
        closeTo(xx / count - x * x, near),
      );
      expect(
        along * sin * sin + across * cos * cos,
        closeTo(yy / count - y * y, near),
      );
      expect((along - across) * cos * sin, closeTo(xy / count - x * y, near));
    }

    Flut5SoftShape? polygon(List<double> pairs) => Flut5SoftShape.polygon(
      pairs,
      pairs,
      pairs.length ~/ 2,
      firstY: 1,
      step: 2,
    );
    Path outline(List<double> pairs) => Path()
      ..addPolygon([
        for (var i = 0; i < pairs.length; i += 2)
          Offset(pairs[i], pairs[i + 1]),
      ], true);

    test('polygons, either way round', () {
      for (final corners in <List<double>>[
        [10, 10, 40, 22, 17, 51],
        [10, 10, 17, 51, 40, 22],
        [0, 0, 60, 8, 75, 30, 30, 61, -12, 33],
        // An arrow head, bent inwards.
        [0, 0, 40, 20, 0, 40, 12, 20],
      ]) {
        expectLike(polygon(corners)!, outline(corners));
      }
    });

    test('ellipses, lying and upright', () {
      for (final rect in const [
        Rect.fromLTRB(10, 20, 50, 33),
        Rect.fromLTRB(10, 20, 21, 80),
        Rect.fromLTRB(50, 33, 10, 20),
      ]) {
        final sorted = Rect.fromPoints(rect.topLeft, rect.bottomRight);
        expectLike(Flut5SoftShape.ellipse(rect), Path()..addOval(sorted));
      }
    });

    test('rounded rects with any corners', () {
      for (final card in [
        RRect.fromLTRBAndCorners(
          10,
          20,
          70,
          52,
          topLeft: const Radius.circular(14),
          topRight: const Radius.circular(3),
          bottomRight: const Radius.elliptical(20, 9),
        ),
        // Corners too large for it are scaled down.
        RRect.fromLTRBAndCorners(
          0,
          0,
          40,
          30,
          topLeft: const Radius.circular(40),
          bottomLeft: const Radius.circular(20),
        ),
      ]) {
        expectLike(Flut5SoftShape.card(card), Path()..addRRect(card));
      }
    });

    test('any outline that is one contour', () {
      for (final path in [
        Path()
          ..moveTo(30, 30)
          ..arcTo(const Rect.fromLTRB(10, 12, 50, 48), .4, 1.9, false)
          ..close(),
        // Closed by a straight line, as far as a fill goes.
        Path()
          ..moveTo(10, 40)
          ..cubicTo(5, 0, 70, -10, 60, 35),
        Path()..addOval(const Rect.fromLTRB(1000, 2000, 1040, 2030)),
        // A bean.
        Path()
          ..moveTo(0, 0)
          ..cubicTo(60, -40, 60, 60, 0, 40)
          ..cubicTo(12, 30, 12, 10, 0, 0),
      ]) {
        expectLike(Flut5SoftShape.path(path)!, path, within: 4);
      }
    });

    test('lines with every kind of end', () {
      for (final (a, b, width) in const [
        (Offset(10, 10), Offset(50, 31), 7.0),
        (Offset(10, 10), Offset(10, 50), 7.0),
        (Offset(10, 10), Offset(14, 12), 20.0),
        (Offset(10, 10), Offset(10, 10), 20.0),
      ]) {
        for (final cap in StrokeCap.values) {
          if (a == b && cap == StrokeCap.butt) continue;
          final way = a == b ? const Offset(1, 0) : (b - a) / (b - a).distance;
          final side = Offset(-way.dy, way.dx) * width / 2;
          final more = cap == StrokeCap.square
              ? way * (width / 2)
              : Offset.zero;
          final from = a - more, to = b + more;
          var path = Path()
            ..addPolygon([
              from + side,
              to + side,
              to - side,
              from - side,
            ], true);
          if (cap == StrokeCap.round) {
            for (final end in [a, b]) {
              path = Path.combine(
                PathOperation.union,
                path,
                Path()
                  ..addOval(Rect.fromCircle(center: end, radius: width / 2)),
              );
            }
          }
          expectLike(Flut5SoftShape.line(a, b, width, cap), path);
        }
      }
    });

    test('how far its middle is from the nearest edge', () {
      expect(
        polygon([10, 10, 30, 10, 30, 30, 10, 30])!.inset,
        closeTo(10, 1e-9),
      );
      // A triangle's centre of mass is a third of the way up.
      expect(polygon([0, 0, 60, 0, 30, 30])!.inset, closeTo(10, 1e-9));
      expect(polygon([30, 30, 60, 0, 0, 0])!.inset, closeTo(10, 1e-9));
      expect(polygon([0, 0, 100, 0, 100, 6, 0, 6])!.inset, closeTo(3, 1e-9));
    });

    test('whether a ring of triangles can stand in for its blur', () {
      // Up to near the middle of a fat shape, 20 from its edges.
      final square = polygon([0, 0, 40, 0, 40, 40, 0, 40])!;
      expect(square.fitsRing(20 * .84 / 2.8), isTrue);
      expect(square.fitsRing(20 * .86 / 2.8), isFalse);
      // For a flat one less far, the flatter it is.
      final flat = Flut5SoftShape.ellipse(const Rect.fromLTRB(0, 0, 100, 20));
      expect(flat.fitsRing(10 * .39 / 2.8), isTrue);
      expect(flat.fitsRing(10 * .41 / 2.8), isFalse);
      // Not at all for sharp tips, wherever the outline starts.
      expect(polygon([0, 0, 40, 0, 0, 40])!.fitsRing(.1), isTrue);
      for (final tip in <List<double>>[
        [0, 0, 60, -20, 60, 20],
        [60, 20, 0, 0, 60, -20],
        [60, -20, 60, 20, 0, 0],
        [0, 0, 60, 20, 60, -20],
      ]) {
        expect(polygon(tip)!.fitsRing(.1), isFalse, reason: '$tip');
        expect(Flut5SoftShape.path(outline(tip))!.fitsRing(.1), isFalse);
      }
      expect(
        Flut5SoftShape.path(outline([0, 0, 40, 0, 0, 40]))!.pointed,
        isFalse,
      );
      expect(polygon([0, 0, 40, 20, 0, 40, 12, 20])!.fitsRing(.1), isFalse);
    });

    test('whether it is bent inwards anywhere', () {
      expect(polygon([0, 0, 40, 0, 40, 40, 0, 40])!.convex, isTrue);
      expect(polygon([0, 0, 0, 40, 40, 40, 40, 0])!.convex, isTrue);
      // A corner that isn't one.
      expect(polygon([0, 0, 20, 0, 40, 0, 40, 40, 0, 40])!.convex, isTrue);
      expect(polygon([0, 0, 20, 1e-3, 40, 0, 40, 40, 0, 40])!.convex, isTrue);
      expect(polygon([0, 0, 40, 20, 0, 40, 12, 20])!.convex, isFalse);
      expect(polygon([12, 20, 0, 40, 40, 20, 0, 0])!.convex, isFalse);
    });

    test('nothing for what a rect could not stand in for', () {
      // No area, or nowhere.
      expect(polygon([0, 0, 10, 10, 20, 20]), isNull);
      expect(polygon([0, 0, 10, 10]), isNull);
      expect(polygon([0, 0, double.nan, 10, 20, 0]), isNull);
      expect(polygon([0, 0, double.infinity, 10, 20, 0]), isNull);
      // A bow tie, a star drawn in one go, twice round the same square, and a
      // hook whose middle lies outside of it.
      expect(polygon([0, 0, 40, 40, 40, 0, 0, 30]), isNull);
      expect(
        polygon([
          for (var i = 0; i < 5; i++) ...[
            20 * math.cos(i * 4 * math.pi / 5),
            20 * math.sin(i * 4 * math.pi / 5),
          ],
        ]),
        isNull,
      );
      expect(polygon([0, 0, 9, 0, 9, 9, 0, 9, 0, 0, 9, 0, 9, 9, 0, 9]), isNull);
      expect(
        polygon([0, 0, 50, 0, 50, 50, 0, 50, 0, 45, 45, 45, 45, 5, 0, 5]),
        isNull,
      );
      // Two contours, a path without any, and a figure of eight.
      expect(
        Flut5SoftShape.path(
          Path()
            ..addOval(const Rect.fromLTRB(0, 0, 40, 40))
            ..addOval(const Rect.fromLTRB(10, 10, 20, 20)),
        ),
        isNull,
      );
      expect(Flut5SoftShape.path(Path()), isNull);
      expect(Flut5SoftShape.path(Path()..moveTo(4, 4)), isNull);
      expect(
        Flut5SoftShape.path(
          Path()
            ..cubicTo(40, 40, 40, -40, 0, 0)
            ..cubicTo(-40, 40, -40, -40, 0, 0),
        ),
        isNull,
      );
      // As good as no width.
      expect(polygon([0, 0, 1000, 0, 500, 1e-5])!.isSmallFor(1e6), isFalse);
    });
  });
}

/// Impeller's own blurs of circles, squares and even cards are approximations
/// that lose up to a fifth of the light. Nothing here may add any.
final _closeToOne = inInclusiveRange(.78, 1.1);

const _fillColor = Color(0xFF0000FF);
const _shadowColor = Color(0xFFFF0000);

/// How opaque [draw] leaves each pixel of an empty canvas, from 0 to 255. With
/// [ofShadow] only counting what is drawn in [_shadowColor].
Future<List<double>> _alpha(
  void Function(Flut5Engine e) draw, {
  bool ofShadow = false,
}) async {
  final bytes = await _pixels(draw);
  return Float64List.fromList([
    for (var at = ofShadow ? 0 : 3; at < bytes.length; at += 4)
      bytes[at].toDouble(),
  ]);
}

double _worst(List<double> a, List<double> b) {
  var worst = 0.0;
  for (var at = 0; at < a.length; at++) {
    worst = math.max(worst, (a[at] - b[at]).abs());
  }
  return worst;
}

/// [image], 400 pixels wide, blurred by [sigma] pixels.
List<double> _blurred(List<double> image, double sigma) {
  final reach = (sigma * 4).ceil();
  final bell = [
    for (var i = -reach; i <= reach; i++)
      math.exp(-i * i / (2 * sigma * sigma)),
  ];
  final sum = bell.reduce((a, b) => a + b);
  List<double> along(List<double> image, int step, int stride) {
    final result = Float64List(image.length);
    for (var line = 0; line < 400; line++) {
      for (var at = 0; at < 400; at++) {
        final light = image[line * stride + at * step];
        if (light == 0) continue;
        for (var i = math.max(-reach, -at); i <= reach && at + i < 400; i++) {
          result[line * stride + (at + i) * step] +=
              light * bell[i + reach] / sum;
        }
      }
    }
    return result;
  }

  return along(along(image, 1, 400), 400, 1);
}

/// How much light [draw] leaves on an empty canvas, as a sum over pixels.
/// With [ofShadow] only what is drawn in [_shadowColor].
Future<double> _light(
  void Function(Flut5Engine e) draw, {
  bool ofShadow = false,
}) async {
  final bytes = await _pixels(draw);
  var sum = 0.0;
  for (var at = ofShadow ? 0 : 3; at < bytes.length; at += 4) {
    sum += bytes[at];
  }
  return sum;
}

/// What [draw] leaves on an empty canvas of 400 by 400 pixels, the origin at
/// (160, 200) and two pixels to the unit.
Future<Uint8List> _pixels(void Function(Flut5Engine e) draw) async {
  final e = Flut5Engine()
    ..angleMode = AngleMode.degrees
    ..noStroke()
    ..fill(_fillColor)
    ..translate(80, 100);
  draw(e);
  final recorder = ui.PictureRecorder();
  e.renderQueue.execute(Canvas(recorder)..scale(2));
  final picture = recorder.endRecording();
  final image = await picture.toImage(400, 400);
  final bytes = Uint8List.sublistView((await image.toByteData())!);
  image.dispose();
  picture.dispose();
  return bytes;
}
