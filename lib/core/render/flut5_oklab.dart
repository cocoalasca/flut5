import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

/// A colour in OKLab (Björn Ottosson, 2020), where a step of the same size
/// looks equally large everywhere. `shaders/flut5_oklab.glsl` does the same.
class const Flut5Oklab(
  /// From `0` for black to `1` for white.
  final double lightness,

  /// From green to red.
  final double a,

  /// From blue to yellow.
  final double b,
) {
  /// [color], whatever its opacity.
  factory Flut5Oklab.of(Color color) {
    final srgb = color.colorSpace == ui.ColorSpace.sRGB
        ? color
        : color.withValues(colorSpace: ui.ColorSpace.sRGB);
    final red = _toLinear(srgb.r);
    final green = _toLinear(srgb.g);
    final blue = _toLinear(srgb.b);
    final l = _cubeRoot(
      0.4122214708 * red + 0.5363325363 * green + 0.0514459929 * blue,
    );
    final m = _cubeRoot(
      0.2119034982 * red + 0.6806995451 * green + 0.1073969566 * blue,
    );
    final s = _cubeRoot(
      0.0883024619 * red + 0.2817188376 * green + 0.6299787005 * blue,
    );
    return Flut5Oklab(
      0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
      1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
      0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s,
    );
  }

  /// How far it is from grey.
  double get chroma => math.sqrt(a * a + b * b);

  /// The colour a share of [t] of the way to [other].
  Flut5Oklab towards(Flut5Oklab other, double t) => Flut5Oklab(
    lightness + (other.lightness - lightness) * t,
    a + (other.a - a) * t,
    b + (other.b - b) * t,
  );

  /// As an opaque colour, or the nearest one that a screen has.
  Color toColor() {
    final l = _cube(lightness + 0.3963377774 * a + 0.2158037573 * b);
    final m = _cube(lightness - 0.1055613458 * a - 0.0638541728 * b);
    final s = _cube(lightness - 0.0894841775 * a - 1.2914855480 * b);
    int channel(double linear) => (_toSrgb(linear) * 255).round();
    return Color.fromARGB(
      255,
      channel(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
      channel(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
      channel(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s),
    );
  }

  static double _cube(double v) => v * v * v;

  static double _cubeRoot(double v) =>
      v <= 0.0 ? 0.0 : math.pow(v, 1.0 / 3.0).toDouble();

  static double _toLinear(double v) =>
      v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();

  static double _toSrgb(double v) => v <= 0.0
      ? 0.0
      : v >= 1.0
      ? 1.0
      : v <= 0.0031308
      ? v * 12.92
      : 1.055 * math.pow(v, 1.0 / 2.4).toDouble() - 0.055;
}
