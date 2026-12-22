import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../text/flut5_glyph_tint.dart';
import 'flut5_blend_modes.dart';
import 'flut5_overlap_index.dart';
import 'flut5_soft_fill.dart';

/// The canvas for a frame with blend modes that engines are slow at or get
/// wrong.
///
/// The GPU blends in some modes by itself. For the others the engine has to
/// look up what is on the canvas: in a browser it copies that before every
/// call, and Impeller draws every call into a picture of its own first.
///
/// * That takes ten times as long as the call itself: 0.04 ms in a browser,
///   0.024 ms on Metal. But [BlendMode.multiply] and, on an opaque canvas,
///   [BlendMode.screen] come out the same in modes the GPU knows, see
///   [_multiply] and [_screen].
/// * What overlaps within one call isn't blended with each other, only with
///   what was there before. So dots, lines and sprites that overlap get calls
///   of their own, see [_drawApart].
/// * Impeller has a way to draw circles that fades their edge into nothing. In
///   the modes where nothing is a colour too, as in [BlendMode.src], that
///   empties the corners around a circle. It isn't used for a paint with a
///   colour filter, even if that changes no colour.
class Flut5BlendCanvas._(
  final Canvas _canvas, {

  /// Whether nothing in the frame can make opaque pixels transparent.
  required final bool _staysOpaque,
  required bool isOpaque,
}) implements Canvas {
  this : _backdrop = _Backdrop(isOpaque: isOpaque && _staysOpaque);

  /// [canvas] for a frame that blends in [modes]: itself, if none of them needs
  /// help. It [isOpaque] if what it will be drawn over fills it, like a trail
  /// with nothing to see behind it.
  static Canvas over(Canvas canvas, int modes, {bool isOpaque = false}) {
    final helped = Flut5SoftFill.onImpeller ? _helpedOnImpeller : _helpedOnSkia;
    return modes & helped == 0
        ? canvas
        : Flut5BlendCanvas._(
            canvas,
            staysOpaque: modes & Flut5BlendModes.clearing == 0,
            isOpaque: isOpaque,
          );
  }

  /// [canvas] with the help that [parent] gives: for part of the same frame, on
  /// a canvas of its own.
  static Canvas like(Canvas parent, Canvas canvas) => parent is Flut5BlendCanvas
      ? Flut5BlendCanvas._(
          canvas,
          staysOpaque: parent._staysOpaque,
          isOpaque: false,
        )
      : canvas;

  /// The last mode that each engine leaves to the GPU. Those after it look up
  /// what is on the canvas.
  static const BlendMode _lastOnImpeller = BlendMode.modulate;
  static const BlendMode _lastOnSkia = BlendMode.screen;

  /// In a layer these would find nothing to blend with, see [_draw].
  static const _needsBackdrop = [BlendMode.dstOut, BlendMode.srcATop];

  static final int _helpedOnSkia = Flut5BlendModes.setOf([
    ..._needsBackdrop,
    ...BlendMode.values.skip(_lastOnSkia.index + 1),
  ]);
  static final int _helpedOnImpeller =
      Flut5BlendModes.boundless |
      Flut5BlendModes.setOf([
        ..._needsBackdrop,
        ...BlendMode.values.skip(_lastOnImpeller.index + 1),
      ]);

  final bool _isImpeller = Flut5SoftFill.onImpeller;

  // ── What it is drawn on ───────────────────────────────────────────────

  _Backdrop _backdrop;
  bool _isClipped = false;

  /// The two from before each save that is still open.
  final List<(_Backdrop, bool)> _saves = [];

  /// Called after something opaque was drawn all over the canvas.
  void noteCovered() {
    if (_staysOpaque && !_isClipped) _backdrop.isCovered = true;
  }

  @override
  void save() {
    _saves.add((_backdrop, _isClipped));
    _canvas.save();
  }

  @override
  void saveLayer(Rect? bounds, Paint paint) {
    _saves.add((_backdrop, _isClipped));
    _backdrop = _Backdrop(layerMode: paint.blendMode);
    _canvas.saveLayer(bounds, paint);
  }

  @override
  void restore() {
    if (_saves.isNotEmpty) {
      final (backdrop, isClipped) = _saves.removeLast();
      _backdrop = backdrop;
      _isClipped = isClipped;
    }
    _canvas.restore();
  }

  @override
  void restoreToCount(int count) {
    while (_canvas.getSaveCount() > math.max(count, 1)) {
      restore();
    }
  }

  // ── Blending ──────────────────────────────────────────────────────────

  static const Color _white = Color(0xFFFFFFFF);

  /// What a paint leaves out of white: the part of the canvas that stays.
  static const _complement = ColorFilter.mode(_white, BlendMode.difference);
  static const _onWhite = ColorFilter.mode(_white, BlendMode.dstOver);
  static const _unchanged = ColorFilter.mode(_white, BlendMode.modulate);

  // What stands in for a paint, see [_like].
  final Paint _factor = Paint()..blendMode = BlendMode.modulate;
  final Paint _beneath = Paint()..blendMode = BlendMode.dstOver;
  final Paint _added = Paint()
    ..blendMode = BlendMode.plus
    ..colorFilter = _unchanged;
  final Paint _bounded = Paint()..colorFilter = _unchanged;

  /// Has [draw] draw with [paint], or with what stands in for it.
  void _draw(
    Paint paint,
    void Function(Paint paint) draw, {
    bool isImage = false,
  }) {
    final mode = paint.blendMode;
    if (mode == _backdrop.layerMode && _needsBackdrop.contains(mode)) {
      // The layer takes away from what is below it. It has to be filled first.
      draw(Paint.from(paint)..blendMode = BlendMode.srcOver);
      return;
    }
    final isDrawn = switch (mode) {
      BlendMode.multiply => _multiply(paint, draw, isImage: isImage),
      BlendMode.screen when !isImage => _screen(paint, draw),
      _ => false,
    };
    if (isDrawn) return;
    if (_isImpeller &&
        !isImage &&
        Flut5BlendModes.boundless & Flut5BlendModes.bitOf(mode) != 0 &&
        _isPlain(paint)) {
      paint = _like(paint, _bounded)..blendMode = mode;
    }
    draw(paint);
  }

  /// Where a paint covers half of a pixel, half of the canvas stays. That is
  /// the canvas times the paint, put on white. What is transparent in the
  /// canvas shows the paint unchanged: that is the paint drawn beneath it.
  ///
  /// With `s` and `a` for the colour and the opacity of the paint, and `d` and
  /// `b` for those of the canvas, `sd + s(1 - b) + d(1 - a)` is the same as
  /// `d(s + 1 - a) + s(1 - b)`. It holds for what edges cover partly too.
  bool _multiply(
    Paint paint,
    void Function(Paint paint) draw, {
    required bool isImage,
  }) {
    final tint = _isImpeller ? null : Flut5GlyphTint.colorOf(paint);
    if (tint == null && !_takesFilter(paint, isImage: isImage)) return false;
    draw(
      _like(paint, _factor)
        ..colorFilter = tint == null ? _onWhite : _whiteTimes(tint),
    );
    if (!_backdrop.isCovered) {
      draw(_like(paint, _beneath)..colorFilter = paint.colorFilter);
    }
    return true;
  }

  /// Whether [_multiply] takes one call, in which the GPU multiplies by one
  /// thing after the other.
  bool get multipliesInOneCall => !_isImpeller && _backdrop.isCovered;

  /// `s + d - sd` is `d(1 - s) + s`. Skia has the GPU do that by itself. On a
  /// canvas that isn't opaque the opacity would come out wrong, and Impeller
  /// would draw the [_complement] of an image with rough edges and a line
  /// across it.
  bool _screen(Paint paint, void Function(Paint paint) draw) {
    if (!_isImpeller || !_backdrop.isOpaque || !_takesFilter(paint)) {
      return false;
    }
    draw(_like(paint, _factor)..colorFilter = _complement);
    draw(_like(paint, _added));
    return true;
  }

  /// Whether a colour filter does to all that [paint] draws what it does to a
  /// colour.
  ///
  /// Impeller filters the colours of a gradient, not the pixels between them,
  /// and a blur not at all. What fades a see-through image, or a line that is
  /// thinner than a pixel, comes after the filter there. A factor of the canvas
  /// would have to get lighter instead.
  bool _takesFilter(Paint paint, {bool isImage = false}) {
    if (paint.colorFilter != null || paint.imageFilter != null) return false;
    if (!_isImpeller) return true;
    return _isPlain(paint) && !(isImage ? paint.color.a < 1 : _isFaint(paint));
  }

  static bool _isPlain(Paint paint) =>
      paint.colorFilter == null &&
      paint.imageFilter == null &&
      paint.shader == null &&
      paint.maskFilter == null;

  bool _isFaint(Paint paint) {
    final width = paint.strokeWidth;
    if (width == 0) return false;
    final transform = _canvas.getTransform();
    double squared(double x, double y) => x * x + y * y;
    final scale = math.max(
      squared(transform[0], transform[1]),
      squared(transform[4], transform[5]),
    );
    return width * width * scale < 1;
  }

  /// [standIn] with everything from [paint] but its blend mode and its filter
  /// for colours. The miter limit is always the default: native apps can't read
  /// it.
  static Paint _like(Paint paint, Paint standIn) => standIn
    ..color = paint.color
    ..style = paint.style
    ..strokeWidth = paint.strokeWidth
    ..strokeCap = paint.strokeCap
    ..strokeJoin = paint.strokeJoin
    ..isAntiAlias = paint.isAntiAlias
    ..filterQuality = paint.filterQuality
    ..maskFilter = paint.maskFilter
    ..shader = paint.shader;

  Color? _lastTint;
  ColorFilter? _lastFactor;

  /// [_onWhite] for a white raster in the colour of [tint]: what it leaves of
  /// each channel only depends on how opaque the raster is.
  ColorFilter _whiteTimes(Color tint) {
    if (tint == _lastTint) return _lastFactor!;
    double taken(double channel) => -tint.a * (1 - channel);
    _lastTint = tint;
    return _lastFactor = ColorFilter.matrix([
      ...[0, 0, 0, taken(tint.r), 255],
      ...[0, 0, 0, taken(tint.g), 255],
      ...[0, 0, 0, taken(tint.b), 255],
      ...[0, 0, 0, 0, 255],
    ]);
  }

  // ── Several things in one call ────────────────────────────────────────

  final Flut5OverlapIndex _drawn = Flut5OverlapIndex();

  /// Whether what overlaps within one call with [paint] isn't blended with each
  /// other.
  bool _blendsOnce(Paint paint) {
    final mode = paint.blendMode;
    final last = _isImpeller ? _lastOnImpeller : _lastOnSkia;
    if (mode.index <= last.index) return false;
    // [_multiply] then is one call that multiplies by one after the other.
    return mode != BlendMode.multiply ||
        !_backdrop.isCovered ||
        !_takesFilter(paint);
  }

  /// Has [draw] draw [count] things from one to another in as many calls as it
  /// takes for none to overlap within a call.
  void _drawApart(
    int count,
    Rect Function(int index) boxOf,
    void Function(int from, int to) draw,
  ) {
    _drawn.clear();
    var from = 0;
    for (var i = 0; i < count; i++) {
      final Rect(:left, :top, :right, :bottom) = boxOf(i);
      if (_drawn.overlaps(left, top, right, bottom)) {
        draw(from, i);
        _drawn.clear();
        from = i;
      }
      _drawn.add(left, top, right, bottom);
    }
    draw(from, count);
  }

  @override
  void drawRawPoints(ui.PointMode pointMode, Float32List points, Paint paint) {
    final isDots = pointMode == ui.PointMode.points;
    final length = isDots ? 2 : 4;
    final count = points.length ~/ length;
    if (count < 2 || pointMode == ui.PointMode.polygon || !_blendsOnce(paint)) {
      _draw(paint, (paint) {
        _canvas.drawRawPoints(pointMode, points, paint);
      });
      return;
    }
    // As far as the corners of a square cap, if the line is turned, and a pixel
    // more for a smooth edge.
    final isSquare = !isDots && paint.strokeCap == StrokeCap.square;
    final reach = paint.strokeWidth * (isSquare ? math.sqrt1_2 : .5) + 1;
    _drawApart(
      count,
      (index) {
        final at = index * length;
        return Rect.fromPoints(
          Offset(points[at], points[at + 1]),
          Offset(points[at + length - 2], points[at + length - 1]),
        ).inflate(reach);
      },
      (from, to) {
        final part = Float32List.sublistView(
          points,
          from * length,
          to * length,
        );
        _draw(paint, (paint) {
          _canvas.drawRawPoints(pointMode, part, paint);
        });
      },
    );
  }

  @override
  void drawRawAtlas(
    ui.Image atlas,
    Float32List rstTransforms,
    Float32List rects,
    Int32List? colors,
    BlendMode? blendMode,
    Rect? cullRect,
    Paint paint,
  ) {
    void draw(int from, int to) {
      final transforms = Float32List.sublistView(
        rstTransforms,
        from * 4,
        to * 4,
      );
      final sources = Float32List.sublistView(rects, from * 4, to * 4);
      final tints = colors == null
          ? null
          : Int32List.sublistView(colors, from, to);
      void call(Paint paint) => _canvas.drawRawAtlas(
        atlas,
        transforms,
        sources,
        tints,
        blendMode,
        cullRect,
        paint,
      );
      // Impeller would filter all of the sprites as one picture.
      _isImpeller ? call(paint) : _draw(paint, call);
    }

    final count = rects.length ~/ 4;
    final blendsOnce = _isImpeller
        ? paint.blendMode.index > _lastOnImpeller.index
        : _blendsOnce(paint);
    if (count < 2 || !blendsOnce) {
      draw(0, count);
      return;
    }
    _drawApart(count, (index) {
      final at = index * 4;
      final cos = rstTransforms[at], sin = rstTransforms[at + 1];
      final x = rstTransforms[at + 2], y = rstTransforms[at + 3];
      final width = rects[at + 2] - rects[at];
      final height = rects[at + 3] - rects[at + 1];
      // From the corner at x, y along both sides.
      final right = cos * width, down = sin * width;
      final left = -sin * height, below = cos * height;
      return Rect.fromLTRB(
        x + math.min(0, right) + math.min(0, left) - 1,
        y + math.min(0, down) + math.min(0, below) - 1,
        x + math.max(0, right) + math.max(0, left) + 1,
        y + math.max(0, down) + math.max(0, below) + 1,
      );
    }, draw);
  }

  @override
  void drawPoints(ui.PointMode pointMode, List<Offset> points, Paint paint) {
    final coordinates = Float32List(points.length * 2);
    for (var i = 0; i < points.length; i++) {
      coordinates[i * 2] = points[i].dx;
      coordinates[i * 2 + 1] = points[i].dy;
    }
    drawRawPoints(pointMode, coordinates, paint);
  }

  // ── One thing in one call ─────────────────────────────────────────────

  @override
  void drawPaint(Paint paint) => _draw(paint, _canvas.drawPaint);

  @override
  void drawLine(Offset p1, Offset p2, Paint paint) =>
      _draw(paint, (paint) => _canvas.drawLine(p1, p2, paint));

  @override
  void drawRect(Rect rect, Paint paint) =>
      _draw(paint, (paint) => _canvas.drawRect(rect, paint));

  @override
  void drawRRect(RRect rrect, Paint paint) =>
      _draw(paint, (paint) => _canvas.drawRRect(rrect, paint));

  @override
  void drawDRRect(RRect outer, RRect inner, Paint paint) =>
      _draw(paint, (paint) => _canvas.drawDRRect(outer, inner, paint));

  @override
  void drawRSuperellipse(ui.RSuperellipse rsuperellipse, Paint paint) =>
      _draw(paint, (paint) => _canvas.drawRSuperellipse(rsuperellipse, paint));

  @override
  void drawOval(Rect rect, Paint paint) =>
      _draw(paint, (paint) => _canvas.drawOval(rect, paint));

  @override
  void drawCircle(Offset c, double radius, Paint paint) =>
      _draw(paint, (paint) => _canvas.drawCircle(c, radius, paint));

  @override
  void drawArc(
    Rect rect,
    double startAngle,
    double sweepAngle,
    bool useCenter,
    Paint paint,
  ) => _draw(
    paint,
    (paint) => _canvas.drawArc(rect, startAngle, sweepAngle, useCenter, paint),
  );

  @override
  void drawPath(Path path, Paint paint) =>
      _draw(paint, (paint) => _canvas.drawPath(path, paint));

  @override
  void drawImage(ui.Image image, Offset offset, Paint paint) => _draw(
    paint,
    (paint) => _canvas.drawImage(image, offset, paint),
    isImage: true,
  );

  @override
  void drawImageRect(ui.Image image, Rect src, Rect dst, Paint paint) => _draw(
    paint,
    (paint) => _canvas.drawImageRect(image, src, dst, paint),
    isImage: true,
  );

  // ── Passed on ─────────────────────────────────────────────────────────

  @override
  void drawColor(Color color, BlendMode blendMode) =>
      _canvas.drawColor(color, blendMode);

  @override
  void drawImageNine(ui.Image image, Rect center, Rect dst, Paint paint) =>
      _canvas.drawImageNine(image, center, dst, paint);

  @override
  void drawPicture(ui.Picture picture) => _canvas.drawPicture(picture);

  @override
  void drawParagraph(ui.Paragraph paragraph, Offset offset) =>
      _canvas.drawParagraph(paragraph, offset);

  @override
  void drawVertices(ui.Vertices vertices, BlendMode blendMode, Paint paint) {
    void draw(Paint paint) => _canvas.drawVertices(vertices, blendMode, paint);
    // Impeller filters the shader's colours before it blends those of the
    // corners with them.
    _isImpeller ? draw(paint) : _draw(paint, draw);
  }

  @override
  void drawAtlas(
    ui.Image atlas,
    List<RSTransform> transforms,
    List<Rect> rects,
    List<Color>? colors,
    BlendMode? blendMode,
    Rect? cullRect,
    Paint paint,
  ) => _canvas.drawAtlas(
    atlas,
    transforms,
    rects,
    colors,
    blendMode,
    cullRect,
    paint,
  );

  @override
  void drawShadow(
    Path path,
    Color color,
    double elevation,
    bool transparentOccluder,
  ) => _canvas.drawShadow(path, color, elevation, transparentOccluder);

  @override
  int getSaveCount() => _canvas.getSaveCount();

  @override
  void translate(double dx, double dy) => _canvas.translate(dx, dy);

  @override
  void scale(double sx, [double? sy]) => _canvas.scale(sx, sy);

  @override
  void rotate(double radians) => _canvas.rotate(radians);

  @override
  void skew(double sx, double sy) => _canvas.skew(sx, sy);

  @override
  void transform(Float64List matrix4) => _canvas.transform(matrix4);

  @override
  Float64List getTransform() => _canvas.getTransform();

  @override
  void clipRect(
    Rect rect, {
    ui.ClipOp clipOp = ui.ClipOp.intersect,
    bool doAntiAlias = true,
  }) {
    _isClipped = true;
    _canvas.clipRect(rect, clipOp: clipOp, doAntiAlias: doAntiAlias);
  }

  @override
  void clipRRect(RRect rrect, {bool doAntiAlias = true}) {
    _isClipped = true;
    _canvas.clipRRect(rrect, doAntiAlias: doAntiAlias);
  }

  @override
  void clipRSuperellipse(
    ui.RSuperellipse rsuperellipse, {
    bool doAntiAlias = true,
  }) {
    _isClipped = true;
    _canvas.clipRSuperellipse(rsuperellipse, doAntiAlias: doAntiAlias);
  }

  @override
  void clipPath(Path path, {bool doAntiAlias = true}) {
    _isClipped = true;
    _canvas.clipPath(path, doAntiAlias: doAntiAlias);
  }

  @override
  Rect getLocalClipBounds() => _canvas.getLocalClipBounds();

  @override
  Rect getDestinationClipBounds() => _canvas.getDestinationClipBounds();

  /// Lets the package compile with a later Flutter whose [Canvas] has more
  /// methods than the ones above, which are all that is drawn with here.
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// What is known of the pixels that are drawn on: those of the canvas, or of a
/// layer.
class _Backdrop({
  /// The mode the layer will be drawn with.
  final BlendMode? layerMode,
  bool isOpaque = false,
}) {
  this : _fillsCanvas = isOpaque;

  final bool _fillsCanvas;

  /// Whether they are opaque wherever something is drawn.
  bool isCovered = false;

  /// Whether they are opaque inside of the canvas. What is drawn past its edges
  /// can still land on nothing.
  bool get isOpaque => isCovered || _fillsCanvas;
}
