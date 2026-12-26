import 'flut5_edge_index.dart';

/// Follows shapes in the order they were drawn and marks the chains among
/// them: shapes that each touch or overlap one of the two before.
class Flut5ChainFinder() {
  /// So many shapes in a row, each lying on one of the two before it, are a
  /// chain, such as a brush stroke or a ribbon. Shapes scattered at random
  /// don't line up like that.
  static const int shortest = 6;

  /// Shapes closer than this, in logical pixels, touch: within a pixel their
  /// edges share the pixels between them.
  static const double reach = 0.75;

  int _start = 0;

  // Boxes of the last shape and the one before, grown by [reach].
  double _left1 = 0, _top1 = 0, _right1 = 0, _bottom1 = 0;
  double _left2 = 0, _top2 = 0, _right2 = 0, _bottom2 = 0;

  void begin(int shape) {
    _start = shape;
    _left1 = _left2 = _top1 = _top2 = double.infinity;
    _right1 = _right2 = _bottom1 = _bottom2 = double.negativeInfinity;
  }

  /// Goes on to [shape] and returns whether it lies on one of the two before.
  bool add(
    int shape,
    double left,
    double top,
    double right,
    double bottom,
    Flut5EdgeIndex edges,
  ) {
    final continues =
        (left < _right1 &&
            right > _left1 &&
            top < _bottom1 &&
            bottom > _top1) ||
        (left < _right2 && right > _left2 && top < _bottom2 && bottom > _top2);
    if (!continues) {
      end(shape, edges);
      _start = shape;
    }
    _left2 = _left1;
    _top2 = _top1;
    _right2 = _right1;
    _bottom2 = _bottom1;
    _left1 = left - reach;
    _top1 = top - reach;
    _right1 = right + reach;
    _bottom1 = bottom + reach;
    return continues;
  }

  /// Marks the shapes up to [shape] that make a chain, if they do.
  void end(int shape, Flut5EdgeIndex edges) {
    if (shape - _start < shortest) return;
    for (var i = _start; i < shape; i++) {
      edges.mark(i);
    }
  }
}
