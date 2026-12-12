// Native reference frame capture & pixel-diff verification test.
//
// Capture baselines:
//   flutter test test/reference_fidelity_test.dart --dart-define=CAPTURE_REFS=true
//
// Verify exact 0-pixel diff against baselines:
//   flutter test test/reference_fidelity_test.dart --dart-define=VERIFY_REFS=true
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flut5/flut5.dart';
import 'package:flut5_bench/flut5_bench.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const bool _capture = bool.fromEnvironment('CAPTURE_REFS', defaultValue: false);
const bool _verify = bool.fromEnvironment('VERIFY_REFS', defaultValue: false);
const int _refFrames = int.fromEnvironment('REF_FRAMES', defaultValue: 20);
const double _refDpr = 2.0;

Directory get _refDir {
  final dir = Directory('${Directory.current.path}/../references/native');
  if (!dir.existsSync()) dir.createSync(recursive: true);
  return dir;
}

class _RefSketch({
  required final BenchScenarioSpec spec,
  required final bool fullResTrail,
}) extends Flut5Sketch {
  late BenchScenario scenario;
  int step = 0;

  @override
  Future<void> setup() async {
    Flut5TextCache.instance.clear();
    noLoop();
    scenario = spec.create();
    await scenario.setupScenario();
    if (spec.isTrail) {
      if (fullResTrail) {
        flut5.frameSnapshotResolutionFactor = 1.0;
        flut5.frameSnapshotResolutionFactorMax = 1.0;
      } else {
        flut5.clearFrameSnapshotResolutionFactor();
        flut5.frameSnapshotResolutionFactorMax = 1.0;
      }
      flut5.useSyncSnapshotCapture = true;
    }
  }

  @override
  void draw() {
    scenario.drawScenario(step);
    step++;
  }

  @override
  void dispose() {
    scenario.disposeScenario();
    super.dispose();
  }
}

Future<({Uint8List png, Uint8List rgba, int width, int height})> _renderScenario(
  WidgetTester tester,
  BenchScenarioSpec spec, {
  required bool fullResTrail,
}) async {
  tester.view.physicalSize = const Size(1280, 800);
  tester.view.devicePixelRatio = _refDpr;
  addTearDown(tester.view.reset);

  final key = GlobalKey();
  final sketch = _RefSketch(spec: spec, fullResTrail: fullResTrail);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: Colors.transparent,
        body: Center(
          child: SizedBox(
            width: 640,
            height: 400,
            child: RepaintBoundary(
              key: key,
              child: Flut5Canvas(sketch: sketch),
            ),
          ),
        ),
      ),
    ),
  );

  // Let async setup() (including decodeImageFromPixels) complete and paint frame 1.
  await tester.runAsync(() async {
    for (var i = 0; i < 400 && !sketch.isReady; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
  });
  expect(
    sketch.isReady,
    isTrue,
    reason: 'Scenario ${spec.id} setup() did not finish within 10s',
  );
  await tester.pump();

  var safety = 0;
  while (sketch.step < _refFrames && safety++ < _refFrames + 20) {
    sketch.redraw();
    await tester.pump();
  }
  expect(sketch.step, _refFrames);

  late Uint8List png;
  late Uint8List rgba;
  late int pw;
  late int ph;

  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: _refDpr);
    pw = image.width;
    ph = image.height;
    final pngData = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    final rgbaData =
        (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    image.dispose();
    png = pngData.buffer.asUint8List(
      pngData.offsetInBytes,
      pngData.lengthInBytes,
    );
    rgba = rgbaData.buffer.asUint8List(
      rgbaData.offsetInBytes,
      rgbaData.lengthInBytes,
    );
  });

  // Unmount cleanly so sketch resources dispose.
  await tester.pumpWidget(const SizedBox.shrink());
  return (png: png, rgba: rgba, width: pw, height: ph);
}

Future<Uint8List> _decodePngToRgba(Uint8List pngBytes) async {
  final codec = await ui.instantiateImageCodec(pngBytes);
  final frame = await codec.getNextFrame();
  final data = (await frame.image.toByteData(
    format: ui.ImageByteFormat.rawRgba,
  ))!;
  frame.image.dispose();
  codec.dispose();
  return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
}

void main() {
  for (final spec in benchScenarioCatalog) {
    if (spec.category == 'gpu_batch') continue;
    final passes = spec.isTrail
        ? [(suffix: '_fullres', fullRes: true), (suffix: '_default', fullRes: false)]
        : [(suffix: '', fullRes: false)];

    for (final pass in passes) {
      final name = '${spec.id}${pass.suffix}';
      testWidgets(
        'native reference: $name',
        (tester) async {
          final rendered = await _renderScenario(
            tester,
            spec,
            fullResTrail: pass.fullRes,
          );
          final file = File('${_refDir.path}/$name.png');
          if (_capture) {
            file.writeAsBytesSync(rendered.png);
            // ignore: avoid_print
            print(
              'CAPTURED native $name (${rendered.width}x${rendered.height}, '
              '${rendered.png.length} bytes)',
            );
            return;
          }
          expect(
            file.existsSync(),
            isTrue,
            reason: 'Missing baseline reference ${file.path}',
          );
          late Uint8List refRgba;
          await tester.runAsync(() async {
            refRgba = await _decodePngToRgba(file.readAsBytesSync());
          });
          expect(rendered.rgba.length, refRgba.length);
          var diffPixels = 0;
          var maxDiff = 0;
          var sumAbs = 0;
          for (var i = 0; i < refRgba.length; i += 4) {
            final dr = (rendered.rgba[i] - refRgba[i]).abs();
            final dg = (rendered.rgba[i + 1] - refRgba[i + 1]).abs();
            final db = (rendered.rgba[i + 2] - refRgba[i + 2]).abs();
            final da = (rendered.rgba[i + 3] - refRgba[i + 3]).abs();
            if (dr != 0 || dg != 0 || db != 0 || da != 0) {
              diffPixels++;
              sumAbs += dr + dg + db + da;
              final m = [dr, dg, db, da].reduce((a, b) => a > b ? a : b);
              if (m > maxDiff) maxDiff = m;
            }
          }
          final mae = sumAbs / refRgba.length;
          // ignore: avoid_print
          print(
            'DIFF native $name: differing_pixels=$diffPixels max_channel_diff=$maxDiff/255 mae=${mae.toStringAsFixed(6)}',
          );
          if (!spec.isTrail) {
            expect(
              diffPixels,
              0,
              reason: '$name differed by $diffPixels pixels (max $maxDiff/255)',
            );
          } else {
            expect(
              maxDiff,
              lessThanOrEqualTo(2),
              reason:
                  'Trail reference $name regressed: $diffPixels pixels (max $maxDiff/255, mae=$mae)',
            );
            expect(
              mae,
              lessThan(0.01),
              reason:
                  'Trail reference $name MAE regressed: mae=$mae (max $maxDiff/255)',
            );
          }
        },
        skip: !_capture && !_verify,
        timeout: const Timeout(Duration(minutes: 5)),
      );
    }
  }
}
