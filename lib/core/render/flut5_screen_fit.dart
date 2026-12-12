import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// How a canvas lies on the pixels of the screen.
enum Flut5ScreenFit() {
  /// Scaled, rotated, between two pixels or larger than the view, or there is
  /// no telling.
  loose,

  /// On whole pixels, with a part of the view left around it.
  aligned,

  /// On whole pixels, covering the view.
  full;

  /// Whether each pixel of a picture in the screen's resolution falls on one
  /// pixel of the screen.
  bool get isExact => this != loose;

  /// The fit of a [canvas] that [toScreen] places in [view], both in logical
  /// pixels, when the sketch takes the screen to have [pixelRatio] pixels per
  /// logical pixel.
  static Flut5ScreenFit of(
    Size canvas, {
    required Matrix4? toScreen,
    required ui.FlutterView? view,
    required double pixelRatio,
  }) {
    if (toScreen == null ||
        view == null ||
        view.devicePixelRatio != pixelRatio) {
      return loose;
    }
    final matrix = toScreen.storage;
    for (var i = 0; i < 16; i++) {
      if (i >= 12 && i <= 14) continue;
      final unmoved = i % 5 == 0 ? 1.0 : 0.0;
      if ((matrix[i] - unmoved).abs() > _scaleTolerance) return loose;
    }
    final left = matrix[12] * pixelRatio;
    final top = matrix[13] * pixelRatio;
    final width = canvas.width * pixelRatio;
    final height = canvas.height * pixelRatio;
    final screen = view.physicalSize;
    if (!_isWhole(left) ||
        !_isWhole(top) ||
        !_isWhole(width) ||
        !_isWhole(height) ||
        width.round() > screen.width ||
        height.round() > screen.height) {
      return loose;
    }
    final isFull =
        left.round() == 0 &&
        top.round() == 0 &&
        width.round() == screen.width &&
        height.round() == screen.height;
    return isFull ? full : aligned;
  }

  /// What rounding may leave: under a hundredth of a pixel over the width of
  /// a screen.
  static const double _scaleTolerance = 1e-6;
  static const double _pixelTolerance = 0.01;

  static bool _isWhole(double pixels) =>
      (pixels - pixels.roundToDouble()).abs() < _pixelTolerance;
}
