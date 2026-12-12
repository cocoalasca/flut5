import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/painting.dart';

/// Remembers whether a sketch uses colours outside sRGB, such as those of a
/// Display P3 photo.
///
/// A screen with a wide gamut shows them, but a stored picture doesn't hold
/// them: its pixels are sRGB. The trail code asks here before it shows one in
/// place of what was drawn.
abstract final class Flut5WideGamut() {
  static bool _isUsed = false;

  /// Whether the app has used one so far.
  static bool get isUsed => _isUsed;

  static void noteColor(Color color) {
    if (color.colorSpace != ui.ColorSpace.sRGB) _isUsed = true;
  }

  static void noteImage(ui.Image image) {
    if (image.colorSpace != ui.ColorSpace.sRGB) _isUsed = true;
  }

  /// [gradient]'s shader for [rect].
  static ui.Shader shaderOf(Gradient gradient, Rect rect) {
    gradient.colors.forEach(noteColor);
    return gradient.createShader(rect);
  }

  @visibleForTesting
  static void debugReset() => _isUsed = false;
}
