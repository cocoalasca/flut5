import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../flut5_engine.dart';

/// The pixels a trail snapshot is stored in.
///
/// The two axes have a scale each, taken from the rounded pixel counts: with
/// one scale for both, the axis that doesn't round evenly would be off by a
/// fraction of a pixel, which adds up over the many times a trail is stored.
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
  factory Flut5SnapshotSize._at(
    double scale,
    Size canvas, {
    double appliedRatio = 1.0,
    double floorRatio = 1.0,
  }) {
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
    final largest = _scaleFor(
      engine,
      canvas,
      engine.frameSnapshotResolutionFactorMax,
    );
    var floor = _scaleFor(engine, canvas, engine.frameSnapshotResolutionFactor);
    var scale = _scaleFor(engine, canvas, engine.frameSnapshotCalibratedFactor);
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
    return Flut5SnapshotSize._at(_scaleFor(engine, canvas, factor), canvas);
  }

  /// Whether a snapshot of this size has the very pixels a [canvas] covers on
  /// a screen with [pixelRatio] pixels per logical pixel.
  bool matches(Size canvas, double pixelRatio) =>
      width == (canvas.width * pixelRatio).round() &&
      height == (canvas.height * pixelRatio).round();

  /// Stored pixels per logical pixel at [factor] of the screen's resolution,
  /// within [Flut5Engine.frameSnapshotMaxResolution] (the longest side, which
  /// bounds how soft the trail gets) and [Flut5Engine.frameSnapshotMaxPixels]
  /// (the area, which bounds its memory).
  static double _scaleFor(Flut5Engine engine, Size canvas, double factor) {
    final pixelRatio = engine.devicePixelRatio > 0
        ? engine.devicePixelRatio
        : 1.0;
    var scale = pixelRatio * factor;
    final maxSide = engine.frameSnapshotMaxResolution;
    if (maxSide != null && maxSide > 0) {
      final longestSide = math.max(canvas.width, canvas.height);
      scale = math.min(scale, maxSide / longestSide);
    }
    final maxPixels = engine.frameSnapshotMaxPixels;
    if (maxPixels != null) {
      final area = canvas.width * canvas.height;
      scale = math.min(scale, math.sqrt(maxPixels / area));
    }
    return scale;
  }
}
