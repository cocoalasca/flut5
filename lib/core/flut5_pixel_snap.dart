import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'render/flut5_screen_fit.dart';

/// Has its [child] begin on a whole pixel of the screen, as browsers do with a
/// `<canvas>`.
///
/// In a layout a canvas often comes to lie between two pixels: in the middle of
/// a window that is an odd number of pixels wide, or where the system makes
/// everything a quarter larger. Nobody sees it move by half a pixel or less, but
/// a stored picture stays sharp then, and whatever goes by the pixels of the
/// screen works. While it is scaled or turned, it stays where it is.
class const Flut5PixelSnap({
  super.key,
  required final double pixelRatio,
  required super.child,
}) extends SingleChildRenderObjectWidget {
  @override
  RenderFlut5PixelSnap createRenderObject(BuildContext context) =>
      RenderFlut5PixelSnap(pixelRatio);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderFlut5PixelSnap renderObject,
  ) => renderObject.pixelRatio = pixelRatio;
}

class RenderFlut5PixelSnap(double pixelRatio) extends RenderProxyBox {
  double get pixelRatio => _pixelRatio;
  double _pixelRatio = pixelRatio;
  set pixelRatio(double value) {
    if (value == _pixelRatio) return;
    _pixelRatio = value;
    markNeedsPaint();
  }

  /// How far the child is moved, in logical pixels.
  Offset _shift = Offset.zero;

  @override
  void paint(PaintingContext context, Offset offset) {
    _shift = Flut5ScreenFit.shiftToPixels(
      getTransformTo(null),
      pixelRatio: _pixelRatio,
    );
    super.paint(context, offset + _shift);
  }

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) =>
      transform.translateByDouble(_shift.dx, _shift.dy, 0, 1);

  bool _isAsked = false;

  /// The transform from the child to the screen, to be asked for while the child
  /// is painted.
  ///
  /// Something further up, like a list that scrolls, can move all of this
  /// without having it painted again. It lies between two pixels then, and moves
  /// back onto them as soon as that is over.
  Matrix4 transformToScreen() {
    final transform = getTransformTo(null);
    applyPaintTransform(child!, transform);
    final isOff =
        Flut5ScreenFit.shiftToPixels(transform, pixelRatio: _pixelRatio) !=
        Offset.zero;
    if (isOff && !_isAsked) {
      _isAsked = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _isAsked = false;
        if (attached) markNeedsPaint();
      });
    }
    return transform;
  }
}
