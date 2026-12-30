import 'package:flutter/widgets.dart';

import 'render/flut5_neon_look.dart';
import 'render/flut5_render_queue.dart';

/// Neon groups: every stroke drawn between [beginNeon] and [endNeon] looks like
/// a tube of light.
mixin Flut5Neon {
  /// The render queue, provided by [Flut5Engine].
  Flut5RenderQueue get renderQueue;

  /// The explicit-batch path, provided by [Flut5Engine].
  Path? get batchPath;

  /// Starts a neon group: everything drawn with a stroke until the matching
  /// [endNeon] becomes a tube that is almost white in the middle and gives off
  /// light in its own colour.
  ///
  /// The settings go for the whole group. Every shape in it keeps the stroke
  /// colour and weight it is drawn with, so one group can hold tubes of all
  /// colours and sizes.
  ///
  /// - [blur] is how far the light reaches: the radius it is blurred by, as in
  ///   `beginBlur()`. `0` gives it a sharp edge.
  /// - [spread] is how much wider than the stroke the light starts out, in
  ///   logical pixels to each side. More of it makes the light stronger and
  ///   fuller, not only wider.
  /// - [brightness] is how white the middle of the tubes is, from `0` for the
  ///   plain stroke colour to `1` for white. The edges keep more of the
  ///   colour.
  ///
  /// Lines, points, outlines of all shapes and of text all glow. Fills, images
  /// and text without an outline stay as they are and lie under the light, even
  /// when they are drawn after a stroke; use [noFill] for tubes alone. Where
  /// tubes cross they run into each other. It looks best on a dark background.
  ///
  /// The whole group is lit at once, so put as many shapes as you can into one
  /// group instead of opening one for each. However many it holds, it takes no
  /// more than two blurs, as two `beginBlur()` groups do, and a group of a few
  /// plain shapes takes even less. A large [blur] costs no more than a small one
  /// in browsers.
  ///
  /// Shadows are only cast by fills in here, and `blur()` rests until the group
  /// ends. Like [push]/[pop], the group keeps its transforms to itself, and
  /// `scale()` around it makes the light larger too. Groups nest, also with
  /// `beginBlur()` and `beginPixelate()`, but cannot cross; one inside another
  /// has only its own settings. A group left open is closed at the end of
  /// `draw()`, with a warning.
  ///
  /// ```dart
  /// background(10);
  /// noFill();
  /// beginNeon(blur: 12, spread: 3);
  /// stroke('#FF2D95');
  /// strokeWeight(6);
  /// circle(150, 150, 120);
  /// stroke('#19E3FF');
  /// strokeWeight(3);
  /// line(40, 260, 260, 260);
  /// endNeon();
  /// ```
  void beginNeon({
    double blur = 8,
    double spread = 2,
    double brightness = 0.9,
  }) {
    if (batchPath != null) {
      throw FlutterError(
        'beginNeon() cannot be called inside beginBatch/endBatch',
      );
    }
    renderQueue.beginNeon(
      Flut5NeonLook(
        blur: _orNone(blur),
        spread: _orNone(spread),
        brightness: _orNone(brightness).clamp(0.0, 1.0),
      ),
    );
  }

  static double _orNone(double size) => size.isFinite && size > 0 ? size : 0;

  /// Ends the innermost [beginNeon] group.
  void endNeon() {
    if (batchPath != null) {
      throw FlutterError(
        'endNeon() cannot be called inside beginBatch/endBatch',
      );
    }
    renderQueue.endNeon();
  }
}
