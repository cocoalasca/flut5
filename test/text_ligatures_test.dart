// Joined letters that are almost as wide as the single ones, as "fi" in Times.
// In which sizes they are told apart must not depend on whether the font has a
// table of its letters yet.
@TestOn('vm')
library;

import 'dart:io';

import 'package:flut5/flut5.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const String _family = 'TextLigaturesFont';

/// A font of macOS. The one that comes with Flutter has none of such letters.
const String _path = '/System/Library/Fonts/Times.ttc';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final cache = Flut5TextCache.instance;

  Flut5GlyphFont fontOf(double size) => cache.fontFor(
    _family,
    size,
    FontWeight.normal,
    FontStyle.normal,
    null,
    '',
  );

  List<String> glyphsOf(String text, double size) =>
      cache.linesOf(fontOf(size), text, null, null).single.glyphs;

  test('Letters stay joined once a font has a table', () async {
    final bytes = File(_path).readAsBytesSync();
    final loader = FontLoader(_family)
      ..addFont(Future.value(ByteData.sublistView(bytes)));
    await loader.load();
    cache.clear();
    fontOf(20);
    const sizes = [20.0, 40.0, 70.0, 100.0, 300.0];
    final before = [for (final size in sizes) glyphsOf('fly fi 1', size)];
    expect(before.last, contains('fi'));
    for (var i = 0; i < 40; i++) {
      glyphsOf('a$i', 20);
      glyphsOf('b$i', 100);
    }
    for (final (index, size) in sizes.indexed) {
      expect(Flut5TextCache.debugHasLetterTable(fontOf(size)), isTrue);
      final after = glyphsOf('fly fi 2', size);
      expect(after.sublist(0, after.length - 1), [
        ...before[index].take(before[index].length - 1),
      ], reason: 'in $size');
      // It measures them as it draws them.
      expect(
        cache.lineWidthOf(fontOf(size), 'fly fi 3'),
        closeTo(cache.widthOf(fontOf(size), 'fly fi 2'), 1e-2),
      );
    }
  }, skip: !File(_path).existsSync());
}
