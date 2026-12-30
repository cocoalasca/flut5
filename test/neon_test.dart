// `beginNeon()`/`endNeon()` make tubes of light of all strokes in between, each
// in its own colour and weight. However many there are, the group takes two
// blurs at most.
@TestOn('vm')
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_blur_joins.dart';
import 'package:flut5/core/render/flut5_blur_parts.dart';
import 'package:flut5/core/render/flut5_mesh_paints.dart';
import 'package:flut5/core/render/flut5_neon_look.dart';
import 'package:flut5/core/render/flut5_scope_passes.dart';
import 'package:flut5/core/render/flut5_shape_mesh.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Scene = void Function(Flut5Engine e);

const _size = 160;
const Color _pink = Color(0xFFFF2060);
const Color _cyan = Color(0xFF20C0FF);
const Color _navy = Color(0xFF202060);

final bool _isImpeller = ui.ImageFilter.isShaderFilterSupported;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    Flut5Shaders.debugLoadsShapes = true;
    return Flut5Shaders.load();
  });
  tearDownAll(() => Flut5Shaders.debugLoadsShapes = null);
  tearDown(() {
    Flut5RenderQueue.debugWebBatching = null;
    Flut5ShapeMesh.debugIsUsed = null;
    Flut5ScopePasses.debugUsesLayers = null;
    Flut5BlurParts.debugIsUsed = true;
    Flut5BlurJoins.debugIsUsed = true;
  });

  void standInForBrowser() {
    Flut5RenderQueue.debugWebBatching = true;
    Flut5ShapeMesh.debugIsUsed = true;
    Flut5ScopePasses.debugUsesLayers = true;
  }

  group('The look', () {
    test(
      'a tube is almost white in the middle and coloured around it',
      () async {
        final picture = await _Picture.of(
          (e) => e
            ..beginNeon()
            ..stroke(_pink)
            ..strokeWeight(12)
            ..line(20, 80, 140, 80)
            ..endNeon(),
        );
        final middle = picture.at(80, 80), edge = picture.at(80, 74.5);
        final light = picture.at(80, 68), far = picture.at(80, 30);
        expect(middle.g, greaterThan(.8));
        expect(middle.g, lessThan(1), reason: 'some of the colour is left');
        expect(edge.g, lessThan(middle.g - .2));
        expect(light.r, greaterThan(.25));
        expect(light.g, lessThan(light.r / 2), reason: 'light has the colour');
        expect(far.r, lessThan(.02));
      },
    );

    test('brightness goes from the colour to white', () async {
      Future<double> green(double brightness) async => (await _Picture.of(
        (e) => e
          ..beginNeon(brightness: brightness)
          ..stroke(_pink)
          ..strokeWeight(12)
          ..line(20, 80, 140, 80)
          ..endNeon(),
      )).at(80, 80).g;
      expect(await green(0), closeTo(_pink.g, .02));
      expect(await green(.5), closeTo((_pink.g + 1) / 2, .06));
      expect(await green(1), greaterThan(.94));
    });

    test('blur is how far the light reaches, spread how full it is', () async {
      Future<double> red(double blur, double spread, double distance) async =>
          (await _Picture.of(
            (e) => e
              ..beginNeon(blur: blur, spread: spread)
              ..stroke(_pink)
              ..strokeWeight(6)
              ..line(20, 80, 140, 80)
              ..endNeon(),
          )).at(80, 80 - distance).r;
      expect(await red(12, 2, 24), greaterThan(await red(5, 2, 24) + .01));
      expect(await red(8, 6, 14), greaterThan(await red(8, 1, 14) + .1));
      // Without a blur the light ends at once.
      expect(await red(0, 5, 7), closeTo(_pink.r, .02));
      expect(await red(0, 5, 10), closeTo(0, .02));
    });

    test('every shape keeps its colour and weight', () async {
      final picture = await _Picture.of(
        (e) => e
          ..beginNeon(blur: 4)
          ..stroke(_pink)
          ..strokeWeight(14)
          ..line(20, 40, 140, 40)
          ..stroke(_cyan)
          ..strokeWeight(3)
          ..line(20, 120, 140, 120)
          ..endNeon(),
      );
      expect(picture.at(80, 35).r, greaterThan(.9));
      expect(picture.at(80, 115).r, lessThan(.4));
      final pink = picture.at(80, 29.5), cyan = picture.at(80, 115.5);
      expect(pink.r, greaterThan(pink.b));
      expect(cyan.b, greaterThan(cyan.r * 2));
    });

    test('light lies over fills, also over later ones', () async {
      final picture = await _Picture.of(
        (e) => e
          ..beginNeon()
          ..stroke(_pink)
          ..strokeWeight(10)
          ..line(20, 80, 140, 80)
          ..noStroke()
          ..fill(_navy)
          ..rect(60, 40, 40, 80)
          ..endNeon(),
      );
      expect(picture.at(80, 80).g, greaterThan(.7));
      expect(picture.at(80, 71).r, greaterThan(_navy.r + .3));
      expect(picture.at(80, 42).b, closeTo(_navy.b, .05));
    });

    test('scale() around the group makes the light larger', () async {
      final small = await _Picture.of(
        (e) => e
          ..beginNeon(blur: 10, spread: 4)
          ..stroke(_pink)
          ..strokeWeight(8)
          ..line(20, 80, 140, 80)
          ..endNeon(),
      );
      final scaled = await _Picture.of(
        (e) => e
          ..push()
          ..scale(2)
          ..beginNeon(blur: 5, spread: 2)
          ..stroke(_pink)
          ..strokeWeight(4)
          ..line(10, 40, 70, 40)
          ..endNeon()
          ..pop(),
      );
      expect(scaled.differenceTo(small), lessThan(12));
    });

    test('scale() in the group leaves the light as it is', () async {
      final plain = await _Picture.of(
        (e) => e
          ..beginNeon()
          ..stroke(_pink)
          ..strokeWeight(8)
          ..circle(80, 80, 80)
          ..endNeon(),
      );
      final scaled = await _Picture.of(
        (e) => e
          ..beginNeon()
          ..stroke(_pink)
          ..strokeWeight(2)
          ..translate(80, 80)
          ..scale(4)
          ..circle(0, 0, 20)
          ..endNeon(),
      );
      expect(scaled.differenceTo(plain), lessThan(12));
    });

    test('a group in another one goes by its own settings', () async {
      Future<_Picture> inner(void Function(Flut5Engine e) around) =>
          _Picture.of(around);
      void ring(Flut5Engine e) => e
        ..beginNeon(blur: 3, spread: 1)
        ..stroke(_cyan)
        ..strokeWeight(8)
        ..circle(80, 80, 80)
        ..endNeon();
      final alone = await inner(ring);
      final nested = await inner((e) {
        e.beginNeon(blur: 20);
        ring(e);
        e.endNeon();
      });
      expect(nested.differenceTo(alone), lessThan(14));
    });
  });

  group('What a group is drawn with', () {
    List<String> kinds(_Scene scene) => _namesOf(_drawn(scene));
    int blurs(List<String> names) =>
        names.where((name) => name == 'BlurBegin').length;

    test('two layers for hundreds of tubes, which stay batches', () {
      final names = kinds((e) {
        e
          ..beginNeon()
          ..strokeWeight(3)
          ..stroke(_pink);
        for (var i = 0; i < 300; i++) {
          e.line(i % 20 * 8, i ~/ 20 * 10, i % 20 * 8 + 5, i ~/ 20 * 10 + 5);
        }
        e.endNeon();
      });
      expect(blurs(names), 2);
      expect(names.length, lessThan(12));
    });

    test('no layer for a few plain shapes', () {
      final names = kinds(
        (e) => e
          ..beginNeon()
          ..stroke(_pink)
          ..circle(40, 40, 30)
          ..stroke(_cyan)
          ..circle(110, 110, 30)
          ..endNeon(),
      );
      expect(names, contains('Blur'));
      expect(blurs(names), 0);
    });

    test('nothing but the fills without a stroke', () {
      final names = kinds(
        (e) => e
          ..beginNeon()
          ..noStroke()
          ..fill(_navy)
          ..rect(20, 20, 40, 40)
          ..endNeon(),
      );
      expect(blurs(names), 0);
      expect(names.where((name) => name != 'Transform'), hasLength(1));
    });

    test('no markers if all settings are 0', () {
      final queue = _drawn(
        (e) => e
          ..beginNeon(blur: 0, spread: -3, brightness: double.nan)
          ..stroke(_pink)
          ..circle(40, 40, 30)
          ..endNeon(),
      );
      expect(
        _namesOf(queue).where((name) => name != 'Transform'),
        hasLength(1),
      );
    });

    test('in a browser groups side by side share their layers', () async {
      standInForBrowser();
      void scene(Flut5Engine e) {
        for (final (x, y) in [(35.0, 35.0), (125.0, 35.0), (35.0, 125.0)]) {
          e
            ..beginNeon(blur: 4)
            ..stroke(_pink)
            ..strokeWeight(4)
            ..arc(x, y, 24, 24, 0, 4)
            ..endNeon();
        }
      }

      expect(blurs(kinds(scene)), lessThanOrEqualTo(2));
      final joined = await _Picture.of(scene);
      Flut5BlurJoins.debugIsUsed = false;
      expect(blurs(kinds(scene)), greaterThanOrEqualTo(3));
      expect(joined.differenceTo(await _Picture.of(scene)), lessThan(6));
    }, skip: _isImpeller ? 'Browsers draw with Skia' : null);

    test('a group that meets what is between does not move', () async {
      standInForBrowser();
      void scene(Flut5Engine e) {
        for (final (x, color) in [
          (50.0, _pink),
          (80.0, _cyan),
          (110.0, _pink),
        ]) {
          e
            ..beginNeon(blur: 4)
            ..stroke(color)
            ..strokeWeight(6)
            ..arc(x, 80, 50, 50, 0, 4)
            ..endNeon();
        }
      }

      final joined = await _Picture.of(scene);
      Flut5BlurJoins.debugIsUsed = false;
      expect(joined.differenceTo(await _Picture.of(scene)), lessThan(4));
    }, skip: _isImpeller ? 'Browsers draw with Skia' : null);
  });

  group('The same picture on every way', () {
    final scenes = <String, _Scene>{
      'rings, frames and lines of all sizes': (e) => e
        ..stroke(_pink)
        ..strokeWeight(9)
        ..circle(45, 45, 60)
        ..stroke(_cyan)
        ..strokeWeight(3)
        ..rect(90, 20, 50, 40)
        ..rect(20, 95, 50, 40, 12)
        ..stroke(const Color(0xFFFFE020))
        ..strokeWeight(5)
        ..line(90, 90, 140, 140)
        ..ellipse(115, 110, 60, 40),
      'outlines without a hole': (e) => e
        ..stroke(_pink)
        ..strokeWeight(5)
        ..circle(40, 40, 9)
        ..rect(80, 30, 9, 30)
        ..rect(110, 30, 12, 12, 4)
        ..ellipse(40, 110, 20, 11)
        ..triangle(80, 120, 95, 95, 110, 120),
      'fills and points': (e) {
        e
          ..noStroke()
          ..fill(_navy)
          ..circle(80, 80, 90)
          ..stroke(_cyan)
          ..strokeWeight(10);
        for (var i = 0; i < 8; i++) {
          e.point(20 + i * 17, 80 + 40 * math.sin(i));
        }
        e
          ..noStroke()
          ..fill(_pink)
          ..circle(130, 130, 10);
      },
      'see-through': (e) => e
        ..stroke(const Color(0x80FF2060))
        ..strokeWeight(10)
        ..circle(60, 80, 70)
        ..circle(100, 80, 70),
      'turned and clipped': (e) => e
        ..push()
        ..translate(80, 80)
        ..rotate(.5)
        ..stroke(_pink)
        ..strokeWeight(6)
        ..rect(-40, -30, 80, 60)
        ..pop()
        ..push()
        ..clipRect(0, 0, 80, 160)
        ..stroke(_cyan)
        ..circle(80, 80, 120)
        ..pop(),
    };
    for (final MapEntry(:key, :value) in scenes.entries) {
      test(key, () async {
        void scene(Flut5Engine e) {
          e.beginNeon();
          value(e);
          e.endNeon();
        }

        Flut5BlurParts.debugIsUsed = false;
        final layers = await _Picture.of(scene);
        Flut5BlurParts.debugIsUsed = true;
        final shader = await _Picture.of(scene);
        expect(shader.averageDifferenceTo(layers), lessThan(2.5));
        if (_isImpeller) return;
        standInForBrowser();
        final browser = await _Picture.of(scene, isBrowser: true);
        expect(browser.averageDifferenceTo(layers), lessThan(1.5));
        expect(browser.boxDifferenceTo(layers), lessThan(30));
      });
    }

    test('in a browser that is one of marks and meshes', () {
      standInForBrowser();
      final queue = _queueOf(
        (e) => e
          ..beginNeon()
          ..stroke(_pink)
          ..strokeWeight(9)
          ..circle(80, 80, 60)
          ..endNeon(),
        isBrowser: true,
      );
      final canvas = _RecordingCanvas();
      queue.execute(canvas);
      expect(_namesOf(queue), contains('Marks'));
      expect(canvas.calls, contains(#drawVertices));
      expect(canvas.calls, isNot(contains(#drawCircle)));
    }, skip: _isImpeller ? 'Browsers draw with Skia' : null);

    test('drawn twice', () async {
      final queue = _queueOf(scenes.values.first, wraps: true);
      final first = await _Picture.ofQueue(queue);
      final second = await _Picture.ofQueue(queue);
      expect(second.differenceTo(first), 0);
    });
  });

  group('Turned, stretched and mirrored', () {
    void draw(Flut5Engine e) => e
      ..stroke(_pink)
      ..strokeWeight(6)
      ..rect(-44, -30, 50, 36)
      ..triangle(10, 36, 46, 30, 30, 4)
      ..stroke(_cyan)
      ..strokeWeight(4)
      ..ellipse(24, -22, 40, 22)
      ..line(-46, 40, -4, 26)
      ..stroke(const Color(0x8020C0FF))
      ..strokeWeight(5)
      ..circle(-20, 20, 24);
    void letters(Flut5Engine e) => e
      ..stroke(_pink)
      ..strokeWeight(5)
      ..textSize(44)
      ..text('Neon', -46, -20);
    final transforms = <String, _Scene>{
      'turned': (e) => e.rotate(.6),
      'larger': (e) => e.scale(1.4),
      'smaller': (e) => e.scale(.5),
      'turned and larger': (e) => e
        ..rotate(-1.1)
        ..scale(1.3),
      'stretched': (e) => e.scale(1.5, .6),
      'turned and stretched': (e) => e
        ..rotate(.5)
        ..scale(1.4, .6),
      'mirrored': (e) => e.scale(-1, 1),
      'slanted along x': (e) => e.shearX(.4),
      'slanted along y': (e) => e.shearY(-.4),
    };

    void placed(
      Flut5Engine e,
      _Scene transform,
      _Scene shapes, {
      required bool isAround,
    }) {
      e.push();
      if (!isAround) e.beginNeon(blur: 6);
      e.translate(80, 80);
      transform(e);
      if (isAround) e.beginNeon(blur: 6);
      shapes(e);
      if (isAround) e.endNeon();
      if (isAround) {
        e.pop();
      } else {
        e
          ..pop()
          ..endNeon();
      }
    }

    for (final MapEntry(key: name, value: transform) in transforms.entries) {
      for (final isAround in [true, false]) {
        for (final (what, shapes) in [('shapes', draw), ('letters', letters)]) {
          final where = isAround ? 'with the group' : 'in the group';
          test('$what $name $where are the same on every way', () async {
            void scene(Flut5Engine e) =>
                placed(e, transform, shapes, isAround: isAround);
            Flut5BlurParts.debugIsUsed = false;
            final layers = await _Picture.of(scene);
            Flut5BlurParts.debugIsUsed = true;
            final parts = await _Picture.of(scene);
            expect(layers.count((color) => color.b > .3), greaterThan(100));
            // As far apart as the ways are without a transform.
            expect(
              parts.boxDifferenceTo(layers),
              lessThan(_isImpeller ? 36 : 30),
            );
            if (_isImpeller) return;
            standInForBrowser();
            final browser = await _Picture.of(scene, isBrowser: true);
            expect(browser.boxDifferenceTo(layers), lessThan(30));
          });
        }
      }
    }

    test('are what the same shapes are at those places', () async {
      Offset turned(double x, double y) => Offset(
        80 + x * math.cos(.6) - y * math.sin(.6),
        80 + x * math.sin(.6) + y * math.cos(.6),
      );
      Offset mirrored(double x, double y) => Offset(80 - x, 80 + y);
      for (final (transform, place) in [
        ('turned', turned),
        ('mirrored', mirrored),
      ]) {
        final a = place(-40, -30), b = place(44, -10), c = place(-10, 40);
        final expected = await _Picture.of(
          (e) => e
            ..beginNeon(blur: 6)
            ..stroke(_pink)
            ..strokeWeight(6)
            ..triangle(a.dx, a.dy, b.dx, b.dy, c.dx, c.dy)
            ..endNeon(),
        );
        for (final isAround in [true, false]) {
          final actual = await _Picture.of(
            (e) => placed(
              e,
              transforms[transform]!,
              (e) => e
                ..stroke(_pink)
                ..strokeWeight(6)
                ..triangle(-40, -30, 44, -10, -10, 40),
              isAround: isAround,
            ),
          );
          expect(actual.boxDifferenceTo(expected), lessThan(9));
        }
      }
    });

    test('are the same in a browser if there are many', () async {
      void scene(Flut5Engine e) {
        e.beginNeon(blur: 4, spread: 1);
        for (var i = 0; i < 100; i++) {
          e
            ..push()
            ..translate(24 + i % 10 * 13, 24 + i ~/ 10 * 13)
            ..rotate(i * .37)
            ..scale(.6 + i % 4 * .3, i.isEven ? 1 : .7)
            ..stroke(i % 3 == 0 ? _pink : _cyan)
            ..strokeWeight(1 + i % 3 * .5);
          i % 4 == 0 ? e.ellipse(0, 0, 9, 5) : e.rect(-4, -3, 8, 6);
          e.pop();
        }
        e.endNeon();
      }

      final expected = await _Picture.of(scene);
      standInForBrowser();
      final browser = await _Picture.of(scene, isBrowser: true);
      expect(browser.boxDifferenceTo(expected), lessThan(16));
    }, skip: _isImpeller ? 'Browsers draw with Skia' : null);
  });

  group('See-through strokes', () {
    const color = Color(0x4DFF2060);
    void ring(Flut5Engine e) => e
      ..beginNeon(blur: 0, spread: 0)
      ..stroke(color)
      ..strokeWeight(20)
      ..circle(80, 80, 80)
      ..endNeon();

    Future<void> staySeeThrough({required bool isBrowser}) async {
      final alone = await _Picture.of(
        ring,
        isBrowser: isBrowser,
        background: null,
      );
      final middle = alone.at(120, 80);
      expect(middle.a, closeTo(color.a, .02));
      expect(middle.g, closeTo(color.a * .93, .06));
      final inLayer = await _Picture.of(
        (e) {
          e.beginBlur(.3);
          ring(e);
          e.endBlur();
        },
        isBrowser: isBrowser,
        background: const Color(0xFFFFFFFF),
      );
      expect(inLayer.at(120, 80).g, greaterThan(.92));
    }

    test('stay as see-through as they are', () async {
      await staySeeThrough(isBrowser: false);
    });

    test('stay so in a browser', () async {
      standInForBrowser();
      await staySeeThrough(isBrowser: true);
      final queue = _queueOf(ring, isBrowser: true);
      final canvas = _RecordingCanvas();
      queue.execute(canvas);
      expect(canvas.paints, contains(same(Flut5MeshPaints.ofLight)));
    }, skip: _isImpeller ? 'Browsers draw with Skia' : null);

    test('that are added up stay so too', () async {
      final picture = await _Picture.of((e) {
        e.blendMode(ADD);
        ring(e);
      }, background: null);
      expect(picture.at(120, 80).a, closeTo(color.a, .02));
    });

    test('with a gradient are white only where that is there', () async {
      final picture = await _Picture.of(
        (e) => e
          ..beginNeon(blur: 0, spread: 0)
          ..stroke(const LinearGradient(colors: [_pink, Color(0x00FF2060)]))
          ..strokeWeight(20)
          ..line(20, 80, 140, 80)
          ..endNeon(),
      );
      expect(picture.at(26, 80).g, greaterThan(.7));
      expect(picture.at(138, 80).g, lessThan(.12));
    });
  });

  group('Light', () {
    double red(_Picture picture, double x, double y) => picture.at(x, y).r;

    test('does not jump at a flat end', () async {
      Future<double> beyond(double weight) async => red(
        await _Picture.of(
          (e) => e
            ..beginNeon()
            ..stroke(_pink)
            ..strokeCap(StrokeCap.butt)
            ..strokeWeight(weight)
            ..line(40, 80, 120, 80)
            ..endNeon(),
        ),
        122,
        80,
      );
      expect(await beyond(4.01), closeTo(await beyond(3.99), .01));
      expect(await beyond(4), greaterThan(.15));
    });

    test('has the same corners for every rect', () async {
      final picture = await _Picture.of((e) {
        e
          ..beginNeon(blur: 2, spread: 6)
          ..stroke(_pink)
          ..strokeWeight(3);
        for (var i = 0; i < 12; i++) {
          e.rect(15.0 + i % 4 * 38, 25.0 + i ~/ 4 * 45, 16, 16);
        }
        e.endNeon();
      });
      final corners = [
        for (var i = 0; i < 12; i++)
          red(picture, 15.0 + i % 4 * 38 - 6, 25.0 + i ~/ 4 * 45 - 6),
      ];
      expect(
        corners.reduce(math.max) - corners.reduce(math.min),
        lessThan(.06),
      );
    });

    for (final (name, draw) in <(String, _Scene)>[
      (
        'of rounded rects is round',
        (e) {
          e.stroke(const Color(0xFF40FF60));
          for (var i = 0; i < 12; i++) {
            e
              ..strokeWeight(3.0 + i % 4)
              ..rect(12.0 + i % 3 * 50, 14.0 + i ~/ 3 * 38, 34, 22, 5);
          }
        },
      ),
      (
        'goes in the order of the shapes',
        (e) => e
          ..strokeWeight(4)
          ..stroke(_cyan)
          ..triangle(60, 110, 80, 50, 100, 110)
          ..stroke(_pink)
          ..circle(80, 100, 40)
          ..rect(40, 40, 40, 20, 3)
          ..stroke(_cyan)
          ..line(30, 60, 90, 60),
      ),
      (
        'of flat and small ellipses',
        (e) {
          e.stroke(_pink);
          for (var i = 0; i < 9; i++) {
            e
              ..strokeWeight(1.0 + i % 3)
              ..ellipse(30.0 + i % 3 * 50, 25.0 + i * 13, 40, 6.0 + i)
              ..circle(20.0 + i * 14, 150, 1.0 + i);
          }
        },
      ),
      (
        'of a polygon that is drawn again after an open shape',
        (e) => e
          ..strokeWeight(5)
          ..fill(_navy)
          ..stroke(_pink)
          ..quad(20, 60, 140, 65, 130, 140, 30, 135)
          ..stroke(_cyan)
          ..beginShape()
          ..vertex(40, 20)
          ..vertex(120, 20)
          ..vertex(80, 40)
          ..vertex(120, 110)
          ..vertex(40, 110)
          ..endShape(),
      ),
    ]) {
      test(name, () async {
        void scene(Flut5Engine e) {
          e.beginNeon(blur: 6, spread: 5);
          draw(e);
          e.endNeon();
        }

        final native = await _Picture.of(scene);
        standInForBrowser();
        final browser = await _Picture.of(scene, isBrowser: true);
        expect(browser.boxDifferenceTo(native), lessThan(30));
      }, skip: _isImpeller ? 'Browsers draw with Skia' : null);
    }

    test('of a small circle has no hole', () async {
      final picture = await _Picture.of(
        (e) => e
          ..beginNeon(blur: 0, spread: 8, brightness: 0)
          ..stroke(_pink)
          ..strokeWeight(1)
          ..circle(80, 80, 8)
          ..endNeon(),
      );
      expect(red(picture, 80, 80), closeTo(1, .02));
    });

    test('reaches into a scroll container from outside of it', () {
      final e = _engine()
        ..beginNeon(spread: 20)
        ..stroke(_pink)
        ..strokeWeight(2);
      final queue = e.renderQueue..flushPending();
      final start = queue.items.length;
      e
        ..circle(-15, 80, 10)
        ..circle(-80, 80, 10);
      queue
        ..flushPending()
        ..cullOutside(start, const Rect.fromLTWH(0, 0, 160, 160));
      expect(queue.items.length, start + 1);
      e.endNeon();
    });
  });

  group('Letters', () {
    void sign(
      Flut5Engine e, {
      Object color = _pink,
      double weight = 10,
      bool isStatic = false,
    }) {
      e
        ..textSize(90)
        ..beginNeon()
        ..stroke(color)
        ..strokeWeight(weight);
      isStatic ? e.textStatic('H', 40, 30) : e.text('H', 40, 30);
      e.endNeon();
    }

    test('take one image for their light, their tube and its white', () {
      final cache = Flut5TextCache.instance..clear();
      _drawn(sign);
      expect(cache.debugEntryCounts['textures'], lessThanOrEqualTo(3));
    });

    test('are white in the middle in any colour', () async {
      Future<_Picture> of(Object color, {bool isStatic = false}) =>
          _Picture.of((e) => sign(e, color: color, isStatic: isStatic));
      final plain = await of(_pink);
      final whites = plain.count((color) => color.g > .8);
      expect(whites, greaterThan(200));
      const gradient = LinearGradient(colors: [_pink, _pink]);
      for (final other in [
        await of(_pink, isStatic: true),
        await of(gradient),
        await of(gradient, isStatic: true),
      ]) {
        final count = other.count((color) => color.g > .8);
        expect(count, closeTo(whites, whites * .15));
      }
      final faint = await of(const Color(0x80FF2060));
      expect(faint.count((color) => color.g > .4), greaterThan(200));
      expect(faint.count((color) => color.g > .8), 0);
    });

    test('look the same while their size changes', () async {
      final cache = Flut5TextCache.instance;
      final still = await _Picture.of(sign);
      for (var frame = 0; frame < 12; frame++) {
        _drawn((e) => sign(e, weight: 5 + frame * .37));
        cache.finishFrame();
      }
      expect(cache.stylesAreAnimating, isTrue);
      cache.clear();
      final moving = await _Picture.of((e) => sign(e, weight: 10.01));
      expect(moving.averageDifferenceTo(still), lessThan(1.5));
      expect(moving.boxDifferenceTo(still), lessThan(30));
    });
  });

  group('A group', () {
    test('has blur() rest and go on afterwards', () {
      final e = _engine()..blur(5);
      e.beginNeon();
      expect(e.renderQueue.activeBlur, 5);
      e
        ..stroke(_pink)
        ..circle(40, 40, 30)
        ..blur(3)
        ..circle(110, 40, 30);
      expect(e.renderQueue.items.map(_nameOf), isNot(contains('Blur')));
      e.endNeon();
      expect(e.renderQueue.activeBlur, 3);
      e.circle(80, 110, 30);
      expect(e.renderQueue.items.map(_nameOf).last, isNot('Circle'));
    });

    test('that an error left open does not keep blur() from working', () {
      final e = _engine()
        ..blur(5)
        ..beginNeon();
      e.renderQueue.clear();
      expect(e.renderQueue.activeBlur, 5);
      e
        ..noStroke()
        ..fill(_pink)
        ..circle(40, 40, 30);
      e.renderQueue.flushPending();
      expect(e.renderQueue.items, hasLength(1));
      e.noBlur();
      expect(e.renderQueue.activeBlur, 0);
    });

    test('keeps its transforms to itself', () {
      final names = _namesOf(
        _drawn((e) {
          e
            ..stroke(_pink)
            ..beginNeon()
            ..translate(1000, 0)
            ..endNeon()
            ..circle(40, 40, 30);
          e.renderQueue.flushPending();
          expect(e.renderQueue.items.last.bounds!.left, lessThan(100));
        }),
      );
      expect(names, isNot(contains('BlurBegin')));
    });

    test('cannot cross another scope or be used in a batch', () {
      final e = _engine()..beginNeon();
      expect(e.endBlur, throwsFlutterError);
      e
        ..beginBlur(3)
        ..stroke(_pink);
      expect(e.endNeon, throwsFlutterError);
      e
        ..endBlur()
        ..endNeon();
      expect(e.endNeon, throwsFlutterError);
      e.beginBatch();
      expect(e.beginNeon, throwsFlutterError);
      expect(e.endNeon, throwsFlutterError);
    });

    test('that is left open is drawn all the same', () async {
      void ring(Flut5Engine e) => e
        ..stroke(_pink)
        ..circle(80, 80, 60);
      final closed = await _Picture.of((e) {
        e.beginNeon();
        ring(e);
        e.endNeon();
      });
      final open = await _Picture.of((e) {
        e.beginNeon();
        ring(e);
      });
      expect(open.differenceTo(closed), 0);
    });
  });

  group('Tubes', () {
    test('take each of their steps once, together with the others', () {
      for (var rounds = 1; rounds <= 12; rounds++) {
        for (var count = 1; count <= rounds; count++) {
          final steps = Flut5NeonSteps.of(count * 2.5);
          expect(steps.count, count);
          final taken = [
            for (var round = 0; round < rounds; round++)
              if (steps.stepIn(round, rounds) case final step when step >= 0)
                step,
          ];
          expect(taken, [for (var step = 0; step < count; step++) step]);
        }
      }
    });

    test('get narrower and whiter', () {
      final steps = Flut5NeonSteps.of(100);
      expect(steps.widths.first, 1);
      for (var step = 1; step < steps.count; step++) {
        expect(steps.widths[step], lessThan(steps.widths[step - 1]));
        expect(steps.whites[step], greaterThan(steps.whites[step - 1]));
      }
      expect(steps.whites.last, inExclusiveRange(.95, 1));
    });
  });
}

Flut5Engine _engine() => Flut5Engine()
  ..environment = const SketchEnvironment().withSize(
    Size(_size.toDouble(), _size.toDouble()),
  )
  ..noFill();

Flut5RenderQueue _queueOf(
  _Scene scene, {
  bool wraps = false,
  bool isBrowser = false,
}) {
  final e = _engine();
  final queue = e.renderQueue
    ..pixelRatio = 1
    ..liesOnScreenPixels = isBrowser
    ..trailKeepsScreenPixels = isBrowser;
  // Shapes only become marks once a frame was drawn with meshes.
  for (var frame = 0; frame < (isBrowser ? 3 : 1); frame++) {
    if (frame > 0) {
      queue
        ..execute(Canvas(ui.PictureRecorder()))
        ..clear();
      e
        ..noFill()
        ..strokeWeight(1)
        ..strokeCap(StrokeCap.round)
        ..blendMode(BlendMode.srcOver);
    }
    if (isBrowser) _drawManyPoints(e);
    if (wraps) e.beginNeon();
    scene(e);
    if (wraps) e.endNeon();
  }
  return queue;
}

/// Enough for a frame to be worth a mesh, all in one corner.
void _drawManyPoints(Flut5Engine e) {
  for (var i = 0; i < 400; i++) {
    e
      ..stroke(Color(0xFF000000 | i & 1))
      ..point(1 + i % 3, 1 + i % 2);
  }
}

/// Notes what is called on it.
class _RecordingCanvas() implements Canvas {
  final List<Symbol> calls = [];
  final List<Object?> paints = [];

  @override
  Float64List getTransform() => Matrix4.identity().storage;

  @override
  int getSaveCount() => 1;

  @override
  void noSuchMethod(Invocation invocation) {
    calls.add(invocation.memberName);
    paints.addAll(invocation.positionalArguments.whereType<Paint>());
  }
}

Flut5RenderQueue _drawn(_Scene scene) =>
    _queueOf(scene)..execute(Canvas(ui.PictureRecorder()));

String _nameOf(Object item) =>
    '${item.runtimeType}'.replaceAll('RenderItem', '');

List<String> _namesOf(Flut5RenderQueue queue) => [
  for (final item in queue.items) _nameOf(item),
];

/// A frame, on black if nothing else is given.
class _Picture(final ByteData _bytes) {
  static const Color _black = Color(0xFF000000);

  static Future<_Picture> of(
    _Scene scene, {
    bool isBrowser = false,
    Color? background = _black,
  }) => ofQueue(_queueOf(scene, isBrowser: isBrowser), background: background);

  static Future<_Picture> ofQueue(
    Flut5RenderQueue queue, {
    Color? background = _black,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    if (background != null) canvas.drawColor(background, BlendMode.src);
    queue.execute(canvas);
    final image = await recorder.endRecording().toImage(_size, _size);
    return _Picture((await image.toByteData())!);
  }

  Color at(double x, double y) {
    final offset = (y.floor() * _size + x.floor()) * 4;
    return Color.fromARGB(
      _bytes.getUint8(offset + 3),
      _bytes.getUint8(offset),
      _bytes.getUint8(offset + 1),
      _bytes.getUint8(offset + 2),
    );
  }

  Iterable<int> _differences(_Picture other) sync* {
    for (var i = 0; i < _bytes.lengthInBytes; i++) {
      yield (_bytes.getUint8(i) - other._bytes.getUint8(i)).abs();
    }
  }

  int differenceTo(_Picture other) => _differences(other).reduce(math.max);

  /// How many pixels are [like] that.
  int count(bool Function(Color color) like) {
    var count = 0;
    for (var y = 0; y < _size; y++) {
      for (var x = 0; x < _size; x++) {
        if (like(at(x.toDouble(), y.toDouble()))) count++;
      }
    }
    return count;
  }

  /// The largest difference of squares of five pixels: more than an edge that is
  /// smoothed in another way makes.
  double boxDifferenceTo(_Picture other, {int side = 5}) {
    var worst = 0;
    for (var y = 0; y + side <= _size; y++) {
      for (var x = 0; x + side <= _size; x++) {
        for (var channel = 0; channel < 3; channel++) {
          var sum = 0;
          for (var i = 0; i < side * side; i++) {
            final pixel = (y + i ~/ side) * _size + x + i % side;
            final at = 4 * pixel + channel;
            sum += _bytes.getUint8(at) - other._bytes.getUint8(at);
          }
          worst = math.max(worst, sum.abs());
        }
      }
    }
    return worst / (side * side);
  }

  double averageDifferenceTo(_Picture other) =>
      _differences(other).reduce((a, b) => a + b) / _bytes.lengthInBytes;
}
