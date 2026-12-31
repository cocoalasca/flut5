/// clipRect() takes sides that go to the left or up, as rect() does.
library;

import 'package:flut5/flut5.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'A negative width or height clips to the same area as a positive one',
    () {
      // Not every canvas sorts the sides itself, so what is handed on counts.
      for (final radius in [null, 7.0]) {
        for (final invert in [false, true]) {
          ClipRenderItem clipOf(double x, double y, double w, double h) {
            final engine = Flut5Engine()
              ..clipRect(x, y, w, h, radius: radius, invert: invert);
            return engine.renderQueue.items.single as ClipRenderItem;
          }

          final expected = clipOf(10, 60, 30, 20);
          for (final clip in [
            clipOf(40, 80, -30, -20),
            clipOf(40, 60, -30, 20),
            clipOf(10, 80, 30, -20),
          ]) {
            expect(clip.rect, expected.rect);
            expect(clip.rrect, expected.rrect);
            expect(clip.invert, invert);
          }
        }
      }
    },
  );
}
