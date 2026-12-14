// The merger of rect edges on its own: a grid comes to the same long lines
// wherever it sits, and nothing a sketch can pass makes it throw.
import 'dart:typed_data';

import 'package:flut5/core/render/flut5_rect_outline.dart';
import 'package:flutter_test/flutter_test.dart';

/// The rects of a [cols] x [rows] grid of [cell]-sized squares from
/// ([offset], [offset]), four doubles each.
Float64List _grid(int cols, int rows, double cell, double offset) {
  final rects = Float64List(cols * rows * 4);
  var at = 0;
  for (var row = 0; row < rows; row++) {
    for (var col = 0; col < cols; col++) {
      rects[at++] = offset + col * cell;
      rects[at++] = offset + row * cell;
      rects[at++] = offset + (col + 1) * cell;
      rects[at++] = offset + (row + 1) * cell;
    }
  }
  return rects;
}

/// The lines of [merged] as text, sorted, so two mergers can be compared
/// whatever order their tables hand the lines out in.
List<String> _sortedLines(Float32List merged) => [
  for (var i = 0; i < merged.length; i += 4)
    '${merged[i]},${merged[i + 1]} to ${merged[i + 2]},${merged[i + 3]}',
]..sort();

double _single(double value) => (Float32List(1)..[0] = value)[0];

void main() {
  group('The edges of a grid', () {
    // Whole pixels, halves, quarters and fractions with no short form: the
    // lines were hashed by what a double says of itself, which ends in zeros
    // for the middle two and sent all their lines to one slot.
    const places = <(String, double, double)>[
      ('on whole pixels', 4, 0),
      ('half a pixel off', 4, 0.5),
      ('a quarter off, cells of 4.25', 4.25, 0.25),
      ('cells of 6.4', 6.4, 0),
      ('cells of 7.3, a tenth off', 7.3, 0.1),
      ('left of and above the origin', 4, -300.5),
    ];
    for (final (name, cell, offset) in places) {
      test('merge to one line per wall $name', () {
        const cols = 120, rows = 90;
        final rects = _grid(cols, rows, cell, offset);
        final merged = Flut5RectOutline().merge(rects, rects.length)!;
        final far = offset + cols * cell, low = offset + rows * cell;
        final expected = <String>[
          for (var row = 0; row <= rows; row++)
            '${_single(offset)},${_single(offset + row * cell)} to '
                '${_single(far)},${_single(offset + row * cell)}',
          for (var col = 0; col <= cols; col++)
            '${_single(offset + col * cell)},${_single(offset)} to '
                '${_single(offset + col * cell)},${_single(low)}',
        ]..sort();
        expect(_sortedLines(merged), expected);
      });
    }

    test('come out the same from a merger that has grown its tables', () {
      final merger = Flut5RectOutline();
      final big = _grid(700, 3, 1.5, 0.25);
      merger.merge(big, big.length);
      final rects = _grid(40, 30, 2.5, 0.5);
      expect(
        _sortedLines(merger.merge(rects, rects.length)!),
        _sortedLines(Flut5RectOutline().merge(rects, rects.length)!),
      );
    });

    test('at zero count as one line, whichever sign the zero has', () {
      final rects = Float64List.fromList([
        -0.0, 0, 10, 10, //
        0.0, 10, 10, 20, //
        -0.0, 20, 10, 30, //
        0.0, 30, 10, 40,
      ]);
      final merged = Flut5RectOutline().merge(rects, rects.length)!;
      final atZero = [
        for (var i = 0; i < merged.length; i += 4)
          if (merged[i] == 0 && merged[i + 2] == 0)
            (merged[i + 1], merged[i + 3]),
      ];
      expect(atZero, [(0.0, 40.0)]);
    });
  });

  group('Rects no path can hold', () {
    test('with an edge beyond a 32-bit float are left unmerged', () {
      for (final beyond in [1e39, -1e39, double.maxFinite]) {
        final rects = Float64List.fromList([
          0, 0, 10, 10, //
          10, 0, 20, 10, //
          20, 0, beyond, 10,
        ]);
        expect(Flut5RectOutline().merge(rects, rects.length), isNull);
      }
    });

    test('with the largest coordinates a path holds still merge', () {
      const edge = 3.0e38;
      final rects = Float64List.fromList([
        -edge, -edge, 0, 0, //
        0, -edge, edge, 0, //
        -edge, 0, 0, edge, //
        0, 0, edge, edge,
      ]);
      final merged = Flut5RectOutline().merge(rects, rects.length);
      expect(merged, isNotNull);
      expect(merged!.length ~/ 4, 6);
    });
  });
}
