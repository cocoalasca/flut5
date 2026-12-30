import 'package:flutter/painting.dart';

import '../core/render/flut5_neon_look.dart';

/// What is painted of letters, as the numbers their images are kept under.
abstract final class Flut5LetterPass() {
  static const int fill = 0;
  static const int outline = 1;

  /// The white in the middle of an outline, for `beginNeon()`: it fades towards
  /// the edges.
  static const int core = 2;

  /// What paints [pass] in the colour of [paint], from the bottom up. The
  /// outline is [strokeWidth] wide where there are [pixels] in a unit.
  static List<Paint> paintsOf(
    int pass,
    Paint paint,
    double strokeWidth,
    double pixels,
  ) {
    if (pass == fill) return [paint];
    if (pass == outline) return [Paint.from(paint)..strokeWidth = strokeWidth];
    final paints = <Paint>[];
    final steps = Flut5NeonSteps.of(strokeWidth * pixels);
    var before = 0.0;
    for (var step = 0; step < steps.count; step++) {
      final opacity = paint.color.a * steps.whites[step];
      paints.add(
        Paint.from(paint)
          ..color = paint.color.withValues(
            alpha: Flut5NeonSteps.shareToAdd(opacity, before),
          )
          ..strokeWidth = strokeWidth * steps.widths[step],
      );
      before = opacity;
    }
    return paints;
  }
}
