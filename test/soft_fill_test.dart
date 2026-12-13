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

  group('What Impeller gets help with', () {
    setUp(() => Flut5SoftFill.debugImpeller = true);
    tearDown(() => Flut5SoftFill.debugImpeller = null);

    /// Whether the one shape [draw] queues blurs the way it is.
    bool asIs(void Function(Flut5Engine e) draw) {
      final e = Flut5Engine()..noStroke();
      draw(e);
      e.renderQueue.flushPending();
      return switch (e.renderQueue.items.last) {
        PathRenderItem(:final blursAsIs) => blursAsIs,
        EllipseRenderItem(:final blursAsIs) => blursAsIs,
        RectRenderItem(:final blursAsIs) => blursAsIs,
        CircleRenderItem() => true,
        final item => throw StateError('$item'),
      };
    }

    test('a blur that stays short of the middle is left to the engine', () {
      for (final shape in shapes.entries) {
        if (const {
          'pie',
          'chord',
          'open arc',
          'custom curve',
          'square',
          'explicit batch of one triangle',
        }.contains(shape.key)) {
          continue;
        }
        bool blurred(double radius, double size) => asIs((e) {
          e.blur(radius);
          shape.value(e, size);
        });
        bool shadowed(double radius, double size) => asIs((e) {
          e.shadow(0, 0, radius);
          shape.value(e, size);
        });
        final name = shape.key, even = name == 'circle' || name == 'card';
        expect(blurred(4, 100), isTrue, reason: name);
        expect(blurred(40, 100), even, reason: name);
        expect(shadowed(4, 100), isTrue, reason: name);
        expect(shadowed(60, 100), even, reason: name);
      }
    });

    test('several shapes in one path blur right by themselves', () {
      expect(
        asIs((e) {
          e.shadow(0, 0, 60);
          e.triangle(0, 0, 20, 0, 10, 20);
          e.triangle(40, 0, 60, 0, 50, 20);
        }),
        isTrue,
      );
    });

    test('a stretched canvas counts only while it lasts', () {
      bool after(void Function(Flut5Engine e) transform) => asIs((e) {
        e.blur(4);
        transform(e);
        e.triangle(-50, 40, 50, 40, 0, -50);
      });
      expect(after((e) => e.scale(2)), isTrue);
      expect(after((e) => e.scale(1, -1)), isTrue);
      expect(after((e) => e.rotate(30)), isTrue);
      expect(after((e) => e.scale(3, 1)), isFalse);
      expect(after((e) => e.shearX(20)), isFalse);
      expect(
        after(
          (e) => e
            ..push()
            ..scale(3, 1)
            ..circle(0, 0, 10)
            ..pop(),
        ),
        isTrue,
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
        isFalse,
      );
    });

    test('a circle alone under a soft shadow is drawn as one', () {
      Flut5RenderItem only(void Function(Flut5Engine e) draw) {
        final e = Flut5Engine()..noStroke();
        draw(e);
        e.renderQueue.flushPending();
        return e.renderQueue.items.single;
      }

      final circle = only(
        (e) => e
          ..shadow(0, 0, 9)
          ..circle(12.5, 30.25, 23.3),
      ) as CircleRenderItem;
      expect(circle.center.dx, closeTo(12.5, 1e-9));
      expect(circle.center.dy, closeTo(30.25, 1e-9));
      expect(circle.radius, closeTo(11.65, 1e-9));
      expect(circle.shadow, isNotNull);
      // Two share a path, and so does one whose shadow is hard.
      expect(
        only(
          (e) => e
            ..shadow(0, 0, 9)
            ..circle(10, 10, 5)
            ..circle(40, 10, 5),
        ),
        isA<PathRenderItem>(),
      );
      expect(
        only(
          (e) => e
            ..shadow(3, 3, 0)
            ..circle(10, 10, 5),
        ),
        isA<PathRenderItem>(),
      );
    });
  });

  group('The middle of a polygon', () {
    test('is as far from the nearest edge as it should be', () {
      double inset(List<double> pairs) => Flut5SoftFill.insetOf(
        pairs,
        pairs,
        pairs.length ~/ 2,
        firstY: 1,
        step: 2,
      );
      expect(inset([10, 10, 30, 10, 30, 30, 10, 30]), closeTo(10, 1e-9));
      // A triangle's centre of mass is a third of the way up.
      expect(inset([0, 0, 60, 0, 30, 30]), closeTo(10, 1e-9));
      // Either way round, and from any corner.
      expect(inset([30, 30, 60, 0, 0, 0]), closeTo(10, 1e-9));
      expect(inset([0, 0, 100, 0, 100, 6, 0, 6]), closeTo(3, 1e-9));
    });

    test('is 0 without an area', () {
      final xs = [0.0, 10.0, 20.0], ys = [0.0, 10.0, 20.0];
      expect(Flut5SoftFill.insetOf(xs, ys, 3), 0);
      expect(Flut5SoftFill.insetOf(xs, ys, 2), 0);
    });
  });
}

/// Impeller's own blurs of circles, squares and even cards are approximations
/// that lose up to a fifth of the light. Nothing here may add any.
final _closeToOne = inInclusiveRange(.78, 1.1);

const _fillColor = Color(0xFF0000FF);
const _shadowColor = Color(0xFFFF0000);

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
