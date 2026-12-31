// Whether Impeller draws is found out in one place, so that a new Flutter
// version only has to be checked against that one.
@TestOn('vm')
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_renderer.dart';
import 'package:flut5/core/render/flut5_soft_fill.dart';
import 'package:flut5/core/render/items/flut5_blur_render_item.dart';
import 'package:flut5/core/render/items/flut5_rect_outline_render_item.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('all parts of the library know the same renderer', () {
    // Impeller with `flutter test --enable-impeller`, Skia without.
    final isImpeller = ui.ImageFilter.isShaderFilterSupported;
    expect(Flut5Renderer.isImpeller, isImpeller);
    expect(Flut5SoftFill.onImpeller, isImpeller);
    expect(RectOutlineRenderItem.linesAllowed, isImpeller);
    expect(BlurRenderItem.boundLayers, !isImpeller);
  });

  test('nothing else asks Flutter for it', () {
    final asking = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File &&
            file.path.endsWith('.dart') &&
            file.readAsStringSync().contains('isShaderFilterSupported'))
          file.uri.pathSegments.last,
    ];
    expect(asking, ['flut5_renderer.dart']);
  });
}
