// Render items drawn on their own: a retained item keeps its geometry while
// the engine reuses its scratch objects.
import 'dart:ui' as ui;

import 'package:flut5/flut5.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('scratch paths and matrices cannot mutate retained geometry', () async {
    final e = Flut5Engine()
      ..fill(Colors.white)
      ..noStroke();
    e.push();
    e.translate(40, 40);
    e.rotate(.3);
    e.scale(1.4);
    e.ellipse(0, 0, 18, 10);
    e.rect(20, 0, 12, 8, 3);
    e.arc(0, 25, 14, 10, 0, 2);
    e.pop();
    e.renderQueue.flushPending();
    final retained = e.renderQueue.items.toList();
    Future<List<int>> render() async {
      final r = ui.PictureRecorder();
      final c = Canvas(r);
      for (final item in retained) {
        item.execute(c);
      }
      final p = r.endRecording();
      final image = await p.toImage(120, 120);
      final data = await image.toByteData();
      image.dispose();
      p.dispose();
      return data!.buffer.asUint8List();
    }

    final before = await render();
    // Same frame on purpose: the scratch path and matrix are rewritten by
    // every transformed shape, while clear() ends the frame and hands the
    // batches' own paths back for reuse (see batch_path_reuse_test.dart).
    e.rotate(2);
    e.scale(4);
    e.ellipse(90, 90, 80, 40);
    e.rect(0, 0, 100, 80, 4);
    e.renderQueue.flushPending();
    expect(await render(), before);
  });
}
