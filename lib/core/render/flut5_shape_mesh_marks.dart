part of 'flut5_shape_mesh.dart';

/// The marks of a [Flut5MarkList].
///
/// The kinds that come by the thousands are written into the arrays right here.
/// In debug mode, where a browser runs the code as it is written, a call for
/// every corner took most of the time.
extension Flut5MeshMarks on Flut5ShapeMesh {
  /// Adds the marks from [firstWord] to [wordEnd] in [words], whose numbers
  /// start at [firstNumber]. Returns how many canvas calls that saves, or `0` if
  /// one of them can't be added.
  int addMarks(
    Int32List words,
    Float32List numbers,
    BlendMode mode,
    int firstWord,
    int wordEnd,
    int firstNumber,
  ) {
    if (!takesMode(mode)) return 0;
    var at = firstNumber;
    // Those that share a call elsewhere save an eighth of one.
    var savedEighths = 0;
    var lastKind = -1, lastColor = 0;
    var lastSize = 0.0;
    for (var word = firstWord; word < wordEnd; word += 2) {
      final kind = words[word], color = words[word + 1];
      final x = numbers[at], y = numbers[at + 1], size = numbers[at + 2];
      final bool isAdded;
      if (kind == Flut5MarkList.dot) {
        isAdded = _addDot(x, y, size, color) || _addDisc(x, y, size, color);
        at += 3;
      } else if (kind == Flut5MarkList.box) {
        isAdded = _addUprightBox(x, y, size, numbers[at + 3], color);
        at += 4;
      } else if (kind == Flut5MarkList.oval) {
        isAdded = _addOvalMark(x, y, size, numbers[at + 3], color);
        at += 4;
      } else if (kind == Flut5MarkList.card ||
          kind == Flut5MarkList.turnedBox) {
        final c = numbers[at + 3], d = numbers[at + 4];
        isAdded = kind == Flut5MarkList.card
            ? _addCardMark(x, y, size, c, d, 0, color)
            : _addTurnedMark(x, y, size, c, d, 0, color);
        at += 5;
      } else {
        final isRing = kind == Flut5MarkList.ring;
        final takes = Flut5MarkList.sizes[kind];
        var width = numbers[at + takes - 1], faded = color;
        final pixels = width * _scale;
        if (pixels < Flut5ShapeMesh._thinnest) {
          // See [_takesStroke].
          final alpha = ((color >>> 24 & 0xFF) * pixels).round();
          faded = alpha << 24 | color & 0xFFFFFF;
          width = Flut5ShapeMesh._thinnest / _scale * (1 + 1e-12);
        }
        if (isRing) {
          isAdded = _addRing(x, y, size, width, faded);
        } else if (takes == 5) {
          final d = numbers[at + 3];
          isAdded = _addWideMark(kind, x, y, size, d, width, faded);
        } else {
          final c = numbers[at + 3], d = numbers[at + 4];
          isAdded = kind == Flut5MarkList.cardFrame
              ? _addCardMark(x, y, size, c, d, width, faded)
              : _addTurnedMark(x, y, size, c, d, width, faded);
        }
        at += takes;
      }
      if (!isAdded) return 0;
      if (kind == lastKind && color == lastColor && size == lastSize) {
        savedEighths++;
      } else {
        savedEighths += 8;
        lastKind = kind;
        lastColor = color;
        lastSize = size;
      }
    }
    _ownEdges++;
    return math.max(1, savedEighths >> 3);
  }

  /// Adds a filled circle, if there is a cell for it. [_addDisc] adds others.
  bool _addDot(double x, double y, double radius, int color) {
    if (radius != _dotRadius || _scale != _dotScale) {
      if (!_startDisc(radius)) return false;
      _dotRadius = radius;
      _dotScale = _scale;
      _dotReach = radius + 0.5 / _scale;
      final units = _dotReach * _units;
      _dotLeft = _cellX - units;
      _dotRight = _cellX + units;
      _dotTop = _cellY - units;
      _dotBottom = _cellY + units;
    }
    _reserve(6);
    final positions = _positions, coordinates = _coordinates, colors = _colors;
    final reach = _dotReach;
    final left = _dotLeft, right = _dotRight;
    final top = _dotTop, bottom = _dotBottom;
    final middleX = _xx * x + _xy * y + _dx, middleY = _yx * x + _yy * y + _dy;
    // From the middle to that of the right side, and of the lower one.
    final sideX = _xx * reach, sideY = _yx * reach;
    final downX = _xy * reach, downY = _yy * reach;
    final firstX = middleX - sideX - downX, firstY = middleY - sideY - downY;
    var vertex = _vertexCount, to = 2 * vertex;
    if (vertex != _part.firstVertex || _followsCorners) {
      positions[to] = positions[to - 2];
      positions[to + 1] = positions[to - 1];
      coordinates[to] = coordinates[to - 2];
      coordinates[to + 1] = coordinates[to - 1];
      colors[vertex] = colors[vertex - 1];
      positions[to + 2] = firstX;
      positions[to + 3] = firstY;
      coordinates[to + 2] = left;
      coordinates[to + 3] = top;
      colors[vertex + 1] = color;
      vertex += 2;
      to += 4;
    }
    positions[to] = firstX;
    positions[to + 1] = firstY;
    positions[to + 2] = middleX + sideX - downX;
    positions[to + 3] = middleY + sideY - downY;
    positions[to + 4] = middleX - sideX + downX;
    positions[to + 5] = middleY - sideY + downY;
    positions[to + 6] = middleX + sideX + downX;
    positions[to + 7] = middleY + sideY + downY;
    coordinates[to] = left;
    coordinates[to + 1] = top;
    coordinates[to + 2] = right;
    coordinates[to + 3] = top;
    coordinates[to + 4] = left;
    coordinates[to + 5] = bottom;
    coordinates[to + 6] = right;
    coordinates[to + 7] = bottom;
    colors[vertex] = color;
    colors[vertex + 1] = color;
    colors[vertex + 2] = color;
    colors[vertex + 3] = color;
    _vertexCount = vertex + 4;
    return true;
  }

  bool _addUprightBox(
    double left,
    double top,
    double right,
    double bottom,
    int color,
  ) => _writeBox(
    (left + right) / 2,
    (top + bottom) / 2,
    (right - left) / 2,
    (bottom - top) / 2,
    1,
    0,
    color,
  );

  /// Adds what [_addBox] adds. It is one strip here: along its upper half from
  /// left to right, and back along the lower one.
  bool _writeBox(
    double x,
    double y,
    double halfWidth,
    double halfHeight,
    double cos,
    double sin,
    int color,
  ) {
    final scale = _scale;
    final wide = halfWidth * scale, high = halfHeight * scale;
    // A little less than half a pixel, as the numbers are rounded.
    if (!(wide >= 0.499 && high >= 0.499) ||
        wide > Flut5ShapeMesh._longest ||
        high > Flut5ShapeMesh._longest) {
      return false;
    }
    _reserve(13);
    final positions = _positions, coordinates = _coordinates, colors = _colors;
    final reachX = halfWidth + 0.5 / scale, reachY = halfHeight + 0.5 / scale;
    final middleX = _xx * x + _xy * y + _dx, middleY = _yx * x + _yy * y + _dy;
    final sideX = (_xx * cos + _xy * sin) * reachX;
    final sideY = (_yx * cos + _yy * sin) * reachX;
    final downX = (_xy * cos - _xx * sin) * reachY;
    final downY = (_yy * cos - _yx * sin) * reachY;
    // See [_high].
    const edge = 0.5 - 16;
    final inside = -high - 16;
    var vertex = _vertexCount, to = 2 * vertex;
    final firstX = middleX - sideX - downX, firstY = middleY - sideY - downY;
    if (vertex != _part.firstVertex || _followsCorners) {
      positions[to] = positions[to - 2];
      positions[to + 1] = positions[to - 1];
      coordinates[to] = coordinates[to - 2];
      coordinates[to + 1] = coordinates[to - 1];
      colors[vertex] = colors[vertex - 1];
      positions[to + 2] = firstX;
      positions[to + 3] = firstY;
      coordinates[to + 2] = -0.5;
      coordinates[to + 3] = edge;
      colors[vertex + 1] = color;
      vertex += 2;
      to += 4;
    }
    positions[to] = firstX;
    positions[to + 1] = firstY;
    positions[to + 2] = middleX - sideX;
    positions[to + 3] = middleY - sideY;
    positions[to + 4] = middleX - downX;
    positions[to + 5] = middleY - downY;
    positions[to + 6] = middleX;
    positions[to + 7] = middleY;
    positions[to + 8] = middleX + sideX - downX;
    positions[to + 9] = middleY + sideY - downY;
    positions[to + 10] = middleX + sideX;
    positions[to + 11] = middleY + sideY;
    positions[to + 12] = middleX + sideX + downX;
    positions[to + 13] = middleY + sideY + downY;
    positions[to + 14] = middleX;
    positions[to + 15] = middleY;
    positions[to + 16] = middleX + downX;
    positions[to + 17] = middleY + downY;
    positions[to + 18] = middleX - sideX;
    positions[to + 19] = middleY - sideY;
    positions[to + 20] = middleX - sideX + downX;
    positions[to + 21] = middleY - sideY + downY;
    coordinates[to] = -0.5;
    coordinates[to + 1] = edge;
    coordinates[to + 2] = -0.5;
    coordinates[to + 3] = inside;
    coordinates[to + 4] = wide;
    coordinates[to + 5] = edge;
    coordinates[to + 6] = wide;
    coordinates[to + 7] = inside;
    coordinates[to + 8] = -0.5;
    coordinates[to + 9] = edge;
    coordinates[to + 10] = -0.5;
    coordinates[to + 11] = inside;
    coordinates[to + 12] = -0.5;
    coordinates[to + 13] = edge;
    coordinates[to + 14] = wide;
    coordinates[to + 15] = inside;
    coordinates[to + 16] = wide;
    coordinates[to + 17] = edge;
    coordinates[to + 18] = -0.5;
    coordinates[to + 19] = inside;
    coordinates[to + 20] = -0.5;
    coordinates[to + 21] = edge;
    final end = vertex + 11;
    while (vertex < end) {
      colors[vertex++] = color;
    }
    _vertexCount = end;
    return true;
  }

  bool _addOvalMark(
    double left,
    double top,
    double right,
    double bottom,
    int color,
  ) {
    final radiusX = (right - left) / 2, radiusY = (bottom - top) / 2;
    return _isCurve(radiusX, radiusY) &&
        _addFilledEllipse(
          (left + right) / 2,
          (top + bottom) / 2,
          radiusX,
          radiusY,
          color,
        );
  }

  /// Adds a rect with round corners, or its outline if it has a [width].
  bool _addCardMark(
    double left,
    double top,
    double right,
    double bottom,
    double radius,
    double width,
    int color,
  ) {
    final x = (left + right) / 2, y = (top + bottom) / 2;
    final halfWidth = (right - left) / 2, halfHeight = (bottom - top) / 2;
    // They are rounded: a radius of half a side may be a little more than that.
    radius = math.min(radius, math.min(halfWidth, halfHeight));
    return width == 0
        ? _addFilledCard(x, y, halfWidth, halfHeight, radius, color)
        : _addCardOutline(x, y, halfWidth, halfHeight, radius, width, color);
  }

  /// Adds a turned rect, or its outline if it has a [width].
  bool _addTurnedMark(
    double x,
    double y,
    double sideX,
    double sideY,
    double halfHeight,
    double width,
    int color,
  ) {
    final halfWidth = math.sqrt(sideX * sideX + sideY * sideY);
    final cos = sideX / halfWidth, sin = sideY / halfWidth;
    return width == 0
        ? _writeBox(x, y, halfWidth, halfHeight, cos, sin, color)
        : _addFrame(x, y, halfWidth, halfHeight, cos, sin, width, color);
  }

  /// Adds a mark of one of the kinds with four numbers and a [width].
  bool _addWideMark(
    int kind,
    double a,
    double b,
    double c,
    double d,
    double width,
    int color,
  ) {
    if (kind == Flut5MarkList.frame) {
      return _addFrame(
        (a + c) / 2,
        (b + d) / 2,
        (c - a) / 2,
        (d - b) / 2,
        1,
        0,
        width,
        color,
      );
    }
    if (kind == Flut5MarkList.hoop) {
      final radiusX = (c - a) / 2, radiusY = (d - b) / 2;
      return _isCurve(radiusX, radiusY) &&
          _addEllipseOutline(
            (a + c) / 2,
            (b + d) / 2,
            radiusX,
            radiusY,
            width / 2,
            color,
          );
    }
    final alongX = c - a, alongY = d - b;
    final length = math.sqrt(alongX * alongX + alongY * alongY);
    final x = (a + c) / 2, y = (b + d) / 2, half = width / 2;
    final cos = alongX / length, sin = alongY / length;
    if (kind == Flut5MarkList.line + 1) {
      return _writeRoundLine(x, y, length / 2, half, cos, sin, color);
    }
    final isSquare = kind == Flut5MarkList.line + 2;
    final reach = isSquare ? length / 2 + half : length / 2;
    return _writeBox(x, y, reach, half, cos, sin, color);
  }

  /// Adds a line with round ends around ([x], [y]), [halfLength] and [radius]
  /// to either side: what [_addRoundBox] adds for one.
  bool _writeRoundLine(
    double x,
    double y,
    double halfLength,
    double radius,
    double cos,
    double sin,
    int color,
  ) {
    if (halfLength * _scale > Flut5ShapeMesh._longest || !_startDisc(radius)) {
      return false;
    }
    _reserve(10);
    final positions = _positions, coordinates = _coordinates, colors = _colors;
    final reach = radius + 0.5 / _scale, units = reach * _units;
    final xx = _xx * cos + _xy * sin, yx = _yx * cos + _yy * sin;
    final middleX = _xx * x + _xy * y + _dx, middleY = _yx * x + _yy * y + _dy;
    final nearX = xx * halfLength, nearY = yx * halfLength;
    final farX = xx * (halfLength + reach), farY = yx * (halfLength + reach);
    final downX = (_xy * cos - _xx * sin) * reach;
    final downY = (_yy * cos - _yx * sin) * reach;
    final cellX = _cellX;
    final left = cellX - units, right = cellX + units;
    final top = _cellY - units, bottom = _cellY + units;
    final firstX = middleX - farX - downX, firstY = middleY - farY - downY;
    var vertex = _vertexCount, to = 2 * vertex;
    if (vertex != _part.firstVertex || _followsCorners) {
      positions[to] = positions[to - 2];
      positions[to + 1] = positions[to - 1];
      coordinates[to] = coordinates[to - 2];
      coordinates[to + 1] = coordinates[to - 1];
      colors[vertex] = colors[vertex - 1];
      positions[to + 2] = firstX;
      positions[to + 3] = firstY;
      coordinates[to + 2] = left;
      coordinates[to + 3] = top;
      colors[vertex + 1] = color;
      vertex += 2;
      to += 4;
    }
    positions[to] = firstX;
    positions[to + 1] = firstY;
    positions[to + 2] = middleX - farX + downX;
    positions[to + 3] = middleY - farY + downY;
    positions[to + 4] = middleX - nearX - downX;
    positions[to + 5] = middleY - nearY - downY;
    positions[to + 6] = middleX - nearX + downX;
    positions[to + 7] = middleY - nearY + downY;
    positions[to + 8] = middleX + nearX - downX;
    positions[to + 9] = middleY + nearY - downY;
    positions[to + 10] = middleX + nearX + downX;
    positions[to + 11] = middleY + nearY + downY;
    positions[to + 12] = middleX + farX - downX;
    positions[to + 13] = middleY + farY - downY;
    positions[to + 14] = middleX + farX + downX;
    positions[to + 15] = middleY + farY + downY;
    coordinates[to] = left;
    coordinates[to + 1] = top;
    coordinates[to + 2] = left;
    coordinates[to + 3] = bottom;
    coordinates[to + 4] = cellX;
    coordinates[to + 5] = top;
    coordinates[to + 6] = cellX;
    coordinates[to + 7] = bottom;
    coordinates[to + 8] = cellX;
    coordinates[to + 9] = top;
    coordinates[to + 10] = cellX;
    coordinates[to + 11] = bottom;
    coordinates[to + 12] = right;
    coordinates[to + 13] = top;
    coordinates[to + 14] = right;
    coordinates[to + 15] = bottom;
    final end = vertex + 8;
    while (vertex < end) {
      colors[vertex++] = color;
    }
    _vertexCount = end;
    return true;
  }
}
