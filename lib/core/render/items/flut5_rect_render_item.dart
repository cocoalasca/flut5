import 'package:flutter/widgets.dart';

import '../flut5_blurred_shape.dart';
import '../flut5_shape_mesh.dart';
import '../flut5_soft_fill.dart';
import '../flut5_soft_stamps.dart';
import 'flut5_shape_render_item.dart';

class RectRenderItem(
  final Rect rect,
  final RRect? rrect,
  super.fillPaint,
  super.strokePaint, {
  super.shadow,
  super.soft,
  super.fillBlur,
}) extends ShapeRenderItem {
  @override
  Rect? get bounds => rrect?.outerRect ?? rect;

  @override
  Path? get outline {
    final card = rrect;
    return card == null || Flut5SoftFill.hasEvenCorners(card)
        ? null
        : (Path()..addRRect(card));
  }

  @override
  Flut5BlurredShape? get blurredShape {
    final card = rrect;
    if (card == null) return Flut5BlurredShape.box(rect);
    final radius = card.tlRadiusX;
    return Flut5SoftFill.hasEvenCorners(card)
        ? Flut5BlurredShape.box(
            card.outerRect,
            radiusX: radius,
            radiusY: radius,
          )
        : null;
  }

  /// Rounded ones only if there is something between their corners that all
  /// looks the same.
  @override
  bool get hasOwnBlur {
    final card = rrect;
    if (card == null) return true;
    return Flut5SoftFill.hasEvenCorners(card) &&
        (Flut5SoftFill.onImpeller ||
            card.shortestSide > 2 * card.tlRadiusX + 6 * sigma + 4);
  }

  @override
  bool get isCard => true;

  @override
  Flut5SoftLook get look {
    final card = rrect;
    if (card == null) {
      final box = rect;
      return Flut5SoftLook(
        box.left,
        box.top,
        1,
        0,
        box.width.abs(),
        box.height.abs(),
        Flut5SoftLook.rect,
      );
    }
    return Flut5SoftLook(
      card.left,
      card.top,
      1,
      0,
      card.width,
      card.height,
      Flut5SoftLook.card,
      details: [
        card.tlRadiusX,
        card.tlRadiusY,
        card.trRadiusX,
        card.trRadiusY,
        card.brRadiusX,
        card.brRadiusY,
        card.blRadiusX,
        card.blRadiusY,
      ],
    );
  }

  /// Skia's own blur of a rounded rect is made for one with whole pixels.
  @override
  Path? get exactOutline {
    final card = rrect;
    return card == null ? null : (Path()..addRRect(card));
  }

  @override
  RectRenderItem repainted(Paint? fill, Paint? stroke) => RectRenderItem(
    rect,
    rrect,
    fill,
    stroke,
    shadow: fill == null ? null : shadow,
    soft: soft,
    fillBlur: fillBlur,
  );

  @override
  void draw(Canvas canvas, Paint paint) {
    final card = rrect;
    if (card == null) {
      canvas.drawRect(rect, paint);
    } else {
      canvas.drawRRect(card, paint);
    }
  }

  @override
  bool addShapeTo(Flut5ShapeMesh mesh, Paint paint) {
    final card = rrect;
    return card == null ? mesh.addRect(rect, paint) : mesh.addCard(card, paint);
  }
}
