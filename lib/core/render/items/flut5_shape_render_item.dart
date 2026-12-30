import 'package:flutter/widgets.dart';

import '../../../text/flut5_text_cache.dart';
import '../../flut5_shadow.dart';
import '../flut5_blurred_shape.dart';
import '../flut5_glyph_grid.dart';
import '../flut5_paint_bounds.dart';
import '../flut5_render_item.dart';
import '../flut5_shape_mesh.dart';
import '../flut5_soft_fill.dart';
import '../flut5_soft_stamps.dart';
import '../flut5_soft_subject.dart';

/// A shape with a fill, an outline and a shadow, each of them optional.
abstract class ShapeRenderItem(
  final Paint? fillPaint,
  final Paint? strokePaint, {
  final Flut5ShadowSpec? shadow,

  /// How the fill is drawn where it is blurred: the shadow's copy of it or,
  /// without a shadow, the fill itself. `null` if nothing is known of it.
  final Flut5SoftFill? soft,

  /// How much [fillPaint] blurs the fill by itself.
  final double fillBlur = 0,
}) extends Flut5RenderItem {
  /// The same shape with other paints. Only what is filled has a shadow then.
  ShapeRenderItem repainted(Paint? fill, Paint? stroke);

  /// Draws the shape with [paint], filled or as an outline.
  void draw(Canvas canvas, Paint paint);

  /// The shape as a path, or `null` if Impeller has a blur of its own for it.
  Path? get outline => null;

  /// Adds the shape to [mesh] the way [draw] draws it, and returns whether it
  /// could.
  bool addShapeTo(Flut5ShapeMesh mesh, Paint paint) => false;

  /// The shape for the shader that blurs it, or `null` if it isn't one that
  /// has a formula.
  Flut5BlurredShape? get blurredShape => null;

  /// Only shapes with an outline need it: `blur()` gives others a [fillBlur].
  @override
  Flut5SoftSubject? get softSubject {
    final stroke = strokePaint, box = bounds;
    if (stroke == null || box == null || shadow != null || fillBlur > 0) {
      return null;
    }
    final look = this.look;
    if (look == null) return null;
    final reach = flut5StrokeReach(stroke, stroke.strokeWidth, sharp: true);
    return Flut5SoftSubject.of(look, box.inflate(reach), fillPaint, stroke, (
      fill,
      stroke,
    ) {
      final kept = this.kept;
      return (canvas) {
        if (fill != null) kept.draw(canvas, fill);
        kept.draw(canvas, stroke!);
      };
    });
  }

  /// What the shape looks like, for [Flut5SoftStamps]. `null` if it takes too
  /// long to tell.
  Flut5SoftLook? get look => null;

  /// Whether the engine blurs the filled shape by a formula.
  bool get hasOwnBlur => false;

  /// What it is worth to have a stamp for the filled shape.
  double get _worth => hasOwnBlur || soft is Flut5SoftStandIn
      ? 0
      : isCard
      ? Flut5SoftStamps.cardWorth
      : Flut5SoftStamps.shapeWorth;

  bool get isCard => false;

  /// This item, or one like it that can be drawn after the frame has ended.
  ShapeRenderItem get kept => this;

  /// The blur of what a stamp can stand in for: the shadow or, without one, the
  /// fill. 0 if there is no such thing.
  double get sigma {
    final shadow = this.shadow;
    if (shadow == null) return fillPaint == null ? 0 : fillBlur;
    // One that grows is two shapes on top of each other.
    return fillPaint != null && shadow.spread > 0 ? 0 : shadow.sigma;
  }

  /// Whether a stamp is worth it. In meshes nothing else is of use, and what
  /// looks one way in a mesh shouldn't look another way out of it.
  bool get _wantsStamp {
    if (Flut5ShapeMesh.isUsed) return true;
    if (fillPaint == null) return true;
    if (hasOwnBlur || soft is Flut5SoftStandIn) return false;
    return !Flut5SoftFill.onImpeller || soft is! Flut5SoftAsIs;
  }

  /// The shape as a path, for Skia to blur exactly. `null` if it has a formula
  /// for it.
  Path? get exactOutline => outline;

  /// Fills the shape with a [paint] that blurs, for a stamp. A pixel of that is
  /// [pixel] units large.
  void _fillStamp(Canvas canvas, Paint paint, double pixel) {
    if (!_fillExactly(canvas, paint, pixel)) _fill(canvas, paint, soft);
  }

  /// How many units a device pixel is large, or 0 if that isn't known.
  double _pixel = 0;

  /// Whether Skia would blur the shape in a rougher way than its stamp, or than
  /// a larger one like it.
  bool get _isSmallToSkia {
    if (_pixel == 0 || hasOwnBlur) return false;
    final box = bounds;
    return box != null &&
        box.longestSide < Flut5SoftFill.smallToSkia * 1.5 * _pixel;
  }

  bool _fillExactly(Canvas canvas, Paint paint, double pixel) {
    if (Flut5SoftFill.onImpeller || soft is Flut5SoftStandIn) return false;
    final path = exactOutline;
    if (path == null) return false;
    canvas.drawPath(Flut5SoftFill.enlarged(path, pixel), paint);
    return true;
  }

  Flut5SoftLook? _look;

  /// The stamp to draw with [_look], for a canvas with [scale] device pixels
  /// per unit.
  Flut5SoftStamp? _stampAt(double scale) {
    final sigma = this.sigma, box = bounds;
    if (!(sigma * scale > 0) || box == null) return null;
    final look = this.look;
    if (look == null) return null;
    if (fillPaint != null) {
      _look = look;
      return Flut5SoftStamps.of(look, sigma, scale, box, _worth, () {
        final item = kept;
        return (canvas, paint) => item._fillStamp(canvas, paint, 1 / scale);
      });
    }
    final outline = shadow!.strokeShadowPaint(strokePaint!);
    _look = look.outlined(outline);
    return Flut5SoftStamps.of(
      _look!,
      sigma,
      scale,
      box.inflate(flut5StrokeReach(outline, outline.strokeWidth)),
      Flut5SoftStamps.shapeWorth,
      () {
        final item = kept;
        final white = Paint.from(outline)..color = const Color(0xFFFFFFFF);
        return (canvas, _) => item.draw(canvas, white);
      },
    );
  }

  @override
  int addToMesh(Flut5ShapeMesh mesh) {
    final shadow = this.shadow;
    if (shadow == null) return fillBlur > 0 ? _addSoftTo(mesh) : _addTo(mesh);
    final saves = sigma > 0
        ? _addSoftTo(mesh)
        : shadow.blur > 0
        ? 0
        : _addHardShadowTo(mesh, shadow);
    if (saves == 0) return 0;
    final more = _addTo(mesh);
    return more == 0 ? 0 : saves + more;
  }

  int _addSoftTo(Flut5ShapeMesh mesh) {
    final stamp = _stampAt(mesh.scale), shadow = this.shadow;
    if (stamp == null) return 0;
    final isAdded = shadow == null
        ? mesh.addStamp(
            stamp,
            _look!,
            Offset.zero,
            fillPaint!.color,
            fillPaint!.blendMode,
          )
        : mesh.addStamp(
            stamp,
            _look!,
            shadow.offset,
            shadow.color,
            BlendMode.srcOver,
          );
    return isAdded ? 1 : 0;
  }

  int _addHardShadowTo(Flut5ShapeMesh mesh, Flut5ShadowSpec shadow) {
    mesh.enter(1, 0, shadow.offset.dx, shadow.offset.dy);
    final outline = fillPaint == null
        ? shadow.strokeShadowPaint(strokePaint!)
        : shadow.spreadPaint;
    final isAdded =
        (fillPaint == null || addShapeTo(mesh, shadow.fillPaint)) &&
        (outline == null || addShapeTo(mesh, outline));
    mesh.leave();
    return isAdded ? 1 : 0;
  }

  int _addTo(Flut5ShapeMesh mesh) {
    final fill = fillPaint, stroke = strokePaint;
    if (fill != null && !addShapeTo(mesh, fill)) return 0;
    if (stroke != null && !addShapeTo(mesh, stroke)) return 0;
    return calls * ((fill == null ? 0 : 1) + (stroke == null ? 0 : 1));
  }

  /// How many canvas calls of plain shapes it takes as long as to fill it, or to
  /// draw its outline.
  int get calls => 1;

  @override
  bool get keepsCanvasTransform => true;

  /// The shape on top of a shadow that there is no stamp for.
  @override
  int addRestToMesh(Flut5ShapeMesh mesh) =>
      (shadow?.blur ?? 0) > 0 ? _addTo(mesh) : 0;

  @override
  void executeUnderRest(Canvas canvas) => _paintShadow(canvas, shadow!);

  @override
  void execute(Canvas canvas) {
    final shadow = this.shadow, fill = fillPaint, stroke = strokePaint;
    if (shadow != null) {
      _paintShadow(canvas, shadow);
    } else if (_stampOn(canvas) case final stamp?) {
      stamp.paint(canvas, _look!, Offset.zero, fill!.color, fill.blendMode);
      return;
    }
    if (fill != null) _fill(canvas, fill, shadow == null ? soft : null);
    if (stroke != null) draw(canvas, stroke);
  }

  void _paintShadow(Canvas canvas, Flut5ShadowSpec shadow) {
    final stamp = _stampOn(canvas);
    if (stamp == null) {
      shadow.paintShape(
        canvas,
        fillPaint,
        strokePaint,
        (paint) => _fill(canvas, paint, soft),
      );
    } else {
      stamp.paint(
        canvas,
        _look!,
        shadow.offset,
        shadow.color,
        BlendMode.srcOver,
      );
    }
  }

  Flut5SoftStamp? _stampOn(Canvas canvas) {
    if (sigma == 0 || !_wantsStamp) return null;
    final scale = Flut5GlyphGrid.of(
      canvas,
      Flut5TextCache.instance.pixelRatio,
    ).devicePixelsPerUnit;
    _pixel = scale > 0 ? 1 / scale : 0;
    return _stampAt(scale);
  }

  void _fill(Canvas canvas, Paint paint, Flut5SoftFill? soft) {
    if (paint.maskFilter == null || paint.style == PaintingStyle.stroke) {
      draw(canvas, paint);
      return;
    }
    if (_isSmallToSkia && _fillExactly(canvas, paint, _pixel)) return;
    switch (soft ?? Flut5SoftFill.real) {
      case final Flut5SoftStandIn standIn:
        standIn.paint(canvas, paint);
      case Flut5SoftAsIs():
        draw(canvas, paint);
      case Flut5SoftPath(:final blur):
        final path = Flut5SoftFill.onImpeller ? outline : null;
        if (path == null) {
          draw(canvas, paint);
          return;
        }
        if (blur != null) paint = Paint.from(paint)..maskFilter = blur;
        canvas.drawPath(Flut5SoftFill.outlined(path), paint);
    }
  }
}
