import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// How a canvas lies on the pixels of the screen.
enum Flut5ScreenFit() {
  /// Scaled, rotated, between two pixels or larger than the view, or there is
  /// no telling.
  loose,

  /// It begins on a whole pixel, with a part of the view left around it. It may
  /// end between two.
  aligned,

  /// On whole pixels, covering the view.
  full;

  /// Whether each pixel of a picture in the screen's resolution that begins with
  /// the canvas falls on one pixel of the screen.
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
    if (!_isOnlyMoved(toScreen)) return loose;
    final left = toScreen.storage[12] * pixelRatio;
    final top = toScreen.storage[13] * pixelRatio;
    final width = pixelsUnder(canvas.width, pixelRatio);
    final height = pixelsUnder(canvas.height, pixelRatio);
    final screen = view.physicalSize;
    if (!_isWhole(left) ||
        !_isWhole(top) ||
        width > screen.width.ceil() ||
        height > screen.height.ceil()) {
      return loose;
    }
    final isFull =
        left.round() == 0 &&
        top.round() == 0 &&
        width >= screen.width &&
        height >= screen.height;
    return isFull ? full : aligned;
  }

  /// How far to move a canvas that [toScreen] places, in logical pixels, for it
  /// to begin on a whole pixel of the screen: by half a pixel at most, and not
  /// at all if it is scaled or turned.
  static Offset shiftToPixels(Matrix4 toScreen, {required double pixelRatio}) {
    if (!(pixelRatio > 0) || !_isOnlyMoved(toScreen)) return Offset.zero;
    double shift(double logical) {
      final pixels = logical * pixelRatio;
      if (!pixels.isFinite || _isWhole(pixels)) return 0;
      return (pixels.roundToDouble() - pixels) / pixelRatio;
    }

    return Offset(shift(toScreen.storage[12]), shift(toScreen.storage[13]));
  }

  /// How many pixels a side of [length] logical pixels touches that begins with
  /// one. The last of them may lie partly outside.
  static int pixelsUnder(double length, double pixelRatio) =>
      (length * pixelRatio - _pixelTolerance).ceil();

  static bool _isOnlyMoved(Matrix4 toScreen) {
    final matrix = toScreen.storage;
    for (var i = 0; i < 16; i++) {
      if (i >= 12 && i <= 14) continue;
      final unmoved = i % 5 == 0 ? 1.0 : 0.0;
      if ((matrix[i] - unmoved).abs() > _scaleTolerance) return false;
    }
    return true;
  }

  /// What rounding may leave: under a hundredth of a pixel over the width of
  /// a screen.
  static const double _scaleTolerance = 1e-6;
  static const double _pixelTolerance = 0.01;

  static bool _isWhole(double pixels) =>
      (pixels - pixels.roundToDouble()).abs() < _pixelTolerance;
}
