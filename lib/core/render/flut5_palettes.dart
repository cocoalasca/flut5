import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../flut5_console.dart';
import 'flut5_picture_images.dart';
import 'flut5_shaders.dart';

/// What snaps the blocks of pixelate scopes to the colours of their palettes:
/// `shaders/flut5_palette.frag`, and palettes as images for it.
class Flut5Palettes() {
  // ── Images ────────────────────────────────────────────────────────────
  //
  // One pixel per colour, keyed by the colours themselves: a sketch passing a
  // fresh list literal every frame still reuses one image.
  //
  // Kept for the frames that use them: [endFrame] drops every palette the frame
  // just ended did not draw with, so there are as many as a frame needs and an
  // animated palette never piles up images.

  Map<_PaletteKey, ui.Image> _current = {};
  Map<_PaletteKey, ui.Image> _previous = {};

  static double _srgbToLinear(double v) =>
      v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();

  static double _cbrt(double v) =>
      v <= 0.0 ? 0.0 : math.pow(v, 1.0 / 3.0).toDouble();

  static int _encode16(double normalized) =>
      (normalized.clamp(0.0, 1.0) * 65535.0).round();

  ui.Image _imageOf(List<Color> palette) {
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
    for (var i = 0; i < palette.length; i++) {
      final c = palette[i];
      final x = i.toDouble();
      canvas.drawRect(Rect.fromLTWH(x, 0, 1, 1), paint..color = c);

      final hasAlpha = c.a > 0.0;
      final r = hasAlpha ? _srgbToLinear(c.r) : 0.0;
      final g = hasAlpha ? _srgbToLinear(c.g) : 0.0;
      final b = hasAlpha ? _srgbToLinear(c.b) : 0.0;
      final l = _cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
      final m = _cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
      final s = _cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
      final labL = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s;
      final labA = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s;
      final labB = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s;

      final qL = _encode16(labL);
      final qA = _encode16(labA + 0.5);
      final qB = _encode16(labB + 0.5);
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
    return _current[key] = image;
  }

  void endFrame() {
    // Recorded frames hold their own references, so disposing is safe.
    for (final image in _previous.values) {
      image.dispose();
    }
    _previous = _current;
    _current = {};
    _frame++;
    _shaders.removeWhere((_, entry) {
      final isOld = _frame - entry.lastFrame > _framesToKeep;
      if (isOld) entry.shader.dispose();
      return isOld;
    });
  }

  // ── Shaders ───────────────────────────────────────────────────────────
  //
  // Browsers read the numbers of a shader when the picture is drawn, not when it
  // is recorded, and a trail keeps pictures for a while. So there is one for
  // each set of numbers, which never change, and it outlives those pictures. Its
  // images may change: they are read at once.

  /// Longer than a picture waits to be drawn into a trail.
  static const int _framesToKeep = 200;

  final Map<(int, int, int), _PaletteShader> _shaders = {};
  int _frame = 0;
  static bool _warnedNoShader = false;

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
      if (!_warnedNoShader) {
        _warnedNoShader = true;
        Flut5Console.printLater(
          'beginPixelate(): the palette shader is unavailable, so the scope '
          'was drawn without its palette.',
        );
      }
      return null;
    }
    final entry = _shaders[(width, height, palette.length)] ??= _PaletteShader(
      program.fragmentShader()
        ..setFloat(0, width.toDouble())
        ..setFloat(1, height.toDouble())
        ..setFloat(2, palette.length.toDouble()),
    );
    entry.lastFrame = _frame;
    return entry.shader
      ..setImageSampler(0, blocks)
      ..setImageSampler(1, _imageOf(palette));
  }
}

class _PaletteShader(final ui.FragmentShader shader) {
  int lastFrame = 0;
}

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
