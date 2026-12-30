// Shapes smaller than a pixel in a mesh, as there are under a filter, where
// pixels are large. In a wide blur they have to give off as much light as they
// would at full size. In a pixelate scope they have to look the way a browser's
// canvas draws them, one by one.
//
// Meshes need shaders, which tests in a browser don't have.
@TestOn('vm')
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_shape_mesh.dart';
import 'package:flut5/core/render/flut5_traced_path.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Only browsers draw with meshes, and they draw with Skia.
final Object? _needsSkia = ui.ImageFilter.isShaderFilterSupported
    ? 'Browsers draw with Skia'
    : null;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    Flut5Shaders.debugLoadsShapes = true;
    return Flut5Shaders.load();
  });
  tearDownAll(() => Flut5Shaders.debugLoadsShapes = null);
  setUp(() => Flut5ShapeMesh.debugIsUsed = true);
  tearDown(() => Flut5ShapeMesh.debugIsUsed = null);

  final fill = Paint()..color = const Color(0xFFFFFFFF);
  Paint stroke(double width, [StrokeCap cap = StrokeCap.butt]) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = cap
    ..color = const Color(0xFFFFFFFF);

  group('Give off as much light as they cover:', () {
    final shapes = <String, (double, bool Function(Flut5ShapeMesh mesh))>{
      'a dot': (
        math.pi * 0.3 * 0.3,
        (mesh) => mesh.addCircle(8.2, 7.6, 0.3, fill),
      ),
      'dots': (
        3 * math.pi * 0.2 * 0.2,
        (mesh) => mesh.addCircles(
          Float32List.fromList([4.1, 4.7, 8.3, 9.9, 12.5, 3.2]),
          0.2,
          fill,
        ),
      ),
      'a ring': (
        math.pi * (0.7 * 0.7 - 0.3 * 0.3),
        (mesh) => mesh.addCircle(8.2, 7.6, 0.5, stroke(0.4)),
      ),
      'a flat ellipse': (
        math.pi * 3 * 0.2,
        (mesh) => mesh.addEllipse(
          Rect.fromCenter(center: const Offset(8, 8), width: 6, height: 0.4),
          fill,
        ),
      ),
      'a dot between pixels': (
        math.pi * 0.5 * 0.5,
        (mesh) => mesh.addCircle(8, 8, 0.49999, fill),
      ),
      'a small rect': (
        0.5 * 0.3,
        (mesh) => mesh.addRect(const Rect.fromLTWH(6.3, 7.1, 0.5, 0.3), fill),
      ),
      'a narrow rect': (
        0.25 * 8,
        (mesh) => mesh.addRect(const Rect.fromLTWH(6.3, 4, 0.25, 8), fill),
      ),
      'a short line': (
        0.6 * 0.4,
        (mesh) => mesh.addLine(7, 7, 7.6, 7, stroke(0.4)),
      ),
    };
    for (final MapEntry(key: name, value: (area, add)) in shapes.entries) {
      test(name, () async {
        final mesh = _mesh(showsPixels: false);
        expect(add(mesh), isTrue);
        final light = (await _coverage(mesh)).reduce((a, b) => a + b);
        expect(light, closeTo(area, 0.12 * area + 0.02));
      });
    }
  }, skip: _needsSkia);

  for (final showsPixels in [false, true]) {
    test('Far away from the canvas they are left out at once, '
        'showsPixels: $showsPixels', () async {
      final mesh = _mesh(showsPixels: showsPixels);
      for (final far in [1e12, 1e19, 1e300, double.infinity, double.nan]) {
        for (final (x, y) in [(far, 8.0), (8.0, -far)]) {
          mesh
            ..addCircle(x, y, 0.3, fill)
            ..addCircles(Float32List.fromList([x, y]), 0.3, fill);
          if (showsPixels) continue;
          mesh
            ..addRect(Rect.fromLTWH(x, y, 0.5, 0.3), fill)
            ..addLine(x, y, x, y + 0.6, stroke(0.4));
        }
      }
      expect(mesh.addCircle(8.2, 7.6, 0.3, fill), isTrue);
      expect((await _coverage(mesh)).reduce(math.max), greaterThan(0));
    });
  }

  group('In blocks', () {
    test('a dot covers a pixel by how near its middle is', () async {
      for (final (x, y, radius) in [(8.5, 8.5, 0.2), (8.2, 7.9, 0.4)]) {
        final mesh = _mesh(showsPixels: true);
        expect(mesh.addCircle(x, y, radius, fill), isTrue);
        final coverage = await _coverage(mesh);
        for (var row = 6; row < 11; row++) {
          for (var column = 6; column < 11; column++) {
            final across = column + 0.5 - x, down = row + 0.5 - y;
            final away = math.sqrt(across * across + down * down);
            expect(
              coverage[_side * row + column],
              closeTo((radius + 0.5 - away).clamp(0, 1), 0.01),
              reason: '$column, $row',
            );
          }
        }
      }
    });

    test('many dots in one call look like single ones', () async {
      final centers = Float32List.fromList([4.1, 4.7, 8.3, 9.9, 12.5, 3.2]);
      final together = _mesh(showsPixels: true)..addCircles(centers, 0.3, fill);
      final apart = _mesh(showsPixels: true);
      for (var i = 0; i < centers.length; i += 2) {
        apart.addCircle(centers[i], centers[i + 1], 0.3, fill);
      }
      expect(await _coverage(together), await _coverage(apart));
    });

    test('a thin outline does not reach past its corners', () async {
      final corners = Float32List.fromList([8, 3, 13, 13, 3, 13]);
      final path = Flut5TracedPath()
        ..moveTo(8, 3)
        ..lineTo(13, 13)
        ..lineTo(3, 13)
        ..close();
      for (final add in <bool Function(Flut5ShapeMesh mesh)>[
        (mesh) => mesh.addPolygon(corners, stroke(0.5)),
        (mesh) => mesh.addPath(path, stroke(0.5)),
      ]) {
        final mesh = _mesh(showsPixels: true);
        expect(add(mesh), isTrue);
        final coverage = await _coverage(mesh);
        double at(int column, int row) => coverage[_side * row + column];
        expect(at(7, 2), lessThan(0.2));
        expect(at(7, 1), 0);
        expect(at(8, 1), 0);
        expect(at(8, 13), closeTo(0.25, 0.03));
        expect(at(8, 12), closeTo(0.25, 0.03));
      }
    });

    test('a line of short pieces is still there', () async {
      final path = Flut5TracedPath()..moveTo(2, 8);
      for (var i = 1; i <= 40; i++) {
        path.lineTo(2 + 0.3 * i, 8 + 0.1 * math.sin(i));
      }
      final mesh = _mesh(showsPixels: true);
      expect(mesh.addPath(path, stroke(0.5)), isTrue);
      final light = (await _coverage(mesh)).reduce((a, b) => a + b);
      expect(light, closeTo(6, 0.8));
    });

    test('the cap of a thin line is as long as it is wide', () async {
      Future<double> light(StrokeCap cap) async {
        final mesh = _mesh(showsPixels: true);
        expect(mesh.addLine(4, 8.5, 12, 8.5, stroke(0.4, cap)), isTrue);
        return (await _coverage(mesh)).reduce((a, b) => a + b);
      }

      expect(await light(StrokeCap.butt), closeTo(8 * 0.4, 0.05));
      expect(await light(StrokeCap.square), closeTo(8.4 * 0.4, 0.05));
    });
  }, skip: _needsSkia);
}

const int _side = 16;

Flut5ShapeMesh _mesh({required bool showsPixels}) => Flut5ShapeMesh()
  ..pixelRatio = 1
  ..addsTiny = true
  ..showsPixels = showsPixels
  ..place(1, 0, 0, 1, 0, 0, scale: 1);

/// How much of each pixel [mesh] covers, row by row.
Future<List<double>> _coverage(Flut5ShapeMesh mesh) async {
  final recorder = ui.PictureRecorder();
  mesh.draw(Canvas(recorder));
  final picture = recorder.endRecording();
  final image = await picture.toImage(_side, _side);
  final bytes = (await image.toByteData())!.buffer.asUint8List();
  picture.dispose();
  image.dispose();
  return [for (var i = 3; i < bytes.length; i += 4) bytes[i] / 255];
}
