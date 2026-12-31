// The mesh of a browser tells the shader which shape a triangle is part of by
// where in a large table its corners are. How that table is laid out stands in
// Dart and in the shader. This reads both, as Dart can't get at the numbers of a
// shader.
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The number behind [name] in a line such as `const float kDiscCell = 392.0;`.
double _numberOf(String source, String name) {
  final match = RegExp('\\b$name = ([0-9.]+);').firstMatch(source);
  expect(match, isNotNull, reason: '$name is not there');
  return double.parse(match!.group(1)!);
}

void main() {
  final shader = File('shaders/flut5_shapes.glsl').readAsStringSync();
  final mesh = File('lib/core/render/flut5_shape_mesh.dart').readAsStringSync();

  test('Wide rings are in the same cells for the mesh and the shader', () {
    expect(_numberOf(mesh, '_wideRingCell'), _numberOf(shader, 'kBandCell'));
    // The shader counts from the end of the discs, then of the ovals.
    expect(
      _numberOf(mesh, '_wideRingsStart'),
      _numberOf(shader, 'kDiscsEnd') + _numberOf(shader, 'kOvalsEnd'),
    );
    // How much the hole takes is a number from 0 up to this one.
    final steps = _numberOf(mesh, '_holeSteps').toInt();
    expect(
      shader,
      contains('float hole = (fine.x + 64.0 * fine.y) / $steps.0;'),
    );
  });
}
