import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import 'items/flut5_transform_render_item.dart';

/// Where a point goes: `(xx * x + xy * y + dx, yx * x + yy * y + dy)`.
class const Flut5Placement(
  final double xx,
  final double yx,
  final double xy,
  final double yy,
  final double dx,
  final double dy,
) {
  static const Flut5Placement none = Flut5Placement(1, 0, 0, 1, 0, 0);

  /// Where [canvas] puts points now.
  static Flut5Placement of(Canvas canvas) {
    final m = canvas.getTransform();
    return Flut5Placement(m[0], m[1], m[4], m[5], m[12], m[13]);
  }

  /// The same for a canvas.
  Float64List get storage => Float64List(16)
    ..[0] = xx
    ..[1] = yx
    ..[4] = xy
    ..[5] = yy
    ..[10] = 1
    ..[12] = dx
    ..[13] = dy
    ..[15] = 1;

  /// Stands for one that isn't known, or not flat.
  static const Flut5Placement unknown = Flut5Placement(
    double.nan,
    double.nan,
    double.nan,
    double.nan,
    double.nan,
    double.nan,
  );

  /// This one first, and then [outer].
  Flut5Placement after(Flut5Placement outer) => Flut5Placement(
    outer.xx * xx + outer.xy * yx,
    outer.yx * xx + outer.yy * yx,
    outer.xx * xy + outer.xy * yy,
    outer.yx * xy + outer.yy * yy,
    outer.xx * dx + outer.xy * dy + outer.dx,
    outer.yx * dx + outer.yy * dy + outer.dy,
  );

  /// The one that takes points back, or `null` if there is none.
  Flut5Placement? get inverse {
    if (identical(this, none)) return none;
    final area = xx * yy - xy * yx;
    if (!area.isFinite || area == 0) return null;
    return Flut5Placement(
      yy / area,
      -yx / area,
      -xy / area,
      xx / area,
      (xy * dy - yy * dx) / area,
      (yx * dx - xx * dy) / area,
    );
  }

  /// How much larger it makes everything, if that is the same in every
  /// direction and right angles stay right angles.
  double? get evenScale {
    if (identical(this, none)) return 1;
    final x = xx * xx + yx * yx, y = xy * xy + yy * yy;
    final skew = xx * xy + yx * yy;
    final tolerance = 1e-6 * x;
    if (!(x > 0 && x.isFinite)) return null;
    if ((x - y).abs() > tolerance || skew.abs() > tolerance) return null;
    return math.sqrt(x);
  }

  bool isSameAs(Flut5Placement other) =>
      identical(this, other) ||
      (xx == other.xx &&
          yx == other.yx &&
          xy == other.xy &&
          yy == other.yy &&
          dx == other.dx &&
          dy == other.dy);

  /// The one after [item], keeping saved ones in [saved].
  Flut5Placement changedBy(
    TransformRenderItem item,
    List<Flut5Placement> saved,
  ) {
    switch (item.type) {
      case TransformType.push:
        saved.add(this);
        return this;
      case TransformType.pop:
        return saved.isEmpty ? this : saved.removeLast();
      case TransformType.translate:
        return Flut5Placement(1, 0, 0, 1, item.dx!, item.dy!).after(this);
      case TransformType.scale:
        final x = item.scaleX!, y = item.scaleY ?? item.scaleX!;
        return Flut5Placement(x, 0, 0, y, 0, 0).after(this);
      case TransformType.rotate:
        final cos = math.cos(item.rotation!), sin = math.sin(item.rotation!);
        return Flut5Placement(cos, sin, -sin, cos, 0, 0).after(this);
      case TransformType.matrix:
        final m = item.matrix!;
        final isFlat =
            m[2] == 0 &&
            m[3] == 0 &&
            m[6] == 0 &&
            m[7] == 0 &&
            m[14] == 0 &&
            m[15] == 1;
        return isFlat
            ? Flut5Placement(m[0], m[1], m[4], m[5], m[12], m[13]).after(this)
            : unknown;
    }
  }

  /// What holds [box] once its corners are there.
  Rect boxOf(Rect box) {
    final middle = box.center,
        halfWide = box.width / 2,
        halfHigh = box.height / 2;
    final x = xx * middle.dx + xy * middle.dy + dx;
    final y = yx * middle.dx + yy * middle.dy + dy;
    final wide = xx.abs() * halfWide + xy.abs() * halfHigh;
    final high = yx.abs() * halfWide + yy.abs() * halfHigh;
    return Rect.fromLTRB(x - wide, y - high, x + wide, y + high);
  }
}
