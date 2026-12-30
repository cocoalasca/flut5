import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'flut5_scope_pass.dart';
import 'items/flut5_blur_render_item.dart';

/// One open `beginBlur()` scope during a replay whose layer has one pixel for
/// several of the canvas's.
///
/// A wide blur leaves nothing as fine as a pixel, so drawing it at full size is
/// wasted: Skia shrinks the layer itself before it blurs it. Here the shapes are
/// drawn small in the first place, so there are fewer pixels to fill, to shrink
/// and to blur.
class Flut5CoarseBlurPass._(
  final BlurBeginRenderItem _scope,
  super.parent,
  super._logicalAround,
  super.ratioAround,

  /// How far it blurs, in pixels of [parent].
  final double _sigma,
  final int _coarseness,
) extends Flut5ScopePass {
  this : super(pixelSize: _coarseness / ratioAround) {
    startPicture();
  }

  /// The pass for [scope] on [parent], or `null` if it is no wide blur. There
  /// are [pixelsPerUnit] pixels in a unit of the coordinates active there.
  ///
  /// It [isRough] if something in it would come out wrong at a small fraction of
  /// its size. Then the pixels are never more than twice as large.
  static Flut5CoarseBlurPass? open(
    BlurBeginRenderItem scope,
    Canvas parent,
    Matrix4 logicalAround,
    double ratioAround, {
    required double pixelsPerUnit,
    required bool isRough,
  }) {
    if (scope.emptyScope || scope.holdsPixelate) return null;
    final sigma = scope.sigma * pixelsPerUnit;
    final coarseness = coarsenessOf(
      sigma,
      most: isRough
          ? mostIfRough
          : math.max(
              mostIfFull,
              scope.smallestOfFew * pixelsPerUnit / _leastSize,
            ),
    );
    return coarseness == 1
        ? null
        : Flut5CoarseBlurPass._(
            scope,
            parent,
            logicalAround,
            ratioAround,
            sigma,
            coarseness,
          );
  }

  /// How many pixels a layer may have one for, each way, that is blurred by
  /// [sigma] of them: as many as leave the blur [_leastSigma] pixels of its own.
  /// Less than that and its pixels would show. Never more than [most].
  static int coarsenessOf(double sigma, {num most = _mostCoarse}) {
    final limit = math.min(most, _mostCoarse);
    var coarseness = 1;
    while (2 * coarseness <= limit && sigma >= 2 * coarseness * _leastSigma) {
      coarseness *= 2;
    }
    return coarseness;
  }

  static const double _leastSigma = 2;

  static const int _mostCoarse = 16;

  /// The same if something in it would come out wrong at less than that.
  static const int mostIfRough = 2;

  /// With many shapes, more and more of them are smaller than a pixel, and those
  /// take longer to add. On the GPU there is next to nothing left to gain.
  static const int mostIfFull = 4;

  /// How many pixels wide even the smallest of a few marks has to be.
  static const double _leastSize = 2;

  /// Blurs by [sigma] and scales that up to the pixels of [parent].
  ui.ImageFilter _filterOf(double sigma) => ui.ImageFilter.compose(
    outer: ui.ImageFilter.matrix(
      Matrix4.diagonal3Values(pixelsPerPixel, pixelsPerPixel, 1).storage,
      filterQuality: FilterQuality.low,
    ),
    inner: ui.ImageFilter.blur(
      sigmaX: sigma,
      sigmaY: sigma,
      tileMode: TileMode.decal,
    ),
  );

  @override
  void end() {
    final picture = endPicture()!;
    // Going from few pixels to many blurs a little by itself.
    final own = _coarseness / 2;
    final sigma = math.sqrt(_sigma * _sigma - own * own) / _coarseness;
    final content = _scope.contentBounds;
    _scope.noteLayerOpened();
    drawInLayer(
      picture,
      Paint()
        ..color = _scope.layerPaint.color
        ..blendMode = _scope.layerPaint.blendMode
        ..imageFilter = Flut5ScopePass.filterFor((
          sigma,
          pixelsPerPixel,
        ), () => _filterOf(sigma)),
      // Smooth edges take a pixel more.
      bounds: content == null ? null : cellsOf(content)?.inflate(3 * sigma + 2),
    );
    _scope.noteLayerClosed();
    picture.dispose();
  }
}
