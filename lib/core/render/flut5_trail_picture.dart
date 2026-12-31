import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'flut5_screen_fit.dart';

/// A stored picture of a trail.
class Flut5TrailPicture(
  final ui.Image image,

  /// Size of the canvas it was stored for, in logical pixels.
  final Size _canvas, {

  /// Pixels of the screen per logical pixel.
  required final double _screenRatio,
}) {
  /// What it covers, in logical pixels: the canvas, or all pixels of the screen
  /// under it if it is stored in those.
  late final Size size =
      image.width == Flut5ScreenFit.pixelsUnder(_canvas.width, _screenRatio) &&
          image.height ==
              Flut5ScreenFit.pixelsUnder(_canvas.height, _screenRatio)
      ? Size(image.width / _screenRatio, image.height / _screenRatio)
      : _canvas;

  static final Paint _scalePaint = Paint();
  static final Paint _copyPaint = Paint()
    ..filterQuality = FilterQuality.none
    ..isAntiAlias = false;

  /// Whether it has the size and the resolution of a [canvas] that is stored
  /// in [width] by [height] pixels.
  bool matches(Size canvas, {required int width, required int height}) =>
      _canvas == canvas && image.width == width && image.height == height;

  /// How many pixels one of its pixels covers, on the longer side, on a canvas
  /// with [pixelRatio] pixels per logical pixel.
  double upscaleAt(double pixelRatio) => math.max(
    size.width * pixelRatio / image.width,
    size.height * pixelRatio / image.height,
  );

  /// Draws it on a canvas it [matches], pixel by pixel.
  void copyTo(Canvas canvas) => _drawOn(canvas, _copyPaint);

  /// Draws it at the top left of [canvas].
  ///
  /// It keeps the size the canvas had when it was stored. After a resize the
  /// trail stays in place that way: a wider canvas leaves the new pixels
  /// empty, a smaller one cuts the picture off.
  void drawOn(Canvas canvas, FilterQuality filterQuality) =>
      _drawOn(canvas, _scalePaint..filterQuality = filterQuality);

  void _drawOn(Canvas canvas, Paint paint) => canvas.drawImageRect(
    image,
    Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
    Offset.zero & size,
    paint,
  );
}
