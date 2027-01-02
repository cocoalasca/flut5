import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../flut5_engine.dart';
import 'flut5_screen_fit.dart';

/// The pixels a trail snapshot is stored in.
///
/// The two axes have a scale each, taken from the rounded pixel counts: with
/// one scale for both, the axis that doesn't round evenly would be off by a
/// fraction of a pixel, which adds up over the many times a trail is stored.
/// In the resolution of the screen they are the very pixels there. The last ones
/// may lie partly outside of the canvas then.
class const Flut5SnapshotSize._({
  required final int width,
  required final int height,

  /// Stored pixels per logical pixel.
  required final double scaleX,
  required final double scaleY,

  /// This size and the smallest one the throttle may go to, as a share of the
  /// largest the settings allow.
  final double appliedRatio = 1.0,
  final double floorRatio = 1.0,
}) {
  /// What it covers, in logical pixels.
  Size get area => Size(width / scaleX, height / scaleY);

  factory Flut5SnapshotSize._at(
    double scale,
    Size canvas, {
    required double pixelRatio,
    double appliedRatio = 1.0,
    double floorRatio = 1.0,
  }) {
    if (scale == pixelRatio) {
      return Flut5SnapshotSize._(
        width: math.max(1, Flut5ScreenFit.pixelsUnder(canvas.width, scale)),
        height: math.max(1, Flut5ScreenFit.pixelsUnder(canvas.height, scale)),
        scaleX: scale,
        scaleY: scale,
        appliedRatio: appliedRatio,
        floorRatio: floorRatio,
      );
    }
    final width = math.max(1, (canvas.width * scale).round());
    final height = math.max(1, (canvas.height * scale).round());
    return Flut5SnapshotSize._(
      width: width,
      height: height,
      scaleX: width / canvas.width,
      scaleY: height / canvas.height,
      appliedRatio: appliedRatio,
      floorRatio: floorRatio,
    );
  }

  /// The size [engine]'s settings, its calibration and its throttle ask for
  /// right now.
  factory Flut5SnapshotSize.current(Flut5Engine engine, Size canvas) {
    final largest = scaleFor(
      engine,
      canvas,
      engine.frameSnapshotResolutionFactorMax,
    );
    var floor = scaleFor(engine, canvas, engine.frameSnapshotResolutionFactor);
    var scale = scaleFor(engine, canvas, engine.frameSnapshotCalibratedFactor);
    // The throttle may go below what calibration settled on, but not below the
    // resolution the sketch is guaranteed.
    if (engine.adaptiveSnapshotThrottle) {
      final longestSide = math.max(canvas.width, canvas.height);
      final minimum = engine.frameSnapshotMinResolution / longestSide;
      floor = math.min(math.max(floor, minimum), largest);
      scale = math.max(scale * engine.frameSnapshotResolutionScale, floor);
    }
    return Flut5SnapshotSize._at(
      scale,
      canvas,
      pixelRatio: engine.devicePixelRatio,
      appliedRatio: scale / largest,
      floorRatio: floor / largest,
    );
  }

  /// The largest size [engine]'s settings allow, whatever it takes to store.
  factory Flut5SnapshotSize.best(Flut5Engine engine, Size canvas) {
    final factor = math.max(
      engine.frameSnapshotResolutionFactorMax,
      engine.frameSnapshotResolutionFactor,
    );
    return Flut5SnapshotSize._at(
      scaleFor(engine, canvas, factor),
      canvas,
      pixelRatio: engine.devicePixelRatio,
    );
  }

  /// Whether a snapshot of this size has the very pixels its canvas covers on a
  /// screen with [pixelRatio] pixels per logical pixel.
  bool isInPixelsOf(double pixelRatio) =>
      scaleX == pixelRatio && scaleY == pixelRatio;

  /// What [Flut5Engine.frameSnapshotMaxResolution] and
  /// [Flut5Engine.frameSnapshotMaxPixels] are by default.
  static const int defaultLongestSide = 3600;
  static const int defaultMostPixels = 8000000;

  /// The largest canvas that is stored in every pixel of the screen although
  /// that is more than the default limits: one that fills a 4K screen. Only a
  /// limit below its default keeps it from that.
  static const int _longestFullSide = 4096;
  static const int _mostFullPixels = 9500000;

  /// Stored pixels per logical pixel at [factor] of the screen's resolution,
  /// within [Flut5Engine.frameSnapshotMaxResolution] (the longest side, which
  /// bounds how soft the trail gets) and [Flut5Engine.frameSnapshotMaxPixels]
  /// (the area, which bounds its memory).
  static double scaleFor(Flut5Engine engine, Size canvas, double factor) {
    final pixelRatio = engine.devicePixelRatio > 0
        ? engine.devicePixelRatio
        : 1.0;
    final longestSide = math.max(canvas.width, canvas.height);
    final area = canvas.width * canvas.height;
    var scale = pixelRatio * factor;
    final maxSide = engine.frameSnapshotMaxResolution;
    final maxPixels = engine.frameSnapshotMaxPixels;
    final hasMaxSide = maxSide != null && maxSide > 0;
    final isLowered =
        (hasMaxSide && maxSide < defaultLongestSide) ||
        (maxPixels != null && maxPixels < defaultMostPixels);
    // A trail in the pixels of the screen is by far the fastest, which is worth
    // the memory. Larger screens can't have that within any sensible limit, and
    // on the slower way each pixel more takes time.
    if (!isLowered &&
        longestSide * pixelRatio <= _longestFullSide &&
        area * pixelRatio * pixelRatio <= _mostFullPixels) {
      return scale;
    }
    if (hasMaxSide) {
      scale = math.min(scale, maxSide / longestSide);
    }
    if (maxPixels != null) {
      scale = math.min(scale, math.sqrt(maxPixels / area));
    }
    return scale;
  }
}
