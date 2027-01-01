part of 'flut5_shape_mesh.dart';

/// Figures whose corners are known from before, see [Flut5FigureCache].
extension Flut5MeshFigures on Flut5ShapeMesh {
  /// Adds the figure that [path] is as a whole, filled or outlined as [paint]
  /// says, if it is kept or can be from now on. [corners] are those of
  /// [addPolygon], if that is what would add it.
  ///
  /// Returns `false` if it has to be added in the usual way.
  bool addKeptFigure(Flut5TracedPath path, Float32List? corners, Paint paint) {
    // Where each pixel is seen by itself, outlines depend on how they lie.
    if (!Flut5FigureCache.isUsed || showsPixels || _figures.skipsNext) {
      return false;
    }
    if (!path.isFigure) return false;
    final isFilled = paint.style == PaintingStyle.fill;
    if (!(isFilled ? _takesFill(paint) : _takesStroke(paint))) return false;
    final a = path.figureA, b = path.figureB;
    final look = Flut5FigureLook(
      _evened(_scale),
      _evened(math.sqrt(a * a + b * b)),
      isFilled ? -1 : _evened(_lastStrokeWidth),
      (_canAddPixels ? 1 : 0) +
          ((isFilled ? _fillHidesItself : _strokeHidesItself) ? 2 : 0) +
          (isFilled ? 0 : 4 * paint.strokeJoin.index) +
          (isFilled ? 0 : 16 * paint.strokeCap.index),
    );
    if (!(look.growth >= _leastGrowth)) return false;
    final key = Flut5FigureCache.keyOf(path, look);
    if (key == null) return false;
    var figure = _figures.find(key, path, look);
    if (figure == null) {
      if (!_figures.comesBack(key)) return false;
      figure = _makeFigure(path, corners, paint, look);
      if (figure == null) return false;
      _figures.keep(key, figure);
    }
    if (figure.positions == null) return false;
    _ownEdges++;
    _writeFigure(figure, path, isFilled ? _lastFillColor : _lastStrokeColor);
    return true;
  }

  /// How far from its own origin a figure may have corners, and from that of the
  /// canvas its origin, in device pixels. They are written down with 24 binary
  /// digits: further out, as in a world of a million units under a camera, a
  /// corner would be more than a 128th of a pixel off.
  static const double _furthest = 262144;

  /// A figure that is scaled by less than this has a growth that [_evened] makes
  /// clearly another one, and its outline would get another width.
  static const double _leastGrowth = 1 / 64;

  /// [value] without what is lost and gained when something is turned.
  static double _evened(double value) => (value * 65536).round() / 65536;

  /// Adds the figure in the usual way, but where it would be if it weren't
  /// scaled, turned and moved, and takes its corners out of the mesh again. So
  /// it looks the same before and after it is kept.
  ///
  /// Returns `null` if it didn't fit into the canvas call, or is too far away for
  /// its place to be undone.
  Flut5KeptFigure? _makeFigure(
    Flut5TracedPath path,
    Float32List? corners,
    Paint paint,
    Flut5FigureLook look,
  ) {
    final x = path.figureX, y = path.figureY;
    if (!(math.max(x.abs(), y.abs()) * _scale <= _furthest)) return null;
    final place = _Place(_xx, _yx, _xy, _yy, _dx, _dy, _scale);
    final ownEdges = _ownEdges, partCount = _partCount, start = _vertexCount;
    // Between it and the shape before there are two more corners.
    final first = start == _part.firstVertex && !_followsCorners
        ? start
        : start + 2;
    final a = path.figureA, b = path.figureB;
    final square = a * a + b * b, cos = a / square, sin = b / square;
    this.place(
      cos,
      -sin,
      sin,
      cos,
      -cos * x - sin * y,
      sin * x - cos * y,
      scale: _scale,
    );
    final isAdded = corners == null
        ? _addPath(path, paint)
        : _addPolygon(corners, paint);
    this.place(
      place.xx,
      place.yx,
      place.xy,
      place.yy,
      place.dx,
      place.dy,
      scale: place.scale,
    );
    final end = math.max(first, _vertexCount), fits = _partCount == partCount;
    _ownEdges = ownEdges;
    _partCount = partCount;
    _vertexCount = start;
    if (!fits) return null;
    final isKept =
        isAdded &&
        _isWithin(_furthest / (look.growth * _scale), 2 * first, 2 * end);
    return Flut5KeptFigure(
      look,
      path.figureSteps,
      path.figureNumbers,
      isKept ? _positions.sublist(2 * first, 2 * end) : null,
      isKept ? _coordinates.sublist(2 * first, 2 * end) : null,
    );
  }

  /// Whether none of the numbers [from] one [to] another in [_positions] is
  /// further than [most] from 0.
  bool _isWithin(double most, int from, int to) {
    final positions = _positions;
    for (var i = from; i < to; i++) {
      if (!(positions[i].abs() <= most)) return false;
    }
    return true;
  }

  void _writeFigure(Flut5KeptFigure figure, Flut5TracedPath path, int color) {
    final from = figure.positions!, length = from.length;
    if (length == 0) return;
    final a = path.figureA, b = path.figureB;
    final x = path.figureX, y = path.figureY;
    final xx = _xx * a + _xy * b, yx = _yx * a + _yy * b;
    final xy = _xy * a - _xx * b, yy = _yy * a - _yx * b;
    final dx = _xx * x + _xy * y + _dx, dy = _yx * x + _yy * y + _dy;
    _reserve((length >> 1) + 2);
    _startStrip();
    final positions = _positions, start = _vertexCount;
    for (var i = 0, to = 2 * start; i < length; i += 2, to += 2) {
      final x = from[i], y = from[i + 1];
      positions[to] = xx * x + xy * y + dx;
      positions[to + 1] = yx * x + yy * y + dy;
    }
    final end = start + (length >> 1);
    _coordinates.setRange(2 * start, 2 * end, figure.coordinates!);
    _colors.fillRange(start, end, color);
    _vertexCount = end;
    _endStrip();
  }
}
