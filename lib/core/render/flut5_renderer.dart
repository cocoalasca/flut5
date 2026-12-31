import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;

/// Which of Flutter's two renderers draws the sketch.
///
/// They differ in how they blur, blend and smooth edges, so parts of the
/// library ask for it. This is the only place that finds it out.
abstract final class Flut5Renderer() {
  /// Whether Impeller draws, and not Skia.
  ///
  /// Flutter doesn't say so directly. What it documents is that image filters
  /// can be made of shaders with Impeller only. Browsers draw with Skia, and
  /// that has to stay the answer should they learn to filter with shaders.
  static final bool isImpeller =
      !kIsWeb && ui.ImageFilter.isShaderFilterSupported;
}
