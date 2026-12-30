// A hot restart in the browser takes the view away while the app still runs.
// From then on a canvas asks for no frame, and one that something else asks for
// isn't rendered: the web engine would throw for each, even after the restart.
import 'dart:ui' show FlutterView, Scene;

import 'package:flut5/core/flut5_restart_watch.dart';
import 'package:flut5/flut5.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the engine knows once it has taken every view away.
class _NoViews() extends Fake implements TestPlatformDispatcher {
  @override
  FlutterView? view({required int id}) => null;
}

/// A view that the engine can take away.
class _TakeableView(TestFlutterView view) extends TestFlutterView {
  this
    : super(
        view: view,
        platformDispatcher: view.platformDispatcher,
        display: view.display,
      );

  bool isTaken = false;
  int renders = 0;

  @override
  TestPlatformDispatcher get platformDispatcher =>
      isTaken ? _NoViews() : super.platformDispatcher;

  @override
  void render(Scene scene, {Size? size}) => renders++;
}

class _Sketch() extends Flut5Sketch {
  int draws = 0;

  @override
  void setup() => frameRate(10);

  @override
  void draw() {
    draws++;
    background(const Color(0xFF000000));
  }
}

const Duration _displayFrame = Duration(microseconds: 16667);

void main() {
  setUp(() => Flut5RestartWatch.debugIsUsed = true);
  tearDown(() => Flut5RestartWatch.debugIsUsed = null);

  bool asksForFrame() => SchedulerBinding.instance.hasScheduledFrame;

  /// Shows a sketch, and stops as its ticker sleeps.
  Future<(_Sketch, _TakeableView)> showSleeping(WidgetTester tester) async {
    final sketch = _Sketch();
    final view = _TakeableView(tester.view);
    await tester.pumpWidget(
      wrapWithView: false,
      View(
        view: view,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Flut5Canvas(sketch: sketch),
        ),
      ),
    );
    for (var i = 0; i < 30 || asksForFrame(); i++) {
      await tester.pump(_displayFrame);
      expect(i, lessThan(100), reason: 'never sleeps');
    }
    return (sketch, view);
  }

  /// Lets time go by without a frame, which only comes if it is asked for.
  Future<void> waitForWakeUp(WidgetTester tester) =>
      tester.binding.delayed(const Duration(milliseconds: 200));

  testWidgets('a sleeping canvas wakes while its view is there', (
    tester,
  ) async {
    final (sketch, view) = await showSleeping(tester);
    final draws = sketch.draws, renders = view.renders;
    await waitForWakeUp(tester);
    expect(asksForFrame(), isTrue);
    await tester.pump(_displayFrame);
    expect(sketch.draws, greaterThan(draws));
    expect(view.renders, greaterThan(renders));
  });

  testWidgets('it asks for no frame once the view is gone', (tester) async {
    final (sketch, view) = await showSleeping(tester);
    view.isTaken = true;
    await waitForWakeUp(tester);
    expect(asksForFrame(), isFalse);

    // Nor does it when the sketch tells it to, from a timer of its own.
    sketch.redraw();
    expect(asksForFrame(), isFalse);
    view.isTaken = false;
  });

  testWidgets('a stopped one asks for none when it is to loop again', (
    tester,
  ) async {
    final (sketch, view) = await showSleeping(tester);
    // Stopped while awake: a sleeping ticker asks for nothing by itself.
    await waitForWakeUp(tester);
    sketch.noLoop();
    await tester.pump(_displayFrame);
    expect(asksForFrame(), isFalse);
    view.isTaken = true;
    sketch.loop();
    expect(asksForFrame(), isFalse);
    view.isTaken = false;
  });

  testWidgets('a frame something else asks for is not rendered', (
    tester,
  ) async {
    final (_, view) = await showSleeping(tester);
    final renders = view.renders;
    final rendered = tester.binding.renderViews.toSet();
    view.isTaken = true;
    SchedulerBinding.instance.scheduleFrame();
    await tester.pump(_displayFrame);
    expect(view.renders, renders);
    expect(asksForFrame(), isFalse);

    // A restarted app is never taken apart, but this one is.
    view.isTaken = false;
    rendered
        .difference(tester.binding.renderViews.toSet())
        .forEach(tester.binding.addRenderView);
  });

  testWidgets('it only looks where the app can be restarted', (tester) async {
    Flut5RestartWatch.debugIsUsed = false;
    final (_, view) = await showSleeping(tester);
    expect(SchedulerBinding.instance.transientCallbackCount, 0);
    view.isTaken = true;
    await waitForWakeUp(tester);
    expect(asksForFrame(), isTrue);
    view.isTaken = false;
  });

  testWidgets('nothing is left when the canvas goes away', (tester) async {
    await showSleeping(tester);
    expect(SchedulerBinding.instance.transientCallbackCount, 1);
    await tester.pumpWidget(const SizedBox());
    expect(SchedulerBinding.instance.transientCallbackCount, 0);
  });
}
