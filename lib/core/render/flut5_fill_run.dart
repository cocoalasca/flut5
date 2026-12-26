import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointMode;

import 'package:flutter/widgets.dart';

import 'flut5_chain_finder.dart';
import 'flut5_edge_index.dart';
import 'flut5_render_item.dart';
import 'flut5_shape_mesh.dart';
import 'flut5_traced_path.dart';
import 'flut5_turned_outline.dart';
import 'items/flut5_arc_render_item.dart';
import 'items/flut5_circle_render_item.dart';
import 'items/flut5_circle_run_render_item.dart';
import 'items/flut5_ellipse_render_item.dart';
import 'items/flut5_path_render_item.dart';
import 'items/flut5_rect_render_item.dart';
import 'items/flut5_rect_run_render_item.dart';
import 'items/flut5_turned_render_item.dart';

/// Shapes filled with one paint, kept until something else is drawn and then
/// queued with as few canvas calls as they need.
///
/// For the web, where one path holding all of them is the dearest way to
/// draw them (see `Flut5RenderQueue._webBatching`). Circles of one radius go
/// out as one call ([CircleRunRenderItem]), rects of one width too
/// ([RectRunRenderItem]), and everything else as itself, polygons with a
/// path each. Every shape is blended on its own, just as if it had been drawn
/// alone. All of them have one paint, so their order makes no difference to
/// the picture.
///
/// Opaque shapes have always shared a path, and a few drawings depend on it.
/// Two shapes that meet between two pixels each cover part of those pixels.
/// Drawn one by one they let up to a quarter of the background through, a
/// hairline across what should be one area. And where many outlines nearly
/// coincide, as along a brush stroke of overlapping circles, the edge comes
/// out heavier and less smooth. [findStructures] picks those shapes out, and
/// they go into a path together as before.
///
/// One path is cheap, though, while its box is small. A few shapes that lie
/// close together, such as the parts of a little figure, stay in one:
/// [mergeIfSmall].
class Flut5FillRun() {
  static const int _firstCapacity = 64;

  // ── Circles ───────────────────────────────────────────────────────────

  static const int _circleSize = 3;

  /// Centre x, centre y and radius of every circle.
  Float64List _circles = Float64List(_circleSize * _firstCapacity);
  int _circleCount = 0;
  bool _oneRadius = true;

  /// Whether overlapping circles stay in a path. Those drawn by `circle()`
  /// with one radius never did.
  bool _circlesMayMerge = false;

  // ── Rects ─────────────────────────────────────────────────────────────

  static const int _rectSize = 6;

  /// Left, top, right and bottom of every rect, measured along axes that are
  /// turned by the angle whose cosine and sine follow. Upright rects have a
  /// cosine of 1 and a sine of 0, and so the edges they were drawn with.
  Float64List _rects = Float64List(_rectSize * _firstCapacity);
  int _rectCount = 0;
  bool _oneWidth = true;
  bool _oneHeight = true;

  /// Whether every rect is a square that isn't turned.
  bool _squares = true;

  /// Whether no rect is turned.
  bool _uprightRects = true;

  /// Sizes that differ by less than this are the same size: far too little
  /// to show, and more than `(left + width) - left` ever loses.
  static const double _sizeTolerance = 1 / 65536;

  /// Sines and cosines closer to 0 than this are a quarter turn. A rect
  /// would have to be millions of pixels long for the difference to show.
  static const double _quarterTurnTolerance = 1e-9;

  // ── Other shapes ──────────────────────────────────────────────────────

  /// Ellipses, rounded rects and arcs, each the way it is drawn.
  final List<Flut5RenderItem> _others = [];

  // ── Polygons ──────────────────────────────────────────────────────────

  /// A polygon with more corners than this is dearer by itself than in a
  /// path with others. The browser's renderer then draws it through a map of
  /// distances to its outline, which rounds its corners off as well.
  static const int mostCorners = 9;

  /// The corners of all polygons, one polygon after the other, as x and y.
  Float64List _corners = Float64List(8 * _firstCapacity);

  /// Per polygon: where its corners end in [_corners].
  Int32List _cornerEnds = Int32List(_firstCapacity);
  int _polygonCount = 0;

  /// More than [_manyPolygons] of them, smaller than [_tinySide] logical
  /// pixels on average, cost less in a path together.
  static const int _manyPolygons = 500;
  static const double _tinySide = 10;

  // ── Small runs ────────────────────────────────────────────────────────

  /// The browser's renderer draws a path with a box of at most 256 by 1024
  /// device pixels, whichever way it lies, into a texture on the GPU that it
  /// shares with other small paths. A larger one goes over the CPU and costs
  /// 10 to 100 times as much. A few pixels are left for rounding.
  static const double _smallShortSide = 250;
  static const double _smallLongSide = 1000;

  // What drawing costs on CanvasKit, in microseconds on an M3 Pro. Only how
  // the numbers compare matters, and `--wasm` agrees on that.

  /// A small path, whatever is in it.
  static const double _pathCost = 4.2;

  /// A device pixel of its box. Twice what it takes, as the GPU of a phone or
  /// an older laptop is slower by more than its CPU.
  static const double _pathPixelCost = 0.00027;

  /// A canvas call for one shape, or for many of one size.
  static const double _callCost = 2;

  /// A polygon by itself, which needs a path of its own.
  static const double _polygonCost = 3.6;

  /// A shape in the path.
  static const double _pathShapeCost = 0.3;

  /// What a shape costs more by itself than in the path.
  static double _savedOn(Flut5RenderItem item) => switch (item) {
    // Turned shapes cost more either way: the canvas has to be turned for
    // them, or their outline has to be worked out.
    TurnedRenderItem(shape: EllipseRenderItem()) => 1.5,
    TurnedRenderItem(shape: RectRenderItem()) => 0.7,
    TurnedRenderItem() => 0.1,
    ArcRenderItem() => 1.5,
    _ => _callCost - _pathShapeCost,
  };

  /// More circles or rects than this are likely to have sizes in common, and
  /// those share calls.
  static const int _mostSizes = 32;

  // ── Shapes that stay in a path ────────────────────────────────────────

  /// Per circle: 1 when it goes into a path with others.
  Uint8List _circleMerges = Uint8List(_firstCapacity);
  int _mergingCircles = 0;

  /// The same for every rect, then every other shape and every polygon.
  Uint8List _merges = Uint8List(_firstCapacity);
  int _mergingRects = 0;
  int _mergingOthers = 0;
  int _mergingPolygons = 0;

  /// When three quarters of this many shapes belong to a structure, the whole
  /// run is one and the rest needn't be looked at.
  static const int _structureSample = 128;

  /// All widths and heights of rects and other shapes added up, and those of
  /// the polygons' boxes.
  double _sideSum = 0;
  double _polygonSideSum = 0;

  final Flut5EdgeIndex _edges = Flut5EdgeIndex();
  final Flut5ChainFinder _chain = Flut5ChainFinder();

  // ── Filling the run ───────────────────────────────────────────────────

  bool get isEmpty =>
      _circleCount == 0 &&
      _rectCount == 0 &&
      _others.isEmpty &&
      _polygonCount == 0;

  void clear() {
    _circleCount = 0;
    _oneRadius = true;
    _circlesMayMerge = false;
    _rectCount = 0;
    _oneWidth = true;
    _oneHeight = true;
    _squares = true;
    _uprightRects = true;
    if (_others.isNotEmpty) _others.clear();
    _polygonCount = 0;
    _sideSum = 0;
    _polygonSideSum = 0;
    _mergingCircles = 0;
    _mergingRects = 0;
    _mergingOthers = 0;
    _mergingPolygons = 0;
    _mergedToSave = false;
  }

  /// Keeps a circle of a [radius] above 0.
  void addCircle(double x, double y, double radius) {
    final at = _circleCount * _circleSize;
    if (at == _circles.length) _circles = _grown(_circles);
    final circles = _circles;
    circles[at] = x;
    circles[at + 1] = y;
    circles[at + 2] = radius;
    final off = radius - circles[2];
    if (off != 0) {
      _circlesMayMerge = true;
      if (off > _sizeTolerance || off < -_sizeTolerance) _oneRadius = false;
    }
    _circleCount++;
  }

  /// Has overlapping circles stay in a path even if all are the same size:
  /// for circles drawn as ellipses, which have always shared one.
  void keepCirclesTogether() => _circlesMayMerge = true;

  /// Whether the run is nothing but circles of one radius, none of which
  /// [mergeIfSmall] or [findStructures] put into a path: circles that draw
  /// just as well as round points of one paint.
  bool get holdsOnlyLooseCirclesOfOneRadius =>
      _circleCount > 0 &&
      _oneRadius &&
      _mergingCircles == 0 &&
      _rectCount == 0 &&
      _others.isEmpty &&
      _polygonCount == 0;

  /// The radius of the first circle, which is that of them all when
  /// [holdsOnlyLooseCirclesOfOneRadius].
  double get firstRadius => _circles[2];

  /// Hands the centre of every circle to [takeCentre], in the order they
  /// were drawn, and empties the run: for a run that
  /// [holdsOnlyLooseCirclesOfOneRadius].
  void handCentresTo(void Function(double x, double y) takeCentre) {
    final circles = _circles;
    final end = _circleCount * _circleSize;
    for (var at = 0; at < end; at += _circleSize) {
      takeCentre(circles[at], circles[at + 1]);
    }
    clear();
  }

  /// Whether the run is nothing but rects that aren't turned, none of which
  /// [mergeIfSmall] or [findStructures] put into a path: rects that draw
  /// just as well as thick lines with flat ends, each on its own.
  bool get holdsOnlyLooseUprightRects =>
      _rectCount > 0 &&
      _uprightRects &&
      _mergingRects == 0 &&
      _circleCount == 0 &&
      _others.isEmpty &&
      _polygonCount == 0;

  /// Whether the run is nothing but circles, and rects that aren't turned, none
  /// of which [mergeIfSmall] or [findStructures] put into a path.
  bool get holdsOnlyLooseCirclesAndUprightRects =>
      _uprightRects &&
      _mergingCircles == 0 &&
      _mergingRects == 0 &&
      _others.isEmpty &&
      _polygonCount == 0;

  int get count =>
      _circleCount + _rectCount + _others.length + _polygonCount;

  /// Whether the radius of every circle and half of every side of the rects lie
  /// between [least] and [most].
  bool isBetween(double least, double most) {
    final circles = _circles, rects = _rects;
    for (var i = 0; i < _circleCount; i++) {
      final radius = circles[i * _circleSize + 2];
      if (radius < least || radius > most) return false;
    }
    for (var i = 0; i < _rectCount; i++) {
      final at = i * _rectSize;
      final width = rects[at + 2] - rects[at];
      final height = rects[at + 3] - rects[at + 1];
      if (math.min(width, height) < 2 * least ||
          math.max(width, height) > 2 * most) {
        return false;
      }
    }
    return true;
  }

  /// Hands the centre and the radius of every circle to [takeCircle], in the
  /// order they were drawn.
  void handCirclesTo(
    void Function(double x, double y, double radius) takeCircle,
  ) {
    final circles = _circles;
    final end = _circleCount * _circleSize;
    for (var at = 0; at < end; at += _circleSize) {
      takeCircle(circles[at], circles[at + 1], circles[at + 2]);
    }
  }

  /// How many rects the run holds.
  int get rectCount => _rectCount;

  /// Hands the edges of every rect to [takeRect], in the order they were
  /// drawn: for a run whose rects aren't turned.
  void handRectsTo(
    void Function(double left, double top, double right, double bottom)
    takeRect,
  ) {
    final rects = _rects;
    final end = _rectCount * _rectSize;
    for (var at = 0; at < end; at += _rectSize) {
      takeRect(rects[at], rects[at + 1], rects[at + 2], rects[at + 3]);
    }
  }

  /// Keeps the rect from ([x1], [y1]) to ([x2], [y2]) after scaling and
  /// turning it by ([a], [b]), the cosine and sine of the turn times the
  /// scale, and then moving it by ([dx], [dy]). Returns `false`, keeping
  /// nothing, when that leaves it without a size.
  bool addRect(
    double x1,
    double y1,
    double x2,
    double y2,
    double a,
    double b,
    double dx,
    double dy,
  ) {
    double left = x1 < x2 ? x1 : x2, right = x1 < x2 ? x2 : x1;
    double top = y1 < y2 ? y1 : y2, bottom = y1 < y2 ? y2 : y1;
    double cosine = 1, sine = 0;
    if (b == 0 && a > 0) {
      left = a * left + dx;
      right = a * right + dx;
      top = a * top + dy;
      bottom = a * bottom + dy;
    } else {
      final scale = math.sqrt(a * a + b * b);
      cosine = a / scale;
      sine = b / scale;
      left *= scale;
      right *= scale;
      top *= scale;
      bottom *= scale;
      if (cosine < _quarterTurnTolerance && cosine > -_quarterTurnTolerance) {
        // On its side: the axes stay upright, the sides swap.
        final l = left, r = right, t = top, b = bottom;
        if (sine > 0) {
          left = -b;
          right = -t;
          top = l;
          bottom = r;
        } else {
          left = t;
          right = b;
          top = -r;
          bottom = -l;
        }
        cosine = 1;
        sine = 0;
      } else if (sine < _quarterTurnTolerance &&
          sine > -_quarterTurnTolerance) {
        if (cosine < 0) {
          final l = left, t = top;
          left = -right;
          right = -l;
          top = -bottom;
          bottom = -t;
        }
        cosine = 1;
        sine = 0;
      }
      final alongX = cosine * dx + sine * dy;
      final alongY = cosine * dy - sine * dx;
      left += alongX;
      right += alongX;
      top += alongY;
      bottom += alongY;
    }
    final width = right - left, height = bottom - top;
    if (!(width > 0 && height > 0)) return false;
    final at = _rectCount * _rectSize;
    if (at == _rects.length) _rects = _grown(_rects);
    final rects = _rects;
    rects[at] = left;
    rects[at + 1] = top;
    rects[at + 2] = right;
    rects[at + 3] = bottom;
    rects[at + 4] = cosine;
    rects[at + 5] = sine;
    if (sine != 0) _uprightRects = false;
    if (_squares) {
      final off = width - height;
      if (sine != 0 || off > _sizeTolerance || off < -_sizeTolerance) {
        _squares = false;
      }
    }
    if (_oneWidth) {
      final off = width - (rects[2] - rects[0]);
      if (off > _sizeTolerance || off < -_sizeTolerance) _oneWidth = false;
    }
    if (_oneHeight) {
      final off = height - (rects[3] - rects[1]);
      if (off > _sizeTolerance || off < -_sizeTolerance) _oneHeight = false;
    }
    _sideSum += width + height;
    _rectCount++;
    return true;
  }

  static Float64List _grown(Float64List list) =>
      Float64List(list.length * 2)..setRange(0, list.length, list);

  /// Keeps a filled ellipse, rounded rect or arc, [item], which may be a
  /// [TurnedRenderItem] of one. [sideSum] is its width and height together,
  /// and it has to wind clockwise.
  void addOther(Flut5RenderItem item, double sideSum) {
    _others.add(item);
    _sideSum += sideSum;
  }

  /// Keeps the polygon through the first [length] numbers of [corners], x and
  /// y of at most [mostCorners] corners that keep turning one way around
  /// their middle. [reversed] when that is counter-clockwise: they go in last
  /// to first then.
  void addPolygon(Float64List corners, int length, {required bool reversed}) {
    if (_polygonCount == _cornerEnds.length) {
      _cornerEnds = Int32List(_polygonCount * 2)
        ..setRange(0, _polygonCount, _cornerEnds);
    }
    final start = _polygonCount == 0 ? 0 : _cornerEnds[_polygonCount - 1];
    if (start + length > _corners.length) _corners = _grown(_corners);
    final kept = _corners;
    double left = double.infinity, top = double.infinity;
    double right = double.negativeInfinity, bottom = double.negativeInfinity;
    var from = reversed ? length - 2 : 0;
    final step = reversed ? -2 : 2;
    for (var to = start; to < start + length; to += 2, from += step) {
      final x = corners[from], y = corners[from + 1];
      kept[to] = x;
      kept[to + 1] = y;
      if (x < left) left = x;
      if (x > right) right = x;
      if (y < top) top = y;
      if (y > bottom) bottom = y;
    }
    _polygonSideSum += right - left + bottom - top;
    _cornerEnds[_polygonCount++] = start + length;
  }

  // ── Merging a small run ───────────────────────────────────────────────

  /// Picks out all shapes of an opaque run, and returns `true`, when they lie
  /// so close together that one path costs less than drawing them one by one.
  /// [pathBox] is the box of the shapes of the same paint that are in a path
  /// already, which they would join, and [pixelRatio] the number of device
  /// pixels in a logical one.
  bool mergeIfSmall(Rect? pathBox, double pixelRatio) {
    final runs =
        _callsFor(_circleCount, oneSize: _oneRadius) +
        _callsFor(_rectCount, oneSize: _oneWidth || _oneHeight);
    if (pathBox == null && runs + _others.length + _polygonCount < 2) {
      return false;
    }
    final growth = _pathGrowth(pathBox, pixelRatio);
    if (growth == double.infinity) return false;
    var saved =
        runs * _callCost +
        _polygonCount * _polygonCost -
        (_circleCount + _rectCount + _polygonCount) * _pathShapeCost -
        growth * _pathPixelCost;
    if (pathBox == null) saved -= _pathCost;
    for (final item in _others) {
      saved += _savedOn(item);
    }
    if (saved <= 0) return false;
    _circleMerges = _noMarks(_circleMerges, _circleCount)
      ..fillRange(0, _circleCount, 1);
    _mergingCircles = _circleCount;
    _merges = _noMarks(_merges, _rectCount + _others.length + _polygonCount);
    _mergeAll();
    _mergedToSave = true;
    return true;
  }

  /// Whether all shapes were picked out to save time, not because some of them
  /// have to share a path.
  bool _mergedToSave = false;

  /// So few shapes are compared each with all others.
  static const int _mostCompared = 24;
  static final Float64List _comparedBoxes = Float64List(3 * _mostCompared);
  Uint8List _structureMarks = Uint8List(_mostCompared);

  /// Whether the outlines of all shapes of the run only cross each other. Drawn
  /// one by one, such shapes look just as they do in one path. Not so where two
  /// share a stretch of a straight edge, or lie nearly on top of each other.
  bool get crossesClearly {
    if (!_mergedToSave) return false;
    final firstOther = _rectCount;
    final firstPolygon = firstOther + _others.length;
    final count = firstPolygon + _polygonCount;
    if (_circleCount + count > _mostCompared) {
      if (_circlesMayMerge && _circleCount >= Flut5ChainFinder.shortest) {
        return false;
      }
      _structureMarks = _noMarks(_structureMarks, count);
      return count < 2 || _markStructures(_structureMarks, null) == 0;
    }
    _structureMarks = _noMarks(_structureMarks, count);
    final sides = (_sideSum + _polygonSideSum) / (count * 2);
    final edges = _edges..start(_structureMarks, count, sides);
    var compared = 0;
    for (var i = 0; i < _circleCount; i++) {
      final at = i * _circleSize, radius = _circles[at + 2];
      if (!_isClearOf(compared++, _circles[at], _circles[at + 1], radius)) {
        return false;
      }
    }
    for (var i = 0; i < count; i++) {
      if (i < firstOther) {
        _placeRect(i, edges);
      } else if (i < firstPolygon) {
        _placeOther(i, _others[i - firstOther], edges);
      } else {
        _placePolygon(i, i - firstPolygon, edges);
      }
      final half = math.min(_right - _left, _bottom - _top) / 2;
      final x = (_left + _right) / 2, y = (_top + _bottom) / 2;
      if (!_isClearOf(compared++, x, y, half)) return false;
    }
    return !edges.gaveUp && edges.finish(count) == 0;
  }

  /// Whether a shape around ([x], [y]), [half] as wide as its box at least,
  /// crosses the outlines of the [compared] ones before it steeply if at all.
  /// Two circles of one size meet at a quarter of a right angle or more then.
  static bool _isClearOf(int compared, double x, double y, double half) {
    final boxes = _comparedBoxes, end = 3 * compared;
    for (var at = 0; at < end; at += 3) {
      final dx = x - boxes[at], dy = y - boxes[at + 1];
      final near = math.max(half, boxes[at + 2]) / 2;
      if (dx * dx + dy * dy < near * near) return false;
    }
    boxes[end] = x;
    boxes[end + 1] = y;
    boxes[end + 2] = half;
    return true;
  }

  static int _callsFor(int count, {required bool oneSize}) =>
      count > 0 && (oneSize || count > _mostSizes) ? 1 : count;

  /// How many device pixels the box of a path grows by that has the box
  /// [pathBox] and takes in all shapes, or infinity when it gets too large to
  /// be small.
  double _pathGrowth(Rect? pathBox, double pixelRatio) {
    double left = double.infinity, top = double.infinity;
    double right = double.negativeInfinity, bottom = double.negativeInfinity;
    double ownArea = 0;
    if (pathBox != null) {
      left = pathBox.left;
      top = pathBox.top;
      right = pathBox.right;
      bottom = pathBox.bottom;
      ownArea = pathBox.width * pathBox.height;
    }
    final circles = _circles;
    final firstRect = _circleCount;
    final firstOther = firstRect + _rectCount;
    final firstPolygon = firstOther + _others.length;
    final count = firstPolygon + _polygonCount;
    for (var i = 0; i < count; i++) {
      if (i < firstRect) {
        final at = i * _circleSize;
        final x = circles[at], y = circles[at + 1], r = circles[at + 2];
        _left = x - r;
        _top = y - r;
        _right = x + r;
        _bottom = y + r;
      } else if (i < firstOther) {
        _placeRect(i - firstRect);
      } else if (i < firstPolygon) {
        _placeBox(_others[i - firstOther].bounds!);
      } else {
        _placePolygon(i - firstRect, i - firstPolygon);
      }
      if (_left < left) left = _left;
      if (_top < top) top = _top;
      if (_right > right) right = _right;
      if (_bottom > bottom) bottom = _bottom;
      final width = right - left, height = bottom - top;
      final long = width > height ? width : height;
      final short = width > height ? height : width;
      if (short * pixelRatio > _smallShortSide ||
          long * pixelRatio > _smallLongSide) {
        return double.infinity;
      }
    }
    final area = (right - left) * (bottom - top);
    return (area - ownArea) * pixelRatio * pixelRatio;
  }

  // ── Finding structures ────────────────────────────────────────────────

  /// Picks out the shapes of an opaque run that would look different drawn
  /// one by one, and returns whether there are any. [mergeInto] then takes
  /// them out of the run.
  ///
  /// They are the shapes that share a straight edge with another, or a
  /// stretch of one; rects that follow each other and only just miss sharing
  /// one ([_adjoin]); chains of shapes that touch or overlap one after the
  /// other; and those with a straight edge that touch [pathBox], the box of
  /// the shapes of the same paint that are in a path already.
  bool findStructures(Rect? pathBox) {
    if (_circlesMayMerge && _circleCount >= Flut5ChainFinder.shortest) {
      _findCircleChains();
    }
    final count = _rectCount + _others.length + _polygonCount;
    if (count > 1 || (count == 1 && pathBox != null)) {
      _findEdgesAndChains(pathBox);
    }
    return _mergingCircles + _mergingRects + _mergingOthers + _mergingPolygons >
        0;
  }

  void _findCircleChains() {
    final count = _circleCount;
    _circleMerges = _noMarks(_circleMerges, count);
    var start = 0;
    for (var i = 1; i <= count; i++) {
      if (i < count &&
          (_circlesPileUp(i, i - 1) || (i > 1 && _circlesPileUp(i, i - 2)))) {
        continue;
      }
      if (i - start >= Flut5ChainFinder.shortest) {
        for (var j = start; j < i; j++) {
          _circleMerges[j] = 1;
        }
        _mergingCircles += i - start;
      }
      start = i;
    }
  }

  /// Whether one of two circles has its centre inside the other. Further
  /// apart their outlines cross too steeply to share more than a few pixels.
  bool _circlesPileUp(int i, int j) {
    final circles = _circles;
    final one = i * _circleSize, other = j * _circleSize;
    final dx = circles[one] - circles[other];
    final dy = circles[one + 1] - circles[other + 1];
    final r1 = circles[one + 2], r2 = circles[other + 2];
    final radius = r1 > r2 ? r1 : r2;
    return dx * dx + dy * dy < radius * radius;
  }

  void _findEdgesAndChains(Rect? pathBox) {
    final rectCount = _rectCount;
    final firstPolygon = rectCount + _others.length;
    final count = firstPolygon + _polygonCount;
    _merges = _noMarks(_merges, count);
    if (_polygonCount > _manyPolygons &&
        _polygonSideSum < _polygonCount * 2 * _tinySide) {
      _mergeAll();
      _mergedToSave = _mergingCircles == 0;
      return;
    }
    final found = _markStructures(_merges, pathBox);
    if (found == null) return _mergeAll();
    if (found == 0) return;
    _mergingRects = _countMarks(0, rectCount);
    _mergingOthers = _countMarks(rectCount, firstPolygon);
    _mergingPolygons = _countMarks(firstPolygon, count);
  }

  /// Sets [marks] to 1 for every shape but the circles that belongs to a
  /// structure, and returns how many do, or `null` if it's the whole run.
  int? _markStructures(Uint8List marks, Rect? pathBox) {
    final rectCount = _rectCount;
    final firstPolygon = rectCount + _others.length;
    final count = firstPolygon + _polygonCount;
    final sides = (_sideSum + _polygonSideSum) / (count * 2);
    final edges = _edges..start(marks, count, sides);
    final chain = _chain..begin(0);
    for (var i = 0; i < count; i++) {
      if (i == rectCount || i == firstPolygon) {
        chain
          ..end(i, edges)
          ..begin(i);
      }
      final straight = i < rectCount
          ? _placeRect(i, edges)
          : i < firstPolygon
          ? _placeOther(i, _others[i - rectCount], edges)
          : _placePolygon(i, i - firstPolygon, edges);
      if (straight && pathBox != null && _touches(pathBox)) edges.mark(i);
      if (chain.add(i, _left, _top, _right, _bottom, edges) && i < rectCount) {
        for (var j = i - 1; j >= 0 && j >= i - 2; j--) {
          if (!_adjoin(i, j)) continue;
          edges.mark(i);
          edges.mark(j);
        }
      }
      if (edges.gaveUp ||
          (i == _structureSample - 1 &&
              edges.found * 4 >= _structureSample * 3)) {
        return null;
      }
    }
    chain.end(count, edges);
    return edges.finish(count);
  }

  /// Whether two rects lie side by side, flush at one end, with less than a
  /// pixel between them or in common. That is how cells meet whose sizes were
  /// rounded, or made a touch larger to hide the seams.
  bool _adjoin(int i, int j) {
    final rects = _rects;
    final one = i * _rectSize, other = j * _rectSize;
    bool same(int side) =>
        (rects[one + side] - rects[other + side]).abs() < _sizeTolerance;
    const left = 0, top = 1, right = 2, bottom = 3, cosine = 4, sine = 5;
    if (!same(cosine) || !same(sine)) return false;
    // How far apart they are along either axis: below 0 where they overlap.
    final x =
        math.max(rects[one + left], rects[other + left]) -
        math.min(rects[one + right], rects[other + right]);
    final y =
        math.max(rects[one + top], rects[other + top]) -
        math.min(rects[one + bottom], rects[other + bottom]);
    const reach = Flut5ChainFinder.reach;
    return (x < reach &&
            x > -reach &&
            y < -reach &&
            (same(top) || same(bottom))) ||
        (y < reach && y > -reach && x < -reach && (same(left) || same(right)));
  }

  /// Marks everything but the circles.
  void _mergeAll() {
    _mergingRects = _rectCount;
    _mergingOthers = _others.length;
    _mergingPolygons = _polygonCount;
    _merges.fillRange(0, _rectCount + _others.length + _polygonCount, 1);
  }

  int _countMarks(int from, int to) {
    var count = 0;
    for (var i = from; i < to; i++) {
      count += _merges[i];
    }
    return count;
  }

  // Box of the shape placed last.
  double _left = 0;
  double _top = 0;
  double _right = 0;
  double _bottom = 0;

  bool _touches(Rect box) =>
      _left < box.right + Flut5ChainFinder.reach &&
      _right > box.left - Flut5ChainFinder.reach &&
      _top < box.bottom + Flut5ChainFinder.reach &&
      _bottom > box.top - Flut5ChainFinder.reach;

  /// Works out the box of rect [i] and files its sides in [edges], if given.
  bool _placeRect(int i, [Flut5EdgeIndex? edges]) {
    final rects = _rects;
    final at = i * _rectSize;
    final left = rects[at], top = rects[at + 1];
    final right = rects[at + 2], bottom = rects[at + 3];
    final sine = rects[at + 5];
    if (sine == 0) {
      edges?.addUprightRect(i, left, top, right, bottom);
      _left = left;
      _top = top;
      _right = right;
      _bottom = bottom;
      return true;
    }
    final cosine = rects[at + 4];
    edges?.addTurnedRect(i, left, top, right, bottom, cosine, sine);
    final midX = (left + right) / 2, midY = (top + bottom) / 2;
    final halfWidth = (right - left) / 2, halfHeight = (bottom - top) / 2;
    final c = cosine < 0 ? -cosine : cosine, s = sine < 0 ? -sine : sine;
    final x = cosine * midX - sine * midY, y = sine * midX + cosine * midY;
    final reachX = c * halfWidth + s * halfHeight;
    final reachY = s * halfWidth + c * halfHeight;
    _left = x - reachX;
    _top = y - reachY;
    _right = x + reachX;
    _bottom = y + reachY;
    return true;
  }

  /// Works out the box of [item], files its straight edges in [edges] as
  /// those of shape [i], and returns whether it has any.
  bool _placeOther(int i, Flut5RenderItem item, Flut5EdgeIndex edges) {
    _placeBox(item.bounds!);
    return item is TurnedRenderItem
        ? _addEdges(edges, i, item.shape, item.a, item.b, item.dx, item.dy)
        : _addEdges(edges, i, item, 1, 0, 0, 0);
  }

  void _placeBox(Rect box) {
    _left = box.left;
    _top = box.top;
    _right = box.right;
    _bottom = box.bottom;
  }

  /// Files the straight edges of [item], turned by ([a], [b]) and moved by
  /// ([dx], [dy]).
  static bool _addEdges(
    Flut5EdgeIndex edges,
    int shape,
    Flut5RenderItem item,
    double a,
    double b,
    double dx,
    double dy,
  ) {
    void add(double x1, double y1, double x2, double y2) => edges.addEdge(
      shape,
      a * x1 - b * y1 + dx,
      b * x1 + a * y1 + dy,
      a * x2 - b * y2 + dx,
      b * x2 + a * y2 + dy,
    );
    switch (item) {
      case RectRenderItem(rrect: final r?):
        add(r.left + r.tlRadiusX, r.top, r.right - r.trRadiusX, r.top);
        add(r.right, r.top + r.trRadiusY, r.right, r.bottom - r.brRadiusY);
        add(r.left + r.blRadiusX, r.bottom, r.right - r.brRadiusX, r.bottom);
        add(r.left, r.top + r.tlRadiusY, r.left, r.bottom - r.blRadiusY);
        return true;
      case ArcRenderItem(:final rect, :final start, :final sweepAngle):
        if (sweepAngle >= 2 * math.pi) return false;
        final center = rect.center;
        final end = start + sweepAngle;
        final startX = center.dx + math.cos(start) * rect.width / 2;
        final startY = center.dy + math.sin(start) * rect.height / 2;
        final endX = center.dx + math.cos(end) * rect.width / 2;
        final endY = center.dy + math.sin(end) * rect.height / 2;
        if (item.useCenter) {
          add(center.dx, center.dy, startX, startY);
          add(center.dx, center.dy, endX, endY);
        } else {
          add(startX, startY, endX, endY);
        }
        return true;
      default:
        return false;
    }
  }

  /// Works out the box of [polygon] and files its sides in [edges], if given,
  /// as those of shape [i].
  bool _placePolygon(int i, int polygon, [Flut5EdgeIndex? edges]) {
    final corners = _corners;
    final end = _cornerEnds[polygon];
    double lastX = corners[end - 2], lastY = corners[end - 1];
    double left = lastX, top = lastY, right = lastX, bottom = lastY;
    for (var at = _startOf(polygon); at < end; at += 2) {
      final x = corners[at], y = corners[at + 1];
      edges?.addEdge(i, lastX, lastY, x, y);
      if (x < left) left = x;
      if (x > right) right = x;
      if (y < top) top = y;
      if (y > bottom) bottom = y;
      lastX = x;
      lastY = y;
    }
    _left = left;
    _top = top;
    _right = right;
    _bottom = bottom;
    return true;
  }

  int _startOf(int polygon) => polygon == 0 ? 0 : _cornerEnds[polygon - 1];

  /// [marks], or a longer list, with the first [count] set to 0.
  static Uint8List _noMarks(Uint8List marks, int count) {
    if (marks.length < count) {
      return Uint8List(math.max(count, marks.length * 2));
    }
    for (var i = 0; i < count; i++) {
      marks[i] = 0;
    }
    return marks;
  }

  /// Whether [test] holds for the box of any shape [findStructures] picked out.
  bool anyMerging(
    bool Function(double left, double top, double right, double bottom) test,
  ) {
    if (_mergingCircles > 0) {
      final circles = _circles;
      for (var i = 0; i < _circleCount; i++) {
        if (_circleMerges[i] == 0) continue;
        final at = i * _circleSize;
        final x = circles[at], y = circles[at + 1], r = circles[at + 2];
        if (test(x - r, y - r, x + r, y + r)) return true;
      }
    }
    if (_mergingRects + _mergingOthers + _mergingPolygons == 0) return false;
    final firstPolygon = _rectCount + _others.length;
    for (var i = 0; i < firstPolygon + _polygonCount; i++) {
      if (_merges[i] == 0) continue;
      if (i < _rectCount) {
        _placeRect(i);
      } else if (i < firstPolygon) {
        _placeBox(_others[i - _rectCount].bounds!);
      } else {
        _placePolygon(i, i - firstPolygon);
      }
      if (test(_left, _top, _right, _bottom)) return true;
    }
    return false;
  }

  /// Adds the shapes [findStructures] picked out to [path]. They all wind
  /// clockwise, so they add up where they overlap.
  void mergeInto(Path path) {
    if (_mergingCircles > 0) {
      final circles = _circles;
      for (var i = 0; i < _circleCount; i++) {
        if (_circleMerges[i] == 0) continue;
        final at = i * _circleSize;
        final x = circles[at], y = circles[at + 1], r = circles[at + 2];
        path.addOval(Rect.fromLTRB(x - r, y - r, x + r, y + r));
      }
    }
    if (_mergingRects > 0) {
      for (var i = 0; i < _rectCount; i++) {
        if (_merges[i] != 0) _addRectTo(path, i);
      }
    }
    if (_mergingOthers > 0) {
      for (var i = 0; i < _others.length; i++) {
        if (_merges[_rectCount + i] == 0) continue;
        final item = _others[i];
        if (item is TurnedRenderItem) {
          _addTurnedTo(path, item);
        } else {
          _addOtherTo(path, item);
        }
      }
    }
    if (_mergingPolygons > 0) {
      final first = _rectCount + _others.length;
      for (var i = 0; i < _polygonCount; i++) {
        if (_merges[first + i] != 0) _addPolygonTo(path, i);
      }
    }
  }

  Float32List? _cornersForMesh(int polygon) => Flut5ShapeMesh.isUsed
      ? Float32List.fromList(
          Float64List.sublistView(
            _corners,
            _startOf(polygon),
            _cornerEnds[polygon],
          ),
        )
      : null;

  void _addPolygonTo(Path path, int polygon) {
    final corners = _corners;
    final end = _cornerEnds[polygon];
    path.addPolygon([
      for (var at = _startOf(polygon); at < end; at += 2)
        Offset(corners[at], corners[at + 1]),
    ], true);
  }

  void _addRectTo(Path path, int i) {
    final rects = _rects;
    final at = i * _rectSize;
    final left = rects[at], top = rects[at + 1];
    final right = rects[at + 2], bottom = rects[at + 3];
    final c = rects[at + 4], s = rects[at + 5];
    if (s == 0) {
      path.addRect(Rect.fromLTRB(left, top, right, bottom));
      return;
    }
    path.addPolygon([
      Offset(c * left - s * top, s * left + c * top),
      Offset(c * right - s * top, s * right + c * top),
      Offset(c * right - s * bottom, s * right + c * bottom),
      Offset(c * left - s * bottom, s * left + c * bottom),
    ], true);
  }

  static void _addTurnedTo(Path path, TurnedRenderItem item) {
    final TurnedRenderItem(:shape, :a, :b, :dx, :dy) = item;
    switch (shape) {
      case EllipseRenderItem(:final rect):
        if (path is Flut5TracedPath) {
          path.addTurnedOval(rect, a, b, dx, dy);
        } else {
          Flut5TurnedOutline.addOval(path, rect, a, b, dx, dy);
        }
      case RectRenderItem(:final rrect?):
        Flut5TurnedOutline.addRRect(path, rrect, a, b, dx, dy);
      default:
        final upright = Flut5TracedPath.create();
        _addOtherTo(upright, shape);
        path.addPath(upright, Offset.zero, matrix4: item.matrix);
    }
  }

  static void _addOtherTo(Path path, Flut5RenderItem item) {
    switch (item) {
      case EllipseRenderItem(:final rect):
        path.addOval(rect);
      case RectRenderItem(:final rrect?):
        path.addRRect(rrect);
      case ArcRenderItem(
        :final rect,
        :final start,
        :final sweepAngle,
        :final useCenter,
      ):
        if (useCenter) path.moveTo(rect.center.dx, rect.center.dy);
        path.arcTo(rect, start, sweepAngle, !useCenter);
        if (useCenter) path.close();
    }
  }

  // ── Queueing ──────────────────────────────────────────────────────────

  final _SizeGroups _groups = _SizeGroups();
  final _StrokeMemo _pointPaints = _StrokeMemo(StrokeCap.round);
  final _StrokeMemo _linePaints = _StrokeMemo(StrokeCap.butt);
  final _StrokeMemo _squarePaints = _StrokeMemo(StrokeCap.square);

  /// Queues every shape that isn't merged on [items], taking the paths it
  /// needs from [newPath], and empties the run.
  void queueOn(
    List<Flut5RenderItem> items,
    Paint fill,
    Path Function() newPath,
  ) {
    if (_circleCount > _mergingCircles) _queueCircles(items, fill);
    if (_rectCount > _mergingRects) _queueRects(items, fill);
    if (_mergingOthers == 0) {
      if (_others.isNotEmpty) items.addAll(_others);
    } else if (_others.length > _mergingOthers) {
      for (var i = 0; i < _others.length; i++) {
        if (_merges[_rectCount + i] == 0) items.add(_others[i]);
      }
    }
    if (_polygonCount > _mergingPolygons) {
      final first = _rectCount + _others.length;
      for (var i = 0; i < _polygonCount; i++) {
        if (_mergingPolygons > 0 && _merges[first + i] != 0) continue;
        final path = newPath();
        _addPolygonTo(path, i);
        items.add(
          PathRenderItem(path, fill, null, corners: _cornersForMesh(i)),
        );
      }
    }
    clear();
  }

  void _queueCircles(List<Flut5RenderItem> items, Paint fill) {
    final circles = _circles;
    final count = _circleCount;
    if (count == 1) {
      final center = Offset(circles[0], circles[1]);
      items.add(CircleRenderItem(center, circles[2], fill, null));
      return;
    }
    if (_oneRadius && _mergingCircles == 0) {
      final centres = Float32List(count * 2);
      for (var i = 0; i < count; i++) {
        final at = i * _circleSize;
        centres[i * 2] = circles[at];
        centres[i * 2 + 1] = circles[at + 1];
      }
      items.add(_circleRun(centres, circles[2], fill));
      return;
    }
    final merges = _mergingCircles > 0 ? _circleMerges : null;
    final groups = _groups..start(count);
    for (var i = 0; i < count; i++) {
      if (merges != null && merges[i] != 0) continue;
      groups.add(i, circles[i * _circleSize + 2]);
    }
    final runs = groups.makeRuns(2);
    for (var i = 0; i < count; i++) {
      if (merges != null && merges[i] != 0) continue;
      final at = i * _circleSize;
      final x = circles[at], y = circles[at + 1];
      final group = groups.sharedBy(i);
      if (group < 0) {
        items.add(CircleRenderItem(Offset(x, y), circles[at + 2], fill, null));
        continue;
      }
      final centres = runs[group]!;
      final to = groups.advance(group, 2);
      centres[to] = x;
      centres[to + 1] = y;
    }
    for (var group = 0; group < runs.length; group++) {
      final centres = runs[group];
      if (centres == null) continue;
      items.add(_circleRun(centres, groups.sizeOf(group), fill));
    }
  }

  CircleRunRenderItem _circleRun(
    Float32List centres,
    double radius,
    Paint fill,
  ) => CircleRunRenderItem(centres, radius, _pointPaints.of(fill, radius * 2));

  void _queueRects(List<Flut5RenderItem> items, Paint fill) {
    final rects = _rects;
    final count = _rectCount;
    if (count == 1) {
      items.add(_loneRect(0, fill));
      return;
    }
    final merges = _mergingRects > 0 ? _merges : null;
    final step = _squares ? 2 : 4;
    if ((_oneWidth || _oneHeight) && count - _mergingRects > 1) {
      // Every rect is drawn along its other side.
      final lengthwise = !_oneWidth;
      final points = Float32List((count - _mergingRects) * step);
      final boxes = _boxes..start(1);
      var to = 0;
      for (var i = 0; i < count; i++) {
        if (merges != null && merges[i] != 0) continue;
        _writeRect(i, lengthwise, points, to);
        _growBox(boxes, 0, i);
        to += step;
      }
      final width = _oneWidth ? rects[2] - rects[0] : rects[3] - rects[1];
      items.add(_rectRun(points, width, boxes.rect(0), fill));
      return;
    }
    // Rects of one shorter side go out together, whichever way they lie.
    final groups = _groups..start(count);
    for (var i = 0; i < count; i++) {
      if (merges != null && merges[i] != 0) continue;
      final at = i * _rectSize;
      final width = rects[at + 2] - rects[at];
      final height = rects[at + 3] - rects[at + 1];
      groups.add(i, width < height ? width : height);
    }
    final runs = groups.makeRuns(step);
    final boxes = _boxes..start(runs.length);
    for (var i = 0; i < count; i++) {
      if (merges != null && merges[i] != 0) continue;
      final group = groups.sharedBy(i);
      if (group < 0) {
        items.add(_loneRect(i, fill));
        continue;
      }
      final at = i * _rectSize;
      final width = rects[at + 2] - rects[at];
      final height = rects[at + 3] - rects[at + 1];
      final to = groups.advance(group, step);
      _writeRect(i, width >= height, runs[group]!, to);
      _growBox(boxes, group, i);
    }
    for (var group = 0; group < runs.length; group++) {
      final points = runs[group];
      if (points == null) continue;
      items.add(
        _rectRun(points, groups.sizeOf(group), boxes.rect(group), fill),
      );
    }
  }

  /// What draws the rects that [_writeRect] wrote into [points].
  RectRunRenderItem _rectRun(
    Float32List points,
    double width,
    Rect bounds,
    Paint fill,
  ) => _squares
      ? RectRunRenderItem(
          points,
          PointMode.points,
          _squarePaints.of(fill, width),
          bounds,
        )
      : RectRunRenderItem(
          points,
          PointMode.lines,
          _linePaints.of(fill, width),
          bounds,
        );

  Flut5RenderItem _loneRect(int i, Paint fill) {
    final at = i * _rectSize;
    final rects = _rects;
    if (rects[at + 5] == 0) {
      return RectRenderItem(
        Rect.fromLTRB(rects[at], rects[at + 1], rects[at + 2], rects[at + 3]),
        null,
        fill,
        null,
      );
    }
    final line = Float32List(4);
    _writeRect(i, false, line, 0);
    _placeRect(i);
    return _rectRun(
      line,
      rects[at + 2] - rects[at],
      Rect.fromLTRB(_left, _top, _right, _bottom),
      fill,
    );
  }

  /// Writes the centre of rect [i] into [points] at [to] when all are
  /// [_squares], and otherwise its middle line: from its left side to its
  /// right one when [lengthwise], else from top to bottom.
  void _writeRect(int i, bool lengthwise, Float32List points, int to) {
    final rects = _rects;
    final at = i * _rectSize;
    double x1 = rects[at], y1 = rects[at + 1];
    double x2 = rects[at + 2], y2 = rects[at + 3];
    if (_squares) {
      points[to] = (x1 + x2) / 2;
      points[to + 1] = (y1 + y2) / 2;
      return;
    }
    if (lengthwise) {
      y1 = y2 = (y1 + y2) / 2;
    } else {
      x1 = x2 = (x1 + x2) / 2;
    }
    final s = rects[at + 5];
    if (s != 0) {
      final c = rects[at + 4];
      final turnedX1 = c * x1 - s * y1, turnedX2 = c * x2 - s * y2;
      y1 = s * x1 + c * y1;
      y2 = s * x2 + c * y2;
      x1 = turnedX1;
      x2 = turnedX2;
    }
    points[to] = x1;
    points[to + 1] = y1;
    points[to + 2] = x2;
    points[to + 3] = y2;
  }

  final _Boxes _boxes = _Boxes();

  void _growBox(_Boxes boxes, int box, int i) {
    _placeRect(i);
    boxes.grow(box, _left, _top, _right, _bottom);
  }
}

/// Sorts a run's shapes by the size they have in common, so that each size
/// can be drawn in one call.
class _SizeGroups() {
  /// A drawing with this many sizes among the first [_sample] shapes hardly
  /// has any in common, and sorting the rest would gain nothing.
  static const int _sample = 64;
  static const int _tooManySizes = 48;

  final Map<int, int> _groupOfSize = {};
  final List<double> _sizes = [];
  final List<int> _counts = [];
  final List<int> _written = [];
  Int32List _groupOf = Int32List(_sample);
  int _added = 0;
  bool _sorts = true;

  void start(int shapeCount) {
    _groupOfSize.clear();
    _sizes.clear();
    _counts.clear();
    _written.clear();
    _added = 0;
    _sorts = true;
    if (_groupOf.length < shapeCount) {
      _groupOf = Int32List(math.max(shapeCount, _groupOf.length * 2));
    }
  }

  void add(int shape, double size) {
    if (!_sorts) return;
    if (++_added == _sample && _sizes.length > _tooManySizes) {
      _sorts = false;
      return;
    }
    final key = (size / Flut5FillRun._sizeTolerance).round();
    var group = _groupOfSize[key];
    if (group == null) {
      group = _groupOfSize[key] = _sizes.length;
      _sizes.add(size);
      _counts.add(0);
      _written.add(0);
    }
    _counts[group]++;
    _groupOf[shape] = group;
  }

  /// A list per group with room for [length] numbers for each of its shapes,
  /// `null` for the groups of one.
  List<Float32List?> makeRuns(int length) => [
    if (_sorts)
      for (final count in _counts)
        count > 1 ? Float32List(count * length) : null,
  ];

  /// The group [shape] shares with others, or -1 when it has none.
  int sharedBy(int shape) {
    if (!_sorts) return -1;
    final group = _groupOf[shape];
    return _counts[group] > 1 ? group : -1;
  }

  /// Where the next [length] numbers of [group] go.
  int advance(int group, int length) {
    final at = _written[group];
    _written[group] = at + length;
    return at;
  }

  double sizeOf(int group) => _sizes[group];
}

/// Boxes that grow around what is added to them.
class _Boxes() {
  Float64List _edges = Float64List(4);

  void start(int count) {
    if (_edges.length < count * 4) _edges = Float64List(count * 4);
    for (var i = 0; i < count * 4; i += 4) {
      _edges[i] = _edges[i + 1] = double.infinity;
      _edges[i + 2] = _edges[i + 3] = double.negativeInfinity;
    }
  }

  void grow(int box, double left, double top, double right, double bottom) {
    final edges = _edges;
    final at = box * 4;
    if (left < edges[at]) edges[at] = left;
    if (top < edges[at + 1]) edges[at + 1] = top;
    if (right > edges[at + 2]) edges[at + 2] = right;
    if (bottom > edges[at + 3]) edges[at + 3] = bottom;
  }

  Rect rect(int box) {
    final at = box * 4;
    return Rect.fromLTRB(
      _edges[at],
      _edges[at + 1],
      _edges[at + 2],
      _edges[at + 3],
    );
  }
}

/// Turns a fill into the paint for points or segments of some width, keeping
/// the last one: paints never change once queued.
class _StrokeMemo(final StrokeCap _cap) {
  Paint? _fill;
  double _width = 0;
  Paint? _paint;

  Paint of(Paint fill, double width) {
    final last = _paint;
    if (last != null && identical(fill, _fill) && width == _width) return last;
    _fill = fill;
    _width = width;
    return _paint = Paint()
      ..color = fill.color
      ..blendMode = fill.blendMode
      ..isAntiAlias = fill.isAntiAlias
      ..invertColors = fill.invertColors
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = _cap;
  }
}
