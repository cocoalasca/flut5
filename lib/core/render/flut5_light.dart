import 'package:flutter/painting.dart';

import 'flut5_shaders.dart';

/// Paints that only add light: what is there gets brighter, but covers no more
/// than before.
///
/// [BlendMode.plus] adds opacities as well. On an opaque canvas that makes no
/// difference, but in a layer, or on a canvas with nothing behind it, a
/// see-through stroke would turn opaque wherever light is added to it. A colour
/// can't have light without opacity, so it takes a shader,
/// `shaders/flut5_light.frag`.
abstract final class Flut5Light() {
  /// Whether the shader is there: it takes a moment to load.
  static bool get canDraw => Flut5Shaders.light != null;

  static final Expando<int> _colors = Expando('light');

  /// Has [paint] add [red], [green] and [blue], from 0 to 1.
  ///
  /// A mesh, which has 8 bits for each, takes [argb] instead: the same light as
  /// a colour whose opacity is only a factor.
  static void shine(
    Paint paint,
    double red,
    double green,
    double blue, {
    required int argb,
  }) {
    paint
      ..color = const Color(0xFF000000)
      ..blendMode = BlendMode.plus
      ..shader = (Flut5Shaders.light!.fragmentShader()
        ..setFloat(0, red)
        ..setFloat(1, green)
        ..setFloat(2, blue));
    _colors[paint] = argb;
  }

  /// Has [paint] add [argb], a colour whose opacity is only a factor.
  static void shineLike(Paint paint, int argb) {
    final share = (argb >>> 24 & 0xFF) / (255 * 255);
    shine(
      paint,
      (argb >>> 16 & 0xFF) * share,
      (argb >>> 8 & 0xFF) * share,
      (argb & 0xFF) * share,
      argb: argb,
    );
  }

  /// The light that [paint] adds as a colour, or `null` if it draws in any other
  /// way.
  static int? colorOf(Paint paint) =>
      paint.shader == null ? null : _colors[paint];

  /// What a stroke of [argb] is missing on its way to white, from [before] to
  /// [after] of all of it. Rounded so that the parts add up to the whole.
  static int missing(int argb, double before, double after) {
    int channel(int shift) {
      final all = 255 - (argb >>> shift & 0xFF);
      return ((all * after).round() - (all * before).round()) << shift;
    }

    return argb & 0xFF000000 | channel(16) | channel(8) | channel(0);
  }
}
