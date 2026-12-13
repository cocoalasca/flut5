// Where cached glyphs are placed on the pixels of the screen. Also run it with
// `flutter test --platform chrome`: numbers behave differently in JavaScript.
import 'dart:ui';

import 'package:flut5/core/render/flut5_glyph_grid.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Canvas canvas;

  setUp(() {
    canvas = Canvas(PictureRecorder());
    Flut5GlyphGrid.beginReplay(canvas);
  });
  tearDown(Flut5GlyphGrid.endReplay);

  for (final (pixelRatio, x, snapped, phase) in [
    (1.0, 20.0, 20.0, 0),
    (1.0, 20.3, 20.0, 1),
    (2.0, 20.3, 20.0, 2),
    (1.0, -0.1, 0.0, 0),
    (1.0, -0.3, -1.0, 3),
    (2.0, -10.1, -10.5, 3),
    (1.0, -300.0, -300.0, 0),
    (1.0, -300.5, -301.0, 2),
  ]) {
    test(
      'a glyph at $x with a pixel ratio of $pixelRatio is drawn at $snapped, '
      'from the raster $phase quarters of a pixel to the right',
      () {
        final grid = Flut5GlyphGrid.of(canvas, pixelRatio);
        expect(grid.isAligned(1, 0), isTrue);
        expect(grid.snapX(x), snapped);
        expect(grid.phase, phase);
      },
    );
  }
}
