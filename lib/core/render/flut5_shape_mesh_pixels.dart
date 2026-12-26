part of 'flut5_shape_mesh.dart';

/// Shapes that can't be made of triangles without some of them lying over each
/// other, or that are smaller than a pixel. They are added pixel by pixel, each
/// a small rect that is covered as much as [Flut5PixelCoverage] says.
///
/// The canvas has to lie exactly on the pixels of the screen for that, see
/// [Flut5ShapeMesh.pixelRatio].
extension Flut5MeshPixels on Flut5ShapeMesh {
  static final Flut5PixelCoverage _coverage = Flut5PixelCoverage();

  /// How many pixels may be looked at for one mesh, some 3 ms of work. A sketch
  /// with more shapes of this kind is better off without meshes.
  static const int _mostPixelWork = 1 << 20;

  /// What it takes to get a shape ready, in the same measure.
  static const int _workPerShape = 400;

  /// Adds the shape that [draw] draws on a path, filled or outlined as [paint]
  /// says.
  bool _addPixels(Paint paint, void Function(Path path) draw) {
    if (!_canAddPixels) return false;
    final path = Flut5TracedPath();
    draw(path);
    return _addPathPixels(path, paint);
  }

  bool get _canAddPixels => pixelRatio > 0 && _pixelWork < _mostPixelWork;

  bool _addPathPixels(Flut5TracedPath path, Paint paint) {
    if (!_canAddPixels || !path.canTrace(apart: null)) return false;
    final isFilled = paint.style == PaintingStyle.fill;
    if (!(isFilled ? _takesFill(paint) : _takesStroke(paint))) return false;
    final half = isFilled ? 0.0 : _lastStrokeWidth / 2;
    final halfPixels = half * _scale;
    if (!isFilled && !(halfPixels > 0)) return false;
    final coverage = _coverage..start();
    bool take(Flut5MeshContour contour, bool isClosed) {
      contour.isClosed = isFilled || isClosed;
      if (!contour.measure(Flut5MeshContours._apart / _scale)) {
        // Nothing inside. As a line it would still be a dot.
        return isFilled && contour.count < 2;
      }
      contour.findWays();
      final ratio = pixelRatio;
      coverage.add(
        contour,
        _xx * ratio,
        _yx * ratio,
        _xy * ratio,
        _yy * ratio,
        _dx * ratio,
        _dy * ratio,
      );
      return true;
    }

    final isTraced = path.trace(
      _startContour(half),
      take,
      takeOval: (oval, a, b, dx, dy) => false,
    );
    if (!isTraced) return false;
    if (coverage.isEmpty) return true;
    final isThere = isFilled
        ? coverage.fill()
        : coverage.outline(halfPixels, paint.strokeJoin, paint.strokeCap);
    _pixelWork += _workPerShape + coverage.work;
    if (!isThere) return false;
    _addCoverage(coverage, isFilled ? _lastFillColor : _lastStrokeColor);
    return true;
  }

  /// Adds what [coverage] has found, with one rect for neighbours in a row that
  /// are covered alike.
  void _addCoverage(Flut5PixelCoverage coverage, int color) {
    final values = coverage.values, width = coverage.width;
    final toUnits = 1 / pixelRatio;
    final deep = Flut5ShapeMesh._high(Flut5ShapeMesh._far);
    for (var row = 0; row < coverage.height; row++) {
      _reserve(6 * width);
      final top = (coverage.top + row) * toUnits;
      final bottom = (coverage.top + row + 1) * toUnits;
      final start = row * coverage.rowLength, end = start + width;
      final toLeft = coverage.left - start;
      var steps = (values[start] * _coverageSteps + 0.5).toInt();
      for (var from = start, at = start + 1; from < end; at++) {
        final next = at < end
            ? (values[at] * _coverageSteps + 0.5).toInt()
            : -1;
        if (next == steps) continue;
        if (steps > 0) {
          _addBlock(
            (toLeft + from) * toUnits,
            top,
            (toLeft + at) * toUnits,
            bottom,
            steps / _coverageSteps - 0.5,
            deep,
            color,
          );
        }
        steps = next;
        from = at;
      }
    }
  }

  /// Adds an upright rect that is covered alike all over.
  void _addBlock(
    double left,
    double top,
    double right,
    double bottom,
    double inside,
    double deep,
    int color,
  ) {
    final positions = _positions, coordinates = _coordinates, colors = _colors;
    var vertex = _vertexCount, at = 2 * vertex;
    if (vertex != _part.firstVertex || _followsCorners) {
      _copyCorner(vertex - 1, vertex);
      vertex++;
      at += 2;
      positions[at] = left;
      positions[at + 1] = top;
      coordinates[at] = inside;
      coordinates[at + 1] = deep;
      colors[vertex++] = color;
      at += 2;
    }
    positions[at] = left;
    positions[at + 1] = top;
    positions[at + 2] = right;
    positions[at + 3] = top;
    positions[at + 4] = left;
    positions[at + 5] = bottom;
    positions[at + 6] = right;
    positions[at + 7] = bottom;
    for (var i = 0; i < 8; i += 2) {
      coordinates[at + i] = inside;
      coordinates[at + i + 1] = deep;
    }
    colors[vertex] = color;
    colors[vertex + 1] = color;
    colors[vertex + 2] = color;
    colors[vertex + 3] = color;
    _vertexCount = vertex + 4;
  }

  /// Finer than what a pixel can show.
  static const int _coverageSteps = 512;
}
