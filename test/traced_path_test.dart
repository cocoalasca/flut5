import 'dart:ui';

import 'package:flut5/core/render/flut5_traced_path.dart';
import 'package:flutter_test/flutter_test.dart';

/// The [Path] of a later Flutter, with a member more.
abstract interface class _LaterPath() implements Path {
  void addStar(Offset center);
}

// Compiles only as long as a traced path takes members it doesn't know.
class _TracedLaterPath() extends Flut5TracedPath implements _LaterPath;

void main() {
  test('a path of a later Flutter has all it had and names what it lacks', () {
    final path = _TracedLaterPath()
      ..moveTo(10, 10)
      ..lineTo(30, 10)
      ..lineTo(30, 30)
      ..close();

    expect(
      () => path.addStar(Offset.zero),
      throwsA(
        isA<NoSuchMethodError>().having(
          (error) => '$error',
          'message',
          contains('addStar'),
        ),
      ),
    );
    // What was drawn before is still there.
    expect(path.getBounds(), const Rect.fromLTRB(10, 10, 30, 30));
    expect(path.contains(const Offset(25, 15)), isTrue);
  });
}
