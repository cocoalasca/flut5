import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui show ImageFilter;

import 'package:flutter/widgets.dart';

/// Layers that their paint's image filter blurs as they close.
///
/// Impeller stretches and turns the blur of a layer by the transform that is
/// active when the layer closes, with two flaws:
///
/// * That includes what was transformed inside of the layer. So there a save
///   of its own keeps that apart.
/// * It turns the width and the height of the blur as if they were the two
///   coordinates of a point. At 45 degrees that leaves 1.4 times the blur
///   upwards and none at all sideways: whatever turns under a blur would turn
///   into streaks and back. So there the layer opens on a canvas turned back
///   upright, and the canvas is turned again inside of it.
abstract final class Flut5BlurLayer() {
  static final bool _impeller = ui.ImageFilter.isShaderFilterSupported;

  /// Opens a layer on [canvas] that [paint] blurs, for what is drawn inside of
  /// [bounds]. A `null` [paint] only saves the canvas. Either way [close] has
  /// to follow.
  static void open(Canvas canvas, Rect? bounds, Paint? paint) {
    if (!_impeller) {
      paint == null ? canvas.save() : canvas.saveLayer(bounds, paint);
      return;
    }
    final turn = paint == null ? null : _turnOf(canvas);
    canvas.save();
    if (turn != null) canvas.transform(_backFrom(turn));
    paint == null ? canvas.save() : canvas.saveLayer(null, paint);
    canvas.save();
    if (turn != null) canvas.transform(turn);
  }

  /// Whether a layer opened on [canvas] would turn it back upright.
  static bool turnsBack(Canvas canvas) => _impeller && _turnOf(canvas) != null;

  static void close(Canvas canvas) {
    canvas.restore();
    if (!_impeller) return;
    canvas
      ..restore()
      ..restore();
  }

  /// How [canvas] is turned or mirrored, without its scale and its offset.
  /// `null` if it is upright, and if it is scaled more one way than another:
  /// then there is no canvas on which the blur would come out right.
  static Float64List? _turnOf(Canvas canvas) {
    final transform = canvas.getTransform();
    final xx = transform[0], xy = transform[1];
    final yx = transform[4], yy = transform[5];
    final scale = math.sqrt(xx * xx + xy * xy);
    bool isNothing(double part) => part.abs() < scale * 1e-6;
    if (isNothing(xy) && isNothing(yx) || isNothing(xx) && isNothing(yy)) {
      return null;
    }
    final turned = isNothing(xx - yy) && isNothing(xy + yx);
    final mirrored = isNothing(xx + yy) && isNothing(xy - yx);
    return turned || mirrored
        ? _matrix(xx / scale, xy / scale, yx / scale, yy / scale)
        : null;
  }

  /// What undoes [turn]: the same with its rows as columns.
  static Float64List _backFrom(Float64List turn) =>
      _matrix(turn[0], turn[4], turn[1], turn[5]);

  static Float64List _matrix(double xx, double xy, double yx, double yy) =>
      Float64List(16)
        ..[0] = xx
        ..[1] = xy
        ..[4] = yx
        ..[5] = yy
        ..[10] = 1
        ..[15] = 1;
}
