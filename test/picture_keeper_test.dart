// Images made from a browser's canvas, which the app has to hold until the
// thread of the WebAssembly renderer is done with them.
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flut5/core/render/flut5_picture_keeper.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

ui.Image _image() {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawColor(const Color(0xFF123456), BlendMode.src);
  final picture = recorder.endRecording();
  final image = picture.toImageSync(2, 2);
  picture.dispose();
  return image;
}

extension on ui.Image {
  int get holds => debugGetOpenHandleStackTraces()!.length;
}

void main() {
  /// Tells that the renderer has drawn the frame with this number.
  void report(int frame) {
    final scheduler = SchedulerBinding.instance;
    scheduler.platformDispatcher.onReportTimings?.call([
      ui.FrameTiming(
        vsyncStart: 0,
        buildStart: 0,
        buildFinish: 0,
        rasterStart: 0,
        rasterFinish: 0,
        rasterFinishWallTime: 0,
        frameNumber: frame,
      ),
    ]);
  }

  int nextFrame() =>
      SchedulerBinding.instance.platformDispatcher.frameData.frameNumber + 1;

  testWidgets('An image is held until a frame without it is drawn', (
    tester,
  ) async {
    final keeper = Flut5PictureKeeper();
    final first = _image(), second = _image();
    keeper.show(first);
    expect(first.holds, 2);
    report(nextFrame() + 5);
    expect(first.holds, 2, reason: 'it is still shown');

    keeper.show(second);
    report(nextFrame() - 1);
    expect(first.holds, 2, reason: 'the last frame with it may be under way');
    report(nextFrame());
    expect(first.holds, 1);
    expect(second.holds, 2);

    keeper.clear();
    report(nextFrame());
    expect(second.holds, 1);
    expect(keeper.retiredCount, 0);
  });

  testWidgets('Images are let go of when no more frames come', (tester) async {
    var questions = 0;
    final keeper = Flut5PictureKeeper(
      hearFromRenderer: () async {
        questions++;
      },
    );
    final image = _image();
    keeper.show(image);
    keeper.clear();
    await tester.pump(const Duration(milliseconds: 900));
    expect(image.holds, 2);
    await tester.pump(const Duration(milliseconds: 1100));
    expect(questions, 2);
    expect(image.holds, 1);
  });

  testWidgets('A lot of images are not kept until the timings come', (
    tester,
  ) async {
    final answers = <Completer<void>>[];
    final keeper = Flut5PictureKeeper(
      hearFromRenderer: () {
        answers.add(Completer());
        return answers.last.future;
      },
      mostBytes: 12 * 2 * 2 * 4,
    );
    final images = [for (var i = 0; i < 20; i++) _image()];
    images.forEach(keeper.show);
    expect(answers, hasLength(1));
    answers.last.complete();
    await tester.pump();
    expect(images.first.holds, 2, reason: 'a frame may have waited');
    expect(answers, hasLength(2));
    answers.last.complete();
    await tester.pump();
    // Those that were there when it asked.
    expect(images.first.holds, 1);
    expect(images[12].holds, 1);
    expect(images[13].holds, 2);
    expect(images.last.holds, 2);
    keeper.clear();
    report(nextFrame());
    expect(images.map((image) => image.holds), everyElement(1));
  });
}
