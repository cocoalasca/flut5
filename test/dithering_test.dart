import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_dither.dart';
import 'package:flut5/core/render/flut5_oklab.dart';
import 'package:flut5/core/render/flut5_palettes.dart';
import 'package:flut5/core/render/flut5_picture_images.dart';
import 'package:flut5/core/render/flut5_scope_passes.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _size = 160;
const _black = Color(0xFF000000);
const _white = Color(0xFFFFFFFF);
const _green = Color(0xFF9BBC0F);
const _gameBoy = [
  Color(0xFF0F380F),
  Color(0xFF306230),
  Color(0xFF8BAC0F),
  Color(0xFF9BBC0F),
];

/// The matrix of a Game Boy Camera: how many of 16 steps a pixel waits for.
const _matrix = [
  [0, 8, 2, 10],
  [12, 4, 14, 6],
  [3, 11, 1, 9],
  [15, 7, 13, 5],
];

double _cutAt(int column, int row) => (_matrix[row % 4][column % 4] + 0.5) / 16;

/// `beginDithering()`/`endDithering()` draw their scope with a pixel per block,
/// and make each of them one of a few colours in a 4x4 pattern.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(Flut5Shaders.load);
  tearDown(() {
    debugPictureImagesResize = null;
    Flut5ScopePasses.debugUsesLayers = null;
  });

  Flut5Engine engine() => Flut5Engine()
    ..environment = const SketchEnvironment().withSize(
      Size(_size.toDouble(), _size.toDouble()),
    )
    ..noStroke();

  Future<_Picture> dithered(
    void Function(Flut5Engine e) draw, {
    Object ink = _black,
    double resolution = 4,
    int? levels,
    double threshold = 0.5,
    List<Object>? palette,
  }) {
    final e = engine()..fill(ink);
    e.beginDithering(
      resolution: resolution,
      levels: levels,
      threshold: threshold,
      palette: palette,
    );
    draw(e);
    e.endDithering();
    return _Picture.of(e);
  }

  void drawTones(Flut5Engine e) =>
      e.background(const LinearGradient(colors: [_black, _white]));

  test('the shader loaded', () => expect(Flut5Shaders.dither, isNotNull));

  group('Queue', () {
    List<Type> kinds(Flut5Engine e) {
      e.renderQueue.flushPending();
      return [for (final item in e.renderQueue.items) item.runtimeType];
    }

    test('shapes in the scope still batch', () {
      final e = engine()..fill(_green);
      e.beginDithering();
      e.rect(20, 0, 10, 10);
      e.rect(40, 0, 10, 10);
      e.endDithering();
      expect(kinds(e), [
        PixelateBeginRenderItem,
        PathRenderItem,
        PixelateEndRenderItem,
      ]);
    });

    test('the scope keeps its transforms to itself', () {
      final e = engine();
      e.beginDithering();
      e.push();
      e.translate(50, 0);
      e.endDithering();
      e.rect(0, 0, 10, 10);
      e.renderQueue.flushPending();
      expect(
        e.renderQueue.items.last.bounds,
        const Rect.fromLTWH(0, 0, 10, 10),
      );
    });

    test('blocks below a pixel queue what push() and pop() do', () {
      final plain = engine()
        ..push()
        ..rect(0, 0, 10, 10)
        ..pop();
      for (final size in [0.0, 0.5, -4.0, double.nan, double.infinity]) {
        final e = engine()..beginDithering(resolution: size);
        e.rect(0, 0, 10, 10);
        e.endDithering();
        expect(kinds(e), kinds(plain), reason: '$size');
      }
    });

    test('misuse throws and names the scope that is open', () {
      expect(engine().endDithering, throwsFlutterError);
      expect((engine()..beginBatch()).beginDithering, throwsFlutterError);
      expect(
        () => engine().beginDithering(palette: ['no colour']),
        throwsArgumentError,
      );
      Matcher names(String name) => throwsA(
        isA<FlutterError>().having((e) => '$e', 'text', contains(name)),
      );
      expect((engine()..beginDithering()).endPixelate, names('endDithering()'));
      expect((engine()..beginDithering()).endBlur, names('endDithering()'));
      expect((engine()..beginPixelate(4)).endDithering, names('endPixelate()'));
    });

    test('a scope left open is still drawn', () async {
      final e = engine()..fill(_green);
      e.beginDithering();
      e.rect(40, 40, 40, 40);
      expect((await _Picture.of(e)).at(60, 60), _packed(_green));
    });
  });

  group('Pattern', () {
    test('is flat blocks on a grid at the canvas origin', () async {
      final e = engine()
        ..fill(_green)
        ..translate(3, 7);
      e.beginDithering(resolution: 8);
      e.circle(70, 70, 100);
      e.endDithering();
      final picture = await _Picture.of(e);
      for (var y = 0; y < _size; y++) {
        for (var x = 0; x < _size; x++) {
          expect(picture.at(x, y), picture.at(x ~/ 8 * 8, y ~/ 8 * 8));
        }
      }
    });

    test('makes greys of black and white as the reference does', () async {
      for (final threshold in [0.2, 0.5, 0.8]) {
        for (final palette in [
          null,
          const [_black, _white],
          const [_white, _black],
        ]) {
          final picture = await dithered(
            (e) {
              for (var i = 0; i < 16; i++) {
                e.fill(i * 17);
                e.rect(i % 4 * 40, i ~/ 4 * 40, 40, 40);
              }
            },
            ink: _black,
            levels: 2,
            threshold: threshold,
            palette: palette,
          );
          for (var row = 0; row < 40; row++) {
            for (var column = 0; column < 40; column++) {
              final grey = (row ~/ 10 * 4 + column ~/ 10) * 17;
              final tone = Flut5Oklab.of(Color.fromARGB(255, grey, grey, grey));
              final share = _weighed(tone.lightness, threshold);
              final cut = _cutAt(column, row);
              // Float32 may see a near-tie the other way.
              if ((share - cut).abs() < 1e-3) continue;
              expect(
                picture.block(column, row, 4),
                _packed(share > cut ? _white : _black),
                reason: 'grey $grey at $column, $row, $threshold, $palette',
              );
            }
          }
        }
      }
    });

    test('gives see-through shapes as many pixels as they cover', () async {
      for (final alpha in [0, 40, 128, 200, 255]) {
        final picture = await dithered((e) {
          e.fill(_green.withAlpha(alpha));
          e.rect(0, 0, 160, 160);
        }, ink: _green);
        for (var row = 0; row < 40; row++) {
          for (var column = 0; column < 40; column++) {
            expect(
              picture.block(column, row, 4),
              alpha / 255 > _cutAt(column, row) ? _packed(_green) : 0,
              reason: 'alpha $alpha at $column, $row',
            );
          }
        }
      }
    });

    test('mixes see-through colours in the same shares', () async {
      // Half of the pixels are drawn, and half of those are white.
      final halfway = _greyOf(0.5);
      final picture = await dithered((e) {
        e.fill(halfway.withAlpha(128));
        e.rect(0, 0, 160, 160);
      }, palette: const [_black, _white]);
      final counts = picture.counts(blockSize: 4);
      expect(counts[0], 800);
      expect(counts[_packed(_white)], closeTo(400, 100));
      expect(counts[_packed(_black)], closeTo(400, 100));
    });

    test('stays where it is when a shape moves', () async {
      // The scope covers just its contents, which start at any block.
      final everywhere = await dithered(drawTones);
      for (final (x, y) in const [(20.0, 36.0), (24.0, 40.0), (52.0, 68.0)]) {
        final part = await dithered((e) {
          e.fill(
            const LinearGradient(colors: [_black, _white]),
            0,
            0,
            160,
            160,
          );
          e.rect(x, y, 60, 60);
        }, ink: _black);
        for (var dy = 2; dy < 60; dy += 4) {
          for (var dx = 2; dx < 60; dx += 4) {
            final column = x.toInt() + dx, row = y.toInt() + dy;
            expect(part.at(column, row), everywhere.at(column, row));
          }
        }
      }
    });

    test('is the same in a layer and on larger images', () async {
      Future<_Picture> drawn() async {
        final e = engine()..fill(_green);
        for (final (x, y, side) in const [
          (4.0, 8.0, 100.0),
          (60.0, 64.0, 32.0),
          (100.0, 20.0, 90.0),
        ]) {
          e.beginDithering();
          e.fill(const LinearGradient(colors: [_black, _green]), x, y, side, 1);
          e.rect(x, y, side, side);
          e.endDithering();
        }
        return _Picture.of(e);
      }

      final plain = await drawn();
      debugPictureImagesResize = true;
      expect((await drawn()).bytes, plain.bytes);
      expect((await drawn()).bytes, plain.bytes);
      Flut5ScopePasses.debugUsesLayers = true;
      expect((await drawn()).bytes, plain.bytes);
    });
  });

  group('Shades', () {
    test('there are four, and the fill is one of them', () async {
      for (final ink in const [_green, Colors.red, Colors.blue, _black]) {
        final picture = await dithered(drawTones, ink: ink);
        final colours = picture.counts().keys.toSet();
        expect(colours, hasLength(4), reason: '$ink');
        expect(colours, contains(_packed(ink)), reason: '$ink');
      }
    });

    test('as many as asked for, from 2 to 16', () async {
      for (final (levels, count) in const [
        (-1, 2),
        (1, 2),
        (2, 2),
        (3, 3),
        (7, 7),
        (16, 16),
        (99, 16),
      ]) {
        final picture = await dithered(
          drawTones,
          ink: _black,
          resolution: 1,
          levels: levels,
        );
        expect(picture.counts(), hasLength(count), reason: '$levels');
      }
    });

    test('go from dark to light', () {
      for (final ink in [
        for (var hue = 0; hue < 360; hue += 15)
          for (final value in [0.05, 0.3, 0.7, 1.0])
            HSVColor.fromAHSV(1, hue.toDouble(), 0.9, value).toColor(),
        _black,
        _white,
        const Color(0xFF808080),
      ]) {
        for (var count = 2; count <= Flut5Shades.most; count++) {
          final shades = Flut5Shades.of(ink, count);
          expect(shades.colors, hasLength(count));
          expect(shades.colors[shades.inkIndex], ink);
          for (var i = 1; i < count; i++) {
            expect(
              Flut5Oklab.of(shades.colors[i]).lightness,
              greaterThan(Flut5Oklab.of(shades.colors[i - 1]).lightness),
              reason: '$ink, $i of $count',
            );
          }
        }
      }
    });

    test('black and white can be told from the fill', () async {
      for (final ink in const [
        _green,
        Colors.red,
        Colors.blue,
        Color(0xFFFFFF00),
        Color(0xFFFFE0E0),
        Color(0xFF000033),
      ]) {
        final picture = await dithered((e) {
          e.background(_white);
          e.rect(0, 0, 80, 80);
          e.fill(_black);
          e.rect(80, 80, 80, 80);
        }, ink: ink);
        expect(picture.at(40, 40), _packed(ink));
        expect({
          picture.at(40, 40),
          picture.at(120, 40),
          picture.at(120, 120),
        }, hasLength(3));
        expect(picture.counts(), hasLength(3));
      }
    });
  });

  group('The fill that counts', () {
    Future<Uint8List> shadesOf(Object ink) async =>
        (await dithered(drawTones, ink: ink)).bytes;

    Future<Uint8List> drawnWith(void Function(Flut5Engine e) begin) async {
      final e = engine();
      begin(e);
      drawTones(e);
      e.endDithering();
      return (await _Picture.of(e)).bytes;
    }

    test('may be set before the scope or inside of it', () async {
      final expected = await shadesOf(_green);
      expect(
        await drawnWith(
          (e) => e
            ..beginDithering()
            ..fill(_green),
        ),
        expected,
      );
      expect(
        await drawnWith(
          (e) => e
            ..fill(Colors.red)
            ..beginDithering()
            ..background(_white)
            ..push()
            ..translate(5, 5)
            ..pop()
            ..fill(Colors.blue)
            ..fill(155, 188, 15),
        ),
        expected,
      );
    });

    test('is that of the first shape', () async {
      final e = engine()..beginDithering();
      e.fill(_green);
      e.rect(0, 0, 40, 40);
      e.fill(Colors.red);
      e.rect(40, 0, 40, 40);
      e.fill(Colors.blue);
      e.rect(80, 0, 40, 40);
      e.endDithering();
      e.fill(Colors.red);
      final picture = await _Picture.of(e);
      expect(picture.at(20, 20), _packed(_green));
      final shades = Flut5Shades.of(_green, 4).colors.map(_packed).toSet();
      expect(shades.union({0}), containsAll(picture.counts().keys));
    });

    test('is what shapes are drawn with, however it was set', () async {
      Future<_Picture> drawn(void Function(Flut5Engine e) change) {
        final e = engine()
          ..fill(Colors.red)
          ..beginDithering();
        change(e);
        e.rect(0, 0, 160, 160);
        e.endDithering();
        return _Picture.of(e);
      }

      const all = _size * _size;
      const plain = LinearGradient(colors: [_green, _green]);
      expect((await drawn((e) => e.fillGradient = plain)).counts(), {
        _packed(_green): all,
      });
      // Shapes stay red then, without a scope too.
      expect((await drawn((e) => e.fillColor = _green)).counts(), {
        _packed(Colors.red): all,
      });
    });

    test('is found for every scope around the first shape', () async {
      for (final begin in <void Function(Flut5Engine e)>[
        (e) => e
          ..beginDithering()
          ..fill(_green)
          ..rect(0, 0, 160, 160)
          ..endDithering(),
        for (final (resolution, palette) in const [
          (0.0, null),
          (4.0, null),
          (4.0, [_black, _white]),
        ])
          (e) => e
            ..beginDithering(resolution: resolution, palette: palette)
            ..background(_white)
            ..endDithering()
            ..fill(_green)
            ..rect(0, 0, 160, 160),
      ]) {
        final e = engine()
          ..fill(Colors.red)
          ..beginDithering();
        begin(e);
        e.endDithering();
        expect((await _Picture.of(e)).counts(), {
          _packed(_green): _size * _size,
        });
      }
    });

    test('has the opacity of the shape, not of the shades', () async {
      expect(await shadesOf(_green.withAlpha(90)), await shadesOf(_green));
    });

    test('of a gradient is its most vivid colour', () async {
      expect(
        await shadesOf(const LinearGradient(colors: [_black, _green, _white])),
        await shadesOf(_green),
      );
    });

    test('is Game Boy green without one', () async {
      expect(
        await drawnWith((e) {
          e
            ..noFill()
            ..beginDithering();
        }),
        await shadesOf(_green),
      );
    });
  });

  group('Palette', () {
    test('every pixel takes one of its colours or stays empty', () async {
      final picture = await dithered((e) {
        e.fill(const LinearGradient(colors: [Colors.red, _white, Colors.blue]));
        e.circle(80, 80, 120);
        e.shadow(6, 6, 12);
        e.fill(Colors.teal.withAlpha(120));
        e.rect(20, 90, 60, 40);
      }, palette: _gameBoy);
      expect({0, ..._gameBoy.map(_packed)}, containsAll(picture.counts().keys));
    });

    test('its own colours stay solid', () async {
      final picture = await dithered((e) {
        for (var i = 0; i < 4; i++) {
          e.fill(_gameBoy[i]);
          e.rect(i * 40, 0, 40, 160);
        }
      }, palette: _gameBoy);
      for (var i = 0; i < 4; i++) {
        for (var y = 0; y < _size; y++) {
          for (var x = i * 40; x < i * 40 + 40; x++) {
            expect(picture.at(x, y), _packed(_gameBoy[i]));
          }
        }
      }
    });

    // With these, rounding once left the fill out of every mix, and a mix of two
    // others won. Which ones do depends on the GPU.
    for (final (fill, colours) in [
      (
        '#d7fb89',
        '#8266e1 #b5043d #77e3c1 #53a35b #e92f36 #ac766d #add9e9 #335621 '
            '#587c99 #3bc38e #f66024 #50d49b #07ccfc #d7fb89 #87b3f6 #8c882c',
      ),
      (
        '#06c205',
        '#48a4c3 #3a2824 #5c7440 #0090f1 #0f9414 #eca669 #06fb65 #40d600 '
            '#d40f55 #53e90b #07b2e2 #b1007a #06c205 #73a8bb #cde634 #4c24c8',
      ),
    ]) {
      test('$fill stays solid among 15 others', () async {
        final picture = await dithered((e) {
          e.fill(fill);
          e.rect(0, 0, 160, 160);
        }, palette: colours.split(' '));
        final color = Color(
          0xFF000000 | int.parse(fill.substring(1), radix: 16),
        );
        expect(picture.counts().keys, [_packed(color)]);
      });
    }

    test('a mix is close to the colour it stands for', () async {
      const palette = [_black, _white, Colors.red, Colors.blue, Colors.yellow];
      for (final (first, second) in const [
        (_black, Colors.red),
        (Colors.red, Colors.yellow),
        (Colors.blue, _white),
      ]) {
        final from = Flut5Oklab.of(first), to = Flut5Oklab.of(second);
        final target = from.towards(to, 0.5);
        final picture = await dithered((e) {
          e.fill(target.toColor());
          e.rect(0, 0, 160, 160);
        }, palette: palette);
        var lightness = 0.0, a = 0.0, b = 0.0;
        for (final MapEntry(:key, :value) in picture.counts().entries) {
          final lab = Flut5Oklab.of(Color(0xFF000000 | key >> 8));
          final share = value / (_size * _size);
          lightness += lab.lightness * share;
          a += lab.a * share;
          b += lab.b * share;
        }
        expect(lightness, closeTo(target.lightness, 0.06));
        expect(a, closeTo(target.a, 0.06));
        expect(b, closeTo(target.b, 0.06));
      }
    });

    test(
      'greys are a mix of black and white, whatever else there is',
      () async {
        for (final vivid in const [
          Color(0xFFFF0000),
          Color(0xFF00FF00),
          Color(0xFF0000FF),
        ]) {
          final picture = await dithered(
            drawTones,
            palette: [_black, _white, vivid],
          );
          // A dot or two next to black, where hues are hard to tell.
          final strays = picture.counts()[_packed(vivid)] ?? 0;
          expect(strays, lessThan(_size * _size ~/ 100), reason: '$vivid');
        }
      },
    );

    test('a long one still makes patterns', () async {
      for (final count in [2, 16, 17, 64, 216]) {
        final picture = await dithered(
          (e) => e.background(_greyOf(0.5)),
          palette: [for (var i = 0; i < count; i++) i.isEven ? _black : _white],
        );
        expect(
          picture.counts(blockSize: 4)[_packed(_white)],
          closeTo(800, 100),
          reason: '$count colours',
        );
      }
    });

    test('its order does not matter', () async {
      void draw(Flut5Engine e) =>
          e.background(const LinearGradient(colors: [Colors.red, _green]));
      expect(
        (await dithered(draw, palette: _gameBoy.reversed.toList())).bytes,
        (await dithered(draw, palette: _gameBoy)).bytes,
      );
    });

    test('of a Game Boy shades greys in a pattern', () async {
      final picture = await dithered(drawTones, palette: _gameBoy);
      var changes = 0;
      for (var column = 1; column < 40; column++) {
        if (picture.block(column, 0, 4) != picture.block(column - 1, 0, 4)) {
          changes++;
        }
      }
      // Flat bands would change three times.
      expect(changes, greaterThan(6));
    });

    test('levels takes that many of its colours', () async {
      Set<int> packed(Iterable<Color> colours) => colours.map(_packed).toSet();
      Future<Set<int>> seen(int? levels) async => (await dithered(
        drawTones,
        palette: _gameBoy,
        levels: levels,
      )).counts().keys.toSet();
      expect(await seen(null), packed(_gameBoy));
      expect(await seen(9), packed(_gameBoy));
      expect(await seen(2), packed([_gameBoy.first, _gameBoy.last]));
      expect(await seen(3), packed([_gameBoy[0], _gameBoy[2], _gameBoy[3]]));
    });

    test('takes colours in any form, and an empty one is none', () async {
      expect(
        (await dithered(drawTones, palette: ['#000', 255])).bytes,
        (await dithered(drawTones, palette: const [_black, _white])).bytes,
      );
      expect(
        (await dithered(drawTones, palette: const [])).bytes,
        (await dithered(drawTones)).bytes,
      );
    });

    test('of one colour covers everything with it', () async {
      final picture = await dithered(drawTones, palette: const [_green]);
      expect(picture.counts(), {_packed(_green): _size * _size});
    });

    test('changing the list afterwards leaves the frame alone', () async {
      final palette = [_green];
      final e = engine()..beginDithering(palette: palette);
      drawTones(e);
      e.endDithering();
      palette[0] = Colors.red;
      expect((await _Picture.of(e)).at(80, 80), _packed(_green));
    });
  });

  group('Threshold', () {
    Future<int> whites(double threshold) async =>
        (await dithered(
          drawTones,
          palette: const [_black, _white],
          threshold: threshold,
        )).counts()[_packed(_white)] ??
        0;

    test('a higher one makes the picture darker', () async {
      var last = _size * _size + 1;
      for (final threshold in [0.0, 0.1, 0.3, 0.5, 0.7, 0.9, 1.0]) {
        final count = await whites(threshold);
        expect(count, lessThan(last), reason: '$threshold');
        last = count;
      }
    });

    test('is the tone of which half the pixels are light', () async {
      for (final threshold in [0.25, 0.5, 0.75]) {
        final picture = await dithered(
          (e) => e.background(_greyOf(threshold)),
          palette: const [_black, _white],
          threshold: threshold,
        );
        // Rounded to a byte, the tone may fall just short of the middle step.
        expect(
          picture.counts(blockSize: 4)[_packed(_white)],
          closeTo(800, 100),
        );
      }
    });

    test('leaves solid colours alone, whatever it is', () async {
      for (final threshold in [-3.0, 0.0, 0.5, 1.0, 7.0, double.nan]) {
        final picture = await dithered(
          (e) {
            e.rect(0, 0, 80, 160);
            e.fill(_white);
            e.rect(80, 0, 40, 160);
          },
          ink: _black,
          threshold: threshold,
        );
        expect(picture.counts(), {
          _packed(_black): 80 * 160,
          _packed(_white): 40 * 160,
          0: 40 * 160,
        }, reason: '$threshold');
      }
    });
  });

  test('solid colours stay solid at any threshold and opacity', () async {
    for (final threshold in [0.0, 0.1, 0.5, 0.9, 1.0]) {
      for (final ink in const [
        _green,
        Color(0xFFF44336),
        Color(0xFF3B50D6),
        Color(0xFF808080),
        Color(0xFFFFF1A8),
      ]) {
        for (final alpha in [60, 100, 220, 255]) {
          for (final palette in [
            null,
            [_black, ink, _white],
          ]) {
            final picture = await dithered(
              (e) {
                e.fill(ink.withAlpha(alpha));
                e.rect(0, 0, 160, 160);
              },
              ink: ink,
              threshold: threshold,
              palette: palette,
            );
            expect(
              {0, _packed(ink)},
              containsAll(picture.counts().keys),
              reason: '$ink, alpha $alpha, $threshold, $palette',
            );
          }
        }
      }
    }
  });

  test('shaders are used again, however many fills there are', () async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder);
    final blocks = await recorder.endRecording().toImage(4, 4);
    final palettes = Flut5Palettes();
    List<ui.Shader?> shaders() => [
      for (var i = 0; i < 40; i++)
        palettes.dithering(
          blocks,
          4,
          4,
          Flut5Dither(
            levels: null,
            threshold: 0.5,
            ink: Color.fromARGB(255, i, 0, 0),
          ),
        ),
    ];
    final first = shaders();
    palettes.endFrame();
    expect(first.toSet(), hasLength(40));
    expect(shaders(), first);
    blocks.dispose();
  });

  group('With other scopes', () {
    test('a blur inside becomes a pattern', () async {
      final picture = await dithered((e) {
        e.beginBlur(12);
        e.circle(80, 80, 60);
        e.endBlur();
      }, ink: _green);
      expect(picture.counts().keys.toSet(), {0, _packed(_green)});
      expect(picture.at(80, 80), _packed(_green));
    });

    test('nested scopes, each with its own colours', () async {
      final e = engine()..fill(_green);
      e.beginPixelate(4);
      e.beginDithering(palette: const [Colors.red]);
      e.rect(0, 0, 80, 80);
      e.endDithering();
      e.beginDithering();
      e.rect(80, 80, 80, 80);
      e.endDithering();
      e.endPixelate();
      final picture = await _Picture.of(e);
      expect(picture.at(40, 40), _packed(Colors.red));
      expect(picture.at(120, 120), _packed(_green));
    });
  });
}

/// How much counts of a [share] if half of it is reached at [threshold].
double _weighed(double share, double threshold) {
  final more = share * (1 - threshold);
  return more / (more + (1 - share) * threshold);
}

Color _greyOf(double lightness) => Flut5Oklab(lightness, 0, 0).toColor();

int _packed(Color color) {
  final argb = color.toARGB32();
  return (argb << 8 | argb >>> 24) & 0xFFFFFFFF;
}

class _Picture(final Uint8List bytes) {
  static Future<_Picture> of(Flut5Engine e) async {
    final recorder = ui.PictureRecorder();
    e.renderQueue.execute(Canvas(recorder));
    final picture = recorder.endRecording();
    final image = await picture.toImage(_size, _size);
    final data = await image.toByteData();
    image.dispose();
    picture.dispose();
    return _Picture(data!.buffer.asUint8List());
  }

  int at(int x, int y) {
    final offset = (y * _size + x) * 4;
    return bytes[offset] << 24 |
        bytes[offset + 1] << 16 |
        bytes[offset + 2] << 8 |
        bytes[offset + 3];
  }

  int block(int column, int row, int blockSize) =>
      at(column * blockSize + blockSize ~/ 2, row * blockSize + blockSize ~/ 2);

  /// How many pixels, or blocks, there are of each colour.
  Map<int, int> counts({int blockSize = 1}) {
    final counts = <int, int>{};
    final blocks = math.max(1, _size ~/ blockSize);
    for (var row = 0; row < blocks; row++) {
      for (var column = 0; column < blocks; column++) {
        counts.update(
          block(column, row, blockSize),
          (count) => count + 1,
          ifAbsent: () => 1,
        );
      }
    }
    return counts;
  }
}
