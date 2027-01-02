import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import '../core/flut5_engine.dart';
import '../core/render/flut5_render_queue.dart';
import '../flut5.dart' show Flut5;
import '../math/flut5_vector.dart';

/// What a [Flut5MetaballsField] needs to know of a ball. Mix it into a class of
/// your own to make that a metaball, whatever it extends:
///
/// ```dart
/// class Blob with Flut5MetaballMixin {
///   Blob(this.position, this.radius);
///
///   @override
///   Flut5Vector position;
///   @override
///   double radius;
///
///   final velocity = Flut5Vector(2, 1);
///   void update() => position.add(velocity);
/// }
///
/// final blob = field.addBall(Blob(Flut5Vector(200, 200), 70));
/// ```
///
/// A class that already has a `position` and a `radius`, its own or from the
/// class it extends, needs nothing else. For a plain ball there is
/// [Flut5Metaball].
mixin Flut5MetaballMixin {
  /// Center of the ball, in pixels from the top-left corner of its field. `z`
  /// is ignored.
  abstract Flut5Vector position;

  /// Size of the ball while no other is near: on its own it is drawn as a
  /// circle of this radius. Near others it bulges towards them and merges.
  /// A ball with a radius of `0` or less is left out.
  abstract double radius;
}

/// A plain ball for a [Flut5MetaballsField]. See [Flut5MetaballMixin] for balls
/// of your own.
///
/// Move it or change its size at any time; the next [Flut5MetaballsField.draw]
/// shows it where it is then. It keeps the vector it is given, not a copy, so
/// it follows whatever else moves that.
class Flut5Metaball(
  @override var Flut5Vector position,
  @override var double radius,
) with Flut5MetaballMixin {
  @override
  String toString() =>
      'Flut5Metaball(${position.x}, ${position.y}, radius: $radius)';
}

/// A field of balls that melt into each other where they come close.
///
/// The field is a grid of [rows] × [columns] blocks, each [resolution] pixels
/// wide and high. The outline of the blobs is found block by block (marching
/// squares), so smaller blocks follow it more closely and take more time.
///
/// ```dart
/// final field = Flut5MetaballsField(80, 120); // 600 × 400 pixels
///
/// void setup() {
///   field.addBall(Flut5Metaball(Flut5Vector(200, 200), 70));
///   field.addBall(Flut5Metaball(Flut5Vector(300, 200), 50));
/// }
///
/// void draw() {
///   background(20);
///   fill(Colors.teal);
///   stroke(255);
///   strokeWeight(3);
///   field.balls[1].position = Flut5Vector(mouseX, mouseY);
///   field.balls[1].radius = 50 + 10 * sin(frameCount / 20);
///   field.draw(0, 0);
/// }
/// ```
///
/// The blobs are drawn as a single shape with the current fill and stroke, so
/// everything that works on a shape works on them: `noFill()`, gradients,
/// shadows, line dashes, transforms, `clip()`…
///
/// A ball is only seen where it covers a corner of a block. Keep [resolution]
/// below the radius of the smallest ball, or that ball comes and goes as it
/// moves.
///
/// The field draws on the sketch that is running when [draw] is called, so it
/// can be created anywhere. Only in instance mode ([Flut5.instanceMode]) it
/// needs the engine of its sketch, as `flut5`. Pass it as well to draw in
/// `setup()` while several canvases start at the same time.
final class Flut5MetaballsField(
  /// How many blocks the field is high.
  final int rows,

  /// How many blocks the field is wide.
  final int columns, {

  /// Width and height of a block in pixels.
  final double resolution = defaultResolution,

  /// Whether the outline crosses the side of a block where the blob really
  /// ends, which makes it smooth. When `false` it always crosses in the middle
  /// of the side, for a blocky look with nothing but straight and diagonal
  /// lines.
  var bool linearInterpolation = true,

  /// The engine to draw with instead of that of the running sketch.
  final Flut5Engine? _flut5,
}) {
  /// Creates a field without balls.
  this {
    if (rows < 1) {
      throw ArgumentError.value(rows, 'rows', 'must be at least 1');
    }
    if (columns < 1) {
      throw ArgumentError.value(columns, 'columns', 'must be at least 1');
    }
    if (!(resolution > 0 && resolution.isFinite)) {
      throw ArgumentError.value(
        resolution,
        'resolution',
        'must be greater than 0',
      );
    }
  }

  /// The [resolution] a field gets when you don't pass one.
  static const double defaultResolution = 5;

  /// The balls in the field, in the order they were added. Reach for one to
  /// change it, as in `balls[2].radius = 40`, and add or remove them as you
  /// like.
  final List<Flut5MetaballMixin> balls = [];

  /// Width of the field in pixels.
  double get width => columns * resolution;

  /// Height of the field in pixels.
  double get height => rows * resolution;

  /// Adds [ball], a [Flut5Metaball] or one of your own with
  /// [Flut5MetaballMixin], at the end of [balls] and returns it.
  T addBall<T extends Flut5MetaballMixin>(T ball) {
    balls.add(ball);
    return ball;
  }

  /// Draws the blobs with the current fill and stroke. ([x], [y]) is the
  /// top-left corner of the field.
  ///
  /// Blobs that reach past the field are cut off at its edge and closed there,
  /// outline included. A gradient without a rect of its own spans the whole
  /// field, so it stays in place while the balls move.
  void draw(double x, double y) {
    final engine = _engine;
    _readBalls();
    _measureStrengths();
    _linkCrossings();
    _traceContours(x, y);
    if (_contourEnds.isEmpty) return;

    final batchPath = engine.batchPath;
    if (batchPath != null) {
      _addContoursTo(batchPath);
      engine.markBatchDirty();
      return;
    }

    final fieldRect = Rect.fromLTWH(x, y, width, height);
    final fill = engine.snapshotFillPaintForShape(fieldRect);
    final stroke = engine.snapshotStrokePaintForShape(fieldRect);
    // A clip goes by the outline, whatever it would be painted with.
    if (fill == null && stroke == null && !engine.renderQueue.isRecordingClip) {
      return;
    }
    final path = engine.renderQueue.takeBatchPath();
    _addContoursTo(path);
    engine.renderQueue.appendShapePath(
      path,
      fill,
      stroke,
      // Holes wind the other way, but only ever inside a blob. No part of the
      // shape winds backwards, so it can't cut a hole into one it overlaps.
      oriented: true,
      corners: _points,
      cornerCount: _contourEnds.length == 1 ? _contourEnds.single : 0,
      isClosed: true,
    );
  }

  Flut5Engine get _engine {
    final engine = _flut5 ?? (Flut5.instanceMode ? null : Flut5Engine.current);
    if (engine != null) return engine;
    throw StateError(
      Flut5.instanceMode
          ? 'Flut5 is in instance mode (Flut5.instanceMode == true), so a '
                'Flut5MetaballsField must receive its engine through the '
                'constructor:\n'
                '  Flut5MetaballsField(40, 60, flut5: flut5)'
          : 'Flut5MetaballsField.draw() was called while no sketch exists. '
                "Call it from a sketch's draw() or setup().",
    );
  }

  // ── Strengths ─────────────────────────────────────────────────────────
  //
  // Every corner of a block has a strength: the sum of
  // (radius / distance)² over all balls. The blobs are where it is at least 1,
  // which for a single ball is the circle of its radius.
  //
  // Around the corners of the field lies one more ring of them that no ball
  // reaches. It closes the outline of blobs that are cut off at the edge.

  static const double _threshold = 1;

  late final int _cornersPerRow = columns + 3;
  late final int _cornerRows = rows + 3;
  late final int _cornerCount = _cornersPerRow * _cornerRows;
  late final Float64List _strengths = Float64List(_cornerCount);

  /// The balls that count, for one draw. Objects and not lists of numbers: every
  /// look into one of those is a function call in debug mode on the web.
  List<_PlainBall> _plainBalls = const [];

  /// Leaves out balls without a size or a place: one of them must not take all
  /// the others with it.
  void _readBalls() {
    _plainBalls = [
      for (final Flut5MetaballMixin(:position, :radius) in balls)
        if (radius > 0 &&
            radius * radius > 0 &&
            (position.x + position.y + radius * radius).isFinite)
          _PlainBall(position.x, position.y, radius * radius),
    ];
  }

  double _strengthAt(double x, double y) {
    var strength = 0.0;
    for (final ball in _plainBalls) {
      final distanceX = x - ball.x, distanceY = y - ball.y;
      strength += ball.reach / (distanceX * distanceX + distanceY * distanceY);
    }
    return strength;
  }

  /// How many corners a tile has to either side: enough to skip many at once,
  /// and few enough that most tiles have no outline near them.
  static const int _tileSize = 4;

  /// How far from the middle of a tile the corners right beside it are, in
  /// blocks.
  static final double _tileReach =
      math.sqrt(
        (_tileSize + 1) * (_tileSize + 1) + (_tileSize - 1) * (_tileSize - 1),
      ) /
      2;

  /// Measures the corners near the outline, tile by tile, and gives those of
  /// all other tiles the strength in the middle of their tile. Which side of the
  /// outline they are on is all that has to be known of them.
  void _measureStrengths() {
    const toMiddle = (_tileSize - 1) / 2;
    final strengths = _strengths, size = resolution;
    for (var top = 0; top <= rows; top += _tileSize) {
      final bottom = math.min(top + _tileSize, rows + 1);
      for (var left = 0; left <= columns; left += _tileSize) {
        final right = math.min(left + _tileSize, columns + 1);
        final middleX = (left + toMiddle) * size;
        final middleY = (top + toMiddle) * size;
        var strength = 0.0, nearestSquared = double.infinity;
        for (final ball in _plainBalls) {
          final distanceX = middleX - ball.x, distanceY = middleY - ball.y;
          final squared = distanceX * distanceX + distanceY * distanceY;
          strength += ball.reach / squared;
          if (squared < nearestSquared) nearestSquared = squared;
        }
        final isFar = _isFarFromOutline(strength, math.sqrt(nearestSquared));
        for (var row = top; row < bottom; row++) {
          final first = (row + 1) * _cornersPerRow + 1;
          strengths.fillRange(
            first + left,
            first + right,
            isFar ? strength : 0,
          );
        }
        if (!isFar) _measureTile(left, top, right, bottom);
      }
    }
  }

  /// Adds up what the balls do to each corner of a tile. It goes ball by ball:
  /// a sum over all balls for one corner has to wait for each of its divisions,
  /// which takes a native app three times as long.
  void _measureTile(int left, int top, int right, int bottom) {
    final strengths = _strengths, size = resolution;
    for (final ball in _plainBalls) {
      final ballX = ball.x, ballY = ball.y, reach = ball.reach;
      for (var row = top; row < bottom; row++) {
        final first = (row + 1) * _cornersPerRow + 1;
        final distanceY = row * size - ballY, squareY = distanceY * distanceY;
        for (var column = left; column < right; column++) {
          final distanceX = column * size - ballX;
          strengths[first + column] +=
              reach / (distanceX * distanceX + squareY);
        }
      }
    }
  }

  /// Whether a tile lies on one side of the outline, and the corners right
  /// beside it too, if the balls have this [strength] in its middle and the
  /// nearest one is that far from there. One with the outline next to it says
  /// where that runs, so it has to be exact.
  ///
  /// A step as long as a share `s` of the way to the nearest ball changes the
  /// distance to no ball by more than that share. The strength then stays
  /// between `1 / (1 + s)²` and `1 / (1 - s)²` of what it was, so it can't get
  /// to 1 before `s` is `|1 - √strength|`.
  bool _isFarFromOutline(double strength, double distanceToNearest) =>
      // Endless on a ball, or as good as on it.
      strength.isFinite &&
      (1 - math.sqrt(strength)).abs() * distanceToNearest >
          _tileReach * resolution;

  /// Whether the middle of the block whose top-left corner is [corner] lies in
  /// a blob.
  bool _coversMiddleOf(int corner) =>
      _strengthAt(
        _xOf(corner) + resolution / 2,
        _yOf(corner) + resolution / 2,
      ) >=
      _threshold;

  double _xOf(int corner) => (corner % _cornersPerRow - 1) * resolution;
  double _yOf(int corner) => (corner ~/ _cornersPerRow - 1) * resolution;

  // ── Marching squares ──────────────────────────────────────────────────
  //
  // The outline crosses the side of a block wherever one end of the side lies
  // in a blob and the other does not. Sides are numbered: the one that goes
  // right from a corner has the number of that corner, the one that goes down
  // from it has [_cornerCount] more.

  /// For every side the outline crosses, the side it crosses next. The blob is
  /// always on the right hand, so outlines run clockwise and holes
  /// counter-clockwise. `-1` for all other sides.
  late final Int32List _nextSide = Int32List(2 * _cornerCount)
    ..fillRange(0, 2 * _cornerCount, -1);

  /// Every side the outline crosses.
  final List<int> _crossedSides = [];

  void _link(int side, int nextSide) {
    _nextSide[side] = nextSide;
    _crossedSides.add(side);
  }

  void _linkCrossings() {
    final strengths = _strengths;
    final perRow = _cornersPerRow;
    _crossedSides.clear();
    for (var row = 0; row < _cornerRows - 1; row++) {
      final rowStart = row * perRow;
      // The first corners of a row are never in a blob: they are in the ring.
      var topLeftIn = false, bottomLeftIn = false;
      for (var topLeft = rowStart; topLeft < rowStart + perRow - 1; topLeft++) {
        final topRightIn = strengths[topLeft + 1] >= _threshold;
        final bottomRightIn = strengths[topLeft + perRow + 1] >= _threshold;
        final cornersIn =
            (topLeftIn ? 8 : 0) |
            (topRightIn ? 4 : 0) |
            (bottomRightIn ? 2 : 0) |
            (bottomLeftIn ? 1 : 0);
        if (cornersIn != 0 && cornersIn != 15) _linkBlock(topLeft, cornersIn);
        topLeftIn = topRightIn;
        bottomLeftIn = bottomRightIn;
      }
    }
  }

  /// Links the sides of the block at [topLeft]. [cornersIn] says which of its
  /// corners lie in a blob: 8 is top left, 4 top right, 2 bottom right and
  /// 1 bottom left.
  void _linkBlock(int topLeft, int cornersIn) {
    final top = topLeft;
    final bottom = topLeft + _cornersPerRow;
    final left = topLeft + _cornerCount;
    final right = left + 1;
    switch (cornersIn) {
      case 1:
        _link(left, bottom);
      case 2:
        _link(bottom, right);
      case 3:
        _link(left, right);
      case 4:
        _link(right, top);
      case 6:
        _link(bottom, top);
      case 7:
        _link(left, top);
      case 8:
        _link(top, left);
      case 9:
        _link(top, bottom);
      case 11:
        _link(top, right);
      case 12:
        _link(right, left);
      case 13:
        _link(right, bottom);
      case 14:
        _link(bottom, left);
      // Only two opposite corners: the middle tells whether they are joined.
      case 5 when _coversMiddleOf(topLeft):
        _link(left, top);
        _link(right, bottom);
      case 5:
        _link(left, bottom);
        _link(right, top);
      case 10 when _coversMiddleOf(topLeft):
        _link(top, right);
        _link(bottom, left);
      case 10:
        _link(top, left);
        _link(bottom, right);
    }
  }

  // ── Contours ──────────────────────────────────────────────────────────

  /// The points of all contours one after the other, as pairs of `x, y`.
  Float64List _points = Float64List(256);
  int _pointCount = 0;

  /// How many points there are up to the end of each contour.
  final List<int> _contourEnds = [];

  /// Follows the links from side to side until every contour is closed, for a
  /// field with its top-left corner at ([left], [top]).
  void _traceContours(double left, double top) {
    final nextSide = _nextSide;
    _contourEnds.clear();
    _pointCount = 0;
    for (final firstSide in _crossedSides) {
      if (nextSide[firstSide] < 0) continue; // In a contour already.
      final start = _pointCount;
      var side = firstSide;
      do {
        _addCrossing(side, left, top, start);
        final next = nextSide[side];
        nextSide[side] = -1;
        side = next;
      } while (side != firstSide);
      if (_pointCount - start > 1 && _isSamePoint(start, _pointCount - 1)) {
        _pointCount--;
      }
      // Fewer than three points enclose nothing.
      if (_pointCount - start < 3) {
        _pointCount = start;
      } else {
        _contourEnds.add(_pointCount);
      }
    }
  }

  /// Adds the point where the outline crosses [side] to the contour that began
  /// at point [start], unless the contour is at that point already.
  void _addCrossing(int side, double left, double top, int start) {
    final goesDown = side >= _cornerCount;
    final corner = goesDown ? side - _cornerCount : side;
    final otherCorner = corner + (goesDown ? _cornersPerRow : 1);
    final startsIn = _strengths[corner] >= _threshold;
    final share = startsIn
        ? _shareInside(corner, otherCorner)
        : 1 - _shareInside(otherCorner, corner);
    final along = share * resolution;

    if (2 * _pointCount == _points.length) {
      _points = Float64List(2 * _points.length)..setAll(0, _points);
    }
    _points[2 * _pointCount] = left + _xOf(corner) + (goesDown ? 0 : along);
    _points[2 * _pointCount + 1] = top + _yOf(corner) + (goesDown ? along : 0);
    if (_pointCount == start || !_isSamePoint(_pointCount - 1, _pointCount)) {
      _pointCount++;
    }
  }

  /// How much of the side from [inside], a corner in a blob, to [outside], one
  /// that isn't, belongs to the blob: from 0 to 1.
  double _shareInside(int inside, int outside) {
    if (_isInRing(outside)) return 0;
    if (!linearInterpolation) return 0.5;
    // Strengths shoot up towards the middle of a ball, and a straight line
    // between two of them misses the outline by far. One over their root grows
    // evenly, like the distance from the ball, and is 1 on the outline too.
    final insideDistance = 1 / math.sqrt(_strengths[inside]);
    final outsideDistance = 1 / math.sqrt(_strengths[outside]);
    return (1 - insideDistance) / (outsideDistance - insideDistance);
  }

  /// Whether [corner] is one of those around the field.
  bool _isInRing(int corner) {
    final column = corner % _cornersPerRow, row = corner ~/ _cornersPerRow;
    return column == 0 ||
        row == 0 ||
        column == _cornersPerRow - 1 ||
        row == _cornerRows - 1;
  }

  bool _isSamePoint(int a, int b) =>
      _points[2 * a] == _points[2 * b] &&
      _points[2 * a + 1] == _points[2 * b + 1];

  void _addContoursTo(Path path) {
    final points = _points;
    var start = 0;
    for (final end in _contourEnds) {
      if (Flut5RenderQueue.addsWholePolygons) {
        path.addPolygon([
          for (var i = 2 * start; i < 2 * end; i += 2)
            Offset(points[i], points[i + 1]),
        ], true);
      } else {
        path.moveTo(points[2 * start], points[2 * start + 1]);
        for (var i = 2 * start + 2; i < 2 * end; i += 2) {
          path.lineTo(points[i], points[i + 1]);
        }
        path.close();
      }
      start = end;
    }
  }
}

/// A ball of a [Flut5MetaballsField] where it is right now. [reach] is the
/// square of its radius.
class _PlainBall(final double x, final double y, final double reach);
