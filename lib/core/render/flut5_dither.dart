import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'flut5_oklab.dart';

/// What a `beginDithering()` scope turns its pixels into: the colours of a
/// palette, or shades of one colour.
class Flut5Dither({
  /// How many colours there are at most, or `null` for all of [palette] and
  /// [defaultShades] otherwise.
  required int? levels,

  /// How much of the lighter one of two colours a mix must have for half of its
  /// pixels to take that.
  required double threshold,
  List<Color>? palette,

  /// The colour to make shades of if there is no [palette].
  required var Color ink,
}) {
  this
    : threshold = threshold.isNaN
          ? 0.5
          : threshold.clamp(_leastThreshold, 1 - _leastThreshold),
      palette = palette == null || palette.isEmpty
          ? null
          : _pick(palette, levels),
      shadeCount = math.min(
        math.max(levels ?? defaultShades, 2),
        Flut5Shades.most,
      );

  final double threshold;

  /// The queue's own copy, never empty.
  final List<Color>? palette;

  /// How many shades of [ink] there are without a [palette].
  final int shadeCount;

  /// As many as a Game Boy has.
  static const int defaultShades = 4;

  /// The pattern repeats after this many pixels, each way.
  static const int period = 4;

  /// At 0 and 1 the shader would divide by zero.
  static const double _leastThreshold = 0.001;

  /// [levels] colours of [palette], evenly spread from the first to the last.
  static List<Color> _pick(List<Color> palette, int? levels) {
    final count = palette.length;
    final wanted = levels == null ? count : math.max(levels, 2);
    if (wanted >= count) return List<Color>.unmodifiable(palette);
    return List<Color>.unmodifiable([
      for (var i = 0; i < wanted; i++)
        palette[(i * (count - 1) / (wanted - 1)).round()],
    ]);
  }

  /// The one colour that stands for a fill: of a [gradient] its most vivid one,
  /// and the green of a Game Boy where there is no fill.
  static Color inkOf(Color color, Gradient? gradient) {
    if (gradient == null) return color.a == 0 ? _gameBoyGreen : color;
    var ink = gradient.colors.first, best = -1.0;
    for (final candidate in gradient.colors) {
      if (candidate.a == 0) continue;
      final chroma = Flut5Oklab.of(candidate).chroma;
      // Greys are all alike, give or take what rounding leaves of them.
      if (chroma > best + 1e-4) {
        best = chroma;
        ink = candidate;
      }
    }
    return ink;
  }

  static const Color _gameBoyGreen = Color(0xFF9BBC0F);
}

/// Shades of one colour from dark to light. The colour itself is one of them, so
/// what is drawn in it stays as it is; from three shades on, darker and lighter
/// ones lie on both sides, so black and white can be told from it.
class Flut5Shades._(
  final List<Color> colors,

  /// How light the colour is, in OKLab.
  final double inkLightness,

  /// Which of [colors] it is.
  final int inkIndex,
) {
  /// With more than these there is no pattern to see. The size of an array in
  /// `shaders/flut5_dither.frag`.
  static const int most = 16;

  /// [count] shades of [ink].
  static Flut5Shades of(Color ink, int count) {
    final lab = Flut5Oklab.of(ink), chroma = lab.chroma;
    final dark = lab.towards(
      const Flut5Oklab(0, 0, 0),
      1 - _darkest(lab.lightness, chroma),
    );
    final light = Flut5Oklab(
      math.max((1 + lab.lightness) / 2, 1 - 0.3 * chroma),
      0.4 * lab.a,
      0.4 * lab.b,
    );
    final inkIndex = _indexOf(lab.lightness, count);
    return Flut5Shades._(
      List<Color>.unmodifiable([
        for (var i = 0; i < count; i++)
          i == inkIndex
              ? ink.withValues(alpha: 1, colorSpace: ui.ColorSpace.sRGB)
              : i < inkIndex
              ? dark.towards(lab, i / inkIndex).toColor()
              : lab
                    .towards(light, (i - inkIndex) / (count - 1 - inkIndex))
                    .toColor(),
      ]),
      lab.lightness,
      inkIndex,
    );
  }

  /// How light the darkest shade is, as a share of the ink's lightness. Greys go
  /// down to black, and vivid colours stay as visible as on a Game Boy.
  static double _darkest(double lightness, double chroma) =>
      lightness <= 0 ? 0 : math.min(0.5, (0.1 + 1.1 * chroma) / lightness);

  /// Where a colour of [lightness] lies among [count] shades: at an end only if it
  /// is black or white, or if there are but two.
  static int _indexOf(double lightness, int count) {
    final last = count - 1;
    if (last == 1) return lightness < 0.5 ? 0 : 1;
    if (lightness < 0.02) return 0;
    if (lightness > 0.99) return last;
    return (lightness * last).round().clamp(1, last - 1);
  }
}
