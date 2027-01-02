import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/foundation.dart'
    show kIsWasm, kIsWeb, visibleForTesting;

import 'flut5_facets.dart';
import 'flut5_figure_cache.dart';
import 'flut5_frame_sheet.dart';
import 'flut5_light.dart';
import 'flut5_mark_list.dart';
import 'flut5_mesh_canvas.dart';
import 'flut5_mesh_balance.dart';
import 'flut5_mesh_contour.dart';
import 'flut5_mesh_paints.dart';
import 'flut5_pixel_coverage.dart';
import 'flut5_shaders.dart';
import 'flut5_soft_fill.dart';
import 'flut5_soft_stamps.dart';
import 'flut5_traced_path.dart';

part 'flut5_shape_mesh_contours.dart';
part 'flut5_shape_mesh_facets.dart';
part 'flut5_shape_mesh_figures.dart';
part 'flut5_shape_mesh_marks.dart';
part 'flut5_shape_mesh_pixels.dart';
part 'flut5_shape_mesh_tiny.dart';

/// Simple shapes of any colours, in the order they are drawn, as one mesh of
/// triangles that takes a single canvas call.
///
/// For browsers, where a canvas call is dear: each one sets up a paint in
/// Skia's WebAssembly module, about ten calls into it. A sketch where every
/// shape has another colour needs a call for each.
///
/// The triangles reach half a device pixel past a shape's edges, and
/// `shaders/flut5_shapes.frag` works out from the texture coordinates how much
/// of each pixel is covered. That is also how Skia draws such shapes, only that
/// it has a less exact way for circles and lines in some places. There an edge
/// is closer to the truth here. A translucent colour may be one of 255 levels
/// off, because a corner's colour has 8 bits per channel.
///
/// The methods that add something return whether that is possible. What a
/// shape added before it wasn't is still in the mesh: go back to a [mark].
class Flut5ShapeMesh({
  /// Whether it is for a whole frame, that a [Flut5TrailSurface] draws. Then
  /// it takes what else a frame has as well: fills, changes of the blend mode
  /// and long runs of sprites, each a part of its own.
  final bool _isFrame = false,

  /// The paints to draw it with and the figures it knows, if it shares them
  /// with other meshes.
  Flut5MeshPaints? paints,
  Flut5FigureCache? figures,
}) {
  this
    : _paints = paints ?? Flut5MeshPaints(),
      _figures = figures ?? Flut5FigureCache();

  /// Whether this platform draws meshes. Others are quick at canvas calls.
  static bool get isUsed => debugIsUsed ?? kIsWeb;

  /// Stands in for [kIsWeb] in tests.
  @visibleForTesting
  static bool? debugIsUsed;

  /// Corners in one canvas call. WebAssembly has to copy them to its stack.
  static const int _mostVerticesPerCall = 65535;

  /// Once there are this many, it's time to draw them. It keeps the arrays
  /// below at 10 MB.
  static const int _manyVertices = 4 * _mostVerticesPerCall;
  bool get isFull => _vertexCount >= _manyVertices;

  Float32List _positions = Float32List(2 * _firstCapacity);
  Float32List _coordinates = Float32List(2 * _firstCapacity);
  Int32List _colors = Int32List(_firstCapacity);
  static const int _firstCapacity = 1024;

  int _vertexCount = 0;

  /// The corners of everything in it, with those of sprites in runs.
  int get cornerCount => _vertexCount + 4 * _spriteCount;

  /// The parts that need a canvas call each, of which [_partCount] are in use.
  final List<Flut5MeshPart> _parts = [Flut5MeshPart()];
  int _partCount = 1;
  Flut5MeshPart get _part => _parts[_partCount - 1];

  bool get isEmpty => _vertexCount == 0 && _partCount == 1;

  /// What the shapes added from now on are cut off at, in a whole frame.
  RRect? get clip => _clip;
  RRect? _clip;
  set clip(RRect? value) {
    assert(_isFrame);
    if (value == _clip) return;
    _clip = value;
    _openPart(_part.mode, isLight: _part.isLight);
  }

  /// How many of its shapes have edges that come out a little different in
  /// canvas calls. Rects aren't among them, nor are images and text.
  int _ownEdges = 0;

  /// How many device pixels there are to a unit of the canvas, if the canvas
  /// lies exactly on them. Then a shape that has no triangles can be added pixel
  /// by pixel, see [Flut5MeshPixels]. `0` if not.
  double pixelRatio = 0;

  /// Whether shapes smaller than a pixel only have to give off the right light,
  /// see [Flut5MeshTiny].
  bool addsTiny = false;

  /// Whether each pixel is seen by itself, as in a pixelate scope. A circle that
  /// is smaller than one, and an outline that is thinner, then have to be as
  /// bright as on a canvas: see [Flut5MeshTiny._addTinyDot] and
  /// [Flut5MeshTiny._addThinSides].
  bool showsPixels = false;

  /// How many pixels were looked at for that.
  int _pixelWork = 0;

  /// Whether images and text may be added.
  bool takesImages = true;

  void clear() {
    _ownEdges = 0;
    _pixelWork = 0;
    _vertexCount = 0;
    _spriteCount = 0;
    _partCount = 1;
    _clip = null;
    _parts[0].start(0, BlendMode.srcOver);
  }

  /// Takes what is drawn on it into the mesh, for items with images or text.
  late final Flut5MeshCanvas canvas = Flut5MeshCanvas(this);

  // ── Where shapes go ───────────────────────────────────────────────────

  double _xx = 1, _yx = 0, _xy = 0, _yy = 1, _dx = 0, _dy = 0;

  /// Device pixels per unit of the shapes' coordinates.
  double get scale => _scale;
  double _scale = 1;

  /// Places the shapes to come: their x axis points along ([xx], [yx]) on the
  /// canvas and their y axis along ([xy], [yy]), which have the same length and
  /// are at a right angle. A unit is [scale] device pixels long.
  void place(
    double xx,
    double yx,
    double xy,
    double yy,
    double dx,
    double dy, {
    required double scale,
  }) {
    _xx = xx;
    _yx = yx;
    _xy = xy;
    _yy = yy;
    _dx = dx;
    _dy = dy;
    _scale = scale;
  }

  final List<_Place> _outerPlaces = [];

  /// Moves on to the coordinates of a shape that is drawn on a canvas turned
  /// and scaled for it: its x axis points along ([a], [b]), and its origin is
  /// at ([dx], [dy]). [leave] goes back.
  void enter(double a, double b, double dx, double dy) {
    final outer = _Place(_xx, _yx, _xy, _yy, _dx, _dy, _scale);
    _outerPlaces.add(outer);
    _xx = outer.xx * a + outer.xy * b;
    _yx = outer.yx * a + outer.yy * b;
    _xy = outer.xy * a - outer.xx * b;
    _yy = outer.yy * a - outer.yx * b;
    _dx = outer.xx * dx + outer.xy * dy + outer.dx;
    _dy = outer.yx * dx + outer.yy * dy + outer.dy;
    _scale = outer.scale * math.sqrt(a * a + b * b);
  }

  void leave() {
    final outer = _outerPlaces.removeLast();
    place(
      outer.xx,
      outer.yx,
      outer.xy,
      outer.yy,
      outer.dx,
      outer.dy,
      scale: outer.scale,
    );
  }

  // ── Going back ────────────────────────────────────────────────────────

  /// How far the mesh is filled, to [goBackTo] later.
  Flut5MeshMark get mark => Flut5MeshMark()..take(this);

  void goBackTo(Flut5MeshMark mark) {
    _ownEdges = mark._ownEdges;
    _vertexCount = mark._vertexCount;
    _partCount = mark._partCount;
    _part.images.cutTo(mark._imageCount);
  }

  // ── Paints ────────────────────────────────────────────────────────────

  Paint? _lastFill;
  int _lastFillColor = 0;
  bool _lastFillIsPlain = false;
  BlendMode _lastFillMode = BlendMode.srcOver;
  Paint? _lastStroke;
  int _lastStrokeColor = 0;
  double _lastStrokeWidth = 0;
  double _lastStrokeScale = 0;
  bool _lastStrokeIsPlain = false;
  bool _lastStrokeIsLight = false;
  BlendMode _lastStrokeMode = BlendMode.srcOver;

  /// Whether [paint] is nothing but a colour and a blend mode the mesh takes.
  /// If so, [_lastFillColor] is the colour.
  bool _takesFill(Paint paint) {
    // Paints don't change once they are queued.
    if (!identical(paint, _lastFill)) {
      _lastFill = paint;
      _lastFillColor = paint.color.toARGB32();
      _lastFillIsPlain = _isPlain(paint);
      _lastFillMode = paint.blendMode;
    }
    return _lastFillIsPlain && takesMode(_lastFillMode);
  }

  /// [_takesFill] for outlines, with [_lastStrokeWidth] for the width. They may
  /// only add light too.
  ///
  /// A line can't cover less than a pixel from side to side. One that is thinner
  /// has a fainter colour instead, as it does on a canvas.
  bool _takesStroke(Paint paint) {
    _readStroke(paint);
    return _lastStrokeIsPlain &&
        takesMode(_lastStrokeMode, isLight: _lastStrokeIsLight);
  }

  void _readStroke(Paint paint) {
    if (!identical(paint, _lastStroke) || _scale != _lastStrokeScale) {
      _lastStroke = paint;
      _lastStrokeScale = _scale;
      final light = Flut5Light.colorOf(paint);
      _lastStrokeIsLight = light != null;
      _lastStrokeColor = light ?? paint.color.toARGB32();
      _lastStrokeWidth = paint.strokeWidth;
      final pixels = _lastStrokeWidth * _scale;
      if (pixels > 0 && pixels < _thinnest) {
        final alpha = ((_lastStrokeColor >>> 24) * pixels).round();
        _lastStrokeColor = alpha << 24 | _lastStrokeColor & 0xFFFFFF;
        _lastStrokeWidth = _thinnest / _scale * (1 + 1e-12);
      }
      // One that is as wide as no number is nothing to draw with triangles.
      _lastStrokeIsPlain =
          _lastStrokeWidth < double.infinity &&
          _isPlain(paint, isLight: light != null);
      _lastStrokeMode = paint.blendMode;
    }
  }

  static int _colorOf(Paint paint) =>
      Flut5Light.colorOf(paint) ?? paint.color.toARGB32();

  /// Whether the canvas multiplies by one triangle after the other, see
  /// [Flut5BlendCanvas.multipliesInOneCall].
  bool canMultiply = false;

  /// Whether the mesh can take something that blends with [mode]: the same as
  /// what is in it, or if it is empty, one of those the GPU does by itself, one
  /// triangle after the other. In them a pixel that is half covered changes by
  /// half as much.
  ///
  /// [BlendMode.multiply] is one of them only if [canMultiply]. What only adds
  /// light, as [Flut5Light] does, is a part of its own.
  bool takesMode(BlendMode mode, {bool isLight = false}) {
    if (mode == _part.mode && isLight == _part.isLight && !_part.isClosed) {
      return true;
    }
    if (isLight && Flut5Shaders.shapesOfLight == null) return false;
    if (mode != BlendMode.srcOver &&
        mode != BlendMode.plus &&
        mode != BlendMode.screen &&
        !(mode == BlendMode.multiply && canMultiply)) {
      return false;
    }
    if (isEmpty) {
      _part
        ..mode = mode
        ..isLight = isLight;
    } else if (_isFrame) {
      final part = _part;
      if (!part.isClosed && _vertexCount == part.firstVertex) {
        part
          ..mode = mode
          ..isLight = isLight;
      } else {
        // A surface can draw both at once if images keep their places.
        final next = _openPart(mode, isLight: isLight);
        if (!part.isClosed) next.images.take(part.images);
      }
    } else {
      return false;
    }
    return true;
  }

  static bool _isPlain(Paint paint, {bool isLight = false}) =>
      paint.isAntiAlias &&
      (isLight || paint.shader == null) &&
      paint.maskFilter == null &&
      paint.colorFilter == null &&
      paint.imageFilter == null;

  // ── Shapes ────────────────────────────────────────────────────────────

  /// Thinner lines and rects than this, in device pixels, fade in a way of
  /// their own.
  static const double _thinnest = 1;

  /// Adds a circle, filled or outlined as [paint] says.
  bool addCircle(double x, double y, double radius, Paint paint) =>
      _addCircle(x, y, radius, paint) ||
      _addTinyDot(x, y, radius, radius, paint) ||
      _addTinyOval(x, y, radius, radius, paint) ||
      _addPixels(paint, (path) => path.addOval(_around(x, y, radius)));

  static Rect _around(double x, double y, double radius) =>
      Rect.fromLTRB(x - radius, y - radius, x + radius, y + radius);

  bool _addCircle(double x, double y, double radius, Paint paint) {
    _ownEdges++;
    if (paint.style == PaintingStyle.fill) {
      return _takesFill(paint) && _addDisc(x, y, radius, _lastFillColor);
    }
    return _takesStroke(paint) &&
        _addRing(x, y, radius, _lastStrokeWidth, _lastStrokeColor);
  }

  /// Adds circles of one [radius] around the `x, y` pairs in [centers], or
  /// those of them from [start] to [end].
  bool addCircles(
    Float32List centers,
    double radius,
    Paint paint, [
    int start = 0,
    int? end,
  ]) {
    _ownEdges++;
    if (!_takesFill(paint)) return false;
    end ??= centers.length;
    for (var i = start; i + 1 < end; i += 2) {
      final x = centers[i], y = centers[i + 1];
      if (!_addDisc(x, y, radius, _lastFillColor) &&
          !_addTinyDot(x, y, radius, radius, paint) &&
          !_addTinyOval(x, y, radius, radius, paint) &&
          !_addPixels(paint, (path) => path.addOval(_around(x, y, radius)))) {
        return false;
      }
    }
    return true;
  }

  /// Adds upright squares with [side] around the `x, y` pairs in [centers], or
  /// those of them from [start] to [end].
  bool addSquares(
    Float32List centers,
    double side,
    Paint paint, [
    int start = 0,
    int? end,
  ]) {
    if (!_takesFill(paint)) return false;
    final half = side / 2;
    end ??= centers.length;
    for (var i = start; i + 1 < end; i += 2) {
      final x = centers[i], y = centers[i + 1];
      if (!_addBox(x, y, half, half, 1, 0, _lastFillColor) &&
          !_addTinyBox(x, y, half, half, 1, 0, _lastFillColor) &&
          !_addPixels(paint, (path) => path.addRect(_around(x, y, half)))) {
        return false;
      }
    }
    return true;
  }

  /// Adds the lines between each two of the `x, y` pairs in [ends], with the
  /// width and the caps of [paint], or those of them from [start] to [end].
  bool addLines(Float32List ends, Paint paint, [int start = 0, int? end]) {
    end ??= ends.length;
    for (var i = start; i + 3 < end; i += 4) {
      if (!addLine(ends[i], ends[i + 1], ends[i + 2], ends[i + 3], paint)) {
        return false;
      }
    }
    return true;
  }

  /// Adds the line from ([x1], [y1]) to ([x2], [y2]).
  bool addLine(double x1, double y1, double x2, double y2, Paint paint) {
    _ownEdges++;
    if (!_takesStroke(paint)) return false;
    final half = _lastStrokeWidth / 2, cap = paint.strokeCap;
    return _addThinLine(x1, y1, x2, y2, paint) ||
        _addLine(x1, y1, x2, y2, half, cap, _lastStrokeColor) ||
        _addTinyLine(x1, y1, x2, y2, paint) ||
        _addPixels(paint, (path) {
          path
            ..moveTo(x1, y1)
            ..lineTo(x2, y2);
        });
  }

  /// Adds a rect, filled or outlined as [paint] says.
  bool addRect(Rect rect, Paint paint) =>
      _addRect(rect, paint) ||
      _addTinyRect(rect, 0, paint) ||
      _addPixels(paint, (path) => path.addRect(rect));

  bool _addRect(Rect rect, Paint paint) {
    final x = (rect.left + rect.right) / 2, y = (rect.top + rect.bottom) / 2;
    final halfWidth = (rect.right - rect.left).abs() / 2;
    final halfHeight = (rect.bottom - rect.top).abs() / 2;
    if (paint.style == PaintingStyle.fill) {
      return _takesFill(paint) &&
          _addBox(x, y, halfWidth, halfHeight, 1, 0, _lastFillColor);
    }
    if (!_takesStroke(paint)) return false;
    if (_isTurned && _hasThinSides(paint.strokeWidth)) {
      return _addThinFrame(x, y, halfWidth, halfHeight, 1, 0, _lastStrokeColor);
    }
    return paint.strokeJoin == StrokeJoin.miter &&
        _addFrame(
          x,
          y,
          halfWidth,
          halfHeight,
          1,
          0,
          _lastStrokeWidth,
          _lastStrokeColor,
        );
  }

  /// Adds a rounded rect whose corners are all quarters of one circle, filled
  /// or outlined as [paint] says.
  bool addCard(RRect card, Paint paint) =>
      _addCard(card, paint) ||
      _addTinyCard(card, paint) ||
      _addPixels(paint, (path) => path.addRRect(card));

  bool _addCard(RRect card, Paint paint) {
    _ownEdges++;
    var radius = card.tlRadiusX;
    if (radius != card.tlRadiusY ||
        radius != card.trRadiusX ||
        radius != card.trRadiusY ||
        radius != card.blRadiusX ||
        radius != card.blRadiusY ||
        radius != card.brRadiusX ||
        radius != card.brRadiusY) {
      return false;
    }
    final halfWidth = card.width / 2, halfHeight = card.height / 2;
    // Where two of them don't fit next to each other, all get smaller.
    radius = math.min(radius, math.min(halfWidth, halfHeight));
    final x = card.left + halfWidth, y = card.top + halfHeight;
    if (paint.style == PaintingStyle.fill) {
      return _takesFill(paint) &&
          _addFilledCard(x, y, halfWidth, halfHeight, radius, _lastFillColor);
    }
    return _takesStroke(paint) &&
        _addCardOutline(
          x,
          y,
          halfWidth,
          halfHeight,
          radius,
          _lastStrokeWidth,
          _lastStrokeColor,
        );
  }

  // The cards and ellipses that follow are turned by the angle with this `cos`
  // and `sin`, if they are given.

  bool _addFilledCard(
    double x,
    double y,
    double halfWidth,
    double halfHeight,
    double radius,
    int color, [
    double cos = 1,
    double sin = 0,
  ]) =>
      _startDisc(radius) &&
      _addRoundBox(
        x,
        y,
        halfWidth - radius,
        halfHeight - radius,
        radius,
        cos,
        sin,
        color,
      );

  bool _addCardOutline(
    double x,
    double y,
    double halfWidth,
    double halfHeight,
    double radius,
    double width,
    int color, [
    double cos = 1,
    double sin = 0,
  ]) {
    final reach = radius + width / 2;
    if (width * _scale > _widestRing || reach * _scale > _largestRing) {
      if (sin != 0) return false;
      _traceCard(x, y, halfWidth, halfHeight, radius, reach: reach);
      return _addOutline(width / 2, color);
    }
    // The middle has to be clear of the outline.
    if (!((reach - width) * _scale >= 1)) return false;
    return width * _scale >= _thinnest &&
        _startRing(reach, width) &&
        _addRoundBox(
          x,
          y,
          halfWidth - radius,
          halfHeight - radius,
          reach,
          cos,
          sin,
          color,
        );
  }

  /// Adds the ellipse inside [rect], filled or outlined as [paint] says.
  bool addEllipse(Rect rect, Paint paint) =>
      _addEllipse(rect, paint) ||
      _addNarrowEllipse(rect, paint) ||
      _addTinyEllipse(rect, paint) ||
      _addPixels(paint, (path) => path.addOval(rect));

  bool _addEllipse(Rect rect, Paint paint) {
    _ownEdges++;
    final x = (rect.left + rect.right) / 2, y = (rect.top + rect.bottom) / 2;
    final radiusX = (rect.right - rect.left).abs() / 2;
    final radiusY = (rect.bottom - rect.top).abs() / 2;
    if ((radiusX - radiusY).abs() * _scale < 1 / 256) {
      return _addCircle(x, y, radiusX, paint);
    }
    if (!_isCurve(radiusX, radiusY)) return false;
    if (paint.style == PaintingStyle.fill) {
      return _takesFill(paint) &&
          _addFilledEllipse(x, y, radiusX, radiusY, _lastFillColor);
    }
    if (!_takesStroke(paint)) return false;
    final half = _lastStrokeWidth / 2;
    if (!(2 * half * _scale >= _thinnest)) return false;
    return _addEllipseOutline(x, y, radiusX, radiusY, half, _lastStrokeColor);
  }

  /// Adds the polygon with these [corners], `x, y` pairs, filled or outlined
  /// as [paint] says.
  bool addPolygon(Float32List corners, Paint paint) =>
      _addPolygon(corners, paint) ||
      _addPixels(paint, (path) {
        path.moveTo(corners[0], corners[1]);
        for (var i = 2; i + 1 < corners.length; i += 2) {
          path.lineTo(corners[i], corners[i + 1]);
        }
        path.close();
      });

  bool _addPolygon(Float32List corners, Paint paint) {
    _ownEdges++;
    if (paint.style == PaintingStyle.fill) {
      if (!_takesFill(paint)) return false;
      if (_tracePolygon(corners) && _addArea(_lastFillColor)) return true;
    } else {
      if (!_takesStroke(paint)) return false;
      final count = corners.length >> 1;
      if (_isOfThinSides(paint.strokeWidth, corners, count, isClosed: true)) {
        return _addThinSides(corners, count, isClosed: true);
      }
      if (paint.strokeJoin == StrokeJoin.miter &&
          _tracePolygon(corners) &&
          _addOutline(_lastStrokeWidth / 2, _lastStrokeColor)) {
        return true;
      }
    }
    return _addAnyPolygon(corners, paint);
  }

  // ── Straight edges ────────────────────────────────────────────────────

  /// Adds a rect around ([x], [y]) that is turned by the angle with this
  /// [cos] and [sin].
  bool _addBox(
    double x,
    double y,
    double halfWidth,
    double halfHeight,
    double cos,
    double sin,
    int color,
  ) {
    final wide = halfWidth * _scale, high = halfHeight * _scale;
    if (!(wide >= _thinnest / 2 && high >= _thinnest / 2) ||
        wide > _longest ||
        high > _longest) {
      return false;
    }
    final fringe = 0.5 / _scale;
    final reachX = halfWidth + fringe, reachY = halfHeight + fringe;
    _turn(x, y, cos, sin);
    _reserve(16);
    for (var side = -1.0; side <= 1; side += 2) {
      _startStrip();
      _corner(-reachX, side * reachY, -0.5, _high(-0.5), color);
      _corner(-reachX, 0, -0.5, _high(high), color);
      _corner(0, side * reachY, wide, _high(-0.5), color);
      _corner(0, 0, wide, _high(high), color);
      _corner(reachX, side * reachY, -0.5, _high(-0.5), color);
      _corner(reachX, 0, -0.5, _high(high), color);
      _endStrip();
    }
    return true;
  }

  /// Longer sides, in device pixels, leave too little precision.
  static const double _longest = 16000;

  /// The y coordinate for a distance to the nearest edge above or below.
  static double _high(double distance) => -distance - 16;

  /// Adds the outline of a rect: a band that has the distances to its outer and
  /// its inner edge.
  bool _addFrame(
    double x,
    double y,
    double halfWidth,
    double halfHeight,
    double cos,
    double sin,
    double width,
    int color,
  ) {
    final half = width / 2;
    if (!(width * _scale >= _thinnest)) return false;
    // The rect inside the outline, which may be gone.
    if (!(halfWidth > half && halfHeight > half)) return false;
    final fringe = 0.5 / _scale;
    if ((halfWidth - half) * _scale < 0.5 ||
        (halfHeight - half) * _scale < 0.5 ||
        halfWidth * _scale > _longest ||
        halfHeight * _scale > _longest) {
      return false;
    }
    _turn(x, y, cos, sin);
    _reserve(12);
    final across = width * _scale + 0.5, reach = half + fringe;
    _startStrip();
    for (var i = 0; i <= 4; i++) {
      final wayX = i == 1 || i == 2 ? 1.0 : -1.0;
      final wayY = i == 2 || i == 3 ? 1.0 : -1.0;
      _corner(
        wayX * (halfWidth + reach),
        wayY * (halfHeight + reach),
        -0.5,
        _high(across),
        color,
      );
      _corner(
        wayX * (halfWidth - reach),
        wayY * (halfHeight - reach),
        across,
        _high(-0.5),
        color,
      );
    }
    _endStrip();
    return true;
  }

  /// A distance to an edge that has no say.
  static const double _far = 32000;

  bool _addLine(
    double x1,
    double y1,
    double x2,
    double y2,
    double half,
    StrokeCap cap,
    int color,
  ) {
    final alongX = x2 - x1, alongY = y2 - y1;
    final length = math.sqrt(alongX * alongX + alongY * alongY);
    // A dot, or a line of nothing.
    if (!(length * _scale >= _thinnest)) return false;
    final x = (x1 + x2) / 2, y = (y1 + y2) / 2;
    final cos = alongX / length, sin = alongY / length;
    return switch (cap) {
      StrokeCap.butt => _addBox(x, y, length / 2, half, cos, sin, color),
      StrokeCap.square => _addBox(
        x,
        y,
        length / 2 + half,
        half,
        cos,
        sin,
        color,
      ),
      StrokeCap.round =>
        _startDisc(half) &&
            _addRoundBox(x, y, length / 2, 0, half, cos, sin, color),
    };
  }

  // ── Round edges ───────────────────────────────────────────────────────
  //
  // A cell of the shader's plane stands for a radius. So that few cells do for
  // all of them, a filled circle is enlarged until its radius is 64 to 128
  // units, and then a little more or less until it is one there is a cell for.
  // That makes its edge up to 0.4 % softer or sharper.

  static const double _discCell = 392;
  static const double _discsEnd = 3920;

  /// The largest and the smallest radius with a cell, in device pixels.
  static const double _largestDisc = 255;
  static const double _smallestRadius = 0.5;

  // The middle of the current cell, and units in it per unit of the shape.
  double _cellX = 0;
  double _cellY = 0;
  double _units = 1;

  // The last circle of [_addDot]: many in a row have one size.
  double _dotRadius = -1;
  double _dotScale = 0;
  double _dotReach = 0;
  double _dotLeft = 0;
  double _dotRight = 0;
  double _dotTop = 0;
  double _dotBottom = 0;

  /// Finds the cell for filled circles with [radius].
  bool _startDisc(double radius) {
    final pixels = radius * _scale;
    if (!(pixels >= _smallestRadius && pixels <= _largestDisc)) return false;
    // Rows go from the largest circles, enlarged least, to the smallest.
    var row = 0;
    var enlarged = pixels / 2;
    while (enlarged < 64) {
      enlarged *= 2;
      row++;
    }
    final column = ((enlarged - 64) * 2).round();
    _cellX = (column + 0.5) * _discCell;
    _cellY = (row + 0.5) * _discCell;
    _units = (64 + column / 2) / radius;
    return true;
  }

  // Outlines around circles have cells of their own, a column for a radius and
  // a row for a width. They aren't enlarged, but fitted too: by up to 0.8 %,
  // and the width with it, which is then up to a 128th of a pixel off.

  static const double _ringCell = 136;
  static const double _largestRing = 64;
  static const int _thinnestRing = 60;
  static const double _widestRing = 4;

  /// Finds the cell for outlines of [width] inside a circle with [radius].
  bool _startRing(double radius, double width) {
    final pixels = radius * _scale;
    if (!(pixels >= 1 && pixels <= _largestRing)) return false;
    var octave = 0;
    var size = 1.0;
    while (pixels >= 2 * size) {
      size *= 2;
      octave++;
    }
    final step = ((pixels / size - 1) * 64).round();
    final fitted = (1 + step / 64) * size;
    // A step of 64 is the first one of the next octave.
    final column = 64 * octave + step;
    final row = (width * _scale * fitted / pixels * 64).round() - _thinnestRing;
    _cellX = (column + 0.5) * _ringCell;
    _cellY = _discsEnd + (row + 0.5) * _ringCell;
    _units = fitted / radius;
    return true;
  }

  // Wider ones are enlarged as ellipses are, so that their outer edge is where it
  // belongs. The inner edge is up to a 64th of a pixel off.

  static const double _wideRingCell = 164;
  static const double _wideRingsStart = 48976;
  static const int _holeSteps = 2048;

  /// Finds the cell for outlines from [inner] to [outer].
  bool _startWideRing(double outer, double inner) {
    final pixels = outer * _scale;
    if (!(pixels >= 2 && pixels <= _largestRing)) return false;
    final hole = math.min(_holeSteps - 1, (inner / outer * _holeSteps).round());
    final size = (math.log(pixels / 2) * _ovalCells / 2).round();
    final column = (hole & 63) + 64 * (size % 6);
    final row = (hole >> 6) + 32 * (13 - size ~/ 6);
    _cellX = -(column + 0.5) * _wideRingCell;
    _cellY = _wideRingsStart + (row + 0.5) * _wideRingCell;
    _units = 64 / outer;
    return true;
  }

  bool _addDisc(double x, double y, double radius, int color) {
    // The corners of a mesh are 32-bit numbers, and one that isn't there takes
    // all shapes along.
    if (!(x < 1e30 && x > -1e30 && y < 1e30 && y > -1e30)) return false;
    if (_startDisc(radius)) {
      _addDiscQuad(x, y, radius, color);
      return true;
    }
    return _isCurve(radius, radius) &&
        _addFilledEllipse(x, y, radius, radius, color);
  }

  void _addDiscQuad(double x, double y, double radius, int color) {
    final reach = radius + 0.5 / _scale, units = reach * _units;
    _writeQuad(
      x,
      y,
      reach,
      reach,
      _cellX - units,
      _cellY - units,
      _cellX + units,
      _cellY + units,
      color,
    );
  }

  bool _addRing(double x, double y, double radius, double width, int color) {
    final pixels = width * _scale;
    if (!(pixels >= _thinnest)) return false;
    final outer = radius + width / 2, inner = radius - width / 2;
    if (inner * _scale < _smallestRadius) return false;
    if (pixels <= _widestRing && _startRing(outer, width)) {
      _addDiscQuad(x, y, outer, color);
      return true;
    }
    if (pixels > _widestRing && _startWideRing(outer, inner)) {
      _addDiscQuad(x, y, outer, color);
      return true;
    }
    if (pixels > _widestRing && outer * _scale <= _largestDisc) {
      return _addWideRing(x, y, outer, inner, color);
    }
    return _isCurve(radius, radius) &&
        _addEllipseOutline(x, y, radius, radius, width / 2, color);
  }

  /// Adds an outline as a band between two polygons in it, which is covered,
  /// with the outer edge around it and the inner edge inside.
  bool _addWideRing(double x, double y, double outer, double inner, int color) {
    const clearance = 0.55;
    if (inner * _scale < 1 || !_startDisc(inner)) return false;
    final innerX = -_cellX, innerY = _cellY, innerUnits = _units;
    // The corners of the inner polygon must not leave the cell, nor its sides
    // touch the edge.
    final far = outer - clearance / _scale;
    final near = math.min(far, (_discCell / 2 - 1) / innerUnits);
    final sides = inner + clearance / _scale;
    final count = math.max(5, (math.pi / math.acos(sides / near)).ceil());
    if (count > _mostRingCorners || !_startDisc(outer)) return false;
    _turn(x, y, 1, 0);
    _reserve(5 * count + 10);
    // A polygon around the circle, with its sides at the end of the fringe.
    final reach = (outer + 0.5 / _scale) / math.cos(math.pi / count);
    final circle = _circleOf(count);
    _startStrip();
    for (var i = 0; i <= count; i++) {
      final at = 2 * (i % count), cos = circle[at], sin = circle[at + 1];
      _roundCorner(reach * cos, reach * sin, _cellX, _cellY, _units, color);
      _roundCorner(far * cos, far * sin, _cellX, _cellY, _units, color);
    }
    _endStrip();
    _startStrip();
    for (var i = 0; i <= count; i++) {
      final at = 2 * (i % count), cos = circle[at], sin = circle[at + 1];
      _corner(far * cos, far * sin, _far, _high(_far), color);
      _corner(near * cos, near * sin, _far, _high(_far), color);
    }
    _endStrip();
    _startStrip();
    for (var i = 0; i < count; i++) {
      final at = 2 * _acrossFrom(i, count);
      final x = near * circle[at], y = near * circle[at + 1];
      _roundCorner(x, y, innerX, innerY, innerUnits, color);
    }
    _endStrip();
    return true;
  }

  /// A corner at ([x], [y]) of a shape around the middle of the cell at
  /// ([cellX], [cellY]).
  void _roundCorner(
    double x,
    double y,
    double cellX,
    double cellY,
    double units,
    int color,
  ) => _corner(x, y, cellX + x * units, cellY + y * units, color);

  static const int _mostRingCorners = 40;

  /// Adds a box with round corners in the current cell. The middles of their
  /// circles lie [halfWidth] and [halfHeight] from ([x], [y]).
  bool _addRoundBox(
    double x,
    double y,
    double halfWidth,
    double halfHeight,
    double radius,
    double cos,
    double sin,
    int color,
  ) {
    if (halfWidth * _scale > _longest || halfHeight * _scale > _longest) {
      return false;
    }
    final reach = radius + 0.5 / _scale;
    final units = reach * _units;
    _turn(x, y, cos, sin);
    if (halfHeight == 0) {
      // A line: its ends, and one strip between them.
      _reserve(10);
      _startStrip();
      for (var side = -1.0; side <= 1; side += 2) {
        final far = side * (halfWidth + reach), near = side * halfWidth;
        final outside = side < 0;
        final x1 = outside ? far : near, x2 = outside ? near : far;
        final u1 = outside ? _cellX - units : _cellX;
        final u2 = outside ? _cellX : _cellX + units;
        _corner(x1, -reach, u1, _cellY - units, color);
        _corner(x1, reach, u1, _cellY + units, color);
        _corner(x2, -reach, u2, _cellY - units, color);
        _corner(x2, reach, u2, _cellY + units, color);
      }
      _endStrip();
      return true;
    }
    _reserve(30);
    final farX = halfWidth + reach, farY = halfHeight + reach;
    final top = _cellY - units, bottom = _cellY + units;
    _addRoundRow(
      halfWidth,
      farX,
      units,
      -farY,
      top,
      -halfHeight,
      _cellY,
      color,
    );
    _addRoundRow(
      halfWidth,
      farX,
      units,
      -halfHeight,
      _cellY,
      halfHeight,
      _cellY,
      color,
    );
    _addRoundRow(
      halfWidth,
      farX,
      units,
      halfHeight,
      _cellY,
      farY,
      bottom,
      color,
    );
    return true;
  }

  /// Adds the row of a box with round corners from [y1] to [y2], where the
  /// cell has [v1] and [v2].
  void _addRoundRow(
    double nearX,
    double farX,
    double units,
    double y1,
    double v1,
    double y2,
    double v2,
    int color,
  ) {
    _startStrip();
    _corner(-farX, y1, _cellX - units, v1, color);
    _corner(-farX, y2, _cellX - units, v2, color);
    _corner(-nearX, y1, _cellX, v1, color);
    _corner(-nearX, y2, _cellX, v2, color);
    _corner(nearX, y1, _cellX, v1, color);
    _corner(nearX, y2, _cellX, v2, color);
    _corner(farX, y1, _cellX + units, v1, color);
    _corner(farX, y2, _cellX + units, v2, color);
    _endStrip();
  }

  // ── Any convex shape ──────────────────────────────────────────────────
  //
  // Its contour as points, each with the way it moves when the shape grows by
  // one. Rings of these points, moved in and out, make the edge.

  static const int mostCorners = 64;
  static const int _mostContourPoints = 512;

  /// Per point: where it is, and where it goes.
  final Float64List _contour = Float64List(4 * _mostContourPoints);
  int _contourLength = 0;

  /// The cosine and the sine of every step of a turn in [pieces] steps.
  static Float64List _circleOf(int pieces) {
    final known = _circles[pieces];
    if (known != null) return known;
    final circle = Float64List(2 * pieces);
    for (var i = 0; i < pieces; i++) {
      final turn = 2 * math.pi * i / pieces;
      circle[2 * i] = math.cos(turn);
      circle[2 * i + 1] = math.sin(turn);
    }
    return _circles[pieces] = circle;
  }

  static final List<Float64List?> _circles = List.filled(
    _mostContourPoints,
    null,
  );

  void _tracePoint(double x, double y, double growX, double growY) {
    final at = 4 * _contourLength++;
    _contour[at] = x;
    _contour[at + 1] = y;
    _contour[at + 2] = growX;
    _contour[at + 3] = growY;
  }

  /// How many straight pieces a full turn with [radius] takes for them to stay
  /// within a 48th of a device pixel of it, on either side. The same for every
  /// quarter.
  int _piecesFor(double radius) =>
      4 *
      (math.pi / 2 * math.sqrt(3 * radius * _scale)).ceil().clamp(
        3,
        _mostContourPoints ~/ 4 - 2,
      );

  /// How much larger than its curve to make a contour of so many [pieces] for
  /// half of every piece to be outside.
  static double _bulgeOf(int pieces) {
    final step = 2 * math.pi / pieces;
    return 1 + step * step / 16;
  }

  void _traceEllipse(
    double x,
    double y,
    double radiusX,
    double radiusY, {
    int? pieces,
  }) {
    _traced = null;
    pieces ??= _piecesFor(math.max(radiusX, radiusY));
    final contour = _contour, circle = _circleOf(pieces);
    final bulge = _bulgeOf(pieces);
    final wide = radiusX * bulge, high = radiusY * bulge;
    for (var i = 0, at = 0; i < 2 * pieces; i += 2, at += 4) {
      final cos = circle[i], sin = circle[i + 1];
      final growX = cos * radiusY, growY = sin * radiusX;
      final unit = 1 / math.sqrt(growX * growX + growY * growY);
      contour[at] = x + wide * cos;
      contour[at + 1] = y + high * sin;
      contour[at + 2] = growX * unit;
      contour[at + 3] = growY * unit;
    }
    _contourLength = pieces;
  }

  /// Whether a contour can follow an ellipse. The ends of a thin one bend too
  /// sharply, and a very large one takes too many points.
  bool _isCurve(double radiusX, double radiusY) {
    final long = math.max(radiusX, radiusY), short = math.min(radiusX, radiusY);
    return short * short / long * _scale >= 1 && long * _scale <= _largestCurve;
  }

  static const double _largestCurve = 2000;

  bool _addFilledEllipse(
    double x,
    double y,
    double radiusX,
    double radiusY,
    int color, [
    double cos = 1,
    double sin = 0,
  ]) {
    final wide = radiusX * _scale, high = radiusY * _scale;
    if (math.max(wide, high) > _largestOval) {
      if (sin != 0) return false;
      _traceEllipse(x, y, radiusX, radiusY);
      return _addArea(color, bendsGently: true);
    }
    final column = (math.log(wide) * _ovalCells).round();
    final row = (math.log(high) * _ovalCells).round();
    final cellX = -(column + 0.5) * _ovalCell;
    final cellY = _discsEnd + (row + 0.5) * _ovalCell;
    final unitsX = 64 + 32 / wide, unitsY = 64 + 32 / high;
    _writeQuad(
      x,
      y,
      radiusX + 0.5 / _scale,
      radiusY + 0.5 / _scale,
      cellX - unitsX,
      cellY - unitsY,
      cellX + unitsX,
      cellY + unitsY,
      color,
      cos,
      sin,
    );
    return true;
  }

  // Filled ellipses have cells too. There the radius is 64 units each way, and
  // the cell only says how long a pixel is: up to 1.1 % more or less than it
  // should be, which makes the edge that much softer or sharper.

  static const double _ovalCell = 200;

  /// The largest radius with a cell, in device pixels. The smallest is 1.
  static const double _largestOval = 128;

  /// Cells from one radius to another that is e times as long.
  static const double _ovalCells = 32 / math.ln2;

  /// Adds the outline of an ellipse, a band as wide everywhere that reaches
  /// [half] to either side. Returns whether its ends bend gently enough for the
  /// inner side.
  bool _addEllipseOutline(
    double x,
    double y,
    double radiusX,
    double radiusY,
    double half,
    int color, [
    double cos = 1,
    double sin = 0,
  ]) {
    final long = math.max(radiusX, radiusY), short = math.min(radiusX, radiusY);
    if (!((short * short / long - half) * _scale >= 0.5)) return false;
    // At its ends the outer side bends as if the ellipse were this much larger.
    final uneven = long / short;
    final pieces = _piecesFor(long + half * uneven * uneven);
    final circle = _circleOf(pieces), bulge = _bulgeOf(pieces);
    final reach = half * bulge + 0.5 / _scale, across = 2 * half * _scale + 0.5;
    _turn(x, y, cos, sin);
    _reserve(2 * pieces + 4);
    _startStrip();
    for (var i = 0; i <= pieces; i++) {
      final at = i == pieces ? 0 : 2 * i;
      final cos = circle[at], sin = circle[at + 1];
      final alongX = radiusX * bulge * cos, alongY = radiusY * bulge * sin;
      // Straight out from there.
      var outX = cos * radiusY, outY = sin * radiusX;
      final out = reach / math.sqrt(outX * outX + outY * outY);
      outX *= out;
      outY *= out;
      _corner(alongX + outX, alongY + outY, -0.5, _high(across), color);
      _corner(alongX - outX, alongY - outY, across, _high(-0.5), color);
    }
    _endStrip();
    return true;
  }

  void _traceCard(
    double x,
    double y,
    double halfWidth,
    double halfHeight,
    double radius, {
    required double reach,
  }) {
    _traced = null;
    _contourLength = 0;
    // Twice as close to the curve: Skia is exact about these.
    final quarter = (_piecesFor(2 * reach) / 4).ceil();
    final circle = _circleOf(4 * quarter);
    final bulge = _bulgeOf(4 * quarter);
    // Clockwise: bottom right, bottom left, top left, top right.
    for (var corner = 0; corner < 4; corner++) {
      final wayX = corner == 0 || corner == 3 ? 1 : -1;
      final wayY = corner < 2 ? 1 : -1;
      final centerX = x + (halfWidth - radius) * wayX;
      final centerY = y + (halfHeight - radius) * wayY;
      for (var i = 0; i <= quarter; i++) {
        final at = 2 * ((corner * quarter + i) % (4 * quarter));
        // The ends belong to the straight sides as well.
        final size = i == 0 || i == quarter ? 1.0 : bulge;
        final cos = size * circle[at], sin = size * circle[at + 1];
        _tracePoint(centerX + radius * cos, centerY + radius * sin, cos, sin);
      }
    }
  }

  /// The corners whose contour is the current one, and whether that is one the
  /// mesh can draw. A shape with an outline comes twice.
  Float32List? _traced;
  bool _tracedIsConvex = false;

  bool _tracePolygon(Float32List corners) {
    if (!identical(corners, _traced)) {
      _tracedIsConvex = _traceCorners(corners);
      _traced = corners;
    }
    return _tracedIsConvex;
  }

  /// Returns whether the polygon is convex and none of its corners is so sharp
  /// that it would be cut off.
  bool _traceCorners(Float32List corners) {
    final count = corners.length ~/ 2;
    if (count < 3 || count > mostCorners) return false;
    var area = 0.0;
    var lastX = corners[2 * count - 2], lastY = corners[2 * count - 1];
    for (var i = 0; i < 2 * count; i += 2) {
      final x = corners[i], y = corners[i + 1];
      area += lastX * y - x * lastY;
      lastX = x;
      lastY = y;
    }
    if (area == 0 || !area.isFinite) return false;
    final way = area > 0 ? 1.0 : -1.0;
    _contourLength = 0;
    // The side before the first corner, as a unit vector.
    var beforeX = corners[0] - lastX, beforeY = corners[1] - lastY;
    var length = math.sqrt(beforeX * beforeX + beforeY * beforeY);
    if (!(length > 0)) return false;
    beforeX /= length;
    beforeY /= length;
    var turns = 0.0;
    for (var i = 0; i < count; i++) {
      final x = corners[2 * i], y = corners[2 * i + 1];
      final next = 2 * ((i + 1) % count);
      var afterX = corners[next] - x, afterY = corners[next + 1] - y;
      length = math.sqrt(afterX * afterX + afterY * afterY);
      if (!(length > 0)) return false;
      afterX /= length;
      afterY /= length;
      final turn = way * (beforeX * afterY - beforeY * afterX);
      if (turn < -1e-6) return false;
      final along = beforeX * afterX + beforeY * afterY;
      turns += math.atan2(turn, along);
      final open = 1 + along;
      if (open < _sharpest) return false;
      _tracePoint(
        x,
        y,
        way * (beforeY + afterY) / open,
        -way * (beforeX + afterX) / open,
      );
      beforeX = afterX;
      beforeY = afterY;
    }
    // Otherwise it goes around more than once, as a pentagram does.
    return turns < 2 * math.pi + 0.01;
  }

  /// Where a mitered corner reaches four times as far out as the sides, the
  /// limit past which a canvas cuts it off.
  static const double _sharpest = 0.125;

  /// Whether the contour, moved in by [by], still goes the same way around.
  bool _canShrink(double by) {
    final contour = _contour, end = 4 * _contourLength;
    var last = end - 4;
    for (var at = 0; at < end; at += 4) {
      final alongX = contour[at] - contour[last];
      final alongY = contour[at + 1] - contour[last + 1];
      // Two points in one place, as where a side has no length.
      if (alongX * alongX + alongY * alongY < 1e-12) {
        last = at;
        continue;
      }
      final innerX = alongX - by * (contour[at + 2] - contour[last + 2]);
      final innerY = alongY - by * (contour[at + 3] - contour[last + 3]);
      if (alongX * innerX + alongY * innerY <= 0) return false;
      last = at;
    }
    return true;
  }

  /// Adds what is between the contour moved outwards by [outwards] and by
  /// [inwards], where the coordinates are ([farU], [farV]) and ([nearU],
  /// [nearV]). Returns where its corners start, first an outer one, then an inner
  /// one, and so on.
  int _addBand(
    double outwards,
    double farU,
    double farV,
    double inwards,
    double nearU,
    double nearV,
    int color,
  ) {
    final contour = _contour, end = 4 * _contourLength;
    final positions = _positions, coordinates = _coordinates, colors = _colors;
    final xx = _shapeXx, xy = _shapeXy, dx = _shapeX;
    final yx = _shapeYx, yy = _shapeYy, dy = _shapeY;
    _startStrip();
    var vertex = _vertexCount;
    for (var i = 0; i <= end; i += 4) {
      final from = i == end ? 0 : i, at = 2 * vertex;
      final x = contour[from], y = contour[from + 1];
      final growX = contour[from + 2], growY = contour[from + 3];
      final farX = x + outwards * growX, farY = y + outwards * growY;
      final nearX = x + inwards * growX, nearY = y + inwards * growY;
      positions[at] = xx * farX + xy * farY + dx;
      positions[at + 1] = yx * farX + yy * farY + dy;
      positions[at + 2] = xx * nearX + xy * nearY + dx;
      positions[at + 3] = yx * nearX + yy * nearY + dy;
      coordinates[at] = farU;
      coordinates[at + 1] = farV;
      coordinates[at + 2] = nearU;
      coordinates[at + 3] = nearV;
      colors[vertex] = color;
      colors[vertex + 1] = color;
      vertex += 2;
    }
    final first = _vertexCount;
    _vertexCount = vertex;
    _endStrip();
    return first;
  }

  /// The corner that comes [i]th when a strip goes from one side of a polygon
  /// with [count] corners to the other.
  static int _acrossFrom(int i, int count) =>
      i.isOdd ? (i + 1) >> 1 : (count - (i >> 1)) % count;

  /// Adds the inside of the contour. [bendsGently] if nowhere on it a circle
  /// that follows it has a radius below half a pixel.
  bool _addArea(int color, {bool bendsGently = false}) {
    final fringe = 0.5 / _scale;
    if (!bendsGently && !_canShrink(fringe)) return false;
    final count = _contourLength;
    _turn(0, 0, 1, 0);
    if (count == 3) {
      _addTriangle(color);
      return true;
    }
    _reserve(3 * count + 6);
    final inside = _high(0.5);
    final band = _addBand(
      fringe,
      _far,
      _high(-0.5),
      -fringe,
      _far,
      inside,
      color,
    );
    _startStrip();
    final positions = _positions, coordinates = _coordinates, colors = _colors;
    var vertex = _vertexCount;
    for (var i = 0; i < count; i++, vertex++) {
      // The inner side of the band has the same corners.
      final from = 2 * (band + 2 * _acrossFrom(i, count) + 1), at = 2 * vertex;
      positions[at] = positions[from];
      positions[at + 1] = positions[from + 1];
      coordinates[at] = _far;
      coordinates[at + 1] = inside;
      colors[vertex] = color;
    }
    _vertexCount = vertex;
    _endStrip();
    return true;
  }

  /// Adds the inside of a contour with three corners: three triangles around
  /// the point that is as far from every side.
  void _addTriangle(int color) {
    final contour = _contour, fringe = 0.5 / _scale;
    final ax = contour[0], ay = contour[1];
    final bx = contour[4], by = contour[5];
    final cx = contour[8], cy = contour[9];
    final sideA = _distance(bx, by, cx, cy);
    final sideB = _distance(cx, cy, ax, ay);
    final sideC = _distance(ax, ay, bx, by);
    final around = sideA + sideB + sideC;
    final middleX = (sideA * ax + sideB * bx + sideC * cx) / around;
    final middleY = (sideA * ay + sideB * by + sideC * cy) / around;
    final area = ((bx - ax) * (cy - ay) - (by - ay) * (cx - ax)).abs();
    final deep = area / around * _scale, away = _high(_far);
    void addCorner(int at) => _corner(
      contour[at] + fringe * contour[at + 2],
      contour[at + 1] + fringe * contour[at + 3],
      -0.5,
      away,
      color,
    );

    _reserve(7);
    _startStrip();
    addCorner(0);
    addCorner(4);
    _corner(middleX, middleY, deep, away, color);
    addCorner(8);
    addCorner(0);
    _endStrip();
  }

  static double _distance(double x1, double y1, double x2, double y2) {
    final x = x2 - x1, y = y2 - y1;
    return math.sqrt(x * x + y * y);
  }

  /// Adds a line along the contour that reaches [half] to either side.
  bool _addOutline(double half, int color) {
    final fringe = 0.5 / _scale;
    if (!(2 * half * _scale >= _thinnest) || !_canShrink(half + fringe)) {
      return false;
    }
    final reach = half + fringe, across = 2 * half * _scale + 0.5;
    _turn(0, 0, 1, 0);
    _reserve(2 * _contourLength + 4);
    _addBand(reach, -0.5, _high(across), -reach, across, _high(-0.5), color);
    return true;
  }

  // ── Images and glyphs ─────────────────────────────────────────────────
  //
  // The shader looks up their pixels in several images. Which one, and where,
  // is in the coordinates, far from those of any shape.

  static const double _spriteX = 1024;
  static const double _spriteY = 64;
  static const double _field = 8192;
  static const int _fieldsPerRow = 3;
  static const int _largestImage = 8064;

  /// How many pixels of an image may lie under one of the screen for its edge
  /// to stay within the room around it.
  static const double _smallestScale = 1 / 64;

  // Where the pixels of the current image begin.
  double _imageLeft = 0;
  double _imageTop = 0;

  /// Makes [image] the one that sprites are from.
  bool _startImage(Image image, FilterQuality quality) {
    if (!takesImages) return false;
    if (image.width > _largestImage ||
        image.height > _largestImage ||
        quality == FilterQuality.high ||
        Flut5Shaders.sprites == null) {
      return false;
    }
    if (_part.isClosed) _openPart(_part.mode);
    var place = _part.images.placeOf(image, quality);
    if (place == Flut5MeshImages.most) {
      Flut5FrameSheet.shared.takeWholeImages();
      place = _openPart(_part.mode).images.placeOf(image, quality);
    }
    _imageLeft = _spriteX + place % _fieldsPerRow * _field;
    _imageTop = _spriteY + place ~/ _fieldsPerRow * _field;
    return true;
  }

  /// Makes the part [source] of [image] the one that a sprite is from, copied
  /// to the [Flut5FrameSheet] if it has to be. A pixel of it is [scale] device
  /// pixels long.
  bool _startFrame(
    Image image,
    Rect source,
    FilterQuality quality,
    double scale,
  ) {
    final sheet = Flut5FrameSheet.shared;
    final isWhole =
        source.left == 0 &&
        source.top == 0 &&
        source.right == image.width &&
        source.bottom == image.height;
    if (isWhole && !sheet.takesWholeImages) return _startImage(image, quality);
    final place = scale < Flut5FrameSheet.smallestScale
        ? null
        : sheet.placeOf(
            image,
            source.left,
            source.top,
            source.right,
            source.bottom,
          );
    if (place == null) return isWhole && _startImage(image, quality);
    if (!_startImage(sheet.image!, quality)) return false;
    if (isWhole) sheet.takeWholeImages();
    _imageLeft += place.x - source.left;
    _imageTop += place.y - source.top;
    return true;
  }

  /// Adds the sprites that `Canvas.drawRawAtlas` would draw from the same
  /// lists, with the edges it gives them: whole pixels.
  bool addSprites(
    Image image,
    Float32List transforms,
    Float32List rects,
    Int32List? colors,
    FilterQuality quality,
  ) {
    if (_isFrame && transforms.length >= 4 * _longRun) {
      return _addRun(image, transforms, rects, colors, quality);
    }
    if (!_startImage(image, quality)) return false;
    _turn(0, 0, 1, 0);
    for (var at = 0; at + 3 < transforms.length; at += 4) {
      _addSprite(
        transforms[at],
        transforms[at + 1],
        transforms[at + 2],
        transforms[at + 3],
        rects[at],
        rects[at + 1],
        rects[at + 2],
        rects[at + 3],
        colors == null ? 0xFFFFFFFF : colors[at >> 2],
      );
    }
    return true;
  }

  // Long runs keep their lists as they are: a [Flut5TrailSurface] draws one
  // sprite for every four numbers in them.

  static const int _longRun = 16;
  Float32List _spriteTransforms = Float32List(4 * _firstCapacity);
  Float32List _spriteRects = Float32List(4 * _firstCapacity);
  Int32List _spriteColors = Int32List(_firstCapacity);
  int _spriteCount = 0;

  bool _addRun(
    Image image,
    Float32List transforms,
    Float32List rects,
    Int32List? colors,
    FilterQuality quality,
  ) {
    if (quality == FilterQuality.high) return false;
    final first = _spriteCount, count = transforms.length ~/ 4;
    if (first + count > _spriteColors.length) {
      final capacity = math.max(2 * _spriteColors.length, first + count);
      _spriteTransforms = Float32List(4 * capacity)
        ..setAll(0, _spriteTransforms);
      _spriteRects = Float32List(4 * capacity)..setAll(0, _spriteRects);
      _spriteColors = Int32List(capacity)..setAll(0, _spriteColors);
    }
    _spriteTransforms.setAll(4 * first, transforms);
    _spriteRects.setAll(4 * first, rects);
    if (colors == null) {
      _spriteColors.fillRange(first, first + count, 0xFFFFFFFF);
    } else {
      _spriteColors.setAll(first, colors);
    }
    _spriteCount += count;
    _openPart(_part.mode)
      ..images.placeOf(image, quality)
      ..firstSprite = first
      ..spriteCount = count
      ..axes = (_xx, _yx, _xy, _yy, _dx, _dy);
    return true;
  }

  void _addSprite(
    double cos,
    double sin,
    double x,
    double y,
    double left,
    double top,
    double right,
    double bottom,
    int color,
  ) {
    _reserve(6);
    final wide = right - left, high = bottom - top;
    final u1 = -left - _imageLeft, u2 = -right - _imageLeft;
    final v1 = -top - _imageTop, v2 = -bottom - _imageTop;
    final alongX = cos * wide, alongY = sin * wide;
    final downX = -sin * high, downY = cos * high;
    _startStrip();
    _corner(x, y, u1, v1, color);
    _corner(x + alongX, y + alongY, u2, v1, color);
    _corner(x + downX, y + downY, u1, v2, color);
    _corner(x + alongX + downX, y + alongY + downY, u2, v2, color);
    _endStrip();
  }

  /// Adds the part [source] of [image], a raster with empty edges, stretched
  /// to fill [target] and multiplied by [color].
  bool addRaster(
    Image image,
    Rect source,
    Rect target,
    int color,
    FilterQuality quality,
  ) {
    if (!_startImage(image, quality)) return false;
    _turn(0, 0, 1, 0);
    _reserve(6);
    final u1 = -source.left - _imageLeft, u2 = -source.right - _imageLeft;
    final v1 = -source.top - _imageTop, v2 = -source.bottom - _imageTop;
    _startStrip();
    _corner(target.left, target.top, u1, v1, color);
    _corner(target.right, target.top, u2, v1, color);
    _corner(target.left, target.bottom, u1, v2, color);
    _corner(target.right, target.bottom, u2, v2, color);
    _endStrip();
    return true;
  }

  /// Adds [stamp] for a shape with this [look], moved by [offset].
  bool addStamp(
    Flut5SoftStamp stamp,
    Flut5SoftLook look,
    Offset offset,
    Color color,
    BlendMode mode,
  ) {
    if (!takesMode(mode) || !_startImage(stamp.image, FilterQuality.low)) {
      return false;
    }
    final source = stamp.source, box = stamp.box;
    final left = box.left * look.unitX, right = box.right * look.unitX;
    final top = box.top * look.unitY, bottom = box.bottom * look.unitY;
    final u1 = -source.left - _imageLeft, u2 = -source.right - _imageLeft;
    final v1 = -source.top - _imageTop, v2 = -source.bottom - _imageTop;
    final argb = color.toARGB32();
    _turn(look.x + offset.dx, look.y + offset.dy, look.cos, look.sin);
    _reserve(6);
    _startStrip();
    _corner(left, top, u1, v1, argb);
    _corner(right, top, u2, v1, argb);
    _corner(left, bottom, u1, v2, argb);
    _corner(right, bottom, u2, v2, argb);
    _endStrip();
    return true;
  }

  /// Adds the part [source] of [image], stretched to fill [target] and
  /// multiplied by [color], with the smooth edges of `Canvas.drawImageRect`.
  bool addImage(
    Image image,
    Rect source,
    Rect target,
    int color,
    FilterQuality quality,
  ) {
    final wide = target.width, high = target.height, fringe = 0.5 / _scale;
    final pixelScale =
        _scale * math.min(wide / source.width, high / source.height);
    if (!(wide > 2 * fringe && high > 2 * fringe) ||
        !(pixelScale > _smallestScale) ||
        !_startFrame(image, source, quality, pixelScale)) {
      return false;
    }
    _turn(0, 0, 1, 0);
    _reserve(18);
    final perUnitX = source.width / wide, perUnitY = source.height / high;
    // One corner of the image, [by] outside of it.
    void addCorner(int corner, double by, int color) {
      final isRight = corner == 1 || corner == 2, isLow = corner >= 2;
      _corner(
        isRight ? target.right + by : target.left - by,
        isLow ? target.bottom + by : target.top - by,
        (isRight
                ? -source.right - by * perUnitX
                : by * perUnitX - source.left) -
            _imageLeft,
        (isLow ? -source.bottom - by * perUnitY : by * perUnitY - source.top) -
            _imageTop,
        color,
      );
    }

    // Nothing of the outer ring shows, and all of the inner one.
    _startStrip();
    for (var i = 0; i <= 4; i++) {
      addCorner(i % 4, fringe, color & 0xFFFFFF);
      addCorner(i % 4, -fringe, color);
    }
    _endStrip();
    _startStrip();
    for (final corner in const [0, 1, 3, 2]) {
      addCorner(corner, -fringe, color);
    }
    _endStrip();
    return true;
  }

  // ── Corners and triangles ─────────────────────────────────────────────

  double _shapeXx = 1, _shapeYx = 0, _shapeXy = 0, _shapeYy = 1;
  double _shapeX = 0, _shapeY = 0;

  /// Has [_corner] count from ([x], [y]), along axes turned by the angle with
  /// this [cos] and [sin].
  void _turn(double x, double y, double cos, double sin) {
    _shapeXx = _xx * cos + _xy * sin;
    _shapeYx = _yx * cos + _yy * sin;
    _shapeXy = _xy * cos - _xx * sin;
    _shapeYy = _yy * cos - _yx * sin;
    _shapeX = _xx * x + _xy * y + _dx;
    _shapeY = _yx * x + _yy * y + _dy;
  }

  /// Adds a rect around ([x], [y]) that reaches [reachX] and [reachY] each way,
  /// turned by the angle with this [cos] and [sin].
  void _writeQuad(
    double x,
    double y,
    double reachX,
    double reachY,
    double left,
    double top,
    double right,
    double bottom,
    int color, [
    double cos = 1,
    double sin = 0,
  ]) {
    _turn(x, y, cos, sin);
    _reserve(6);
    _startStrip();
    _corner(-reachX, -reachY, left, top, color);
    _corner(reachX, -reachY, right, top, color);
    _corner(-reachX, reachY, left, bottom, color);
    _corner(reachX, reachY, right, bottom, color);
    _endStrip();
  }

  void _corner(double x, double y, double u, double v, int color) {
    final vertex = _vertexCount++, at = 2 * vertex;
    _positions[at] = _shapeXx * x + _shapeXy * y + _shapeX;
    _positions[at + 1] = _shapeYx * x + _shapeYy * y + _shapeY;
    _coordinates[at] = u;
    _coordinates[at + 1] = v;
    _colors[vertex] = color;
  }

  // The shapes are strips of triangles: every corner makes one with the two
  // before it. Between two strips the last corner and the first are repeated,
  // for triangles without an area. That way the corners need no numbers, which
  // Flutter would check one by one.

  /// Where the first corner of the strip is to be repeated, if it is.
  int _repeatAt = -1;

  void _startStrip() {
    final vertex = _vertexCount;
    if (vertex == _part.firstVertex && !_followsCorners) {
      _repeatAt = -1;
      return;
    }
    _copyCorner(vertex - 1, vertex);
    _repeatAt = vertex + 1;
    _vertexCount = vertex + 2;
  }

  /// Whether the last part goes on from the corners of the one before, as far as
  /// a [Flut5TrailSurface] is concerned, which can draw both at once.
  bool get _followsCorners {
    if (!_isFrame || _partCount == 1) return false;
    final before = _parts[_partCount - 2];
    return !before.isClosed && before.firstVertex < _vertexCount;
  }

  void _endStrip() {
    if (_repeatAt >= 0) _copyCorner(_repeatAt + 1, _repeatAt);
  }

  void _copyCorner(int from, int to) {
    final positions = _positions, coordinates = _coordinates;
    positions[2 * to] = positions[2 * from];
    positions[2 * to + 1] = positions[2 * from + 1];
    coordinates[2 * to] = coordinates[2 * from];
    coordinates[2 * to + 1] = coordinates[2 * from + 1];
    _colors[to] = _colors[from];
  }

  /// Makes room for a shape with so many [vertices], two more per strip than
  /// that has corners.
  void _reserve(int vertices) {
    final part = _part;
    if (part.isClosed) {
      _openPart(part.mode, isLight: part.isLight);
    } else if (_vertexCount + vertices - part.firstVertex >
        _mostVerticesPerCall) {
      _openPart(part.mode, isLight: part.isLight).images.take(part.images);
    }
    if (_vertexCount + vertices > _colors.length) {
      final capacity = math.max(2 * _colors.length, _vertexCount + vertices);
      _positions = Float32List(2 * capacity)..setAll(0, _positions);
      _coordinates = Float32List(2 * capacity)..setAll(0, _coordinates);
      _colors = Int32List(capacity)..setAll(0, _colors);
    }
  }

  Flut5MeshPart _openPart(BlendMode mode, {bool isLight = false}) {
    if (_partCount == _parts.length) _parts.add(Flut5MeshPart());
    return _parts[_partCount++]
      ..start(_vertexCount, mode, isLight: isLight, clip: _clip);
  }

  // ── Whole frames ──────────────────────────────────────────────────────

  /// Fills everything with [color], over what is there or instead of it.
  void addFill(Color color, {required bool replaces}) {
    assert(_isFrame);
    _openPart(BlendMode.srcOver)
      ..fill = color
      ..replaces = replaces && _clip == null;
  }

  /// The parts in the order they are drawn, some of which may be empty.
  Iterable<Flut5MeshPart> get parts => _parts.take(_partCount);

  /// How many corners the part at [index] has.
  int vertexCountOf(int index) =>
      (index + 1 < _partCount ? _parts[index + 1].firstVertex : _vertexCount) -
      _parts[index].firstVertex;

  int get vertexCount => _vertexCount;
  int get partCount => _partCount;
  Flut5MeshPart partAt(int index) => _parts[index];

  /// The corners of all parts: positions, texture coordinates and colours, as
  /// ARGB.
  Float32List get positions =>
      Float32List.sublistView(_positions, 0, 2 * _vertexCount);
  Float32List get coordinates =>
      Float32List.sublistView(_coordinates, 0, 2 * _vertexCount);
  Int32List get colors => Int32List.sublistView(_colors, 0, _vertexCount);

  /// The sprites of all runs, in the form of `Canvas.drawRawAtlas`.
  Float32List get spriteTransforms =>
      Float32List.sublistView(_spriteTransforms, 0, 4 * _spriteCount);
  Float32List get spriteRects =>
      Float32List.sublistView(_spriteRects, 0, 4 * _spriteCount);
  Int32List get spriteColors =>
      Int32List.sublistView(_spriteColors, 0, _spriteCount);

  bool _runReachesOut(Flut5MeshPart part, double right, double bottom) {
    final (xx, yx, xy, yy, dx, dy) = part.axes;
    if (yx != 0 || xy != 0) return true;
    final transforms = _spriteTransforms, rects = _spriteRects;
    final end = 4 * (part.firstSprite + part.spriteCount);
    for (var at = 4 * part.firstSprite; at < end; at += 4) {
      final cos = transforms[at], sin = transforms[at + 1];
      final wide = rects[at + 2] - rects[at],
          high = rects[at + 3] - rects[at + 1];
      final x = transforms[at + 2] * xx + dx, y = transforms[at + 3] * yy + dy;
      final alongX = xx * cos * wide, alongY = yy * sin * wide;
      final downX = -xx * sin * high, downY = yy * cos * high;
      if (x + math.min(0, alongX) + math.min(0, downX) < -1 ||
          y + math.min(0, alongY) + math.min(0, downY) < -1 ||
          x + math.max(0, alongX) + math.max(0, downX) > right ||
          y + math.max(0, alongY) + math.max(0, downY) > bottom) {
        return true;
      }
    }
    return false;
  }

  /// How many sprites one stands for in [opaqueAreaOf]. Odd, since letters and
  /// their shadows take turns.
  static const int _spritesPerSample = 7;

  /// About how much of the canvas the sprites of the run [part] would take next
  /// to each other. Only those count whose tint leaves their image opaque.
  double opaqueAreaOf(Flut5MeshPart part) {
    final (xx, yx, xy, yy, _, _) = part.axes;
    final transforms = _spriteTransforms, rects = _spriteRects;
    final end = part.firstSprite + part.spriteCount;
    var area = 0.0;
    for (var i = part.firstSprite; i < end; i += _spritesPerSample) {
      if ((_spriteColors[i] >> 24) & 0xFF != 0xFF) continue;
      final cos = transforms[4 * i], sin = transforms[4 * i + 1];
      final wide = rects[4 * i + 2] - rects[4 * i];
      final high = rects[4 * i + 3] - rects[4 * i + 1];
      area += (cos * cos + sin * sin) * wide * high;
    }
    return area * _spritesPerSample * (xx * yy - xy * yx).abs();
  }

  /// Whether something may be drawn outside of a canvas with this [size].
  bool reachesOutOf(Size size) {
    final right = size.width + 1, bottom = size.height + 1;
    for (final part in parts) {
      if (part.spriteCount > 0 && _runReachesOut(part, right, bottom)) {
        return true;
      }
    }
    for (var at = 0; at < 2 * _vertexCount; at += 2) {
      final x = _positions[at], y = _positions[at + 1];
      if (x < -1 || y < -1 || x > right || y > bottom) return true;
    }
    return false;
  }

  // ── Drawing ───────────────────────────────────────────────────────────

  final Flut5MeshPaints _paints;
  final Flut5FigureCache _figures;

  /// Whether the shader is there: it takes a moment to load.
  static bool get canDraw => Flut5Shaders.shapes != null;

  /// How many canvas calls one with a mesh takes as long as, and how many more
  /// if its paint has to be made. That takes longer, but later frames use the
  /// paint as well.
  static const int _callsPerPart = 8;
  static const int _callsPerNewPaint = 2;

  /// How many canvas calls of single shapes it takes as long as to draw
  /// [count] points or lines in one call. Skia smooths the edges of each by
  /// itself there.
  static int callsFor(int count) => 1 + count ~/ 8;

  /// More sprites than this take longer to add than a canvas call and another
  /// mesh after it. Unlike points, Skia draws them as fast as a mesh.
  static const int _mostSpritesToAdd = 128;

  /// How many sprites are added in the time of a canvas call.
  static const int _spritesPerCall = 14;

  /// Whether a run of so many [sprites] should join the mesh. On the canvas it
  /// takes one call, and [callsSaved] more for sprites that need one each.
  bool isWorthAdding(int sprites, {int callsSaved = 0}) =>
      _isFrame || sprites <= _mostSpritesToAdd + callsSaved * _spritesPerCall;

  /// How many canvas calls of single shapes it takes as long as to draw the
  /// mesh up to [mark], or `null` if it can't be drawn.
  int? costOf(Flut5MeshMark mark) {
    final unpainted = _unpainted..clear();
    for (var i = 0; i < mark._partCount; i++) {
      final images = _parts[i].images;
      if (_paints.has(images) || unpainted.any(images.isSameAs)) continue;
      unpainted.add(images);
      if (!_paints.canMake(unpainted.length)) return null;
    }
    return _callsPerPart * mark._partCount +
        _callsPerNewPaint * unpainted.length;
  }

  final List<Flut5MeshImages> _unpainted = [];

  /// Draws the shapes on [canvas] and [clear]s the mesh.
  void draw(Canvas canvas) {
    drawParts(canvas);
    clear();
  }

  /// Whether [drawParts] can draw all of it.
  bool get canDrawParts {
    var newPaints = 0;
    for (final part in parts) {
      if (!part.isClosed && !_paints.has(part.images)) newPaints++;
    }
    return _paints.canMake(newPaints);
  }

  static final Paint _runPaint = Paint();
  static final Float64List _runMatrix = Float64List(16)
    ..[10] = 1
    ..[15] = 1;

  void _drawRun(Canvas canvas, Flut5MeshPart part) {
    final (xx, yx, xy, yy, dx, dy) = part.axes;
    final isMoved = part.axes != Flut5MeshPart.asOnCanvas;
    if (isMoved) {
      canvas
        ..save()
        ..transform(
          _runMatrix
            ..[0] = xx
            ..[1] = yx
            ..[4] = xy
            ..[5] = yy
            ..[12] = dx
            ..[13] = dy,
        );
    }
    final first = part.firstSprite, end = first + part.spriteCount;
    canvas.drawRawAtlas(
      part.images.imageAt(0),
      Float32List.sublistView(_spriteTransforms, 4 * first, 4 * end),
      Float32List.sublistView(_spriteRects, 4 * first, 4 * end),
      Int32List.sublistView(_spriteColors, first, end),
      BlendMode.modulate,
      null,
      _runPaint
        ..blendMode = part.mode
        ..filterQuality = part.images.qualityAt(0),
    );
    if (isMoved) canvas.restore();
  }

  /// Draws everything in the mesh on [canvas].
  void drawParts(Canvas canvas) {
    for (var i = 0; i < _partCount; i++) {
      final clip = _parts[i].clip;
      if (clip == null) {
        _drawPart(canvas, i);
        continue;
      }
      canvas
        ..save()
        ..clipRRect(clip);
      _drawPart(canvas, i);
      canvas.restore();
    }
  }

  void _drawPart(Canvas canvas, int index) {
    final part = _parts[index];
    if (part.fill case final color?) {
      canvas.drawColor(
        color,
        part.replaces ? BlendMode.src : BlendMode.srcOver,
      );
      return;
    }
    if (part.spriteCount > 0) {
      _drawRun(canvas, part);
      return;
    }
    final vertexEnd = part.firstVertex + vertexCountOf(index);
    if (vertexEnd == part.firstVertex) return;
    final vertices = Vertices.raw(
      VertexMode.triangleStrip,
      Float32List.sublistView(_positions, 2 * part.firstVertex, 2 * vertexEnd),
      textureCoordinates: Float32List.sublistView(
        _coordinates,
        2 * part.firstVertex,
        2 * vertexEnd,
      ),
      colors: Int32List.sublistView(_colors, part.firstVertex, vertexEnd),
    );
    canvas.drawVertices(
      vertices,
      BlendMode.modulate,
      part.isLight
          ? Flut5MeshPaints.ofLight
          : (_paints.of(part.images)..blendMode = part.mode),
    );
    vertices.dispose();
  }

  void noteFrameEnded() {
    _paints.noteFrameEnded();
    _figures.noteFrameEnded();
  }
}

/// Where shapes go, see [Flut5ShapeMesh.place].
class _Place(
  final double xx,
  final double yx,
  final double xy,
  final double yy,
  final double dx,
  final double dy,
  final double scale,
);

/// How far a [Flut5ShapeMesh] was filled at some point.
class Flut5MeshMark() {
  int _vertexCount = 0;
  int _partCount = 1;
  int _imageCount = 0;
  int _ownEdges = 0;

  /// Whether a shape before it looks a little different in canvas calls.
  bool get hasOwnEdges => _ownEdges > 0;

  void take(Flut5ShapeMesh mesh) {
    _ownEdges = mesh._ownEdges;
    _vertexCount = mesh._vertexCount;
    _partCount = mesh._partCount;
    _imageCount = mesh._part.images.count;
  }
}

/// What is drawn at once: corners, or in a mesh for a whole frame, a fill or a
/// run of sprites.
class Flut5MeshPart() {
  int firstVertex = 0;
  BlendMode mode = BlendMode.srcOver;

  /// Whether it only adds light, see [Flut5Light]. It has no images then.
  bool isLight = false;
  final Flut5MeshImages images = Flut5MeshImages();

  /// Fills everything, if it isn't `null`. Whatever is there goes if it
  /// [replaces] that.
  Color? fill;
  bool replaces = false;

  /// What it is cut off at, on the canvas. All corners are equally round.
  RRect? clip;

  /// A run of sprites, if there are any, and where it goes: their x axis points
  /// along the first two numbers of [axes], their y axis along the next two,
  /// and the last two are the origin.
  int firstSprite = 0;
  int spriteCount = 0;
  (double, double, double, double, double, double) axes = asOnCanvas;
  static const (double, double, double, double, double, double) asOnCanvas = (
    1,
    0,
    0,
    1,
    0,
    0,
  );

  /// Whether it takes no corners.
  bool get isClosed => fill != null || spriteCount > 0;

  void start(int vertex, BlendMode mode, {bool isLight = false, RRect? clip}) {
    this.clip = clip;
    firstVertex = vertex;
    this.mode = mode;
    this.isLight = isLight;
    images.cutTo(0);
    fill = null;
    replaces = false;
    firstSprite = 0;
    spriteCount = 0;
  }
}
