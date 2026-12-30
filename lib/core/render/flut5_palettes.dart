import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWasm, kIsWeb;
import 'package:flutter/painting.dart';

import '../flut5_console.dart';
import 'flut5_dither.dart';
import 'flut5_oklab.dart';
import 'flut5_picture_images.dart';
import 'flut5_shaders.dart';

/// What gives the pixels of pixelate and dithering scopes the colours of their
/// palettes: `shaders/flut5_palette.frag` and `shaders/flut5_dither.frag`, and
/// palettes as images for them.
class Flut5Palettes() {
  // ── Images ────────────────────────────────────────────────────────────
  //
  // One pixel per colour, keyed by the colours themselves: a sketch passing a
  // fresh list literal every frame still reuses one image.
  //
  // Kept for the frames that use them: [endFrame] drops every palette the frame
  // just ended did not draw with, so there are as many as a frame needs and an
  // animated palette never piles up images.

  Map<_PaletteKey, _PaletteImage> _current = {};
  Map<_PaletteKey, _PaletteImage> _previous = {};

  /// How far the hues of a palette may be apart in OKLab to count as one. Those
  /// of a Game Boy are 0.09, and grey and a vivid red are 0.2.
  static const double _oneHue = 0.12;

  static int _encode16(double normalized) =>
      (normalized.clamp(0.0, 1.0) * 65535.0).round();

  _PaletteImage _imageOf(List<Color> palette) {
    final key = _PaletteKey(palette);
    final hit = _current[key] ?? _previous.remove(key);
    if (hit != null) return _current[key] = hit;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    // `src` without AA stores each texel verbatim:
    //   row 0: exact palette colour (premultiplied by Skia/Impeller)
    //   row 1: opaque high 8 bits of 16-bit OKLab (L, a + 0.5, b + 0.5)
    //   row 2: opaque low  8 bits of 16-bit OKLab (L, a + 0.5, b + 0.5)
    final paint = Paint()
      ..blendMode = BlendMode.src
      ..isAntiAlias = false;
    var hues = Rect.zero;
    for (var i = 0; i < palette.length; i++) {
      final c = palette[i];
      final x = i.toDouble();
      canvas.drawRect(Rect.fromLTWH(x, 0, 1, 1), paint..color = c);

      final lab = c.a > 0.0 ? Flut5Oklab.of(c) : const Flut5Oklab(0, 0, 0);
      final hue = Rect.fromLTRB(lab.a, lab.b, lab.a, lab.b);
      hues = i == 0 ? hue : hues.expandToInclude(hue);
      final qL = _encode16(lab.lightness);
      final qA = _encode16(lab.a + 0.5);
      final qB = _encode16(lab.b + 0.5);
      canvas.drawRect(
        Rect.fromLTWH(x, 1, 1, 1),
        paint..color = Color.fromARGB(255, qL >> 8, qA >> 8, qB >> 8),
      );
      canvas.drawRect(
        Rect.fromLTWH(x, 2, 1, 1),
        paint..color = Color.fromARGB(255, qL & 0xFF, qA & 0xFF, qB & 0xFF),
      );
    }
    final picture = recorder.endRecording();
    final image = Flut5PictureImages.make(picture, palette.length, 3);
    picture.dispose();
    return _current[key] = _PaletteImage(
      image,
      isOneHue: hues.size.longestSide < _oneHue,
    );
  }

  void endFrame() {
    // Recorded frames hold their own references, so disposing is safe.
    for (final palette in _previous.values) {
      palette.image.dispose();
    }
    _previous = _current;
    _current = {};
    _frame++;
    _shaders.removeWhere((_, entry) {
      final isOld = _frame - entry.lastFrame > _framesToKeep;
      if (isOld) entry.shader.dispose();
      return isOld;
    });
    _dropUnusedStands();
  }

  // ── Shaders ───────────────────────────────────────────────────────────
  //
  // Browsers read the numbers of a shader when the picture is drawn, not when it
  // is recorded, and a trail keeps pictures for a while. So there is one for
  // each set of numbers, which never change, and it outlives those pictures. Its
  // images may change, to others of the same size: they are read at once.

  /// Longer than a picture waits to be drawn into a trail.
  static const int _framesToKeep = 200;

  final Map<Object, _PaletteShader> _shaders = {};
  int _frame = 0;

  /// The one that came from here last, until its image is released.
  _PaletteShader? _latest;

  static final Set<String> _warnedNoShader = {};

  ui.FragmentShader _shaderFor(
    Object numbers,
    ui.FragmentProgram program,
    void Function(ui.FragmentShader shader) setNumbers, {
    bool drawsShades = false,
  }) {
    var entry = _shaders[numbers];
    if (entry == null) {
      entry = _shaders[numbers] = _PaletteShader(
        program.fragmentShader(),
        drawsShades: drawsShades,
      );
      setNumbers(entry.shader);
    }
    entry.lastFrame = _frame;
    _latest = entry;
    return entry.shader;
  }

  /// Has the shader that last came from here let go of [blocks], once what it
  /// draws is recorded. It is kept for much longer than they are needed, and
  /// there is one for every frame while its numbers change.
  ///
  /// With an image, a shader is given its size as two more numbers. Browsers read
  /// those late too, so there only an image of the same size can take its place.
  void releaseBlocks(ui.Image blocks) {
    final entry = _latest;
    if (entry == null) return;
    _latest = null;
    final stand = kIsWeb
        ? _stands[(blocks.width, blocks.height)] ??= _standFor(blocks)
        : _noImage;
    entry.stand = stand;
    entry.shader.setImageSampler(0, stand);
    // A palette is tiny, and may stay.
    if (entry.drawsShades) entry.shader.setImageSampler(1, stand);
    if (kIsWeb && !kIsWasm) _drawNowhere(entry.shader);
  }

  /// CanvasKit keeps what a shader last drew with, images included, until it
  /// draws again.
  static void _drawNowhere(ui.Shader shader) {
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
        .drawRect(const Rect.fromLTWH(0, 0, 1, 1), Paint()..shader = shader);
    recorder.endRecording().dispose();
  }

  /// What shaders hold in place of images that are gone, by size.
  final Map<(int, int), ui.Image> _stands = {};

  static final ui.Image _noImage = _emptyImage(1, 1);

  /// An empty image is free where it is a picture until it is drawn, and a used
  /// one would hold on to all it shows. Elsewhere making one takes time.
  static ui.Image _standFor(ui.Image blocks) => pictureImagesReplay
      ? _emptyImage(blocks.width, blocks.height)
      : blocks.clone();

  static ui.Image _emptyImage(int width, int height) {
    final recorder = ui.PictureRecorder();
    Canvas(recorder);
    final picture = recorder.endRecording();
    final image = Flut5PictureImages.make(picture, width, height);
    picture.dispose();
    return image;
  }

  void _dropUnusedStands() {
    if (_stands.isEmpty) return;
    final used = {for (final entry in _shaders.values) entry.stand};
    _stands.removeWhere((_, stand) {
      final isUnused = !used.contains(stand);
      if (isUnused) stand.dispose();
      return isUnused;
    });
  }

  static void _warnNoShader(String warning) {
    if (_warnedNoShader.add(warning)) Flut5Console.printLater(warning);
  }

  /// What draws [blocks], an image of [width] × [height], with every pixel
  /// snapped to the nearest colour of [palette]. It is good for one draw. `null`
  /// if the shader couldn't be loaded.
  ui.Shader? snapping(
    ui.Image blocks,
    int width,
    int height,
    List<Color> palette,
  ) {
    final program = Flut5Shaders.palette;
    if (program == null) {
      _warnNoShader(
        'beginPixelate(): the palette shader is unavailable, so the scope '
        'was drawn without its palette.',
      );
      return null;
    }
    return _shaderFor(
        (width, height, palette.length),
        program,
        (shader) => shader
          ..setFloat(0, width.toDouble())
          ..setFloat(1, height.toDouble())
          ..setFloat(2, palette.length.toDouble()),
      )
      ..setImageSampler(0, blocks)
      ..setImageSampler(1, _imageOf(palette).image);
  }

  /// Like [snapping], but with the pattern of [dither].
  ui.Shader? dithering(
    ui.Image blocks,
    int width,
    int height,
    Flut5Dither dither,
  ) {
    final program = Flut5Shaders.dither;
    if (program == null) {
      _warnNoShader(
        'beginDithering(): the dithering shader is unavailable, so the scope '
        'was drawn as plain blocks.',
      );
      return null;
    }
    final palette = dither.palette, threshold = dither.threshold;
    if (palette != null) {
      // Shades of one hue go by lightness alone, as on a Game Boy: a grey is as
      // far from all of their hues, and would skip some.
      final colours = _imageOf(palette), isOneHue = colours.isOneHue;
      return _shaderFor(
          (width, height, palette.length, threshold, isOneHue),
          program,
          (shader) => _setDither(
            shader,
            width,
            height,
            threshold,
            count: palette.length,
            inkLightness: isOneHue ? 0 : 1,
            inkIndex: -1,
          ),
        )
        ..setImageSampler(0, blocks)
        ..setImageSampler(1, colours.image);
    }
    // As numbers, shades need no image: a fill that changes all the time would
    // take a new one in every frame.
    final numbers = (width, height, dither.ink, dither.shadeCount, threshold);
    return _shaderFor(numbers, program, (shader) {
        final shades = Flut5Shades.of(dither.ink, dither.shadeCount);
        _setDither(
          shader,
          width,
          height,
          threshold,
          count: shades.colors.length,
          inkLightness: shades.inkLightness,
          inkIndex: shades.inkIndex,
        );
        var index = _firstShade;
        for (final color in shades.colors) {
          shader
            ..setFloat(index++, color.r)
            ..setFloat(index++, color.g)
            ..setFloat(index++, color.b)
            ..setFloat(index++, 1);
        }
      }, drawsShades: true)
      ..setImageSampler(0, blocks)
      ..setImageSampler(1, blocks);
  }

  static const int _firstShade = 6;

  static void _setDither(
    ui.FragmentShader shader,
    int width,
    int height,
    double threshold, {
    required int count,
    required double inkLightness,
    required int inkIndex,
  }) => shader
    ..setFloat(0, width.toDouble())
    ..setFloat(1, height.toDouble())
    ..setFloat(2, threshold)
    ..setFloat(3, count.toDouble())
    ..setFloat(4, inkLightness)
    ..setFloat(5, inkIndex.toDouble());
}

class _PaletteShader(
  final ui.FragmentShader shader, {

  /// Whether its colours are numbers, so that it has no image of a palette.
  required final bool drawsShades,
}) {
  int lastFrame = 0;

  /// What it holds in place of the last image it drew.
  ui.Image? stand;
}

class _PaletteImage(
  final ui.Image image, {

  /// Whether its colours differ in little but lightness.
  required final bool isOneHue,
});

class _PaletteKey(final List<Color> colors) {
  this : hashCode = Object.hashAll(colors);

  @override
  final int hashCode;

  @override
  bool operator ==(Object other) {
    if (other is! _PaletteKey || other.hashCode != hashCode) return false;
    final a = colors, b = other.colors;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
