// Text that only adds light, in SCREEN and ADD: words next to each other share
// an item, and look as they do with an item each.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/flut5.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'sdk_font.dart';

const String _family = 'TextBlendFont';
const Color _back = Color(0xFF203040);

/// Impeller computes SCREEN by itself, a little differently for each call on the
/// software GPU of `flutter test --enable-impeller`.
int get _tolerance => ui.ImageFilter.isShaderFilterSupported ? 22 : 5;

Flut5Engine _engine() => Flut5Engine()
  ..background(_back)
  ..textFont(_family)
  ..textSize(26)
  ..noStroke();

Color _colorOf(int word) =>
    Color.fromARGB(150 + word * 20, 40 * word, 200 - 30 * word, 120);

/// Draws words that lie over each other, and tells after each of them.
void _drawWords(Flut5Engine engine, [void Function()? afterEach]) {
  for (var word = 0; word < 5; word++) {
    engine
      ..fill(_colorOf(word))
      ..text('AVATAR', 6 + word * 9.0, 8 + word * 5.0);
    afterEach?.call();
  }
}

List<TextDynamicBatchRenderItem> _batchesOf(Flut5Engine engine) {
  engine.renderQueue.flushPending();
  return engine.renderQueue.items
      .whereType<TextDynamicBatchRenderItem>()
      .toList();
}

Future<Uint8List> _pixels(Flut5Engine engine) async {
  final recorder = ui.PictureRecorder();
  engine.renderQueue.execute(Canvas(recorder)..scale(3));
  final picture = recorder.endRecording();
  final image = await picture.toImage(540, 200);
  picture.dispose();
  final bytes = (await image.toByteData())!.buffer.asUint8List();
  image.dispose();
  return bytes;
}

int _mostDifferent(Uint8List drawn, Uint8List expected) {
  var most = 0;
  for (var i = 0; i < drawn.length; i++) {
    most = math.max(most, (drawn[i] - expected[i]).abs());
  }
  return most;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final cache = Flut5TextCache.instance;

  setUpAll(() => loadSdkFont(_family));
  setUp(cache.clear);
  tearDown(cache.clear);

  for (final mode in [BlendMode.screen, BlendMode.plus]) {
    test('words in ${mode.name} share an item and look the same', () async {
      final shared = _engine()..blendMode(mode);
      _drawWords(shared);
      final batch = _batchesOf(shared).single;
      expect(batch.blendMode, mode);
      expect(batch.entries, hasLength(5));

      final apart = _engine()..blendMode(mode);
      _drawWords(apart, apart.renderQueue.flushPending);
      expect(_batchesOf(apart), hasLength(5));

      final plain = _engine();
      _drawWords(plain);

      final drawn = await _pixels(shared);
      expect(_mostDifferent(drawn, await _pixels(apart)), lessThan(_tolerance));
      expect(_mostDifferent(drawn, await _pixels(plain)), greaterThan(40));
    });
  }

  test('a new blend mode, a shape on top and an outline end an item', () {
    final engine = _engine()..blendMode(BlendMode.screen);
    _drawWords(engine);
    engine.blendMode(BlendMode.plus);
    _drawWords(engine);
    engine.rect(10, 10, 60, 30);
    _drawWords(engine);
    engine.blendMode(BlendMode.srcOver);
    _drawWords(engine);
    expect(_batchesOf(engine).map((batch) => batch.blendMode), [
      BlendMode.screen,
      BlendMode.plus,
      BlendMode.plus,
      BlendMode.srcOver,
    ]);

    // What only one word can do at a time stays an item of its own.
    final outlined = _engine()
      ..blendMode(BlendMode.screen)
      ..stroke(Colors.white);
    _drawWords(outlined);
    expect(_batchesOf(outlined), isEmpty);
    final multiplied = _engine()..blendMode(BlendMode.multiply);
    _drawWords(multiplied);
    expect(_batchesOf(multiplied), isEmpty);
  });
}
