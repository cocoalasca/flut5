import 'dart:math' as math;
import 'dart:typed_data';

/// Straight edges of shapes, filed by the line each lies on, to find the
/// shapes that share an edge or a stretch of one.
///
/// Only edges on the very same line count. The cells of a grid, the blocks of
/// a letter or the slices of a pie meet exactly, while shapes scattered at
/// random don't, however many of them overlap. Coordinates that went through
/// single precision are off by a little: edges within [_tolerance] of each
/// other count too if they start and end together, or once so many shapes
/// have one that it can't be chance.
class Flut5EdgeIndex() {
  /// Edges this close, in logical pixels, are on the same line. Arithmetic
  /// in doubles is far more exact, and among thousands of shapes placed at
  /// random no two edges come this close by chance.
  static const double _exact = 1e-6;

  /// Edges this close may be, with single-precision coordinates.
  static const double _tolerance = 5e-4;

  /// How many of the shapes, one in so many, must share an edge for those
  /// that only may ([_near]) to count.
  static const int _nearShare = 8;

  /// Edges that share less than this only touch at a corner.
  static const double _shortestStretch = 0.1;

  /// Lines go into bins of half a logical pixel and are cut into parts of
  /// equal length. Every edge has an entry for each part it reaches into.
  static const double _binsPerPixel = 2;
  double _partsPerPixel = 1 / 16;

  /// Directions, from 0 to just under half a turn, go into so many bins for
  /// every quarter turn.
  static const int _quarterTurn = 4096;

  /// Slot → number of the newest entry filed there. The numbers run on from
  /// one use to the next, so a slot holding one below [_firstNumber] is
  /// empty and the table needs no wiping.
  Int32List _slots = Int32List(256);
  int _firstNumber = 1;
  int _count = 0;
  static const int _mostSlots = 1 << 16;

  /// Per entry: the number of the one filed in its slot before it, its shape
  /// and its direction.
  Int32List _older = Int32List(256);
  Int32List _shapes = Int32List(256);
  Int32List _directions = Int32List(256);

  /// Per entry: the line's distance from the origin, and where along the
  /// line the edge starts and ends.
  Float64List _places = Float64List(256 * 3);

  /// Steps left before the search is given up.
  int _stepsLeft = 0;

  /// Whether the edges were too many or too crowded to go through. What is
  /// marked then is only a part.
  bool gaveUp = false;

  static const int _marked = 1;
  static const int _near = 2;
  Uint8List _marks = Uint8List(0);
  int _markedCount = 0;
  int _nearCount = 0;

  /// How many shapes are marked, or may be.
  int get found => _markedCount + _nearCount;

  /// Starts over for [shapeCount] shapes with sides about [typicalSide] long.
  /// [marks], all 0 at first, holds 1 after [finish] for every shape that
  /// shares an edge.
  void start(Uint8List marks, int shapeCount, double typicalSide) {
    _marks = marks;
    _markedCount = 0;
    _nearCount = 0;
    gaveUp = false;
    _stepsLeft = shapeCount * 64 + 4096;
    _partsPerPixel = 1 / math.min(math.max(typicalSide * 2, 16), 256);
    _firstNumber += _count;
    _count = 0;
    var slots = _slots.length;
    while (slots < shapeCount * 4 && slots < _mostSlots) {
      slots *= 2;
    }
    if (slots > _slots.length) {
      _slots = Int32List(slots);
      _firstNumber = 1;
    } else if (_firstNumber > 1 << 30) {
      _slots.fillRange(0, slots, 0);
      _firstNumber = 1;
    }
  }

  /// Marks [shape] without asking for a shared edge.
  void mark(int shape) {
    final before = _marks[shape];
    if (before == _marked) return;
    if (before == _near) _nearCount--;
    _marks[shape] = _marked;
    _markedCount++;
  }

  /// Settles which of the first [shapeCount] shapes are marked and returns
  /// how many.
  int finish(int shapeCount) {
    if (_nearCount == 0) return _markedCount;
    final counts = found * _nearShare >= shapeCount;
    final marks = _marks;
    for (var i = 0; i < shapeCount; i++) {
      if (marks[i] == _near) marks[i] = counts ? _marked : 0;
    }
    if (counts) _markedCount += _nearCount;
    _nearCount = 0;
    return _markedCount;
  }

  /// Files the sides of an upright rect.
  void addUprightRect(
    int shape,
    double left,
    double top,
    double right,
    double bottom,
  ) {
    _add(shape, 0, top, left, right);
    _add(shape, 0, bottom, left, right);
    _add(shape, _quarterTurn, -left, top, bottom);
    _add(shape, _quarterTurn, -right, top, bottom);
  }

  /// Files the sides of a rect measured along axes turned by the angle with
  /// this [cosine] and [sine].
  void addTurnedRect(
    int shape,
    double left,
    double top,
    double right,
    double bottom,
    double cosine,
    double sine,
  ) {
    _addAlong(shape, cosine, sine, top, left, right);
    _addAlong(shape, cosine, sine, bottom, left, right);
    _addAlong(shape, -sine, cosine, -left, top, bottom);
    _addAlong(shape, -sine, cosine, -right, top, bottom);
  }

  /// Files the edge from ([x1], [y1]) to ([x2], [y2]).
  void addEdge(int shape, double x1, double y1, double x2, double y2) {
    final dx = x2 - x1, dy = y2 - y1;
    final length = math.sqrt(dx * dx + dy * dy);
    if (!(length >= _shortestStretch && length.isFinite)) return;
    final x = dx / length, y = dy / length;
    final from = x * x1 + y * y1;
    _addAlong(shape, x, y, x * y1 - y * x1, from, from + length);
  }

  /// Files an edge in the direction ([x], [y]), of length 1, running from
  /// [from] to [to] along a line whose distance from the origin, towards
  /// (-[y], [x]), is [offset].
  void _addAlong(
    int shape,
    double x,
    double y,
    double offset,
    double from,
    double to,
  ) {
    // A line is the same both ways round: take the way that points down.
    if (y < 0) {
      _addAlong(shape, -x, -y, -offset, -to, -from);
      return;
    }
    final direction = x > 0
        ? (y / (x + y) * _quarterTurn).round()
        : _quarterTurn + (-x / (y - x) * _quarterTurn).round();
    if (direction == _quarterTurn * 2) {
      _add(shape, 0, -offset, -to, -from);
    } else {
      _add(shape, direction, offset, from, to);
    }
  }

  void _add(int shape, int direction, double offset, double from, double to) {
    if (gaveUp) return;
    final place = offset * _binsPerPixel;
    final bin = place.floor();
    // An edge close to the border of its bin may match one in the next.
    const border = _tolerance * _binsPerPixel;
    final into = place - bin;
    final beside = into < border
        ? -1
        : into > 1 - border
        ? 1
        : 0;
    final slots = _slots;
    final first = _firstNumber;
    final line = bin * _binStep + direction * _directionStep;
    final last = (to * _partsPerPixel).floor();
    for (var part = (from * _partsPerPixel).floor(); part <= last; part++) {
      final key = line + part * _partStep;
      final slot = key & (slots.length - 1);
      final newest = slots[slot];
      if (newest >= first) {
        _compare(newest, shape, direction, offset, from, to);
      }
      if (beside != 0) {
        final next = slots[(key + beside * _binStep) & (slots.length - 1)];
        if (next >= first) _compare(next, shape, direction, offset, from, to);
      }
      if (--_stepsLeft < 0) {
        gaveUp = true;
        return;
      }
      final entry = _count++;
      if (entry == _older.length) _grow();
      _older[entry] = newest;
      _shapes[entry] = shape;
      _directions[entry] = direction;
      final places = _places;
      final at = entry * 3;
      places[at] = offset;
      places[at + 1] = from;
      places[at + 2] = to;
      slots[slot] = first + entry;
    }
  }

  // Primes that spread bins, parts and directions over the slots.
  static const int _binStep = 7919;
  static const int _partStep = 104729;
  static const int _directionStep = 31;

  /// Marks [shape] and those its edge runs along, among the entry [number]
  /// and the ones filed in its slot before it.
  void _compare(
    int number,
    int shape,
    int direction,
    double offset,
    double from,
    double to,
  ) {
    final first = _firstNumber;
    final places = _places;
    for (; number >= first; number = _older[number - first]) {
      if (--_stepsLeft < 0) return;
      final entry = number - first;
      if (_directions[entry] != direction) continue;
      final at = entry * 3;
      final apart = places[at] - offset;
      if (apart > _tolerance || apart < -_tolerance) continue;
      final otherFrom = places[at + 1], otherTo = places[at + 2];
      final start = from > otherFrom ? from : otherFrom;
      final end = to < otherTo ? to : otherTo;
      if (end - start < _shortestStretch) continue;
      final other = _shapes[entry];
      if (other == shape) continue;
      if ((apart <= _exact && apart >= -_exact) ||
          ((from - otherFrom).abs() <= _tolerance &&
              (to - otherTo).abs() <= _tolerance)) {
        mark(other);
        mark(shape);
      } else {
        _markNear(other);
        _markNear(shape);
      }
    }
  }

  void _markNear(int shape) {
    if (_marks[shape] != 0) return;
    _marks[shape] = _near;
    _nearCount++;
  }

  void _grow() {
    final length = _older.length;
    _older = Int32List(length * 2)..setRange(0, length, _older);
    _shapes = Int32List(length * 2)..setRange(0, length, _shapes);
    _directions = Int32List(length * 2)..setRange(0, length, _directions);
    _places = Float64List(length * 6)..setRange(0, length * 3, _places);
  }
}
