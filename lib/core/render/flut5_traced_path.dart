import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/foundation.dart' show kIsWasm;

import 'flut5_chain_finder.dart';
import 'flut5_edge_index.dart';
import 'flut5_facets.dart';
import 'flut5_mesh_contour.dart';
import 'flut5_shape_mesh.dart';
import 'flut5_soft_stamps.dart';
import 'flut5_turned_outline.dart';

/// Takes the triangles of a strip or a fan, turned and scaled by the second
/// and third number and moved by the last two. Returns whether it could.
typedef Flut5FacetsTaker = bool Function(
  Flut5Facets facets,
  double a,
  double b,
  double dx,
  double dy,
);

/// A path that writes down what is added to it, for browsers.
///
/// There, every step of a path is a call into the renderer, and a shape mesh
/// needs none of them: it goes by what is written here, see [trace]. Only a
/// path that is drawn after all becomes a [real] one, step by step the one it
/// would have been.
class Flut5TracedPath() implements Path {
  /// A new path that is written down where that helps, or a plain one.
  static Path create() => Flut5ShapeMesh.isUsed ? Flut5TracedPath() : Path();

  static const int _move = 0;
  static const int _line = 1;
  static const int _quad = 2;
  static const int _cubic = 3;
  static const int _conic = 4;
  static const int _arc = 5;
  static const int _close = 6;
  static const int _rect = 7;
  static const int _oval = 8;
  static const int _card = 9;
  static const int _polygon = 10;

  /// An ellipse that is turned.
  static const int _turnedOval = 12;

  /// The steps of another path, turned and moved.
  static const int _group = 11;

  /// The triangles of a strip or a fan, see [Flut5Facets].
  static const int _facets = 13;

  Uint8List _steps = Uint8List(16);
  int _stepCount = 0;
  Float64List _numbers = Float64List(32);
  int _numberCount = 0;

  /// Whether nothing was added that can't be written down.
  bool _isTraceable = true;
  bool _hasArcs = false;

  /// Whether there are strips or fans of triangles in it.
  bool get hasFacets => _hasFacets;
  bool _hasFacets = false;

  /// Whether whoever filled it kept all contours clear of each other, outlines
  /// included.
  bool isKeptApart = false;

  /// Whether its contours wind the same way, and their edges only cross. Then it
  /// can be filled one contour after the other, if the colour hides what is
  /// beneath. Whoever fills it may know. Holds until something is added.
  bool get crossesClearly => _crossesClearly ??= _findsNoStructures();
  set crossesClearly(bool value) => _crossesClearly = value;
  bool? _crossesClearly;

  bool get isEmpty => _stepCount == 0;

  /// About how many points it goes through.
  int get pointCount => _numberCount >> 1;

  /// Whether it goes from point to point in straight lines.
  bool get isStraight {
    for (var i = 0; i < _stepCount; i++) {
      final step = _steps[i];
      if (step > _line && step != _close && step != _polygon) return false;
    }
    return _isTraceable;
  }

  /// How many contours it has, or more than one if that isn't clear.
  int _contourCount = 0;

  void _add(int step, int numbers) {
    _crossesClearly = null;
    if (step == _move || step >= _arc && step != _close) _contourCount++;
    if (_stepCount == _steps.length) {
      _steps = Uint8List(2 * _stepCount)..setAll(0, _steps);
    }
    _steps[_stepCount++] = step;
    if (_numberCount + numbers > _numbers.length) {
      _numbers = Float64List(
        math.max(2 * _numbers.length, _numberCount + numbers),
      )..setAll(0, _numbers);
    }
  }

  /// Paths with more numbers than this take too long to compare.
  static const int _mostLookNumbers = 128;

  /// What it looks like, `null` if that isn't known or takes many numbers. One
  /// that is turned as a whole looks the same as before.
  Flut5SoftLook? get look {
    if (!_isTraceable || _stepCount == 0 || _numberCount > _mostLookNumbers) {
      return null;
    }
    final numbers = _numbers;
    var step = 0, at = 0;
    var a = 1.0, b = 0.0, dx = 0.0, dy = 0.0;
    if (_steps[0] == _group) {
      if (1 + numbers[4].toInt() != _stepCount) return null;
      a = numbers[0];
      b = numbers[1];
      dx = numbers[2];
      dy = numbers[3];
      step = 1;
      at = 6;
    }
    final scale = math.sqrt(a * a + b * b);
    if (step == _stepCount || !(scale > 0)) return null;
    if (step == _stepCount - 1 && _steps[step] >= _rect) {
      final signs = switch (_steps[step]) {
        _rect => Flut5SoftLook.rect,
        _oval => Flut5SoftLook.ellipse,
        _card => Flut5SoftLook.card,
        _ => null,
      };
      final left = numbers[at], top = numbers[at + 1];
      if (signs != null) {
        return Flut5SoftLook(
          a * left - b * top + dx,
          b * left + a * top + dy,
          a / scale,
          b / scale,
          (numbers[at + 2] - left) * scale,
          (numbers[at + 3] - top) * scale,
          signs,
          details: [
            if (_steps[step] == _card)
              for (var i = at + 4; i < at + 12; i++) numbers[i] * scale,
          ],
        );
      }
    }
    final start = at + (_steps[step] == _polygon ? 2 : 0);
    final x = numbers[start], y = numbers[start + 1];
    final signs = <int>[], lengths = <double>[];
    void addPoints(int count) {
      for (final end = at + 2 * count; at < end; at += 2) {
        lengths
          ..add((numbers[at] - x) * scale)
          ..add((numbers[at + 1] - y) * scale);
      }
    }

    // Angles, weights and choices.
    var isKnown = true;
    void addSigns(int count) {
      for (final end = at + count; at < end; at++) {
        final sign = numbers[at] * 4096;
        isKnown &= sign.isFinite;
        signs.add(isKnown ? sign.round() : 0);
      }
    }

    for (; step < _stepCount; step++) {
      final kind = _steps[step];
      signs.add(16 + kind);
      switch (kind) {
        case _move || _line:
          addPoints(1);
        case _quad || _rect || _oval:
          addPoints(2);
        case _cubic:
          addPoints(3);
        case _conic:
          addPoints(2);
          addSigns(1);
        case _arc:
          addPoints(2);
          addSigns(3);
        case _card:
          addPoints(2);
          for (final end = at + 8; at < end; at++) {
            lengths.add(numbers[at] * scale);
          }
        case _polygon:
          final count = numbers[at].toInt();
          addSigns(2);
          addPoints(count);
        case _turnedOval || _group || _facets:
          return null;
      }
    }
    if (!isKnown) return null;
    return Flut5SoftLook.free(
      a * x - b * y + dx,
      b * x + a * y + dy,
      a / scale,
      b / scale,
      signs,
      lengths,
    );
  }

  // ── As a figure ───────────────────────────────────────────────────────

  /// Figures with more numbers than this take too long to compare.
  static const int _mostFigureNumbers = 256;

  /// How many numbers a [_group] has before those of its steps.
  static const int _groupNumbers = 6;

  /// Whether it is a single figure: numbers that may come back, and how all of
  /// that is scaled, turned and moved.
  bool get isFigure {
    if (!_isTraceable || _stepCount == 0) return false;
    if (_numberCount > _mostFigureNumbers) return false;
    return !_isPlaced || 1 + _numbers[4].toInt() == _stepCount;
  }

  bool get _isPlaced => _steps[0] == _group;
  int get _figureStep => _isPlaced ? 1 : 0;
  int get _figureNumber => _isPlaced ? _groupNumbers : 0;

  /// Where the x axis of the figure points, and where its origin is.
  double get figureA => _isPlaced ? _numbers[0] : 1;
  double get figureB => _isPlaced ? _numbers[1] : 0;
  double get figureX => _isPlaced ? _numbers[2] : 0;
  double get figureY => _isPlaced ? _numbers[3] : 0;

  /// Its steps and their numbers in its own coordinates, for [hasFigure].
  Uint8List get figureSteps => _steps.sublist(_figureStep, _stepCount);
  Float64List get figureNumbers =>
      _numbers.sublist(_figureNumber, _numberCount);

  /// A number that is likely another one for another figure. [start] stands for
  /// what else there is to tell apart.
  double hashFigure(double start) {
    final numbers = _numbers, end = _numberCount;
    var hash = start + _stepCount;
    for (var at = _figureNumber; at < end; at++) {
      hash = hash * 1.0314159 + numbers[at];
    }
    return hash;
  }

  /// Whether its figure has these [steps] and [numbers].
  bool hasFigure(Uint8List steps, Float64List numbers) {
    final firstStep = _figureStep, firstNumber = _figureNumber;
    if (steps.length != _stepCount - firstStep ||
        numbers.length != _numberCount - firstNumber) {
      return false;
    }
    final ownSteps = _steps, ownNumbers = _numbers;
    for (var i = 0; i < steps.length; i++) {
      if (steps[i] != ownSteps[firstStep + i]) return false;
    }
    for (var i = 0; i < numbers.length; i++) {
      if (numbers[i] != ownNumbers[firstNumber + i]) return false;
    }
    return true;
  }

  // ── The real path ─────────────────────────────────────────────────────

  Path? _real;
  int _realSteps = 0;
  int _realNumbers = 0;

  /// The same path for the renderer.
  Path get real {
    final real = _real ??= Path();
    if (_realSteps < _stepCount) {
      _build(real, _realSteps, _stepCount, _realNumbers);
      _realSteps = _stepCount;
      _realNumbers = _numberCount;
    }
    return real;
  }

  /// [path] itself, or the real one behind it.
  static Path realOf(Path path) => path is Flut5TracedPath ? path.real : path;

  /// Something is added that can't be written down.
  Path get _untraced {
    final real = this.real;
    _isTraceable = false;
    return real;
  }

  static Path? _groupPath;

  int _build(Path path, int from, int to, int at) {
    final numbers = _numbers;
    for (var step = from; step < to; step++) {
      switch (_steps[step]) {
        case _move:
          path.moveTo(numbers[at], numbers[at + 1]);
          at += 2;
        case _line:
          path.lineTo(numbers[at], numbers[at + 1]);
          at += 2;
        case _quad:
          path.quadraticBezierTo(
            numbers[at],
            numbers[at + 1],
            numbers[at + 2],
            numbers[at + 3],
          );
          at += 4;
        case _cubic:
          path.cubicTo(
            numbers[at],
            numbers[at + 1],
            numbers[at + 2],
            numbers[at + 3],
            numbers[at + 4],
            numbers[at + 5],
          );
          at += 6;
        case _conic:
          path.conicTo(
            numbers[at],
            numbers[at + 1],
            numbers[at + 2],
            numbers[at + 3],
            numbers[at + 4],
          );
          at += 5;
        case _arc:
          path.arcTo(
            _rectAt(at),
            numbers[at + 4],
            numbers[at + 5],
            numbers[at + 6] != 0,
          );
          at += 7;
        case _close:
          path.close();
        case _rect:
          path.addRect(_rectAt(at));
          at += 4;
        case _oval:
          path.addOval(_rectAt(at));
          at += 4;
        case _card:
          path.addRRect(_cardAt(at));
          at += 12;
        case _polygon:
          final end = at + 2 + 2 * numbers[at].toInt();
          path.addPolygon([
            for (var i = at + 2; i < end; i += 2)
              Offset(numbers[i], numbers[i + 1]),
          ], numbers[at + 1] != 0);
          at = end;
        case _turnedOval:
          Flut5TurnedOutline.addOval(
            path,
            _rectAt(at),
            numbers[at + 4],
            numbers[at + 5],
            numbers[at + 6],
            numbers[at + 7],
          );
          at += 8;
        case _facets:
          _buildFacets(path, _facetsAt(at), numbers[at + 2] != 0);
          at += 3 + 2 * numbers[at].toInt();
        case _group:
          final steps = numbers[at + 4].toInt();
          // The browser may still draw an earlier one with `--wasm`.
          final shared = kIsWasm ? null : _groupPath;
          _groupPath = null;
          final group = (shared ?? Path())..reset();
          final end = _build(group, step + 1, step + 1 + steps, at + 6);
          final a = numbers[at], b = numbers[at + 1];
          final offset = Offset(numbers[at + 2], numbers[at + 3]);
          if (a == 1 && b == 0) {
            path.addPath(group, offset);
          } else {
            path.addPath(
              group,
              Offset.zero,
              matrix4: _groupMatrix
                ..[0] = a
                ..[1] = b
                ..[4] = -b
                ..[5] = a
                ..[12] = offset.dx
                ..[13] = offset.dy,
            );
          }
          _groupPath = group;
          step += steps;
          at = end;
      }
    }
    return at;
  }

  static final Float64List _groupMatrix = Float64List(16)
    ..[10] = 1
    ..[15] = 1;

  Flut5Facets _facetsAt(int at) => Flut5Facets(
    _numbers,
    at + 3,
    _numbers[at].toInt(),
    isFan: _numbers[at + 1] != 0,
  );

  /// Adds one triangle after the other to [path], clockwise if [turns] that way.
  static void _buildFacets(Path path, Flut5Facets facets, bool turns) {
    if (facets.length == 0) return;
    // Straight from the numbers. In debug mode on the web asking for each
    // corner takes about as long as adding it.
    final numbers = facets.numbers, isFan = facets.isFan;
    var at = facets.start;
    final end = at + 2 * facets.pointCount;
    var ax = numbers[at++], ay = numbers[at++];
    var bx = numbers[at++], by = numbers[at++];
    while (at < end) {
      final cx = numbers[at++], cy = numbers[at++];
      final isBackwards =
          turns && (bx - ax) * (cy - ay) - (by - ay) * (cx - ax) < 0;
      path.moveTo(ax, ay);
      if (isBackwards) {
        path
          ..lineTo(cx, cy)
          ..lineTo(bx, by);
      } else {
        path
          ..lineTo(bx, by)
          ..lineTo(cx, cy);
      }
      path.close();
      if (!isFan) {
        ax = bx;
        ay = by;
      }
      bx = cx;
      by = cy;
    }
  }

  Rect _rectAt(int at) => Rect.fromLTRB(
    _numbers[at],
    _numbers[at + 1],
    _numbers[at + 2],
    _numbers[at + 3],
  );

  RRect _cardAt(int at) => RRect.fromLTRBAndCorners(
    _numbers[at],
    _numbers[at + 1],
    _numbers[at + 2],
    _numbers[at + 3],
    topLeft: Radius.elliptical(_numbers[at + 4], _numbers[at + 5]),
    topRight: Radius.elliptical(_numbers[at + 6], _numbers[at + 7]),
    bottomRight: Radius.elliptical(_numbers[at + 8], _numbers[at + 9]),
    bottomLeft: Radius.elliptical(_numbers[at + 10], _numbers[at + 11]),
  );

  // ── Adding ────────────────────────────────────────────────────────────

  @override
  void reset() {
    _stepCount = 0;
    _numberCount = 0;
    _realSteps = 0;
    _realNumbers = 0;
    _isTraceable = true;
    _hasArcs = false;
    _hasFacets = false;
    isKeptApart = false;
    _crossesClearly = null;
    _contourCount = 0;
    if (kIsWasm) {
      // The renderer's thread may still draw it.
      _real = null;
    } else {
      _real?.reset();
    }
  }

  @override
  void moveTo(double x, double y) {
    if (!_isTraceable) return _untraced.moveTo(x, y);
    _add(_move, 2);
    _numbers[_numberCount++] = x;
    _numbers[_numberCount++] = y;
  }

  @override
  void lineTo(double x, double y) {
    if (!_isTraceable) return _untraced.lineTo(x, y);
    _add(_line, 2);
    _numbers[_numberCount++] = x;
    _numbers[_numberCount++] = y;
  }

  @override
  void quadraticBezierTo(double x1, double y1, double x2, double y2) {
    if (!_isTraceable) return _untraced.quadraticBezierTo(x1, y1, x2, y2);
    _add(_quad, 4);
    _numbers[_numberCount++] = x1;
    _numbers[_numberCount++] = y1;
    _numbers[_numberCount++] = x2;
    _numbers[_numberCount++] = y2;
  }

  @override
  void cubicTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) {
    if (!_isTraceable) return _untraced.cubicTo(x1, y1, x2, y2, x3, y3);
    _add(_cubic, 6);
    _numbers[_numberCount++] = x1;
    _numbers[_numberCount++] = y1;
    _numbers[_numberCount++] = x2;
    _numbers[_numberCount++] = y2;
    _numbers[_numberCount++] = x3;
    _numbers[_numberCount++] = y3;
  }

  @override
  void conicTo(double x1, double y1, double x2, double y2, double w) {
    if (!_isTraceable) return _untraced.conicTo(x1, y1, x2, y2, w);
    _add(_conic, 5);
    _numbers[_numberCount++] = x1;
    _numbers[_numberCount++] = y1;
    _numbers[_numberCount++] = x2;
    _numbers[_numberCount++] = y2;
    _numbers[_numberCount++] = w;
  }

  @override
  void arcTo(Rect rect, double start, double sweep, bool forceMoveTo) {
    if (!_isTraceable) return _untraced.arcTo(rect, start, sweep, forceMoveTo);
    _hasArcs = true;
    _add(_arc, 7);
    _addRectNumbers(rect);
    _numbers[_numberCount++] = start;
    _numbers[_numberCount++] = sweep;
    _numbers[_numberCount++] = forceMoveTo ? 1 : 0;
  }

  void _addRectNumbers(Rect rect) {
    _numbers[_numberCount++] = rect.left;
    _numbers[_numberCount++] = rect.top;
    _numbers[_numberCount++] = rect.right;
    _numbers[_numberCount++] = rect.bottom;
  }

  @override
  void addRect(Rect rect) {
    if (!_isTraceable) return _untraced.addRect(rect);
    _add(_rect, 4);
    _addRectNumbers(rect);
  }

  @override
  void addOval(Rect oval) {
    if (!_isTraceable) return _untraced.addOval(oval);
    _add(_oval, 4);
    _addRectNumbers(oval);
  }

  /// [Flut5TurnedOutline.addOval].
  void addTurnedOval(Rect oval, double a, double b, double dx, double dy) {
    if (!_isTraceable) {
      return Flut5TurnedOutline.addOval(_untraced, oval, a, b, dx, dy);
    }
    _add(_turnedOval, 8);
    _addRectNumbers(oval);
    _numbers[_numberCount++] = a;
    _numbers[_numberCount++] = b;
    _numbers[_numberCount++] = dx;
    _numbers[_numberCount++] = dy;
  }

  @override
  void addRRect(RRect rrect) {
    if (!_isTraceable) return _untraced.addRRect(rrect);
    _add(_card, 12);
    _addRectNumbers(rrect.outerRect);
    for (final radius in [
      rrect.tlRadius,
      rrect.trRadius,
      rrect.brRadius,
      rrect.blRadius,
    ]) {
      _numbers[_numberCount++] = radius.x;
      _numbers[_numberCount++] = radius.y;
    }
  }

  @override
  void addPolygon(List<Offset> points, bool close) {
    if (!_isTraceable) return _untraced.addPolygon(points, close);
    _add(_polygon, 2 + 2 * points.length);
    _numbers[_numberCount++] = points.length.toDouble();
    _numbers[_numberCount++] = close ? 1 : 0;
    for (final point in points) {
      _numbers[_numberCount++] = point.dx;
      _numbers[_numberCount++] = point.dy;
    }
  }

  /// [addPolygon] for the first [length] numbers of [corners], `x, y` pairs,
  /// from the last to the first if [reversed].
  void addCorners(
    List<double> corners,
    int length, {
    required bool close,
    bool reversed = false,
  }) {
    assert(_isTraceable);
    _add(_polygon, 2 + length);
    _numbers[_numberCount++] = length / 2;
    _numbers[_numberCount++] = close ? 1 : 0;
    var at = _numberCount;
    if (reversed) {
      for (var i = length - 2; i >= 0; i -= 2) {
        _numbers[at++] = corners[i];
        _numbers[at++] = corners[i + 1];
      }
    } else {
      for (var i = 0; i < length; i++) {
        _numbers[at++] = corners[i];
      }
    }
    _numberCount = at;
  }

  /// Adds the triangles between [count] points, whose `x, y` pairs are at the
  /// start of [points]: every three in a row, or if it [isFan], the first point
  /// and every two in a row. Each goes clockwise if [turns] that way.
  void addFacets(
    List<double> points,
    int count, {
    required bool isFan,
    required bool turns,
  }) {
    assert(_isTraceable);
    _hasFacets = true;
    _add(_facets, 3 + 2 * count);
    final numbers = _numbers, at = _numberCount;
    numbers[at] = count.toDouble();
    numbers[at + 1] = isFan ? 1 : 0;
    numbers[at + 2] = turns ? 1 : 0;
    for (var i = 0; i < 2 * count; i++) {
      numbers[at + 3 + i] = points[i];
    }
    _numberCount = at + 3 + 2 * count;
  }

  @override
  void close() {
    if (!_isTraceable) return _untraced.close();
    _add(_close, 0);
  }

  @override
  void addPath(Path path, Offset offset, {Float64List? matrix4}) {
    if (!_isTraceable ||
        path is! Flut5TracedPath ||
        !path._isTraceable ||
        !_isTurn(matrix4)) {
      _untraced.addPath(realOf(path), offset, matrix4: matrix4);
      return;
    }
    _crossesClearly = null;
    if (path._hasArcs) _hasArcs = true;
    if (path._hasFacets) _hasFacets = true;
    // It says nothing about those of one shape.
    if (path._contourCount > 1) isKeptApart = false;
    _contourCount += path._contourCount;
    if (matrix4 != null || offset != Offset.zero) {
      _add(_group, 6);
      final numbers = _numbers, at = _numberCount;
      numbers[at] = matrix4 == null ? 1 : matrix4[0];
      numbers[at + 1] = matrix4 == null ? 0 : matrix4[1];
      numbers[at + 2] = offset.dx + (matrix4 == null ? 0 : matrix4[12]);
      numbers[at + 3] = offset.dy + (matrix4 == null ? 0 : matrix4[13]);
      numbers[at + 4] = path._stepCount.toDouble();
      numbers[at + 5] = path._numberCount.toDouble();
      _numberCount += 6;
    }
    final steps = _stepCount + path._stepCount;
    if (steps > _steps.length) {
      _steps = Uint8List(math.max(2 * _steps.length, steps))..setAll(0, _steps);
    }
    _steps.setRange(_stepCount, steps, path._steps);
    _stepCount = steps;
    final numbers = _numberCount + path._numberCount;
    if (numbers > _numbers.length) {
      _numbers = Float64List(math.max(2 * _numbers.length, numbers))
        ..setAll(0, _numbers);
    }
    _numbers.setRange(_numberCount, numbers, path._numbers);
    _numberCount = numbers;
  }

  /// Whether [matrix] only turns, scales and moves.
  static bool _isTurn(Float64List? matrix) =>
      matrix == null ||
      (matrix[0] == matrix[5] &&
          matrix[1] == -matrix[4] &&
          matrix[2] == 0 &&
          matrix[3] == 0 &&
          matrix[6] == 0 &&
          matrix[7] == 0 &&
          matrix[15] == 1);

  // ── Following it ──────────────────────────────────────────────────────

  /// Whether [trace] can follow it. If there are several contours, their boxes
  /// have to be [apart], unless that is `null`.
  bool canTrace({required double? apart}) {
    if (!_isTraceable || _stepCount == 0) return false;
    if (apart == null || isKeptApart || _contourCount < 2) return true;
    _boxCount = 0;
    if (!_findBoxes(0, _stepCount, 0, 1, 0, 0, 0)) return false;
    final boxes = _boxes, end = 4 * _boxCount;
    for (var a = 0; a < end; a += 4) {
      for (var b = a + 4; b < end; b += 4) {
        if (boxes[a] - apart < boxes[b + 2] &&
            boxes[b] - apart < boxes[a + 2] &&
            boxes[a + 1] - apart < boxes[b + 3] &&
            boxes[b + 1] - apart < boxes[a + 3]) {
          return false;
        }
      }
    }
    return true;
  }

  static final Flut5EdgeIndex _edges = Flut5EdgeIndex();
  static final Flut5MeshContour _checked = Flut5MeshContour();
  static Uint8List _marks = Uint8List(64);

  /// Whether all contours wind the same way, none shares an edge with another,
  /// and they are no brush stroke: so many in a row that nearly lie on top of
  /// the one before. Stops at the first sign of that.
  bool _findsNoStructures() {
    final count = _contourCount;
    if (count > _marks.length) {
      _marks = Uint8List(2 * count);
    } else {
      _marks.fillRange(0, count, 0);
    }
    final box = getBounds();
    final sides = math.sqrt(box.width * box.height / count);
    final edges = _edges..start(_marks, count, sides);
    var contours = 0, piledUp = 1, way = 0.0;
    var lastMiddleX = double.infinity, lastMiddleY = 0.0, lastHalf = 0.0;
    final isClear = trace(
      _checked
        ..tolerance = 0.25
        ..reach = 0,
      (contour, _) {
        if (contours == count) return false;
        final points = contour.points, end = 2 * contour.count;
        final firstX = points[0], firstY = points[1];
        var lastX = points[end - 2], lastY = points[end - 1];
        var left = lastX, right = lastX, top = lastY, bottom = lastY;
        var area = 0.0;
        for (var i = 0; i < end; i += 2) {
          final x = points[i], y = points[i + 1];
          area +=
              (lastX - firstX) * (y - firstY) - (x - firstX) * (lastY - firstY);
          edges.addEdge(contours, lastX, lastY, x, y);
          if (x < left) left = x;
          if (x > right) right = x;
          if (y < top) top = y;
          if (y > bottom) bottom = y;
          lastX = x;
          lastY = y;
        }
        if (area * way < 0) return false;
        if (area != 0) way = area;
        contours++;
        final half = math.min(right - left, bottom - top) / 2;
        final middleX = (left + right) / 2, middleY = (top + bottom) / 2;
        final dx = middleX - lastMiddleX, dy = middleY - lastMiddleY;
        final near = math.max(half, lastHalf) / 2;
        piledUp = dx * dx + dy * dy < near * near ? piledUp + 1 : 1;
        lastMiddleX = middleX;
        lastMiddleY = middleY;
        lastHalf = half;
        return piledUp < Flut5ChainFinder.shortest &&
            edges.found == 0 &&
            !edges.gaveUp;
      },
      takeOval: (_, _, _, _, _) => false,
    );
    return isClear;
  }

  /// More contours than this take too long to compare.
  static const int _mostBoxes = 24;
  static final Float64List _boxes = Float64List(4 * _mostBoxes);
  static int _boxCount = 0;

  /// Whether one box holds them all.
  static bool _isOneBox = false;

  static bool _openBox() {
    if (_isOneBox && _boxCount == 1) return true;
    if (_boxCount == _mostBoxes) return false;
    final at = 4 * _boxCount++;
    _boxes[at] = _boxes[at + 1] = double.infinity;
    _boxes[at + 2] = _boxes[at + 3] = double.negativeInfinity;
    return true;
  }

  static void _growBox(double x, double y) {
    final at = 4 * _boxCount - 4;
    if (x < _boxes[at]) _boxes[at] = x;
    if (y < _boxes[at + 1]) _boxes[at + 1] = y;
    if (x > _boxes[at + 2]) _boxes[at + 2] = x;
    if (y > _boxes[at + 3]) _boxes[at + 3] = y;
  }

  /// Finds the boxes of the contours among the steps [from] to [to], whose
  /// numbers start [at], once they are turned by ([a], [b]) and moved.
  bool _findBoxes(
    int from,
    int to,
    int at,
    double a,
    double b,
    double dx,
    double dy,
  ) {
    final numbers = _numbers;
    void grow(double x, double y) =>
        _growBox(a * x - b * y + dx, b * x + a * y + dy);
    void growBy(int count) {
      for (var i = 0; i < count; i += 2) {
        grow(numbers[at + i], numbers[at + i + 1]);
      }
    }

    void growByRect() {
      grow(numbers[at], numbers[at + 1]);
      grow(numbers[at + 2], numbers[at + 1]);
      grow(numbers[at + 2], numbers[at + 3]);
      grow(numbers[at], numbers[at + 3]);
    }

    var isOpen = false;
    for (var step = from; step < to; step++) {
      final kind = _steps[step];
      switch (kind) {
        case _move:
          // One right after another replaces it.
          if (step + 1 == to || _steps[step + 1] != _move) {
            if (!_openBox()) return false;
            isOpen = true;
            growBy(2);
          }
          at += 2;
        case _line || _quad || _cubic || _conic:
          if (!isOpen) return false;
          final count = kind == _line ? 2 : (kind == _cubic ? 6 : 4);
          growBy(count);
          at += kind == _conic ? 5 : count;
        case _arc:
          if (!isOpen || numbers[at + 6] != 0) {
            if (!_openBox()) return false;
            isOpen = true;
          }
          growByRect();
          at += 7;
        case _close:
          isOpen = false;
        case _rect || _oval || _card:
          if (!_openBox()) return false;
          isOpen = false;
          growByRect();
          at += kind == _card ? 12 : 4;
        case _turnedOval:
          if (!_openBox()) return false;
          isOpen = false;
          final c = numbers[at + 4], d = numbers[at + 5];
          final x = numbers[at + 6], y = numbers[at + 7];
          for (var corner = 0; corner < 4; corner++) {
            final atX = numbers[at + (corner.isEven ? 0 : 2)];
            final atY = numbers[at + (corner < 2 ? 1 : 3)];
            grow(c * atX - d * atY + x, d * atX + c * atY + y);
          }
          at += 8;
        case _polygon:
          if (!_openBox()) return false;
          isOpen = false;
          final count = 2 * numbers[at].toInt();
          at += 2;
          growBy(count);
          at += count;
        case _facets:
          if (!_openBox()) return false;
          isOpen = false;
          final count = 2 * numbers[at].toInt();
          at += 3;
          growBy(count);
          at += count;
        case _group:
          final steps = numbers[at + 4].toInt();
          final c = numbers[at], d = numbers[at + 1];
          final x = numbers[at + 2], y = numbers[at + 3];
          final isFound = _findBoxes(
            step + 1,
            step + 1 + steps,
            at + 6,
            a * c - b * d,
            b * c + a * d,
            a * x - b * y + dx,
            b * x + a * y + dy,
          );
          if (!isFound) return false;
          isOpen = false;
          at += 6 + numbers[at + 5].toInt();
          step += steps;
      }
    }
    return true;
  }

  /// Has [contour] follow one contour of this path after the other, and calls
  /// [take] with each. Whole ellipses go to [takeOval] first, each with how it is
  /// scaled, turned and moved, and so do strips and fans to [takeFacets], if there
  /// is one. It has to take them all. Returns whether everything was taken.
  bool trace(
    Flut5MeshContour contour,
    bool Function(Flut5MeshContour contour, bool isClosed) take, {
    required bool Function(Rect oval, double a, double b, double dx, double dy)
    takeOval,
    Flut5FacetsTaker? takeFacets,
  }) =>
      _trace(contour, take, takeOval, takeFacets, 0, _stepCount, 0, 1, 0, 0, 0);

  bool _trace(
    Flut5MeshContour contour,
    bool Function(Flut5MeshContour contour, bool isClosed) take,
    bool Function(Rect oval, double a, double b, double dx, double dy) takeOval,
    Flut5FacetsTaker? takeFacets,
    int from,
    int to,
    int at,
    double a,
    double b,
    double dx,
    double dy,
  ) {
    final numbers = _numbers;
    final isMoved = !(a == 1 && b == 0 && dx == 0 && dy == 0);
    bool end(bool isClosed) {
      if (contour.count == 0) return true;
      if (contour.count == 1 && !isClosed) {
        // Nothing comes after the first point.
        contour.start();
        return true;
      }
      if (isMoved) {
        final points = contour.points;
        for (var i = 0; i < 2 * contour.count; i += 2) {
          final x = points[i], y = points[i + 1];
          points[i] = a * x - b * y + dx;
          points[i + 1] = b * x + a * y + dy;
        }
        contour.turnCurves(a, b);
      }
      final isTaken = take(contour, isClosed);
      contour.start();
      return isTaken;
    }

    contour.start();
    for (var step = from; step < to; step++) {
      switch (_steps[step]) {
        case _move:
          if (!end(false)) return false;
          contour.add(numbers[at], numbers[at + 1]);
          at += 2;
        case _line:
          if (contour.count == 0) return false;
          contour.add(numbers[at], numbers[at + 1]);
          at += 2;
        case _quad:
          if (contour.count == 0) return false;
          contour.quadTo(
            numbers[at],
            numbers[at + 1],
            numbers[at + 2],
            numbers[at + 3],
          );
          at += 4;
        case _cubic:
          if (contour.count == 0) return false;
          contour.cubicTo(
            numbers[at],
            numbers[at + 1],
            numbers[at + 2],
            numbers[at + 3],
            numbers[at + 4],
            numbers[at + 5],
          );
          at += 6;
        case _conic:
          if (contour.count == 0) return false;
          contour.conicTo(
            numbers[at],
            numbers[at + 1],
            numbers[at + 2],
            numbers[at + 3],
            numbers[at + 4],
          );
          at += 5;
        case _arc:
          if (numbers[at + 6] != 0 && !end(false)) return false;
          final sweep = numbers[at + 5];
          final wide = (numbers[at + 2] - numbers[at]) / 2;
          final high = (numbers[at + 3] - numbers[at + 1]) / 2;
          // Beyond a full turn a path starts over.
          if (!(wide > 0 && high > 0 && sweep.abs() < 2 * math.pi)) {
            return false;
          }
          contour.addArc(
            numbers[at] + wide,
            numbers[at + 1] + high,
            wide,
            high,
            numbers[at + 4],
            sweep,
          );
          at += 7;
        case _close:
          if (!end(true)) return false;
        case _rect:
          if (!end(false)) return false;
          contour
            ..add(numbers[at], numbers[at + 1])
            ..add(numbers[at + 2], numbers[at + 1])
            ..add(numbers[at + 2], numbers[at + 3])
            ..add(numbers[at], numbers[at + 3]);
          at += 4;
          if (!end(true)) return false;
        case _oval:
          if (!end(false)) return false;
          final oval = _rectAt(at);
          if (!takeOval(oval, a, b, dx, dy) &&
              !_followOval(contour, take, oval, a, b, dx, dy)) {
            return false;
          }
          at += 4;
        case _turnedOval:
          if (!end(false)) return false;
          final c = numbers[at + 4], d = numbers[at + 5];
          final x = numbers[at + 6], y = numbers[at + 7];
          final oval = _rectAt(at);
          final turnX = a * c - b * d, turnY = b * c + a * d;
          final moveX = a * x - b * y + dx, moveY = b * x + a * y + dy;
          if (!takeOval(oval, turnX, turnY, moveX, moveY) &&
              !_followOval(contour, take, oval, turnX, turnY, moveX, moveY)) {
            return false;
          }
          at += 8;
        case _card:
          if (!end(false)) return false;
          _traceCard(contour, _cardAt(at).scaleRadii());
          at += 12;
          if (!end(true)) return false;
        case _polygon:
          if (!end(false)) return false;
          final last = at + 2 + 2 * numbers[at].toInt();
          for (var i = at + 2; i < last; i += 2) {
            contour.add(numbers[i], numbers[i + 1]);
          }
          final isClosed = numbers[at + 1] != 0;
          at = last;
          if (!end(isClosed)) return false;
        case _facets:
          if (!end(false)) return false;
          final facets = _facetsAt(at);
          at += 3 + 2 * facets.pointCount;
          if (takeFacets != null) {
            if (!takeFacets(facets, a, b, dx, dy)) return false;
            contour.start();
            continue;
          }
          for (var facet = 0; facet < facets.length; facet++) {
            for (var i = 0; i < 3; i++) {
              final corner = facets.cornerOf(facet, i);
              contour.add(facets.xOf(corner), facets.yOf(corner));
            }
            if (!end(true)) return false;
          }
        case _group:
          if (!end(false)) return false;
          final steps = numbers[at + 4].toInt();
          final c = numbers[at], d = numbers[at + 1];
          final x = numbers[at + 2], y = numbers[at + 3];
          final isTaken = _trace(
            contour,
            take,
            takeOval,
            takeFacets,
            step + 1,
            step + 1 + steps,
            at + 6,
            a * c - b * d,
            b * c + a * d,
            a * x - b * y + dx,
            b * x + a * y + dy,
          );
          if (!isTaken) return false;
          at += 6 + numbers[at + 5].toInt();
          step += steps;
      }
    }
    return end(false);
  }

  static bool _followOval(
    Flut5MeshContour contour,
    bool Function(Flut5MeshContour contour, bool isClosed) take,
    Rect oval,
    double a,
    double b,
    double dx,
    double dy,
  ) {
    final scale = math.sqrt(a * a + b * b);
    final wide = oval.width.abs() / 2 * scale;
    final high = oval.height.abs() / 2 * scale;
    if (!(wide > 0 && high > 0)) return false;
    contour
      ..start()
      ..addArc(0, 0, wide, high, 0, 2 * math.pi);
    final middle = oval.center, cos = a / scale, sin = b / scale;
    final x = a * middle.dx - b * middle.dy + dx;
    final y = b * middle.dx + a * middle.dy + dy;
    final points = contour.points;
    for (var i = 0; i < 2 * contour.count; i += 2) {
      final alongX = points[i], alongY = points[i + 1];
      points[i] = cos * alongX - sin * alongY + x;
      points[i + 1] = sin * alongX + cos * alongY + y;
    }
    final isTaken = take(contour, true);
    contour.start();
    return isTaken;
  }

  static void _traceCard(Flut5MeshContour contour, RRect card) {
    void corner(double x, double y, double wide, double high, double start) {
      if (wide > 0 && high > 0) {
        contour.addArc(x, y, wide, high, start, math.pi / 2);
      } else {
        contour.add(x, y);
      }
    }

    corner(
      card.right - card.brRadiusX,
      card.bottom - card.brRadiusY,
      card.brRadiusX,
      card.brRadiusY,
      0,
    );
    corner(
      card.left + card.blRadiusX,
      card.bottom - card.blRadiusY,
      card.blRadiusX,
      card.blRadiusY,
      math.pi / 2,
    );
    corner(
      card.left + card.tlRadiusX,
      card.top + card.tlRadiusY,
      card.tlRadiusX,
      card.tlRadiusY,
      math.pi,
    );
    corner(
      card.right - card.trRadiusX,
      card.top + card.trRadiusY,
      card.trRadiusX,
      card.trRadiusY,
      3 * math.pi / 2,
    );
  }

  // ── The rest ──────────────────────────────────────────────────────────

  @override
  Rect getBounds() {
    if (_hasArcs || !_isTraceable || _stepCount == 0) return real.getBounds();
    _boxCount = 0;
    _isOneBox = true;
    final isFound = _findBoxes(0, _stepCount, 0, 1, 0, 0, 0);
    _isOneBox = false;
    if (!isFound || _boxCount == 0) return real.getBounds();
    return Rect.fromLTRB(_boxes[0], _boxes[1], _boxes[2], _boxes[3]);
  }

  @override
  PathFillType get fillType => real.fillType;
  @override
  set fillType(PathFillType value) => _untraced.fillType = value;

  @override
  bool contains(Offset point) => real.contains(point);
  @override
  PathMetrics computeMetrics({bool forceClosed = false}) =>
      real.computeMetrics(forceClosed: forceClosed);
  @override
  Path shift(Offset offset) => real.shift(offset);
  @override
  Path transform(Float64List matrix4) => real.transform(matrix4);

  @override
  void relativeMoveTo(double dx, double dy) => _untraced.relativeMoveTo(dx, dy);
  @override
  void relativeLineTo(double dx, double dy) => _untraced.relativeLineTo(dx, dy);
  @override
  void relativeQuadraticBezierTo(double x1, double y1, double x2, double y2) =>
      _untraced.relativeQuadraticBezierTo(x1, y1, x2, y2);
  @override
  void relativeCubicTo(
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
  ) => _untraced.relativeCubicTo(x1, y1, x2, y2, x3, y3);
  @override
  void relativeConicTo(double x1, double y1, double x2, double y2, double w) =>
      _untraced.relativeConicTo(x1, y1, x2, y2, w);
  @override
  void arcToPoint(
    Offset arcEnd, {
    Radius radius = Radius.zero,
    double rotation = 0.0,
    bool largeArc = false,
    bool clockwise = true,
  }) => _untraced.arcToPoint(
    arcEnd,
    radius: radius,
    rotation: rotation,
    largeArc: largeArc,
    clockwise: clockwise,
  );
  @override
  void relativeArcToPoint(
    Offset arcEndDelta, {
    Radius radius = Radius.zero,
    double rotation = 0.0,
    bool largeArc = false,
    bool clockwise = true,
  }) => _untraced.relativeArcToPoint(
    arcEndDelta,
    radius: radius,
    rotation: rotation,
    largeArc: largeArc,
    clockwise: clockwise,
  );
  @override
  void addArc(Rect oval, double startAngle, double sweepAngle) =>
      _untraced.addArc(oval, startAngle, sweepAngle);
  @override
  void addRSuperellipse(RSuperellipse rsuperellipse) =>
      _untraced.addRSuperellipse(rsuperellipse);
  @override
  void extendWithPath(Path path, Offset offset, {Float64List? matrix4}) =>
      _untraced.extendWithPath(realOf(path), offset, matrix4: matrix4);

  /// Lets the package compile with a later Flutter whose [Path] has more
  /// members than the ones above. The library calls none of those. Whoever does
  /// gets an error with the name of what is missing here, not a shape without
  /// that step.
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
