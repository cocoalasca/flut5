// Finding the shapes that share an edge: which count, and which of the many
// that merely come close don't. Run them with `--platform chrome` too, where
// integers are doubles and the index hashes with them.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flut5/core/render/flut5_edge_index.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Points = List<(double, double)>;

/// Which of [shapes], each a polygon, share an edge with another.
List<int> _sharing(
  List<_Points> shapes, {
  double side = 20,
  Flut5EdgeIndex? index,
}) {
  final marks = Uint8List(shapes.length);
  final edges = (index ?? Flut5EdgeIndex())..start(marks, shapes.length, side);
  for (final (shape, points) in shapes.indexed) {
    for (var i = 0; i < points.length; i++) {
      final (x1, y1) = points[i];
      final (x2, y2) = points[(i + 1) % points.length];
      edges.addEdge(shape, x1, y1, x2, y2);
    }
  }
  expect(edges.gaveUp, isFalse);
  final found = edges.finish(shapes.length);
  final sharing = [
    for (var i = 0; i < shapes.length; i++)
      if (marks[i] != 0) i,
  ];
  expect(sharing, hasLength(found));
  return sharing;
}

_Points _box(double left, double top, double width, double height) => [
  (left, top),
  (left + width, top),
  (left + width, top + height),
  (left, top + height),
];

_Points _turned(_Points points, double angle) => [
  for (final (x, y) in points)
    (
      x * math.cos(angle) - y * math.sin(angle),
      x * math.sin(angle) + y * math.cos(angle),
    ),
];

void main() {
  test('boxes side by side share an edge, boxes apart do not', () {
    final boxes = [
      _box(10.3, 10, 20, 20),
      _box(30.3, 10, 20, 20),
      _box(60, 10, 20, 20),
      _box(60.5, 45, 20, 20),
    ];
    expect(_sharing(boxes), [0, 1]);
  });

  test('a stretch of an edge is enough, a corner is not', () {
    expect(_sharing([_box(0, 0, 20, 20), _box(20, 15, 20, 20)]), [0, 1]);
    expect(_sharing([_box(0, 0, 20, 20), _box(20, 20, 20, 20)]), isEmpty);
    // Both start on one line, the second far inside the first.
    expect(_sharing([_box(0, 0, 900, 20), _box(700, 0, 20, 8)]), [0, 1]);
  });

  test('it makes no difference which way round or how far off', () {
    for (final angle in [0.0, 0.3, 1.2, math.pi / 2, 2.7, math.pi, 4.4, 5.9]) {
      for (final (dx, dy) in [
        (0.0, 0.0),
        (-3000.5, 1200.25),
        (90000.0, -7.0),
      ]) {
        final boxes = [
          _turned(_box(dx, dy, 20, 20), angle),
          _turned(_box(dx + 20, dy + 3, 20, 20), angle).reversed.toList(),
          _turned(_box(dx + 50, dy, 20, 20), angle),
        ];
        expect(_sharing(boxes), [0, 1], reason: '$angle, $dx, $dy');
      }
    }
  });

  test('upright and turned rects are filed like their corners', () {
    final marks = Uint8List(4);
    final edges = Flut5EdgeIndex()..start(marks, 4, 20);
    edges.addUprightRect(0, 10, 10, 30, 30);
    for (final (i, (x, y)) in [(30.0, 25.0), (60.0, 60.0)].indexed) {
      edges.addEdge(i + 1, x, y, x + 10, y);
      edges.addEdge(i + 1, x + 10, y, x, y + 10);
      edges.addEdge(i + 1, x, y + 10, x, y);
    }
    // The same square as the first, turned into place: its top is the
    // first one's right side.
    const right = 30.0;
    edges.addTurnedRect(3, 10, -right, 30, -right + 8, 0, 1);
    expect(edges.finish(4), 3);
    expect(marks, [1, 1, 0, 1]);
  });

  test('edges that are off by single precision count when they match', () {
    double single(double value) => (Float32List(1)..[0] = value)[0];
    _Points rounded(_Points points) => [
      for (final (x, y) in points) (single(x), single(y)),
    ];
    final far = [for (var i = 0; i < 30; i++) _box(40.3 * i, 500, 20, 20)];
    // Whole edges in common count by themselves.
    final pair = [_box(700.1, 10.1, 20.2, 20), _box(720.3, 10.1, 20.2, 20)];
    expect(_sharing([pair[0], rounded(pair[1]), ...far]), [0, 1]);
    // A stretch in common only counts when many shapes have one.
    final brick = rounded(_box(720.3, 17.1, 20.2, 20));
    expect(_sharing([pair[0], brick]), [0, 1]);
    expect(_sharing([pair[0], brick, ...far]), isEmpty);
  });

  test('thousands of shapes at random hardly ever share one', () {
    final random = math.Random(8);
    double at(double size) => random.nextDouble() * size;
    final shapes = [
      for (var i = 0; i < 3000; i++)
        i.isEven
            ? _box(at(1280), at(720), 20, 4 + at(30))
            : _turned(_box(at(1280), at(720), 4 + at(30), 20), at(7)),
    ];
    expect(_sharing(shapes), isEmpty);
    // Two among them that do are still found.
    shapes[1200] = _box(100.1, 50.2, 20, 20);
    shapes[2900] = _box(120.1, 65.2, 20, 30);
    expect(_sharing(shapes), [1200, 2900]);
  });

  test('one index serves run after run', () {
    final index = Flut5EdgeIndex();
    final pair = [_box(10, 10, 20, 20), _box(30, 10, 20, 20)];
    for (var run = 0; run < 200; run++) {
      expect(_sharing(pair, index: index), [0, 1]);
      // The second box of the last run is not there any more.
      expect(_sharing([pair.first], index: index), isEmpty);
    }
  });

  test('a crowd on one line is given up, not gone through', () {
    final marks = Uint8List(4000);
    final edges = Flut5EdgeIndex()..start(marks, 4000, 20);
    for (var i = 0; i < 4000; i++) {
      edges.addUprightRect(i, 10, 10, 30.0 + i, 30.0 + i * 0.5);
    }
    expect(edges.gaveUp, isTrue);
  });

  test('edges of no length and nowhere are left out', () {
    final edges = Flut5EdgeIndex()..start(Uint8List(2), 2, 20);
    for (final bad in [double.nan, double.infinity, double.negativeInfinity]) {
      edges.addEdge(0, bad, 0, 10, 10);
      edges.addEdge(0, 0, 0, 10, bad);
      edges.addEdge(0, bad, bad, bad, bad);
    }
    edges.addEdge(0, 5, 5, 5, 5);
    edges.addEdge(1, 5, 5, 5, 5);
    expect(edges.finish(2), 0);
  });
}
